part of '../player_page.dart';

/// Taking the video elsewhere: copying its link, downloading it, opening it in another player.
extension _PlayerLinksDownloads on _PlayerPageState {
  /// The address being played, as it is: for a torrent that is VyseTV's own engine on this
  /// device (127.0.0.1). Never offered in a watch party, where the link may be the host's.
  bool get _canCopyLink => !widget.party && _playUrl.isNotEmpty;

  bool get _linkIsLocal {
    final host = Uri.tryParse(_playUrl)?.host ?? '';
    return host == '127.0.0.1' || host == 'localhost' || host == '::1';
  }

  /// More → Download. Not in a watch party (the link there may be the host's own), not for a
  /// title from your server (it keeps its own copies), not for something already downloaded.
  bool get _canDownload {
    // (nothing is downloaded on a TV: see NavLayout.downloadsHere)
    if (!NavLayout.downloadsHere || widget.party || _sources.isEmpty || _playUrl.isEmpty || _loadingSources) return false;
    final s = widget.server;
    return s == null || (s is DirectPlayback && s.downloadable && !s.isLocal);
  }

  /// Saves what's playing to this device, fetched the way it streams: a file as a file, a stream
  /// piece by piece through the relay, a torrent through the torrent engine. It carries on after
  /// the player closes; Downloads in the navbar shows how far it is.
  Future<void> _download() async {
    if (!_canDownload) return;
    final src = _sources[_source];
    final ep = _ep;
    final url = _playUrl;
    final u = Uri.tryParse(url.split('#').first);
    final detail = ep != null ? [ep.code, ?ep.name].join(' · ') : (widget.media.year ?? '');
    void say(String text, {IconData icon = Icons.download_rounded}) {
      if (mounted) showToast(context, Text(text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: icon);
    }

    try {
      final lookup = await _downloadLookup();
      final meta = <String, Object?>{'lookup': ?lookup};
      final DownloadRequest r;
      // through the torrent engine: its address is on this device and names the torrent and file
      final hash = _torrent ?? (_linkIsLocal ? u?.queryParameters['link'] : null);
      final index = int.tryParse(u?.queryParameters['index'] ?? '');
      if (hash != null && hash.isNotEmpty && index != null && _linkIsLocal) {
        final file = await Torrents.fileOf(hash, index);
        r = DownloadRequest(
          title: widget.media.title,
          detail: detail,
          poster: widget.media.poster(),
          kind: DownloadKind.torrent,
          url: url,
          torrentHash: hash,
          torrentFile: index,
          trackers: _pick?.stream.trackers ?? const [],
          torrentTitle: _pick?.stream.release,
          extension: RegExp(r'\.([A-Za-z0-9]{2,4})$').firstMatch(file?.path ?? '')?[1],
          meta: meta,
        );
      } else if (_linkIsLocal || u == null || !u.scheme.startsWith('http')) {
        // a manifest VyseTV wrote for this play (some of Movy's servers): nothing to fetch as it is
        throw const DownloadRefused("This source can't be downloaded. Pick another one from Sources and try again.");
      } else {
        r = DownloadRequest(
          title: widget.media.title,
          detail: detail,
          poster: widget.media.poster(),
          kind: src.hls ? DownloadKind.hls : DownloadKind.file,
          url: url,
          headers: src.headers,
          exactHeaders: widget.server is DirectPlayback,
          audioLanguage: _audioNow?.language,
          subtitleLanguage: AppSettings.subtitleLanguage.value,
          meta: meta,
        );
      }
      final item = await Downloads.instance.add(r);
      say('Added to Downloads: ${[widget.media.title, ?ep?.code].join(' · ')}');
      unawaited(_saveSubtitleWith(item));
      if (mounted) _set(() => _panel = false); // the menu is done; the notice says the rest
    } on DownloadRefused catch (e) {
      say(e.message, icon: Icons.error_outline_rounded);
    } catch (_) {
      say("Couldn't start the download.", icon: Icons.error_outline_rounded);
    }
  }

  /// The subtitle that goes with a download: the one on now (not one inside the video: that
  /// comes along in the file), else the first in your language. Saved beside it, it plays with
  /// it offline. And what the title is, so more can be looked up when it plays.
  Future<void> _saveSubtitleWith(DownloadItem d) async {
    try {
      final on = _activeSubTrack;
      sub.SubtitleTrack? track = on != null && !_cameWithVideo(on) ? on : null;
      if (track == null && on == null) {
        final mine = sub.inLanguage(_subtitleTracks, sub.preferredLang()).where((t) => !_isBuiltIn(t.url) && t.provider != 'Built in').toList();
        track = mine.where((t) => !t.translated).firstOrNull ?? mine.firstOrNull;
      }
      if (track != null) {
        final content = _subCache[track.url] ?? await sub.fetchSubtitleContent(track);
        await Downloads.instance.saveSubtitle(d, content, lang: track.lang, language: track.language);
      }
    } catch (_) {}
  }

  /// What a download is, for its subtitles: the TMDB title and episode (an anime's episode as
  /// TMDB counts it, when it is found there).
  Future<Map<String, Object?>?> _downloadLookup() async {
    final ep = _ep;
    try {
      final a = widget.anime;
      if (a != null) {
        final spot = await AnimeTmdb.find(a.anime, ep?.number ?? 1).timeout(const Duration(seconds: 6));
        if (spot == null) return null;
        return {'tmdb': spot.tmdbId, 'tv': !spot.movie, 'season': ?spot.season, 'episode': ?spot.episode};
      }
      if (!widget.media.tmdbKnown || widget.server != null) return null;
      final (s, e) = await MetaAddons.tmdbEpisode(widget.media, ep?.season, ep?.number);
      return {'tmdb': widget.media.id, 'tv': widget.media.isTv, 'season': ?s, 'episode': ?e};
    } catch (_) {
      return null;
    }
  }

  Future<void> _copyLink() async {
    if (!_canCopyLink) return;
    await Clipboard.setData(ClipboardData(text: _playUrl));
    if (!mounted) return;
    showToast(context, const Text('Link copied', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.link_rounded);
  }

  Future<void> _openExternal(pz.ExternalPlayer p) async {
    if (_playUrl.isEmpty || widget.party) return;
    final ep = _ep;
    final title = ep == null ? widget.media.title : '${widget.media.title} · ${ep.code}';
    final headers = _sources.isEmpty ? const <String, String>{} : _sources[_source].headers;
    final err = await p.open(_playUrl, start: _position.value, title: title, headers: headers);
    if (!mounted) return;
    if (err == null) {
      unawaited(_player.pause());
      _set(() => _panel = false);
    }
    showToast(
      context,
      Text(err ?? 'Playing in ${p.name} · VyseTV is paused', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
      icon: err == null ? Icons.open_in_new_rounded : Icons.error_outline_rounded,
    );
  }
}
