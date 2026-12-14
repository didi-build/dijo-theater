part of '../player_page.dart';

/// Opening the video and moving in it: the engine's start and reopen, seeking, the picture's size, quality and step-down, and which source plays.
extension _PlayerPlayback on _PlayerPageState {
  void _onVideoSize((int, int) s) {
    if (!mounted || (s.$1 == _videoW && s.$2 == _videoH)) return;
    final first = _videoW == 0 && s.$1 > 0;
    _set(() {
      _videoW = s.$1;
      _videoH = s.$2;
    });
    // ambient lighting needs the picture's shape; refresh matching needs it decoding
    if (s.$1 > 0) unawaited(_applyPicture());
    if (first) unawaited(_maybeMatchDisplay());
  }

  /// Media3: the picture's size, asked for once frames are showing.
  Future<void> _readVideoSize() async {
    try {
      final w = double.tryParse(await _player.getProperty('dwidth') ?? '')?.round() ?? 0;
      final h = double.tryParse(await _player.getProperty('dheight') ?? '')?.round() ?? 0;
      if (w > 0 && h > 0) _onVideoSize((w, h));
    } catch (_) {}
  }

  /// Media3 couldn't play this video and its plugin carried on with mpv, at the same spot. The
  /// tracks come again under mpv's own numbers, so a subtitle from inside the file is found
  /// again by what it is; and mpv seeks fMP4 streams by reopening them, as on the mpv engine.
  void _handedToMpv() {
    if (!mounted) return;
    final why = _player.handOver;
    SubLog.line('Media3 handed this video to mpv (${why?.kind ?? '?'}: ${why?.reason ?? ''})');
    // The report card keeps what Media3 knew of the video and what it gave it up for; the next
    // first frame is mpv's.
    final facts = _player.handOverFacts ?? const <String, Object?>{};
    _card.engineChanged();
    _card.edit(
      (r) => r
          .withMedia3((facts['stats'] as Map?)?.cast<String, Object?>() ?? const {})
          .withHandOver(kind: why?.kind ?? 'error', reason: why?.reason ?? '', detail: facts['detail'] as String? ?? '', afterMs: facts['afterMs'] as int? ?? _card.elapsedMs),
    );
    // (held a little longer than other notes: it is what a tester reads back to us)
    _switch(PlayerEngine.handOverNote(why), () {}, hold: const Duration(seconds: 5));
    // mpv starts on the file from nothing, so it gets the time any player gets to start one. The
    // clock used to run on from when Media3 opened it; on a slow host that left mpv a few
    // seconds, and the link was given up on while mpv was still opening it ("it says media3
    // can't play this one - using mpv, and then it skips to another source").
    final watched = _watched;
    if (watched != null && (_startTimer?.isActive ?? false)) _watchStart(watched.$1, watched.$2);
    final t = _activeSubTrack;
    if (t != null && _isBuiltIn(t.url)) {
      _embeddedSid = null;
      _rePick = (t.lang, t.release);
    }
    final url = _playUrl;
    if (_sources.isNotEmpty && _sources[_source].hls) {
      final src = _sources[_source];
      // Auto: Media3 was given the whole master, and its plugin carried on with mpv on it
      if (src.qualities.isEmpty && _variant == null && _variants.isNotEmpty && url == src.url) {
        unawaited(_narrowForMpv(src));
        return;
      }
      StreamProxy.instance.fragmentedStart(url, 0).then((start) {
        if (mounted && url == _playUrl && start != null) _fragmented = true;
      }, onError: (Object _) {});
    }
  }

  /// Media3 was playing a whole master (Auto) when it handed the video to mpv, and its plugin
  /// carried on with mpv on that master. mpv is never handed a master with several qualities
  /// (FFmpeg opens and probes every one of them, one after another, before it plays a frame: see
  /// [_playSource]), so it is opened again here, where the video is, on the quality it starts on
  /// on the mpv engine ([_mpvStart]), from the master narrowed to that one.
  Future<void> _narrowForMpv(StreamSource src) async {
    final pick = _preferredPick(_variants) ?? _mpvStart(_variants);
    final at = _position.value;
    final url = StreamProxy.narrow(src.url, _variants[pick].url);
    _set(() => _variant = pick);
    _playUrl = url;
    final proxy = StreamProxy.instance;
    final frag = await proxy.fragmentedStart(url, 0).then((s) => s != null, onError: (Object _) => false);
    final tl = frag ? await proxy.timeline(url).catchError((Object _) => null) : null;
    if (!mounted || url != _playUrl || src != _sources[_source]) return;
    _timeline = tl;
    _fragmented = frag && tl == null;
    _holdAt(at);
    final watched = _watched;
    final watching = watched != null && (_startTimer?.isActive ?? false);
    final reopen = _reopenAt(at);
    // (the reopen is the newest load from here, numbered as it starts: the start-up watch goes
    // on with it)
    if (watching) _watchStart(watched.$1, _openSeq);
    await reopen;
  }

  /// Media3 seeks every kind of HLS stream itself, so nothing is trimmed or reopened for it
  /// (until it hands a video to mpv: [_handedToMpv]). An LG TV's player does too.
  bool get _nativeHlsSeek => _notMpv && !_player.mpvCore;

  bool get _reopening => _reopens > 0;

  Duration get _offsetDur => Duration(milliseconds: (_offset * 1000).round());

  void _holdAt(Duration t) {
    _seekTarget = t;
    _seekAt = DateTime.now();
    _position.value = t;
  }

  /// Seeking from the controls, keys or panels. In a watch party, the host or a member the owner
  /// gave control (the host's player does it for everyone).
  void _seek(Duration to) {
    if (_follower) {
      if (!WatchParty.canCommand) return _hostOnly();
      _commandAt = DateTime.now();
      _seekTo(to);
      _sendCommand('seek', position: to.inMilliseconds / 1000);
      return;
    }
    _seekTo(to);
    _partyReport(position: to);
  }

  /// The bar goes to [to] at once; the engine gets it through [_seekBurst]: at once when nothing
  /// is moving, and from a run of skips (taps, a held key) only where the run ended.
  void _seekTo(Duration to) {
    final end = _duration.value;
    if (end <= Duration.zero || _sources.isEmpty) return;
    final t = to < Duration.zero ? Duration.zero : (to > end ? end : to);
    _holdAt(t);
    _poke();
    _seekBurst.request(t);
  }

  /// One seek, handed to the engine.
  void _engineSeek(Duration t) {
    if (!mounted || _sources.isEmpty) return;
    _frozen.sent(t);
    // (the relay carries on no piece the player asked for before this: it has moved on)
    StreamProxy.instance.seeked();
    if (_subPath != null || _embeddedSid != null) SubLog.line('SEEK to ${_secs(t)} (${_fragmented ? 'fMP4: may reopen' : 'plain seek'}) offset=$_offset');
    if (!_fragmented) {
      _player.seek(t);
      return;
    }
    _reopenTimer?.cancel();
    final seq = ++_seekSeq;
    _cached(t).then((hit) {
      if (!mounted || seq != _seekSeq) return;
      // already downloaded: mpv jumps inside its cache, no reopen and no black screen
      if (hit) {
        SubLog.line('  in cache: seek without reopening');
        _player.seek(t - _offsetDur);
        return;
      }
      // held arrow keys and quick clicks settle into one reopen
      _reopenTimer = Timer(const Duration(milliseconds: 220), () => _reopenAt(t));
    });
  }

  /// Whether [t] sits in the stretch mpv has cached around the playhead (up to ~3 min ahead,
  /// some behind). Seeking there never touches the network, so fMP4 streams don't need a reopen.
  Future<bool> _cached(Duration t) async {
    final mpv = _player;
    if (_reopening) return false;
    try {
      final state = json.decode(await mpv.getProperty('demuxer-cache-state') ?? '');
      final now = double.parse(await mpv.getProperty('time-pos') ?? '');
      final at = t.inMilliseconds / 1000 - _offset;
      for (final r in (state['seekable-ranges'] as List? ?? const [])) {
        final start = (r['start'] as num).toDouble();
        final end = (r['end'] as num).toDouble();
        // the range the playhead is in, with a margin so mpv never falls back to a real seek
        if (now >= start && now <= end + 1 && at >= start + .5 && at <= end - 2) return true;
      }
    } catch (_) {}
    return false;
  }

  Future<void> _reopenAt(Duration t) async {
    final src = _sources[_source];
    final from = _playUrl;
    final secs = t.inMilliseconds / 1000;
    final id = _loadId;
    final seq = ++_openSeq;
    final proxy = StreamProxy.instance;
    var counted = false;
    try {
      final frag = _fragmented;
      final tl = _timeline;
      final start = frag ? await proxy.fragmentedStart(from, secs) ?? 0 : 0.0;
      final url = tl ?? (frag ? await proxy.wrap(from, from: secs) : await proxy.wrap(from));
      if (!mounted || id != _loadId || seq != _openSeq || src != _sources[_source] || from != _playUrl) return;
      final play = _playing;
      _reopens++;
      counted = true;
      _set(() => _veil = true);
      SubLog.line('REOPEN at ${secs.toStringAsFixed(2)}s: playlist starts at ${start.toStringAsFixed(3)}s (was offset $_offset)${tl != null ? ' timeline' : ''}');
      _offset = start;
      await _prepOpen();
      // the trimmed playlist begins at its segment's start; a short seek inside it lands exactly
      final into = Duration(milliseconds: ((secs - start) * 1000).round());
      await _open(pz.Media(url, start: frag ? (into > const Duration(milliseconds: 200) ? into : null) : t), play: play);
      if (tl != null) _watchTimeline(tl, seq);
    } catch (_) {
      if (mounted) _set(() => _veil = false);
    } finally {
      if (counted) _reopens--;
    }
  }

  /// Whether, for a seek to [to], the picture looks stuck at this moment: playing, not loading,
  /// the clock not gone on past the spot, and the video waiting in the buffer past it, so what is
  /// missing is the decoder's output ([_frozen] counts these moments). (Media3 says it is loading
  /// until its first frame there, so on Media3 its own watchdogs see to it: the frame watchdog and
  /// the buffering-stall one, which opens it again where it is.)
  bool _pictureStuck(Duration to) {
    if (!mounted || !_started || _reopening || !_playing || _buffering || _sources.isEmpty) return false;
    final at = _player.state.position + _offsetDur;
    if (at > to + const Duration(milliseconds: 1500)) return false;
    return _buffered.value >= to + const Duration(seconds: 2);
  }

  /// Opens what is playing again at [at], for a picture a seek left stuck that a second seek did
  /// not bring back: a new decoder. (Media3: prepared again at that spot.) An fMP4 stream on mpv
  /// is reopened as for a far seek.
  Future<void> _reopenHere(Duration at) async {
    final m = _lastOpened;
    if (!mounted || _sources.isEmpty || m == null) return;
    SubLog.line('the picture did not come back after a seek: opening it again at ${_secs(at)}');
    if (_fragmented || _timeline != null) return _reopenAt(at);
    _holdAt(at);
    _reopens++;
    try {
      await _prepOpen();
      await _open(m.copyWith(start: at));
    } catch (_) {
    } finally {
      _reopens--;
    }
  }

  /// If mpv can't play the segment timeline (no length after a while, or an error before it
  /// starts), go back to reopening trimmed playlists.
  void _watchTimeline(String tl, int seq) {
    late final StreamSubscription<pz.PlayerError> errors;
    late final Timer timer;
    void check() {
      timer.cancel();
      errors.cancel();
      if (!mounted || seq != _openSeq || _timeline != tl || _player.state.duration > Duration.zero) return;
      _timeline = null;
      _fragmented = true;
      _reopenAt(_position.value);
    }
    timer = Timer(const Duration(seconds: 12), check);
    errors = _player.streams.error.listen((_) => check());
  }

  /// Hands mpv the subtitle file and its timing before a load, so the right line is up from
  /// the first frame instead of being added once the stream is already playing.
  Future<void> _prepOpen() async {
    final mpv = _player;
    if (_subPath != null || _embeddedSid != null) {
      SubLog.line('PREP open: sub-delay=${(_subOffset - _offset).toStringAsFixed(3)} file=${_subPath == null ? '-' : _subPath!.split(Platform.pathSeparator).last} built-in=${_embeddedSid ?? '-'}');
    }
    await mpv.setProperty('sub-delay', (_subOffset - _offset).toStringAsFixed(3));
    if (_notMpv) return; // the file goes in with the video itself: see _open
    await _mpvBrightness();
    final path = _subPath;
    if (path == null) {
      await mpv.command(['change-list', 'sub-files', 'clr', '']);
    } else {
      await mpv.setProperty('sub-files', path);
    }
    // mpv only switches an external file on by itself when its language is a wanted one
    final lang = path == null ? null : RegExp(r'\.([a-z]{2,3})\.\w+$').firstMatch(path)?[1];
    if (lang != null) await mpv.setProperty('slang', lang);
    await mpv.setProperty('sid', _subPath != null ? 'auto' : (_embeddedSid ?? 'no'));
  }

  /// Shows the content warning for 7 seconds, once for the film and once for each episode.
  void _showWarning() {
    final ep = _ep;
    final key = ep == null ? '' : '${ep.season}/${ep.number}';
    if (_warning == null || !AppSettings.contentWarning.value || widget.mini || widget.embedded || _warnedFor == key) return;
    _warnedFor = key;
    _set(() => _warningUp = true);
    _warningTimer?.cancel();
    _warningTimer = Timer(const Duration(seconds: 7), () {
      if (mounted) _set(() => _warningUp = false);
    });
  }

  /// Opens [m]. Media3 and an LG TV's player take the subtitle file in use along with the video
  /// (mpv was told in [_prepOpen]), and put it on.
  Future<void> _open(pz.Media m, {bool play = true}) async {
    _lastOpened = m;
    // (Media3: whether there is a smaller quality to go to, should this picture be too big for
    // the device's decoder: see _stepDown)
    if (_media3) await _player.setProperty('vyse-lower-quality', _stepDownTarget() != null ? 'yes' : 'no');
    if (!_notMpv) return _player.open(m, play: play);
    final path = _subPath;
    await _player.open(m, play: play, externalSubtitles: path == null ? null : [_subFile(path)]);
    // a file picked while this open was on its way reached the player before the video did,
    // and went with the one before it: hand it over again
    final now = _subPath;
    if (now != null && now != path && mounted) {
      await _player.addSubtitleFile(Uri.file(now).toString(), title: _activeSubTrack?.language, language: _activeSubTrack?.lang);
    }
  }

  Future<void> _pickQuality(int? i, {String? note}) async {
    if (i == _variant || _sources.isEmpty) return;
    final src = _sources[_source];
    final at = _position.value;
    _switch(note ?? (i == null ? 'Picking quality' : 'Switching to ${_variants[i].label}'), () => _variant = i,
        hold: note == null ? const Duration(milliseconds: 2400) : const Duration(seconds: 5));
    // (Auto on mpv: the highest quality, as mpv took from a whole master, but opened by itself:
    // mpv is never given a master with several qualities, see _playSource)
    _playUrl = i != null
        ? _variants[i].url
        : (src.hls && !_nativeHlsSeek && _variants.isNotEmpty ? StreamProxy.narrow(src.url, _highest.url) : src.url);
    if (!src.hls) {
      // another file of the same episode: open it where we are
      _holdAt(at);
      await _prepOpen();
      await _open(pz.Media(_playUrl, headers: src.headers, start: at), play: _playing);
      return;
    }
    final url = _playUrl;
    final frag = !_nativeHlsSeek && await StreamProxy.instance.fragmentedStart(url, 0).then((s) => s != null, onError: (Object _) => false);
    final tl = frag ? await StreamProxy.instance.timeline(url).catchError((Object _) => null) : null;
    if (!mounted || url != _playUrl) return;
    _timeline = tl;
    _fragmented = frag && tl == null;
    _holdAt(at);
    await _reopenAt(at);
  }

  void _pickSource(int i) {
    if (i == _source) return;
    final at = _position.value;
    _switch('Switching to ${_sources[i].server}', () => _source = i);
    _playSource(_sources[i], at: at);
    if (widget.anime != null) _useAnimeExtras(_sources[i], _loadId); // skip times from this stream, subs from all
  }

  /// The quality playing, by the server's own labels.
  String get _nowQuality {
    final v = _variant;
    if (v != null && v < _variants.length) return _variants[v].label;
    if (_variants.isNotEmpty) return _variants.first.label; // Auto: mpv takes the best stream
    if (_videoW > 0) return qualityLabel(_videoW, _videoH);
    return _sources.isEmpty ? '' : _sources[_source].quality;
  }

  /// A master playlist offers "Auto"; separate per-quality streams don't.
  bool get _hasAuto => _sources.isNotEmpty && _sources[_source].qualities.isEmpty && _variants.length > 1;

  /// The highest quality: the first, unless this device's decoders may not take it.
  StreamVariant get _highest => _variants.firstWhere((v) => !v.decoderDoubt, orElse: () => _variants.first);

  /// The quality to go to when the one playing is too big for this device's decoder: the best at
  /// or below 1080p, else the next smaller one. [failedLines]: how tall the refused picture was,
  /// when known (Auto). Null when there is nothing smaller, or the quality playing is no bigger
  /// than 1080p.
  int? _stepDownTarget({int? failedLines}) {
    if (_variants.length < 2) return null;
    final v = _variant;
    final now = failedLines != null && failedLines > 0 ? failedLines : (v != null && v < _variants.length ? _variants[v].lines : 0);
    // (Auto, or a size not said: anything up to 1080p is smaller than what was refused)
    final top = now > 0 ? now : 100000;
    if (top <= 1080) return null;
    int? best, next;
    for (var i = 0; i < _variants.length; i++) {
      final l = _variants[i].lines;
      if (l <= 0 || l >= top || i == v) continue;
      if (l <= 1080 && (best == null || l > _variants[best].lines)) best = i;
      if (next == null || l > _variants[next].lines) next = i;
    }
    return best ?? next;
  }

  /// Media3 said the picture is too big for this device's decoder (pz.PlayerError.videoTooBig):
  /// the next smaller quality is opened at the same spot, with a line saying so, and the report
  /// card keeps what the decoder said. False when there is nothing smaller to go to.
  bool _stepDown(pz.PlayerError e) {
    if (_sources.isEmpty || _source >= _sources.length) return false;
    final m = RegExp(r'(\d+)×(\d+)').firstMatch(e.message);
    final failed = m == null ? null : StreamVariant.linesOf(qualityLabel(int.parse(m[1]!), int.parse(m[2]!)));
    final to = _stepDownTarget(failedLines: failed);
    if (to == null) return false;
    final v = _variant;
    final from = v != null && v < _variants.length ? _variants[v].label : (m == null ? 'this quality' : qualityLabel(int.parse(m[1]!), int.parse(m[2]!)));
    final label = _variants[to].label;
    final src = _sources[_source];
    _gaveUp = false;
    SubLog.line('Media3: $from is too big for this device\'s decoder, stepping down to $label (${PlaybackReport.scrub(e.message)})');
    unawaited(() async {
      // what the decoder said of the picture it refused, before the smaller one replaces it
      Map<String, dynamic> stats = const {};
      try {
        stats = await _player.getStats();
      } catch (_) {}
      if (!mounted || _sources.isEmpty || _sources[_source] != src) return;
      final said = [
        PlaybackReport.scrub(e.message),
        if (stats['videoTrackSupport'] is String) stats['videoTrackSupport'] as String,
        if (stats['videoDecoderLimit'] is String) stats['videoDecoderLimit'] as String,
      ].join('\n');
      _card.edit((r) => r.withStepDown(from: from, to: label, why: said));
      await _pickQuality(to, note: "This TV can't decode $from here · playing $label");
      if (mounted && !_started && _sources.isNotEmpty && _sources[_source] == src) _watchStart(src, _openSeq);
    }());
    return true;
  }

  /// Everything plays through the local relay, which sends each host the headers it expects.
  Future<void> _playSource(StreamSource src, {Duration? at}) async {
    AudioFocus.claim(this, _player.pause);
    _set(() {
      _error = null;
      _failure = null;
    });
    _beginReport(src);
    final resume = at != null && at > const Duration(seconds: 5) ? at : null;
    // (a run of skips on the video before is over)
    _seekBurst.cancel();
    _frozen.stop();
    if (resume != null) _holdAt(resume);
    _reopenTimer?.cancel();
    final seq = ++_openSeq;
    _watchStart(src, seq);
    _offset = 0;
    _fragmented = false;
    _timeline = null;
    _playUrl = src.url;
    _set(() {
      _variant = null;
      _variants = const [];
      _videoW = _videoH = 0;
      _displayTried = false;
      // (the link's own subtitle files, in place of another link's, once the list is there)
      if (!_subsLoading) _subtitleTracks = _withStreamSubs(_subtitleTracks);
    });
    if (!src.hls) {
      // plain video files (addon links, some anime servers) and DASH: mpv fetches them itself,
      // with their host's headers; one file per quality, 1080p first
      final files = [for (final q in src.qualities) StreamVariant(url: q.url, name: q.label)];
      final hd = files.indexWhere((v) => v.label == '1080p');
      final own = src.playsUrlFirst ? files.indexWhere((v) => v.url == src.url) : -1;
      final wanted = _preferredPick(files);
      _set(() {
        _variants = files;
        _variant = files.isEmpty ? null : (wanted ?? (own >= 0 ? own : (hd >= 0 ? hd : 0)));
      });
      _playUrl = _variant == null ? src.url : files[_variant!].url;
      await _prepOpen();
      // a torrent can make the player wait on pieces still arriving: let it wait (2 min)
      // instead of giving up on the stream at 60 s
      await _player.setProperty('network-timeout', _torrent != null ? '120' : '60');
      await _open(pz.Media(_playUrl, headers: src.headers, start: resume));
      return;
    }
    final proxy = StreamProxy.instance;
    // Read the server's qualities first so playback starts on the right one: 1080p when it's
    // there. (mpv can't switch quality on its own, so "Auto" would always take the 4K stream.)
    final listed = src.qualities.isNotEmpty
        ? [for (final q in src.qualities) StreamVariant(url: q.url, name: q.label)]
        : await proxy.variants(src.url).catchError((Object _) => const <StreamVariant>[]);
    if (!mounted || _playUrl != src.url) return;
    // (a quality bigger than 1080p that this device's decoders don't take is left out)
    final variants = await DecodeCheck.playable(listed);
    if (!mounted || _playUrl != src.url) return;
    final hd = variants.indexWhere((v) => v.label == '1080p');
    // (a film source's link starts on the size its source picked: CNO's is its 4K)
    final own = src.playsUrlFirst ? variants.indexWhere((v) => v.url == src.url) : -1;
    // (Settings > Playback > Preferred quality, when it isn't Automatic, comes before both)
    var pick = _preferredPick(variants) ?? (own >= 0 ? own : (hd >= 0 ? hd : (src.qualities.isNotEmpty ? 0 : null)));
    // mpv is never handed a master with several qualities: FFmpeg opens and probes every one of
    // them and their sound and subtitles, one after another, before it plays a frame (a 4K
    // master took longer than the start watch). It plays one, picked here, from a master narrowed
    // to it. (Media3 and a TV's player take the whole master and choose themselves.)
    final mpvPicked = pick == null && variants.isNotEmpty && !_nativeHlsSeek;
    if (mpvPicked) pick = _mpvStart(variants);
    _set(() {
      _variants = variants;
      _variant = pick;
    });
    final url0 = pick == null ? src.url : (mpvPicked ? StreamProxy.narrow(src.url, variants[pick].url) : variants[pick].url);
    _playUrl = url0;
    final frag = !_nativeHlsSeek && await proxy.fragmentedStart(url0, 0).then((s) => s != null, onError: (Object _) => false);
    final tl = frag ? await proxy.timeline(url0).catchError((Object _) => null) : null;
    if (!mounted || _playUrl != url0 || seq != _openSeq) return;
    _timeline = tl;
    _fragmented = frag && tl == null;
    if (tl != null) {
      await _prepOpen();
      await _open(pz.Media(tl, start: resume));
      _watchTimeline(tl, seq);
    } else if (resume != null && frag) {
      // fMP4 can't start mid-way by seeking; open a playlist trimmed at that point
      final secs = resume.inMilliseconds / 1000;
      final start = await proxy.fragmentedStart(url0, secs) ?? 0;
      final url = await proxy.wrap(url0, from: secs);
      _reopens++;
      _set(() => _veil = true);
      _offset = start;
      try {
        await _prepOpen();
        await _open(pz.Media(url, start: Duration(milliseconds: ((secs - start) * 1000).round())));
      } finally {
        _reopens--;
      }
    } else {
      final url = await proxy.wrap(url0);
      await _prepOpen();
      await _open(pz.Media(url, start: resume));
    }
  }

  void _togglePause() {
    if (_follower) {
      if (!WatchParty.canCommand) return _hostOnly();
      final pause = WatchParty.state.value?.playing ?? _playing;
      _commandAt = DateTime.now();
      pause ? _player.pause() : _player.play(); // right away here; the host's player does it for everyone
      _sendCommand(pause ? 'pause' : 'play');
      return;
    }
    if (_autoPaused) {
      // the host plays anyway
      _autoPaused = false;
      WatchParty.skipWaiting();
    }
    if (!_playing) AudioFocus.claim(this, _player.pause);
    _player.playOrPause();
  }
}
