part of '../player_page.dart';

/// When a video won't play, or plays half (no sound, no picture), and the report card that says what happened.
extension _PlayerTroubleReport on _PlayerPageState {
  /// mpv's own messages about subtitles and loading, plus every warning and error.
  void _mpvLog(pz.PlayerLog l) {
    if (!SubLog.enabled) return;
    final t = l.text.trim();
    if (t.isEmpty) return;
    final level = l.level.name;
    final subby = l.prefix.contains('sub') || l.prefix.contains('ass') || RegExp(r'\b(Subs|subtitle|sub-|--sid)', caseSensitive: false).hasMatch(t);
    if (subby || level == 'warn' || level == 'error' || level == 'fatal') SubLog.line('mpv [${l.prefix}] $level: ${SubLog.clip(t, 200)}');
  }

  /// mpv gives up one half of a video and plays on with the other, saying so only in its log
  /// (PlaybackFailure.droppedPart). That was the other way to a silent film or a black screen
  /// with nothing said. (Media3 hands such a video to mpv itself.)
  void _watchForDroppedPart(pz.PlayerLog l) {
    // a Samsung TV: the video went to the TV's basic player (player_tizen.dart)
    if (l.prefix == 'tv-basic') {
      _card.edit((r) => r.withTvBasicPlayer(l.text.trim()));
      SubLog.line("the TV's streaming player gave way to its basic player: ${l.text.trim()}");
      return;
    }
    final part = PlaybackFailure.droppedPart(
      error: l.level == pz.PlayerLogLevel.error || l.level == pz.PlayerLogLevel.fatal,
      prefix: l.prefix,
      text: l.text,
    );
    if (part == null || !mounted) return;
    if (_droppedAt != _openSeq) {
      _droppedAt = _openSeq;
      _droppedParts.clear();
    }
    if (!_droppedParts.add(part)) return;
    // (the track playing now: mpv deselects it right after this line)
    final track = _audioNow ?? _audioTracks.firstOrNull;
    _card.edit((r) => r.withDropped(part, l.text.trim()));
    SubLog.line('mpv gave up the $part of this video: ${l.text.trim()}');
    unawaited(part == 'audio' ? _soundDropped(track) : _pictureDropped());
  }

  /// Media3 is waiting on a server that said it is busy (HTTP 429, or 503 with a Retry-After; see
  /// ServerBusyPolicy on Android): said on screen while it waits, kept for the report card, and
  /// the start watch given the time it waits, so the link is not given up on meanwhile.
  void _watchForBusyServer(pz.PlayerLog l) {
    if (l.prefix != 'server-busy' || !mounted) return;
    final line = l.text.trim();
    final secs = int.tryParse(RegExp(r'in (\d+) s').firstMatch(line)?[1] ?? '') ?? 30;
    SubLog.line('the server is busy: $line');
    _card.edit((r) => r.withServerBusy(line));
    _switch('The server is busy · trying again in $secs s', () {}, hold: Duration(seconds: secs < 3 ? 3 : (secs > 65 ? 65 : secs)));
    final w = _watched;
    if (w != null && !_started) _watchStart(w.$1, w.$2, extra: Duration(seconds: secs + 5));
  }

  /// No sound. When it was being sent on untouched (Passthrough) and this device would not open
  /// its output for it, it is decoded here instead from now on, and the track put back on; a
  /// track nothing here can decode says so.
  Future<void> _soundDropped(pz.AudioTrack? track) async {
    final seq = _openSeq;
    void say(String line) {
      if (!mounted || seq != _openSeq || widget.mini) return;
      showToast(
        context,
        Text(line, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        icon: Icons.volume_off_rounded,
      );
    }

    if (_player.audioPassthroughActive && !_passthroughGivenUp && !_notMpv) {
      _passthroughGivenUp = true;
      try {
        await _player.setAudioPassthrough(false);
        if (track != null && mounted && seq == _openSeq) await _player.selectAudioTrack(track);
      } catch (_) {}
      return say('This device would not take the sound untouched · decoding it here for now');
    }
    say("No sound: this device can't play this audio track · try another track or source");
  }

  /// No picture, the sound playing on: said in the middle of the screen once mpv has in fact
  /// let the picture go (it tries software decoding first).
  Future<void> _pictureDropped() async {
    final seq = _openSeq;
    await Future<void>.delayed(const Duration(seconds: 2));
    if (!mounted || seq != _openSeq) return;
    String? vid;
    try {
      vid = await _player.getProperty('vid');
    } catch (_) {}
    if (!mounted || seq != _openSeq || (vid != null && vid != 'no')) return;
    const w = (title: 'No picture', why: "this device can't decode this video's picture", hint: 'Pick another source');
    _card.edit((r) => r.withFailure('no picture'));
    _set(() {
      _failure = w;
      _error = PlaybackFailure.line(w);
      _veil = false;
    });
    _poke();
  }

  /// [_failure] while it is still the trouble on screen (anything that clears or replaces
  /// [_error], a new open or a search for the next link, takes it down with it).
  ({String title, String why, String hint})? get _failureNow {
    final f = _failure;
    return f != null && _error == PlaybackFailure.line(f) ? f : null;
  }

  /// The player's errors. Every one goes on the report card. One that ended the video (it would
  /// not open, nothing here decodes it, the link died) is also said on screen: [_playerFailed].
  void _onPlayerError(pz.PlayerError e) {
    // (a picture too big for the decoder, with a smaller quality to go to: that one plays instead)
    if (e.cause == pz.PlayerError.videoTooBig && _stepDown(e)) return;
    final relay = RelayLog.instance;
    _card.edit((r) => relay.used ? r.withFailure(e.message).withRelay(relay.line) : r.withFailure(e.message));
    final ended = _gaveUp ||
        const {pz.PlayerError.playerInitFailed, pz.PlayerError.serverHttp404, pz.PlayerError.serverHttp500, pz.PlayerError.audioOutputFailed}.contains(e.cause);
    _gaveUp = false;
    // a Usenet release: the engine knows whether the release itself is the trouble
    if (_onUsenet) {
      unawaited(_usenetTrouble(e, ended: ended));
      return;
    }
    if (ended) unawaited(_playerFailed(e));
  }

  /// The player gave the video up. That used to end as a black, silent screen: the spinner went
  /// and nothing took its place, whatever the cause (testers: "a black screen, no audio" on
  /// Dolby Vision and HDR films). A link that was picked for you is moved on from, as one that
  /// never starts is; anything else says why it did not play, in the middle of the screen, with
  /// the controls up so another source is a key away.
  Future<void> _playerFailed(pz.PlayerError e) async {
    if (!mounted) return;
    // (a segment timeline that would not open goes back to trimmed playlists by itself)
    if (_timeline != null && _player.state.duration == Duration.zero) return;
    final seq = _openSeq, id = _loadId;
    final src = _sources.isEmpty || _source >= _sources.length ? null : _sources[_source];
    SubLog.line('the player gave the video up: ${PlaybackReport.scrub(e.message)}');
    // (a server that kept saying it is busy refuses its other links too: 111477's limit is per
    // client, so the next source is asked instead)
    if (!_started && src != null && await _moveOn(src, seq, id, busy: e.cause == pz.PlayerError.serverHttp429)) return;
    if (!mounted || seq != _openSeq || id != _loadId) return;
    final w = PlaybackFailure.words(
      e.message,
      cause: e.cause,
      started: _started,
      handOverOff: _media3 && !_player.mpvCore && !PlayerEngine.handOver,
      otherSources: widget.server == null,
    );
    _startTimer?.cancel();
    _set(() {
      _failure = w;
      _error = PlaybackFailure.line(w);
      _loadingSources = false;
      _loadNote = null;
      _buffering = false;
      _veil = false;
    });
    _poke();
  }

  /// Carries the search on past a link that was picked for you and will not play: an addon's
  /// next best, or the next film source that answers. False when the link was your own pick or
  /// there is nothing to move on to.
  Future<bool> _moveOn(StreamSource src, int seq, int id, {bool busy = false}) async {
    if (!mounted || _userPicked || seq != _openSeq || id != _loadId) return false;
    if (_pick != null) return _nextBest(id);
    final session = _session, l = _playingLink;
    if (session == null || l == null || l.stream != src) return false;
    session.giveUp(l, wholeSource: busy);
    _set(() {
      _error = null;
      _failure = null;
      _loadingSources = true;
      _loadNote = "That one didn't play. Trying the next…";
    });
    bool stop() => !mounted || id != _loadId || seq != _openSeq || _userPicked;
    final next = await session.firstHit(after: l, stop: stop);
    if (!mounted || id != _loadId) return true;
    if (next == null || stop()) {
      // (nothing else answers: what the first one said is what is shown)
      _set(() {
        _loadingSources = false;
        _loadNote = null;
      });
      return _userPicked || seq != _openSeq;
    }
    _set(() => _loadNote = null);
    await _playLink(next);
    return true;
  }

  /// A link that was picked for you and never gets going shouldn't leave you on the spinner:
  /// after a while, carry on the search from there, one at a time, to the next that plays.
  void _watchStart(StreamSource src, int seq, {Duration extra = Duration.zero}) {
    _startTimer?.cancel();
    _watched = null;
    if (_userPicked) return;
    _watched = (src, seq);
    // (a disc's clip from the Usenet engine, .ts or .m2ts, reads a lot before it starts: longer)
    final clip = UsenetEngine.instance.isEngineUrl(src.url) && RegExp(r'\.(m2ts|mts|ts)$', caseSensitive: false).hasMatch(Uri.tryParse(src.url)?.path ?? '');
    _startTimer = Timer(Duration(seconds: clip ? 90 : 25) + extra, () async {
      final session = _session, l = _playingLink, id = _loadId;
      // the best source was a dead link (a torrent is still finding peers, so it's left be)
      if (mounted && _pick != null && _torrent == null && seq == _openSeq && _player.state.duration == Duration.zero && _nextBest(id)) return;
      if (!mounted || session == null || l == null || l.stream != src || seq != _openSeq || _userPicked || _player.state.duration > Duration.zero) {
        return;
      }
      session.giveUp(l);
      bool stop() => !mounted || id != _loadId || seq != _openSeq || _userPicked;
      final next = await session.firstHit(after: l, stop: stop);
      if (next != null && !stop()) await _playLink(next);
    });
  }

  /// A new report, for [src] being opened now.
  void _beginReport(StreamSource src) {
    final l = _films ? _playingLink : null;
    final addon = _pick?.stream.addon.name;
    final ep = _ep;
    _saidLesser = false;
    _card.begin(PlaybackReport.begin(
      title: ep == null ? widget.media.title : '${widget.media.title} · ${episodeLabel(ep.season, ep.number)}',
      source: l?.source.name ?? addon ?? widget.server?.label ?? src.server,
      link: _torrent != null
          ? 'Torrent'
          : _usenet.session?.url == src.url
          ? 'Usenet · ${_usenet.session!.filename}'
          : (l != null ? [l.name, l.quality, ?l.format].where((x) => x.isNotEmpty).join(' · ') : [if (addon != null || widget.server != null) src.server, src.quality].where((x) => x.isNotEmpty).toSet().join(' · ')),
      url: src.url,
      // (a Media3 player that has handed one video to mpv plays the next ones on mpv too)
      engine: _tvPlayer ? _player.playerType : (!_media3 ? 'mpv' : (_player.mpvCore ? 'mpv-kept' : 'media3')),
    ));
  }

  void _reportFirstFrame() {
    if (!_card.firstFrame()) return;
    unawaited(_refreshReport().then((_) => _sayLesser()));
  }

  /// Once per video, when it plays in a lesser form than the link carries (Dolby Vision shown
  /// as HDR10, HDR on a screen without it, Atmos decoded here): a line saying so and why, so a
  /// fallback is never silent. The sound output can open a moment after the first frame, so
  /// the player is read once more when it had nothing to say of it yet.
  Future<void> _sayLesser({bool again = true}) async {
    if (!mounted || _saidLesser || widget.mini) return;
    final report = _card.report.value;
    if (report == null) return;
    final line = report.lesser;
    if (line == null) {
      if (!again || report.heard.isNotEmpty) return;
      final seq = _openSeq;
      await Future<void>.delayed(const Duration(seconds: 3));
      if (!mounted || seq != _openSeq) return;
      await _refreshReport();
      return _sayLesser(again: false);
    }
    _saidLesser = true;
    showToast(
      context,
      Text(line, maxLines: 4, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
      icon: Icons.info_outline_rounded,
    );
  }

  /// Reads the player again for the report: the picture and the sound as the engine has them,
  /// and the audio track and subtitle in use. Asked for when the first frame shows, and every
  /// couple of seconds while Stream info is open.
  Future<void> _refreshReport() async {
    if (_card.report.value == null) return;
    // a Usenet release: what the engine says of it now
    final u = _usenet.session;
    if (u != null && _onUsenet) {
      unawaited(UsenetEngine.instance.diagnostics(u.id).then((d) {
        if (d != null && mounted && _usenet.session?.id == u.id) _card.edit((r) => r.withUsenet(UsenetPlay.liveFacts(u, d)));
      }));
    }
    final audio = _audioNow;
    final t = _activeSubTrack;
    await _card.refresh(_player, media3: _media3 && !_player.mpvCore, tv: _tvPlayer, also: (r) {
      if (audio != null) r = r.withAudio(language: _audioName(audio), codec: audio.codec, channels: audio.channels, sampleRate: audio.sampleRate);
      return t == null
          ? r.withSubtitle()
          : r.withSubtitle(
              name: t.release.isEmpty ? t.language : t.release,
              language: t.language,
              origin: t.provider == 'Built in'
                  ? (_isBuiltIn(t.url) ? 'Inside the file' : (_onUsenet ? 'A file in the release' : 'A file in the torrent'))
                  : (t.translated ? '${t.provider}, translated' : t.provider),
            );
    });
  }
}
