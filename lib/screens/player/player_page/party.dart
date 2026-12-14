part of '../player_page.dart';

/// A watch party: a guest playing the host's stream, sharing a link, the room's commands, and keeping everyone at one place.
extension _PlayerParty on _PlayerPageState {
  bool get _host => widget.party && WatchParty.canControl;

  bool get _follower => widget.party && !WatchParty.canControl;

  /// The link the host is streaming this episode from, when they share one: everyone in the
  /// room plays the same file (their debrid link, their source's stream). Waits a while for it
  /// while the host is still finding theirs. False: find our own (the host streams peer to peer
  /// or from their own server, theirs wouldn't play here, or none came).
  Future<bool> _playShared(int id) async {
    Map<String, dynamic>? link() {
      final s = WatchParty.state.value, ep = _ep;
      if (s == null || s.isMusic || s.isLive || s.media.key != widget.media.key || s.season != ep?.season || s.episode != ep?.number) return null;
      return s.link;
    }

    var l = link();
    if (l == null) {
      _set(() => _loadNote = "Waiting for the host's stream…");
      final until = DateTime.now().add(const Duration(seconds: 25));
      while (l == null && DateTime.now().isBefore(until)) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        if (!mounted || id != _loadId) return true;
        l = link();
      }
      _set(() => _loadNote = null);
    }
    final src = SharedLink.decode(l);
    if (src == null || src.url == _sharedSkip) return false;
    final url = src.url, headers = src.headers;
    final proxy = StreamProxy.instance;
    proxy.useHeaders(src.url, headers);
    for (final q in src.qualities) {
      proxy.useHeaders(q.url, headers);
    }
    _sharedUrl = url;
    final ep = _ep;
    // this device's own subtitle list, asked for now rather than once the video is open (the
    // host's subtitle is looked up in it: their links to some files only work for them)
    final subs = widget.anime == null ? _filmSubtitles(ep) : null;
    if (widget.anime == null && widget.media.tmdbKnown && !widget.media.isAddon && (!widget.media.isTv || ep != null)) {
      fetchSegments(tmdbId: widget.media.id, season: ep?.season, episode: ep?.number).then((s) {
        if (mounted && id == _loadId) _set(() => _segments = s);
      });
    }
    _set(() {
      _sources = [src];
      _source = 0;
      _loadingSources = false;
      _serverState[src.server] = _Srv.ready;
    });
    final room = WatchParty.state.value;
    await _playSource(src, at: room != null && room.now > 5 ? Duration(milliseconds: (room.now * 1000).round()) : _resumeAt);
    if (!mounted || id != _loadId) return true;
    _watchShared(url, id);
    if (subs == null) {
      _fetchAddonSubs(id);
      _useAnimeExtras(src, id);
    } else {
      _loadSubtitles(id, await subs);
    }
    return true;
  }

  /// The host's link won't play here (tied to their connection, say): find our own. As soon as
  /// the player gives up on it, or when no picture has come in 20 s (a link whose list opens but
  /// whose video is refused never ends in an error, it just waits). The whole room waits while a
  /// guest loads, so this mustn't hang on.
  void _watchShared(String url, int id) {
    StreamSubscription<void>? failed;
    void give() {
      failed?.cancel();
      if (!mounted || id != _loadId || _sharedUrl != url || _started) return;
      _sharedSkip = url;
      _sharedUrl = null;
      _switch("The host's stream won't play here. Finding another", () {});
      _loadAndPlay();
    }

    failed = _player.streams.fileLoadFailed.listen((_) => give());
    Timer(const Duration(seconds: 20), give);
  }

  /// The stream playing here, for the room's guests to play too (see [_playShared]). `own`: it
  /// only exists on this machine (our torrent engine, your own media server) or none was found,
  /// so guests look for their own. Null while it's still loading.
  Map<String, dynamic>? get _shareLink {
    if (widget.server != null) return SharedLink.own;
    // a plugin's link is often only good for whoever asked: guests run the plugin themselves
    if (_pick?.stream.plugin != null) return SharedLink.own;
    if (_loadingSources) return null;
    if (_torrent != null) return SharedLink.own;
    if (_sources.isEmpty || _source >= _sources.length) return _error != null ? SharedLink.own : null;
    return SharedLink.encode(_sources[_source]);
  }

  void _hostOnly() => showToast(
    context,
    const Text('The host controls playback in a watch party', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
    icon: Icons.groups_rounded,
  );

  void _say(String text) => showToast(context, Text(text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.groups_rounded);

  /// A follower with control asks the host's player to play, pause or seek.
  void _sendCommand(String action, {double? position}) {
    WatchParty.command(action, position: position).catchError((Object e) {
      if (mounted) _say(Account.describe(e));
    });
  }

  /// The host's player carries out a member's play, pause or seek, and tells the room who did it.
  void _onCommand(WatchCommand c) {
    if (!_host || !mounted) return;
    switch (c.action) {
      case 'pause':
        _autoPaused = false;
        _player.pause();
        _say('${c.byName} paused');
      case 'play':
        if (_autoPaused) {
          _autoPaused = false;
          WatchParty.skipWaiting();
        }
        _player.play();
        _say('${c.byName} pressed play');
      case 'seek':
        final p = c.position;
        if (p == null) return;
        final to = Duration(milliseconds: (p * 1000).round());
        _seekTo(to);
        _partyReport(position: to);
        _say('${c.byName} skipped to ${_clockOf(to)}');
    }
  }

  /// The host's player tells the room what it's doing (followers never report).
  void _partyReport({Duration? position, bool? playing}) {
    if (!_host || !mounted) return;
    // the room is on a song, live TV or another title now: this player closing (or still
    // running a moment) mustn't put its title back over it
    final room = WatchParty.state.value;
    if (room != null && (room.isMusic || room.isLive || room.media.key != widget.media.key)) return;
    final ep = _ep, t = _activeSubTrack;
    WatchParty.report(WatchState(
      media: widget.media,
      season: ep?.season,
      episode: ep?.number,
      episodeName: ep?.name,
      position: (position ?? _position.value).inMilliseconds / 1000,
      playing: playing ?? (_playing && !_stalled),
      rate: _speed,
      subtitle: t == null
          ? null
          : {'id': t.id, 'provider': t.provider, 'lang': t.lang, 'language': t.language, 'release': t.release, 'url': t.url, 'format': t.format, 'translated': t.translated},
      subDelay: _subOffset,
      by: Account.user.value?.id ?? '',
      source: _pick == null ? null : WatchParty.sourceJson(_pick!),
      // guests look in these, in this order, starting with the one playing here
      sources: _films ? [for (final s in activeFilmSources()) s.id] : null,
      server: _films ? _playingLink?.partyKey : null,
      link: _shareLink,
    ));
  }

  void _partyTick() {
    _partyTicks++;
    final names = WatchParty.blocking();
    if (!listEquals(names, _waitingFor) && mounted) _set(() => _waitingFor = names);
    if (_host) {
      // pause while someone is loading, carry on once they're ready
      if (names.isNotEmpty && _playing && _started && !_autoPaused) {
        _autoPaused = true;
        _player.pause();
      } else if (names.isEmpty && _autoPaused) {
        _autoPaused = false;
        _player.play();
      }
      if (_started && _partyTicks % 4 == 0) _partyReport();
    } else {
      WatchParty.wait(_error == null && (!_started || _stalled));
      _partyFollow();
    }
  }

  /// Buffering for over a second (or back from it). The host's room pauses with it; a follower's
  /// waiting is sent on the next tick.
  void _setStalled(bool v) {
    if (_stalled == v) return;
    _stalled = v;
    if (_host && _started) _partyReport();
  }

  /// Puts the host's subtitle ([h], null: off) on here: this device's own copy of the same file,
  /// from the list it fetched itself (a link the host got may not answer this device); failing
  /// that the host's link; then another file in the same language, saying so. Each subtitle the
  /// host picks is answered once: one that won't load isn't tried, and reported, every second.
  Future<void> _followSubtitle(Map<String, dynamic>? h, String? want) async {
    final id = _loadId;
    _partySubBusy = id;
    var answered = false;
    bool stale() => !mounted || id != _loadId || _ownSubs || '${WatchParty.state.value?.subtitle?['url']}' != '${h?['url']}';
    try {
      if (h == null) {
        answered = await _setSubtitleTrack(null);
        _partySubExact = true;
        return;
      }
      final host = hostSubtitle(h);
      final copy = subtitleCopy(host, [..._builtIn, ..._subtitleTracks], failed: _subFailed);
      final tries = [
        ?copy,
        // the host's link (a track inside the video only when this is the host's very file)
        if (copy?.url != host.url && !_subFailed.contains(host.url) && (!_isBuiltIn(host.url) || _sharedUrl != null)) host,
      ];
      for (final t in tries) {
        if (await _setSubtitleTrack(t, quiet: true)) {
          _partySubExact = true;
          answered = true;
          return;
        }
        if (stale()) return;
      }
      _partySubExact = false;
      answered = true;
      final near = subtitleNear(host, [..._builtIn, ..._subtitleTracks], failed: _subFailed);
      final shown = near != null && await _setSubtitleTrack(near, quiet: true);
      if (stale() || _partySubSaid == want) return;
      _partySubSaid = want;
      _say(shown
          ? "The host's subtitles didn't load here. Showing other ${host.language} ones."
          : "The host's ${host.language} subtitles didn't load here. Pick others in Subtitles.");
    } finally {
      if (_partySubBusy == id) _partySubBusy = null;
      if (answered && id == _loadId) _partySubFor = want;
    }
  }

  /// Followers match the host: speed, subtitle file and timing, play/pause, then position (how
  /// far off is worth a jump, or a touch faster or slower: [PartyCatchUp]).
  void _partyFollow() {
    final s = WatchParty.state.value;
    if (s == null || !_follower || s.mine || !mounted) return;

    // the host's subtitle, once this device's own list is in and the video is playing (a player
    // with nothing open can't take a subtitle file: the host's link failing here used to report
    // the subtitle failing, every second)
    final h = s.subtitle;
    final want = h == null ? null : '${h['url']}';
    if (!_ownSubs && !_subsLoading && _started && _partySubBusy != _loadId) {
      if (want != _partySubFor) {
        unawaited(_followSubtitle(h, want));
      } else if (h != null && !_partySubExact) {
        // another file (or none) is on in its place: its own may have turned up since
        final copy = subtitleCopy(hostSubtitle(h), [..._builtIn, ..._subtitleTracks], failed: _subFailed);
        if (copy != null && copy.url != _activeSubTrack?.url) unawaited(_followSubtitle(h, want));
      }
    }
    if (!_ownSubs && (_subOffset - s.subDelay).abs() > .01) {
      _set(() => _subOffset = s.subDelay);
      _applySubDelay();
    }

    // just played, paused or seeked for the room: give the host a moment to catch up
    final at = _commandAt;
    if (at != null && DateTime.now().difference(at) < const Duration(seconds: 3)) return;

    if (s.playing != _playing && _started) s.playing ? _player.play() : _player.pause();

    final move = _catchUp.next(
      hostAt: s.now,
      hostPlaying: s.playing,
      hostRate: s.rate,
      here: _position.value.inMilliseconds / 1000,
      buffering: _buffering,
      canSeek: _started && !_reopening && _seekTarget == null && _sources.isNotEmpty,
    );
    if (move.seekTo case final to?) _seekTo(Duration(milliseconds: (to * 1000).round()));
    final rate = move.rate;
    if (_speed != s.rate && mounted) _set(() => _speed = s.rate);
    if ((_player.state.rate - rate).abs() > .001) _player.setRate(rate);
  }
}
