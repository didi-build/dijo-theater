part of '../player_page.dart';

/// Subtitles: finding them (addons, sites, the video's own tracks, a torrent's files), picking one, putting it on and checking it plays.
extension _PlayerSubtitles on _PlayerPageState {
  /// A subtitle file of ours, the way Media3 is handed one.
  pz.SubtitleTrack _subFile(String path) => pz.SubtitleTrack.uri(
    Uri.file(path).toString(),
    title: _activeSubTrack?.language,
    language: RegExp(r'\.([a-z]{2,3})\.\w+$').firstMatch(path)?[1],
    isDefault: true,
  );

  String get _sidPrefix => _tvPlayer ? 'lgs-sid:' : (_media3 ? 'exo-sid:' : 'mpv-sid:');

  Future<String> _writeSub(sub.SubtitleTrack track, String content) async {
    final dir = Directory('${Directory.systemTemp.path}${Platform.pathSeparator}vyse_subs');
    await dir.create(recursive: true);
    final ext = content.trimLeft().startsWith('WEBVTT') ? 'vtt' : (content.contains('[Script Info]') ? 'ass' : 'srt');
    final lang = track.lang.split('-').first.toLowerCase().replaceAll(RegExp('[^a-z]'), '');
    final file = File('${dir.path}${Platform.pathSeparator}${track.url.hashCode.toUnsigned(32)}${lang.length >= 2 && lang.length <= 3 ? '.$lang' : ''}.$ext');
    await file.writeAsString(content);
    return file.path;
  }

  /// VyseTV's subtitle settings as mpv's style for plain-text subtitles (SRT, VTT). Styled ASS keeps
  /// its own look (mpv's default sub-ass-override=scale only scales it).
  Future<void> _applySubtitleStyle() async {
    // (drawn by the app from the settings as they stand: caption_overlay.dart listens itself)
    if (!_mpvSubtitles) return;
    // font, colours, outline, shadow, box, placement, styled-subtitle policy (Settings > Subtitles)
    await SubtitleStyle.apply(_player);
    // apply() put sub-pos back to its resting place: let the next frame lift it again if needed
    _subPos = -1;
    if (mounted) _set(() {});
  }

  void _syncSubPos(double pos) {
    final p = pos.clamp(40.0, 100.0).roundToDouble();
    if (p == _subPos) return;
    _subPos = p;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _subPos != p) return;
      _player.setProperty('sub-pos', p.toStringAsFixed(0)).catchError((Object _) {});
    });
  }

  void _applySubDelay() {
    _player.setProperty('sub-delay', (_subOffset - _offset).toStringAsFixed(3));
  }

  /// Your subtitle addons' files for the episode now playing (none when you have none), and
  /// those of the stream picked from your addons (its own, and the addons asked with its file's
  /// name and size, as Stremio asks).
  Future<List<sub.SubtitleTrack>> _addonSubtitles(PlayerEpisode? ep) async {
    final picked = _pick?.stream;
    final own = picked?.subtitles ?? const <sub.SubtitleTrack>[];
    if (Addons.subtitleAddons.isEmpty) return own;
    try {
      final t = await Addons.target(widget.media, season: ep?.season, episode: ep?.number, anime: widget.anime?.anime);
      return [...own, ...await Addons.subtitles(t, filename: picked?.filename, size: picked?.sizeBytes)];
    } catch (_) {
      return own;
    }
  }

  /// Films and shows: the usual subtitle sites plus your subtitle addons. (A title from a
  /// metadata addon: the sites only once it is matched to TMDB, with its episode where TMDB
  /// counts it.)
  Future<List<sub.SubtitleTrack>> _filmSubtitles(PlayerEpisode? ep) async {
    Future<List<sub.SubtitleTrack>> sites() async {
      if (!widget.media.tmdbKnown) return const [];
      final (s, e) = await MetaAddons.tmdbEpisode(widget.media, ep?.season, ep?.number);
      return sub.fetchSubtitles(widget.media, season: s, episode: e);
    }

    final l = await Future.wait([
      sites().catchError((Object _) => <sub.SubtitleTrack>[]),
      _addonSubtitles(ep),
    ]);
    return [...l[0], ...l[1]];
  }

  /// Anime: the addons' files join the servers' in the merged menu as they arrive, and so do
  /// the subtitle sites' ([_fetchSiteSubs]).
  void _fetchAddonSubs(int id) {
    _addonSubtitles(_ep).then((l) {
      if (!mounted || id != _loadId || l.isEmpty) return;
      _addonSubs = l;
      if (_sources.isNotEmpty && _source < _sources.length) _useAnimeExtras(_sources[_source], id);
    });
    _fetchSiteSubs(id);
  }

  /// Anime: the subtitle sites' files (OpenSubtitles and the rest, asked by TMDB's numbers), once
  /// the episode is found on TMDB (data/anime/anime_tmdb.dart): AniList counts a cour's episodes
  /// from 1, TMDB by seasons of the whole show.
  void _fetchSiteSubs(int id) {
    final a = widget.anime?.anime;
    if (a == null || _siteSubsFor == id) return;
    _siteSubsFor = id;
    final n = _ep?.number ?? 1;
    unawaited(() async {
      try {
        final spot = await AnimeTmdb.find(a, n);
        SubLog.line(spot == null ? 'ANIME on TMDB: episode $n not found' : 'ANIME on TMDB: episode $n is $spot');
        if (spot == null || !mounted || id != _loadId) return;
        final l = await sub.fetchSubtitlesFor(spot.tmdbId, tv: !spot.movie, season: spot.season, episode: spot.episode);
        if (!mounted || id != _loadId || l.isEmpty) return;
        _siteSubs = l;
        if (_sources.isNotEmpty && _source < _sources.length) _useAnimeExtras(_sources[_source], id);
      } catch (e) {
        SubLog.line('ANIME on TMDB: $e');
      }
    }());
  }

  /// Text subtitle tracks inside the video file (an MKV's), from mpv's track list. Pictures (PGS,
  /// VobSub) are left out: they have no text for the overlay to draw.
  Future<void> _scanEmbedded() async {
    if (!mounted) return;
    final mpv = _player;
    final id = _loadId;
    Future<String> get(String p) async {
      try {
        return await mpv.getProperty(p) ?? '';
      } catch (_) {
        return '';
      }
    }

    final found = <sub.SubtitleTrack>[];
    if (_notMpv) {
      // Media3 (and the mpv it hands over to) lists its tracks itself, under its own ids; so
      // does an LG TV's player
      for (final t in _player.state.tracks.subtitle) {
        if (t.isExternal || t.id == 'no' || t.id == 'auto') continue;
        final codec = (t.codec ?? '').toLowerCase();
        final lang = t.language ?? '';
        found.add(sub.subtitleTrack(
          'builtin-${t.id}',
          'Built in',
          lang.isEmpty ? 'und' : lang,
          '$_sidPrefix${t.id}',
          release: [if ((t.title ?? '').isNotEmpty) t.title!, if (t.isForced) 'Forced'].join(' · '),
          format: codec.contains('ass') || codec.contains('ssa') ? 'ass' : 'srt',
        ));
      }
    }
    final n = _notMpv ? 0 : int.tryParse(await get('track-list/count')) ?? 0;
    for (var i = 0; i < n; i++) {
      if (await get('track-list/$i/type') != 'sub' || await get('track-list/$i/external') == 'yes') continue;
      final codec = (await get('track-list/$i/codec')).toLowerCase();
      if (!const {'subrip', 'srt', 'ass', 'ssa', 'webvtt', 'mov_text', 'text'}.contains(codec)) continue;
      final sid = await get('track-list/$i/id');
      final lang = await get('track-list/$i/lang');
      final title = await get('track-list/$i/title');
      final forced = await get('track-list/$i/forced') == 'yes';
      found.add(sub.subtitleTrack(
        'builtin-$sid',
        'Built in',
        lang.isEmpty ? 'und' : lang,
        'mpv-sid:$sid',
        release: [if (title.isNotEmpty) title, if (forced) 'Forced'].join(' · '),
        format: codec == 'ass' || codec == 'ssa' ? 'ass' : 'srt',
      ));
    }
    if (!mounted || id != _loadId) return;
    // the file's chapters, for the rail
    final chapters = <PlayerChapter>[];
    final count = int.tryParse(await get('chapter-list/count')) ?? 0;
    for (var i = 0; i < count; i++) {
      final at = double.tryParse(await get('chapter-list/$i/time'));
      if (at == null) continue;
      final title = (await get('chapter-list/$i/title')).trim();
      chapters.add(PlayerChapter(Duration(milliseconds: ((at + _offset) * 1000).round()), title.isEmpty ? 'Chapter ${i + 1}' : title));
    }
    if (!mounted || id != _loadId) return;
    final files = _builtIn.where((t) => !_isBuiltIn(t.url));
    _set(() {
      _builtIn = [...found, ...files];
      _chapters = chapters;
    });
    // after Media3 handed over to mpv: the track that was on, under its new id
    final again = _rePick;
    if (again != null && found.isNotEmpty) {
      _rePick = null;
      final t = found.where((b) => b.lang == again.$1 && b.release == again.$2).firstOrNull ?? found.where((b) => b.lang == again.$1).firstOrNull;
      if (t != null) {
        unawaited(_setSubtitleTrack(t));
        return;
      }
    }
    _pickBuiltIn(id);
    unawaited(_autoSync.arm());
  }

  /// Subtitle files that came in the torrent, served by the engine; the language is read from
  /// the file name ("Movie.en.srt", "Subs/2_English.srt").
  Future<void> _torrentSubtitles(String hash, int id) async {
    final files = await Torrents.subtitleFiles(hash);
    if (files.isEmpty || !mounted || id != _loadId) return;
    final tracks = <sub.SubtitleTrack>[];
    for (final (i, f) in files.indexed) {
      final name = f.path.split(RegExp(r'[/\\]')).last;
      final words = name.replaceFirst(RegExp(r'\.[^.]+$'), '').split(RegExp(r'[\s._\-\[\]()]+')).where((w) => w.isNotEmpty).toList();
      String? lang;
      for (final w in words.reversed.take(3)) {
        lang = sub.exactLanguage(w);
        if (lang != null) break;
      }
      final ext = name.split('.').last.toLowerCase();
      tracks.add(sub.subtitleTrack('torrent-$i', 'Built in', lang ?? 'und', f.url, release: name, format: ext == 'ssa' ? 'ass' : ext));
    }
    if (!mounted || id != _loadId) return;
    _set(() => _builtIn = [..._builtIn.where((t) => _isBuiltIn(t.url)), ...tracks]);
    _pickBuiltIn(id);
  }

  /// With subtitles turning on by themselves, a built-in track in the Settings language (timed
  /// to this very file) beats one found online, unless one was picked by hand.
  void _pickBuiltIn(int id) {
    final r = _restoreSub;
    if (r != null && !_subsChosen && !_follower && id == _loadId) {
      // the one you had was inside the video: it's back as soon as the file lists it
      final url = r['url'];
      if (url is String && _isBuiltIn(url) && !url.startsWith(_sidPrefix)) {
        // remembered under the other engine's number for it: Settings' default takes over
        _restoreSub = null;
      } else {
        if (url is String && _isBuiltIn(url)) {
          final t = _builtIn.where((b) => b.url == url).firstOrNull;
          if (t != null) {
            _restoreSub = null;
            _subsChosen = true;
            _setSubtitleTrack(t);
          }
        }
        return; // the one you had comes first; nothing is picked for you meanwhile
      }
    }
    if (!AppSettings.autoSubtitles.value || _subsChosen || _follower || id != _loadId) return;
    if (_activeSubTrack?.provider == 'Built in') return;
    final mine = sub.inLanguage(_builtIn, sub.preferredLang());
    final pick = mine.where((t) => !t.release.contains('Forced')).firstOrNull ?? mine.firstOrNull;
    if (pick != null) _setSubtitleTrack(pick);
  }

  /// Match audio (Account > Subtitles): the sound changed language (a switch, or the first
  /// report of it), so subtitles picked for you follow it. One you picked yourself stays.
  void _followAudio() {
    final a = _audioNow;
    final lang = a == null ? null : _audioName(a);
    if (lang == sub.playingAudioLanguage) return;
    sub.playingAudioLanguage = lang;
    if (sub.subtitleMode != 'audio' || _subsChosen || _follower || _subtitleTracks.isEmpty) return;
    final want = sub.preferredLang();
    final on = _activeSubTrack;
    if (on != null && on.lang.split('-').first == want.split('-').first) return;
    final mine = sub.inLanguage(_subtitleTracks, want);
    if (mine.isEmpty) return;
    _subsPicked = _loadId;
    unawaited(_autoSubtitle(_loadId, mine));
  }

  void _loadSubtitles(int id, List<sub.SubtitleTrack> tracks) {
    try {
      if (!mounted || id != _loadId) return;
      _set(() {
        _subtitleTracks = _withStreamSubs(tracks);
        _subsLoading = false;
      });
      // with Auto-enable subtitles on, the first track in the Settings language (none in it: off)
      if (_follower && !_ownSubs) {
        _partyFollow(); // the host's subtitle, not ours
      } else if (_restoreSub != null && !_subsChosen) {
        _resumeSubtitle(id);
      } else if (AppSettings.autoSubtitles.value && !_subsChosen && _subsPicked != id && _activeSubTrack?.provider != 'Built in') {
        // once per episode: later refreshes (anime servers adding their tracks) keep what's on,
        // or off
        final mine = sub.inLanguage(_subtitleTracks, sub.preferredLang());
        final pick = mine.where((t) => !t.translated).firstOrNull ?? mine.firstOrNull;
        if (pick != null) {
          _subsPicked = id;
          unawaited(_autoSubtitle(id, mine));
        } else if (_activeSubTrack == null && _subtitle != 'Off') {
          _set(() => _subtitle = 'Off'); // the CC button stops claiming captions are on
        }
      }
    } catch (_) {}
  }

  /// The automatic subtitle: the first file in your language, and when that one won't load, the
  /// next in the same language (up to five), before saying it couldn't. Stops as soon as another
  /// is picked (by you, or by a newer load). It used to try the first only, and one link that
  /// failed left a film with no subtitles while others in your language were in the list (which
  /// file comes first changes with which sites answered in time).
  Future<void> _autoSubtitle(int id, List<sub.SubtitleTrack> mine) async {
    final real = mine.where((t) => !t.translated).toList();
    final order = real.isNotEmpty ? real : mine.take(1).toList();
    sub.SubtitleTrack? first;
    var tried = 0;
    for (final t in order) {
      if (tried >= 5) break;
      if (_subFailed.contains(t.url)) continue;
      tried++;
      first ??= t;
      final seq = _subSeq;
      if (await _setSubtitleTrack(t, quiet: true)) return;
      if (!mounted || id != _loadId || _subsChosen || _subSeq != seq + 1) return;
      SubLog.line('  the automatic pick tries the next ${t.language} file');
    }
    if (first == null || !mounted || id != _loadId) return;
    showToast(
      context,
      Text(
        tried == 1 ? "Couldn't load ${first.language} subtitles from ${first.provider}. Try another." : "Couldn't load any of $tried ${first.language} subtitles. Try another.",
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
      icon: Icons.error_outline_rounded,
    );
  }

  /// [tracks] with the playing link's own subtitle files first (a Cinejoy server's captions, made
  /// for that very stream), in place of any other link's.
  List<sub.SubtitleTrack> _withStreamSubs(List<sub.SubtitleTrack> tracks) {
    final own = _sources.isEmpty || _source >= _sources.length ? const <sub.SubtitleTrack>[] : _sources[_source].subtitles;
    final rest = tracks.where((t) => !sub.fromStream(t));
    if (own.isEmpty && rest.length == tracks.length) return tracks;
    return [...own, ...rest];
  }

  /// What to remember with your progress: the subtitle on, "off" if you turned them off, or null
  /// when nothing was chosen (Settings decides next time).
  Map<String, dynamic>? get _subMemo {
    final t = _activeSubTrack;
    if (t != null) {
      return {
        'id': t.id,
        'provider': t.provider,
        'lang': t.lang,
        'language': t.language,
        'release': t.release,
        'url': t.url,
        'format': t.format,
        if (t.translated) 'translated': true,
        // the timing is the automatic sync's, not yours (see _loadAndPlay)
        if (_autoOffset != null && _autoOffset == _subOffset) 'autoSync': true,
      };
    }
    return _subsChosen ? const {'off': true} : null;
  }

  /// Puts back the subtitle (and its delay) you had: the same file from the list when it's there,
  /// otherwise straight from its link. If it can't be loaded any more, Settings' default takes over.
  Future<void> _resumeSubtitle(int id) async {
    final r = _restoreSub;
    if (r == null) return;
    if (r['off'] == true) {
      _restoreSub = null;
      _subsChosen = true;
      await _setSubtitleTrack(null);
      return;
    }
    final url = '${r['url'] ?? ''}';
    if (url.isEmpty) {
      _restoreSub = null;
      return;
    }
    if (_isBuiltIn(url)) return; // waits for the file's own tracks (_pickBuiltIn)
    _restoreSub = null;
    final listed = _subtitleTracks.where((t) => t.url == url || (t.provider == r['provider'] && t.id == r['id'])).firstOrNull;
    final track = listed ??
        sub.SubtitleTrack(
          id: '${r['id'] ?? url}',
          provider: '${r['provider'] ?? 'Subtitles'}',
          lang: '${r['lang'] ?? 'und'}',
          language: '${r['language'] ?? 'Subtitles'}',
          release: '${r['release'] ?? ''}',
          url: url,
          format: '${r['format'] ?? 'srt'}',
          translated: r['translated'] == true,
        );
    _subsChosen = true;
    await _setSubtitleTrack(track);
    if (!mounted || id != _loadId || _activeSubTrack != null) return;
    // gone from where it came from: Settings' default, at no delay
    _subsChosen = false;
    if (_subOffset != 0) {
      _set(() => _subOffset = 0);
      _applySubDelay();
    }
    _loadSubtitles(id, _subtitleTracks);
  }

  /// Puts [track] on (null: off). True once it's on; false when it couldn't be loaded (said so
  /// unless [quiet]) or another was picked meanwhile.
  Future<bool> _setSubtitleTrack(sub.SubtitleTrack? track, {bool quiet = false}) async {
    final seq = ++_subSeq;
    SubLog.line(track == null
        ? 'PICK off'
        : 'PICK ${track.language} · ${track.provider} · ${track.format}${track.translated ? ' · translated' : ''} · ${SubLog.clip(track.release, 50)} · ${SubLog.clip(track.url, 90)}');
    _embeddedSid = null;
    if (track != null && _isBuiltIn(track.url)) {
      // a track inside the video file: the player already has it
      final sid = track.url.substring(8);
      _subPath = null;
      _autoSyncLeaves(); // (in time already; and it may be the one listened to)
      try {
        if (_notMpv) {
          final t = _player.state.tracks.subtitle.where((x) => x.id == sid).firstOrNull;
          if (t != null) await _player.selectSubtitleTrack(t);
        } else {
          await _player.command(['change-list', 'sub-files', 'clr', '']);
          await _player.setProperty('sid', sid);
        }
      } catch (e) {
        SubLog.line('  built-in #$sid FAILED: $e');
      }
      _embeddedSid = sid;
      if (mounted) _set(() { _activeSubTrack = track; _subtitle = track.language; _cues = const []; });
      _partyReport();
      unawaited(_checkSubs('after pick'));
      return true;
    }
    if (track == null) {
      _subPath = null;
      _autoSyncStop();
      if (!_notMpv) await _player.command(['change-list', 'sub-files', 'clr', '']);
      await _player.selectSubtitleTrack(pz.SubtitleTrack.off);
      if (mounted) _set(() { _activeSubTrack = null; _subtitle = 'Off'; _cues = const []; });
      _syncTimer?.cancel();
      _partyReport();
      return true;
    }
    try {
      if (track.translated && !_subCache.containsKey(track.url) && mounted) {
        showToast(context, Text('Translating subtitles to ${track.language}…', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.translate_rounded);
      }
      final sw = Stopwatch()..start();
      final cached = _subCache.containsKey(track.url);
      final content = _subCache[track.url] ??= await sub.fetchSubtitleContent(track);
      if (seq != _subSeq || !mounted) {
        SubLog.line('  dropped: another subtitle was picked while this one loaded');
        return false;
      }
      final cues = parseCues(content);
      SubLog.line('  ${cached ? 'cached' : 'downloaded in ${sw.elapsedMilliseconds} ms'}: ${content.length} chars, ${cues.length} lines'
          '${cues.isEmpty ? '' : ' from ${cues.first.start.toStringAsFixed(1)}s to ${cues.last.end.toStringAsFixed(1)}s'}, starts "${SubLog.clip(content, 50)}"');
      if (cues.isEmpty) SubLog.line('  WARNING: no lines could be read from it');
      final path = await _writeSub(track, content);
      _subPath = path;
      _subRetried = null;
      final mpv = _player;
      if (_notMpv) {
        // (a video not open yet takes the file with its open: see _open)
        await mpv.addSubtitleFile(Uri.file(path).toString(), title: track.language, language: track.lang);
        SubLog.line('  handed to ${_tvPlayer ? "the TV's player" : 'Media3'}: ${path.split(Platform.pathSeparator).last}');
      } else {
        await mpv.setProperty('sub-files', path);
        await mpv.command(['sub-add', path, 'select', track.language, track.lang]);
        SubLog.line('  handed to mpv: ${path.split(Platform.pathSeparator).last}');
        await _dropOtherSubs(path);
      }
      if (mounted) _set(() { _activeSubTrack = track; _subtitle = track.language; _cues = cues; });
      _autoSyncStart();
      _warnIfShort(cues);
      _partyReport();
      unawaited(_checkSubs('after pick'));
      if (SubLog.enabled) _syncTimer ??= Timer.periodic(const Duration(seconds: 8), (_) => _syncProbe());
      return true;
    } catch (e) {
      SubLog.line('  FAILED: $e');
      _subFailed.add(track.url);
      if (mounted && seq == _subSeq && !quiet) {
        showToast(
          context,
          Text("Couldn't load ${track.language} subtitles from ${track.provider}. Try another.", style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          icon: Icons.error_outline_rounded,
        );
      }
      return false;
    }
  }

  /// What mpv has for subtitles, written to the log; and if the file you picked isn't the one
  /// selected (a reload can leave another track on, or none), it's put back.
  Future<void> _checkSubs(String why, {bool retried = false}) async {
    if (_notMpv) return _checkSubsMedia3(why);
    final mpv = _player;
    final path = _subPath;
    String norm(String x) => x.replaceAll('\\', '/').toLowerCase();
    try {
      Future<String> get(String name) async => (await mpv.getProperty(name)) ?? '';
      final n = int.tryParse(await get('track-list/count')) ?? 0;
      final rows = <String>[];
      String? ours;
      var oursOn = false;
      for (var i = 0; i < n; i++) {
        if (await get('track-list/$i/type') != 'sub') continue;
        final id = await get('track-list/$i/id');
        final ext = await get('track-list/$i/external') == 'yes';
        final file = await get('track-list/$i/external-filename');
        final on = await get('track-list/$i/selected') == 'yes';
        final lang = await get('track-list/$i/lang');
        final codec = await get('track-list/$i/codec');
        final def = await get('track-list/$i/default') == 'yes';
        rows.add('#$id${on ? '(on)' : ''} ${ext ? 'file ${file.split(RegExp(r'[\\/]')).last}' : 'in-stream${def ? ' default' : ''}'} $lang $codec');
        if (path != null && ext && norm(file) == norm(path)) {
          ours = id;
          if (on) oursOn = true;
        }
      }
      SubLog.line('CHECK ($why): sid=${await get('sid')} sub-delay=${await get('sub-delay')} visible=${await get('sub-visibility')} '
          'offset=$_offset yours=$_subOffset · ${rows.isEmpty ? 'no subtitle tracks' : rows.join(' | ')}');
      if (_embeddedSid != null) {
        if (await get('sid') != _embeddedSid) {
          SubLog.line('  FIX: built-in #$_embeddedSid was not on, selecting it');
          await mpv.setProperty('sid', _embeddedSid!);
        }
        return;
      }
      if (path == null) return;
      if (ours == null) {
        // mpv may still be loading it with the video: look again before adding a second copy
        if (!retried) {
          _subCheckTimer?.cancel();
          _subCheckTimer = Timer(const Duration(milliseconds: 1500), () => _checkSubs('look again', retried: true));
          return;
        }
        SubLog.line('  FIX: your subtitle file was not loaded, adding it again');
        await mpv.command(['sub-add', path, 'select']);
      } else if (!oursOn) {
        SubLog.line('  FIX: your subtitle file was loaded but not on, selecting #$ours');
        await mpv.setProperty('sid', ours);
      }
    } catch (e) {
      SubLog.line('CHECK ($why) failed: $e');
    }
  }

  /// The same check on a Media3 player, through what it reports itself: the track that should
  /// be on is on, and with subtitles off nothing is (Media3 turns a file's default track on by
  /// itself).
  Future<void> _checkSubsMedia3(String why) async {
    try {
      final tracks = _player.state.tracks.subtitle;
      final on = _player.state.track.subtitle;
      final onId = on == null || on.id == 'no' ? null : on.id;
      SubLog.line('CHECK ($why, ${_tvPlayer ? 'the TV' : 'Media3'}${_player.mpvCore ? ' on mpv' : ''}): on=${onId ?? '-'} yours=${_embeddedSid ?? _subPath?.split(Platform.pathSeparator).last ?? '-'} '
          '· ${tracks.isEmpty ? 'no subtitle tracks' : tracks.map((t) => '#${t.id}${t.isExternal ? ' file' : ''} ${t.language ?? ''}').join(' | ')}');
      final sid = _embeddedSid;
      if (sid != null) {
        final t = tracks.where((x) => x.id == sid).firstOrNull;
        if (t != null && onId != sid) await _player.selectSubtitleTrack(t);
        return;
      }
      final path = _subPath;
      if (path == null) {
        if (onId != null && _activeSubTrack == null) await _player.selectSubtitleTrack(pz.SubtitleTrack.off);
        return;
      }
      if (tracks.isEmpty && _player.state.tracks.audio.isEmpty) return; // nothing is loaded yet
      final uri = Uri.file(path).toString();
      final name = path.split(Platform.pathSeparator).last;
      final ours = tracks.where((x) => x.isExternal && (x.uri == uri || (x.uri ?? '').endsWith(name))).firstOrNull;
      if (ours != null) {
        // (an earlier file can still be attached, and Media3 may have put that one on)
        if (ours.id != onId) await _player.selectSubtitleTrack(ours);
      } else if (why == 'after pick') {
        // Media3 is preparing the video again with the file, and still lists the tracks from
        // before: look once that has had time. (Handing it over again now, as this did, spent
        // the one retry before there was anything to retry.)
        _subCheckTimer?.cancel();
        _subCheckTimer = Timer(const Duration(milliseconds: 2500), () => _checkSubs('look again'));
      } else if (_subRetried != path) {
        _subRetried = path;
        SubLog.line('  FIX: your subtitle file was not loaded, handing it over again');
        await _player.addSubtitleFile(Uri.file(path).toString(), title: _activeSubTrack?.language, language: _activeSubTrack?.lang);
      }
    } catch (e) {
      SubLog.line('CHECK ($why) failed: $e');
    }
  }

  /// Removes subtitle files mpv still holds from earlier picks (and second copies of [keep]).
  Future<void> _dropOtherSubs(String keep) async {
    final mpv = _player;
    String norm(String x) => x.replaceAll('\\', '/').toLowerCase();
    try {
      Future<String> get(String name) async => (await mpv.getProperty(name)) ?? '';
      final n = int.tryParse(await get('track-list/count')) ?? 0;
      final drop = <String>[];
      var kept = false;
      for (var i = 0; i < n; i++) {
        if (await get('track-list/$i/type') != 'sub' || await get('track-list/$i/external') != 'yes') continue;
        final id = await get('track-list/$i/id');
        final mine = norm(await get('track-list/$i/external-filename')) == norm(keep);
        final on = await get('track-list/$i/selected') == 'yes';
        if (mine && (!kept || on) && !drop.contains(id)) {
          kept = true;
          continue;
        }
        drop.add(id);
      }
      for (final id in drop) {
        await mpv.command(['sub-remove', id]);
      }
      if (drop.isNotEmpty) SubLog.line('  removed old subtitle tracks ${drop.map((d) => '#$d').join(', ')}');
    } catch (e) {
      SubLog.line('  removing old tracks failed: $e');
    }
  }

  /// A file whose lines stop long before the film ends is for something else (a making-of, a
  /// trailer, another film of the same name): it looks like nothing was added, so say so.
  void _warnIfShort(List<SyncCue> cues) {
    final total = _duration.value.inMilliseconds / 1000;
    if (cues.isEmpty || total < 600) return;
    final end = cues.last.end;
    if (end >= total * .6) return;
    String clock(double s) => '${s ~/ 3600 > 0 ? '${s ~/ 3600}:' : ''}${((s % 3600) ~/ 60).toString().padLeft(s ~/ 3600 > 0 ? 2 : 1, '0')}:${(s % 60).floor().toString().padLeft(2, '0')}';
    SubLog.line('  WARNING: its lines end at ${end.toStringAsFixed(0)}s of a ${total.toStringAsFixed(0)}s video');
    if (!mounted) return;
    showToast(
      context,
      Text('These subtitles stop at ${clock(end)} of ${clock(total)}. They are probably for another video; try another.', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
      icon: Icons.warning_amber_rounded,
    );
  }
}
