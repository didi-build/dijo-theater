part of '../player_page.dart';

/// Where the video comes from: your own server, a torrent, a source picked from your addons, the best source played for you, Usenet, and film source links.
extension _PlayerLoading on _PlayerPageState {
  /// Whether the next episode plays by itself once this one ends.
  bool get _autoNext => AppSettings.autoNext.value && _sleepMinutes != -1;

  Future<void> _loadAndPlay() async {
    final id = ++_loadId;
    final ep = _ep;
    final viaNext = _nextPressed; // only this load: an episode picked in the list isn't "next"
    _nextPressed = false;
    final saved = widget.server != null ? null : WatchProgress.find(widget.media);
    final room = widget.party ? WatchParty.state.value : null;
    final plan = planResume(
      saved: saved,
      season: ep?.season,
      episode: ep?.number,
      override: _resumeOverride,
      follower: _follower,
      roomAt: room != null && !room.isMusic && !room.isLive && room.media.key == widget.media.key && room.season == ep?.season && room.episode == ep?.number
          ? room.now
          : null,
    );
    _resumeAt = plan.resumeAt;
    _resumeOverride = null;
    // carrying on with this film or episode: the subtitle and timing you had beat Settings
    _restoreSub = plan.subtitle;
    _autoOffset = null;
    if (plan.subDelay case final d?) {
      _subOffset = d;
      // timed by the automatic sync, not by you: it may be timed again (another source, a later spot)
      if (plan.delayIsAuto) _autoOffset = d;
    }
    _player.stop();
    _subPath = null;
    _autoSyncStop();
    _set(() {
      _loadingSources = true;
      _started = false;
      _error = null;
      _failure = null;
      _loadNote = null;
      _sources = [];
      _source = 0;
      _segments = const [];
      _segNow = null;
      _segDismissed.clear();
      _serverState.clear();
      _userPicked = false;
      _chapters = const [];
      _buffered.value = Duration.zero;
      _subtitleTracks = [];
      _builtIn = const [];
      _embeddedSid = null;
      _subsChosen = false;
      _activeSubTrack = null;
      _cues = const [];
      _subsLoading = true;
    });
    _anime?.close();
    _anime = widget.anime == null
        ? null
        : AnimeSession(
            widget.anime!.anime,
            ep?.number ?? 1,
            onChange: () {
              if (mounted && id == _loadId) _set(() {});
            },
            onFound: (found) => _animeFound(found, id),
          );
    _addonSubs = const [];
    _siteSubs = const [];
    _subFailed.clear();
    _partySubFor = null;
    _partySubExact = false;
    _partySubSaid = null;
    if (widget.server != null) return _loadServer(id);
    // a party guest plays the host's exact link when they share one
    _sharedUrl = null;
    if (_follower && await _playShared(id)) return;
    if (!mounted || id != _loadId) return;
    if (_pick != null) return _loadPicked(id, viaNext: viaNext);
    // the host shared a source but is still finding this episode's: wait for it
    if (_follower && WatchParty.state.value?.source != null) return;
    if (widget.anime != null) return _loadAnime(id);
    // A title from a metadata addon plays from the film sources as its TMDB match, with its
    // episodes where TMDB counts them. One that isn't matched has nothing for them to find.
    if (!widget.media.tmdbKnown) {
      _set(() {
        _loadingSources = false;
        _error = "${widget.media.title} isn't on TMDB, so VyseTV's sources can't find it. Turn off Streaming mode to play it from your addons.";
      });
      return;
    }
    final (fs, fe) = await MetaAddons.tmdbEpisode(widget.media, ep?.season, ep?.number);
    if (!mounted || id != _loadId) return;
    final subs = _filmSubtitles(ep);
    if (!widget.media.isTv || ep != null) {
      fetchSegments(tmdbId: widget.media.id, season: fs, episode: fe).then((s) {
        if (mounted && id == _loadId) _set(() => _segments = s);
      });
    }
    // A party guest looks in the host's sources, in the host's order, starting with the one
    // they're playing; everyone else in their own (Settings → Sources).
    final host = _follower ? WatchParty.state.value : null;
    final theirs = filmSourcesFrom(host?.sources ?? const []);
    _hostOrder = theirs.isNotEmpty;
    final session = _session = FilmSession(
      tmdbId: widget.media.id,
      isTv: widget.media.isTv,
      season: fs,
      episode: fe,
      order: _hostOrder ? theirs : activeFilmSources(),
      dash: _notMpv || !Platform.isLinux,
      onChange: () {
        if (mounted && id == _loadId) _set(() {});
      },
    )..warmUp();
    _playingLink = null;
    _wanted = null;
    // One source at a time: the first link that plays is used, and nothing else is asked
    // unless you pick another source from the menu.
    // (in a party the host's source; carrying on, the one it played from last time)
    final hit = await session.firstHit(first: host?.server ?? saved?.server, stop: () => !mounted || id != _loadId || _userPicked);
    if (!mounted || id != _loadId) return;
    if (!_userPicked) {
      if (hit == null) {
        _set(() {
          _loadingSources = false;
          _error = 'No sources found';
        });
      } else {
        await _playLink(hit);
      }
    }
    _loadSubtitles(id, await subs);
  }

  Future<void> _loadServer(int id) async {
    final ServerStream stream;
    try {
      stream = await widget.server!.open(_ep);
    } catch (e) {
      if (!mounted || id != _loadId) return;
      _set(() {
        _loadingSources = false;
        _subsLoading = false;
        _error = serverError(e);
      });
      return;
    }
    if (!mounted || id != _loadId) return;
    final src = stream.source;
    stream.segments?.then((s) {
      if (mounted && id == _loadId) _set(() => _segments = s);
    });
    _set(() {
      _sources = [src];
      _source = 0;
      _loadingSources = false;
      _serverState[src.server] = _Srv.ready;
    });
    _resumeAt ??= stream.resumeAt;
    await _playSource(src, at: _resumeAt);
    if (!mounted || id != _loadId) return;
    _loadSubtitles(id, stream.subtitles);
    // (a download: the subtitle sites' too, for its title, after its own)
    stream.moreSubtitles?.then((more) {
      if (mounted && id == _loadId && more.isNotEmpty) _loadSubtitles(id, [...stream.subtitles, ...more]);
    });
  }

  /// Peers and speed for the torrent playing, once a second, for the line under the spinner.
  void _watchTorrent(String hash) {
    _torrent = hash;
    _torrentTimer?.cancel();
    _torrentTimer = Timer.periodic(const Duration(seconds: 1), (_) async {
      if (!mounted || _torrent != hash || !(_buffering || _loadingSources)) return;
      final t = await Torrents.stats(hash);
      if (t == null || !mounted || _torrent != hash) return;
      final speed = t.downloadSpeed >= 1e6 ? '${(t.downloadSpeed / 1e6).toStringAsFixed(1)} MB/s' : '${(t.downloadSpeed / 1e3).round()} KB/s';
      final note = t.fileStats.isEmpty
          ? (t.activePeers > 0 ? 'Getting the file list from ${t.activePeers} peers…' : 'Finding peers…')
          : '${t.activePeers} peers · $speed';
      if (note != _torrentNote) _set(() => _torrentNote = note);
    });
  }

  /// The badges for what's on screen: the addon stream's, or the picture size on our own servers.
  List<SourceBadge> get _nowBadges {
    final p = _pick?.stream;
    if (p != null) return p.badges;
    final w = _videoW;
    if (w <= 0) return const [];
    return Badges.of(w >= 3000 ? '2160p' : (w >= 1800 ? '1080p' : (w >= 1200 ? '720p' : '480p')));
  }

  /// Another source picked in the overlay: plays from where the video is now. (The old one's
  /// torrent, if it was one, is let go once the new one takes over.)
  void _usePick(AddonPick p) {
    _set(() => _sourcesOverlay = false);
    final now = _pick?.stream;
    if (now != null && p.stream.sameAs(now)) return;
    _resumeOverride = _position.value > const Duration(seconds: 5) ? _position.value : null;
    _pick = p;
    // picked by hand: the next episodes follow this one, not the best
    _fallback.picked();
    _switch('Switching to ${p.stream.addon.name}', () {});
    _loadAndPlay();
  }

  /// Your addons' streams for [ep] in the order to try them: your autoplay order from Settings,
  /// or best first without one ([Addons.best]). Without the ones that would have to ask first:
  /// a torrent goes through your debrid service, or peer to peer once you've allowed that
  /// (never for a room, where everyone has to). Among equals, [like]'s release.
  Future<List<AddonPick>> _findBest(PlayerEpisode? ep, {AddonPick? like}) async {
    try {
      final t = like?.target.withEpisode(ep?.season, ep?.number) ??
          await Addons.target(widget.media, season: ep?.season, episode: ep?.number, anime: widget.anime?.anime);
      final p2p = AppSettings.p2pStreaming.value && !widget.party;
      // (a room plays no Usenet release: each one is your own providers')
      final list = await Addons.best(t, where: (s) => (!s.torrent || Debrid.active || p2p) && !(s.usenet && widget.party));
      return [for (final s in AddonFallback.sameReleaseFirst(list, like?.stream.bingeGroup)) AddonPick(s, t)];
    } catch (_) {
      return const [];
    }
  }

  void _useBest(List<AddonPick> found) {
    _pick = found.first;
    _fallback.best(found);
    final s = found.first.stream;
    showToast(
      context,
      Text(
        'Best source: ${[if (s.quality != 'SD') s.quality, ?s.audio, ?s.channels, s.addon.name].join(' · ')}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
      icon: Icons.auto_awesome_rounded,
    );
  }

  /// The source picked for you didn't play: the next one lined up behind it ([AddonFallback]).
  bool _nextBest(int id) {
    if (!mounted || id != _loadId) return false;
    final next = _fallback.next(follower: _follower, fromPlugin: _pick?.stream.plugin != null, autoplayBest: AppSettings.autoplayBest.value);
    if (next == null) return false;
    _pick = next.pick;
    _set(() {
      _error = null;
      _loadingSources = true;
      _loadNote = next.note;
    });
    unawaited(_loadPicked(id));
    return true;
  }

  /// Nothing to play [ep] from by itself: its sources screen, to pick from.
  void _toSources(PlayerEpisode? ep) {
    if (widget.embedded) return;
    if (widget.mini) {
      // the small window has no page of its own to swap for the list
      showToast(
        context,
        Text(
          "Couldn't find a source for ${ep == null ? widget.media.title : episodeLabel(ep.season, ep.number)}",
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        icon: Icons.error_outline_rounded,
      );
      widget.onClose?.call();
      return;
    }
    Navigator.of(context).pushReplacement(PageRouteBuilder(
      settings: const RouteSettings(name: SourcesPage.route),
      transitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (_, _, _) => SourcesPage(media: widget.media, episode: ep, runtime: widget.runtime, anime: widget.anime),
      transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
    ));
  }

  /// Plays the picked stream. Another episode comes from the same addon, the same release when
  /// it has it. The exception is the Next episode button with "Autoplay the best source" on
  /// ([viaNext]): then every addon is asked and the best match by your autoplay order plays,
  /// staying with the source you had only when nothing fits. An episode picked in the list is
  /// never chosen for you. When nothing has the episode, its sources screen opens.
  Future<void> _loadPicked(int id, {bool viaNext = false}) async {
    final ep = _ep;
    var pick = _pick!;
    final t = pick.target;
    if (ep != null && (t.episode != ep.number || (!t.anime && t.season != ep.season))) {
      if (_follower) return; // the host sends the next episode's source
      AddonPick? next;
      if (viaNext && _playsBest) {
        _set(() => _loadNote = 'Finding the best source…');
        final found = await _findBest(ep, like: pick);
        if (!mounted || id != _loadId) return;
        _loadNote = null;
        if (found.isNotEmpty) {
          _useBest(found);
          next = found.first;
        }
      }
      if (next == null) {
        next = await Addons.follow(pick, ep.season, ep.number);
        if (!mounted || id != _loadId) return;
        // following what you picked: there's no "next best" lined up behind it
        _fallback.picked();
      }
      if (next == null) return _toSources(ep);
      pick = _pick = next;
    }
    // a watch party's guest: the host's plugin runs here and finds this device's own link,
    // the one most like the host's (theirs is often only good for them)
    if (pick.stream.findHere) {
      final ref = pick.stream.plugin!;
      _fallback.closest(const []);
      _set(() => _loadNote = "Finding the host's stream with ${ref.name}…");
      final found = await Addons.pluginAgain(pick);
      if (!mounted || id != _loadId) return;
      if (found.isEmpty) {
        _set(() {
          _loadNote = null;
          _loadingSources = false;
          _error = "${ref.name} found nothing for this on your device. Ask the host to pick another source.";
        });
        return;
      }
      pick = _pick = found.first;
      _fallback.closest(found);
    }
    // a torrent from the last episode stops downloading
    final was = _torrent;
    if (was != null && was != pick.stream.infoHash) {
      _torrent = null;
      unawaited(Torrents.release(was));
    }
    // a Usenet release from before, with something else to play now: the engine lets it go (the
    // next Usenet release's open lets go of it by itself, once that one is ready)
    if (!pick.stream.usenet) _usenet.release();
    // a Usenet release plays from your own providers through this device's engine: nobody else
    // in a room could play it
    if (pick.stream.usenet && widget.party) {
      _set(() {
        _loadingSources = false;
        _error = "Usenet sources play from your own providers, so they can't be played in a room. Pick another source.";
      });
      return;
    }
    // debrid on: the service fetches the torrent and hands back an HTTPS link, no P2P here
    final viaDebrid = pick.stream.torrent && Debrid.active;
    // P2P turned off since (the next episode's torrent, say): ask before the engine starts
    if (pick.stream.torrent && !viaDebrid && !await allowP2p(context)) {
      if (!mounted || id != _loadId) return;
      _set(() {
        _loadingSources = false;
        _error = 'P2P streaming is off. Pick another source.';
      });
      return;
    }
    if (!mounted || id != _loadId) return;
    // Your room, through your debrid account: everyone there plays the link it makes. Asked
    // once per room; the sources list asks first, this catches every other way in (the next
    // episode, a source changed from the player, the room reopened after a restart).
    if (viaDebrid && _host && !await allowDebridInRoom(context)) {
      if (!mounted || id != _loadId) return;
      _set(() {
        _loadingSources = false;
        _error = 'Not shared with the room. Pick another source.';
      });
      return;
    }
    if (!mounted || id != _loadId) return;
    final StreamSource src;
    if (pick.stream.torrent) {
      final st = pick.stream;
      final season = widget.anime != null ? null : ep?.season; // (anime counts its episodes on their own)
      final AddonOpen opened;
      if (viaDebrid) {
        _set(() => _loadNote = 'Getting it from ${Debrid.name}…');
        opened = await openViaDebrid(st, season: season, episode: ep?.number, episodeTitle: ep?.name);
      } else {
        _watchTorrent(st.infoHash!);
        _set(() => _torrentNote = 'Finding peers…');
        opened = await openPeerToPeer(st, season: season, episode: ep?.number, episodeTitle: ep?.name);
      }
      if (!mounted || id != _loadId) return;
      switch (opened) {
        case AddonOpenFailed(:final message):
          if (_nextBest(id)) return;
          _set(() {
            _loadNote = null;
            _loadingSources = false;
            _error = message;
          });
          return;
        case AddonOpened(:final source):
          _loadNote = null;
          if (!viaDebrid) unawaited(_torrentSubtitles(st.infoHash!, id));
          src = source;
      }
    } else if (pick.stream.usenet) {
      final opened = await _openUsenet(id, ep);
      if (opened == null) return;
      src = opened;
    } else {
      src = Addons.sourceOf(pick);
    }
    if (widget.anime == null && widget.media.tmdbKnown && !widget.media.isAddon && (!widget.media.isTv || ep != null)) {
      fetchSegments(tmdbId: widget.media.id, season: ep?.season, episode: ep?.number).then((s) {
        if (mounted && id == _loadId) _set(() => _segments = s);
      });
    }
    _set(() {
      _sources = [src];
      _source = 0;
      _loadingSources = false;
      _loadNote = null;
      _serverState[src.server] = _Srv.ready;
    });
    await _playSource(src, at: _resumeAt);
    if (!mounted || id != _loadId) return;
    if (widget.anime != null) {
      // the anime servers' subtitles (MegaPlay, ReCloud…) and your addons', together
      _fetchAddonSubs(id);
      _useAnimeExtras(src, id);
    } else {
      _loadSubtitles(id, await _filmSubtitles(ep));
    }
  }

  /// Opens the picked Usenet release (or, with Automatic Usenet fallback on, the ones after it).
  /// Null when nothing opened (why is on screen) or this load was replaced.
  Future<StreamSource?> _openUsenet(int id, PlayerEpisode? ep) async {
    final r = await _usenet.open(
      _pick!,
      season: widget.anime != null ? null : ep?.season,
      episode: ep?.number,
      note: (n) => _set(() => _loadNote = n),
      stale: () => !mounted || id != _loadId,
    );
    switch (r) {
      case UsenetStale():
        return null;
      case UsenetGaveUp(:final message, :final othersMayPlay):
        if (othersMayPlay && _nextBest(id)) return null;
        _set(() {
          _loadNote = null;
          _loadingSources = false;
          _error = message;
        });
        return null;
      case UsenetOpened(:final source, :final pick, :final subtitles):
        _pick = pick;
        if (subtitles.isNotEmpty) {
          _set(() => _builtIn = [..._builtIn.where((t) => _isBuiltIn(t.url)), ...subtitles]);
          _pickBuiltIn(id);
        }
        return source;
    }
  }

  /// The Usenet release playing, if the player is on its engine address now.
  bool get _onUsenet => _usenet.playing(_sources.isEmpty || _source >= _sources.length ? null : _sources[_source].url);

  /// The player gave a Usenet release up: the release's own trouble is followed by the next
  /// release, from where this one stopped; anything else goes the usual way ([_playerFailed]).
  Future<void> _usenetTrouble(pz.PlayerError e, {required bool ended}) async {
    final seq = _openSeq, id = _loadId;
    final stop = await _usenet.stopped(_pick?.stream, canReplace: _pick != null, stale: () => !mounted || seq != _openSeq || id != _loadId);
    if (stop == null) return;
    switch (stop) {
      case UsenetNotTheRelease():
        if (ended) await _playerFailed(e);
      case UsenetStopped(:final message):
        _startTimer?.cancel();
        _set(() {
          _error = message;
          _loadingSources = false;
          _loadNote = null;
          _buffering = false;
          _veil = false;
        });
        _poke();
      case UsenetNext(:final next, :final why):
        // the next release, from where this one stopped
        _resumeOverride = _position.value > const Duration(seconds: 1) ? _position.value : _resumeAt;
        _pick = AddonPick(next, _pick!.target);
        _switch('$why. Trying the next release…', () {});
        await _usenet.replace(_loadAndPlay);
    }
  }

  /// Plays [l], which answered: the first one, or in place of what's on.
  Future<void> _playLink(FilmLink l) async {
    final src = l.stream;
    if (src == null || !mounted) return;
    var i = _sources.indexOf(src);
    if (i < 0) {
      _sources.add(src);
      i = _sources.length - 1;
    }
    _playingLink = l;
    if (_loadingSources || i == _source) {
      // nothing is playing yet
      _set(() {
        _loadingSources = false;
        _error = null;
        _source = i;
      });
      await _playSource(src, at: _resumeAt);
    } else {
      _pickSource(i);
    }
    _partyReport();
  }

  /// From the Sources menu (or a dubbed audio row): check that link now and switch to it. The
  /// start-up search stops here.
  Future<void> _tapLink(FilmLink l) async {
    final session = _session;
    if (session == null || l == _playingLink) return;
    final id = _loadId;
    _userPicked = true;
    _startTimer?.cancel();
    _wanted = l;
    final src = await session.open(l);
    if (!mounted || id != _loadId || _wanted != l) return;
    _wanted = null;
    if (src == null) {
      final what = l.source.scraper == null ? l.name : '${l.name} on ${l.source.name}';
      final msg = l.format == 'DASH' && !session.dash ? "$what is DASH, which this player can't play" : "$what isn't playing this one";
      showToast(context, Text(msg, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.error_outline_rounded);
      return;
    }
    await _playLink(l);
  }
}
