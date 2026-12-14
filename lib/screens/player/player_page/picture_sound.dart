part of '../player_page.dart';

/// The picture and the sound: brightness, audio tracks, lip-sync and levelling, upscaling and shape, turning a phone, the sleep timer, matching the display and picture-in-picture.
extension _PlayerPictureSound on _PlayerPageState {
  /// The picture's brightness in percent: 100 is as it comes.
  int get _pictureBrightness => pictureBrightness(AppSettings.videoBrightness.value);

  /// mpv draws it itself, on the GPU: mostly gamma, so black bars stay black, and a little
  /// brightness when dimming.
  Future<void> _mpvBrightness() async {
    final (:gamma, :brightness) = mpvBrightness(_pictureBrightness);
    try {
      await _player.setProperty('gamma', '$gamma');
      await _player.setProperty('brightness', '$brightness');
    } catch (_) {}
  }

  /// [ dimmer, ] brighter (10% a press, 50% to 200%), \ back to as it comes.
  void _stepBrightness(int by) {
    final b = steppedBrightness(_pictureBrightness, by);
    AppSettings.videoBrightness.set(b);
    _switch(brightnessNote(b, mpv: !_notMpv), () {});
  }

  /// Puts the sound on the language wanted ([_audioWanted], or Settings > Playback > Audio
  /// language) once a load's tracks are known, when the video has it and isn't on it already.
  void _audioByLanguage(List<pz.AudioTrack> audio) {
    final want = _audioWanted ?? AppSettings.audioLanguage.value;
    if (want.isEmpty || audio.length < 2 || _audioSetFor == _openSeq) return;
    final seq = _openSeq;
    final match = audio.where((t) => _audioName(t) == want).firstOrNull ??
        audio.where((t) => (t.title ?? '').toLowerCase().contains(want.toLowerCase())).firstOrNull;
    if (match == null) return;
    _audioSetFor = seq;
    // (after the track the file starts on is reported, so the change isn't undone by it)
    Timer(const Duration(milliseconds: 250), () {
      if (!mounted || seq != _openSeq || _audioNow?.id == match.id) return;
      unawaited(_player.selectAudioTrack(match).catchError((Object _) {}));
    });
  }

  String _audioName(pz.AudioTrack t) {
    final lang = t.language;
    if (lang != null && lang.isNotEmpty && lang != 'und') return sub.languageName(lang);
    final title = t.title;
    if (title != null && title.isNotEmpty) return title;
    // one unnamed track, on a link whose source says what language it's in: that's the language
    // ('English sub' says the subtitles, not the sound)
    final said = _films ? _playingLink?.audio : null;
    if (said != null && _audioTracks.length == 1 && audioLabel(said) == said) return said;
    return 'Track ${t.id}';
  }

  String _audioInfo(pz.AudioTrack t, {required bool single}) {
    final ch = t.channels;
    return [
      if (t.title != null && t.title!.isNotEmpty && t.title != _audioName(t)) t.title!,
      switch (ch) { 1 => 'Mono', 2 => 'Stereo', 6 => '5.1', 8 => '7.1', null => null, _ => '$ch channels' },
      if (t.codec != null && t.codec!.isNotEmpty) t.codec!.toUpperCase(),
      if (single) 'the only audio on this server',
    ].whereType<String>().join(' · ');
  }

  /// Lip-sync, channel limit, levelling, passthrough and HDR output, as the player takes
  /// them. Its own queue settles the order (levelling and stereo turn passthrough off).
  Future<void> _applySound() async {
    // An LG TV's player takes none of these: it decodes or sends the sound on as the TV's own
    // sound settings say, and has no delay, channel limit or levelling to set.
    if (_tvPlayer) return;
    Future<void> safe(Future<void> Function() f) async {
      try {
        await f();
      } catch (_) {}
    }

    await safe(() => _player.setProperty('audio-delay', (AppSettings.audioDelayMs.value / 1000).toStringAsFixed(3)));
    await safe(() => _player.setAudioChannelLimit(channelLimitOf(AppSettings.audioChannels.value), centerBoostDb: 0, normalize: true));
    await safe(() => _player.setAudioNormalization(AppSettings.volumeLevelling.value));
    // (not once this device has refused the sound untouched: see _soundDropped)
    await safe(() => _player.setAudioPassthrough(AppSettings.audioPassthrough.value && !_passthroughGivenUp));
    // (Linux too: its player keeps HDR off until it is asked for, and was never asked. There
    // "yes" allows it: the picture is only sent as HDR when the desktop and the screen take it.)
    if (Platform.isWindows || Platform.isLinux) await safe(() => _player.setProperty('hdr-enabled', AppSettings.hdrOutput.value ? 'yes' : 'no'));
  }

  void _nudgeDelay(int ms) => AppSettings.audioDelayMs.set(nudgedAudioDelay(AppSettings.audioDelayMs.value, ms));

  Future<void> _applyPicture() async {
    if (_notMpv) return; // upscaling and ambient lighting are mpv shaders
    await _effects.apply(
      upscaler: pz.Upscaler.chosen(AppSettings.upscaler.value),
      // (the glow fills black bars: with the picture cropped, stretched or forced to a shape
      // there are none of the picture's own)
      ambient: AppSettings.ambientLight.value && _shapeNow == PictureShape.fit,
      videoAspect: _videoW > 0 && _videoH > 0 ? _videoW / _videoH : null,
    );
  }

  void _setZoom(int percent) {
    final z = clampedZoom(percent);
    _set(() => _zoom = z);
    // Apple scales its video layer; everywhere else mpv zooms (video-zoom is log2)
    _player.setVideoZoom(z / 100).catchError((Object _) {});
    if (!Platform.isIOS && !Platform.isMacOS) {
      _player.setProperty('video-zoom', mpvVideoZoom(z)).catchError((Object _) {});
    }
    unawaited(_applyShape()); // (subtitles keep to the screen once the picture runs off it)
  }

  /// The shape in use: Fit in a small window (picture-in-picture, the mini player), where a
  /// cropped or stretched picture is no use.
  PictureShape get _shapeNow => widget.mini || pz.Pip.active.value ? PictureShape.fit : _shape;

  void _setShape(PictureShape s, {bool note = false}) {
    if (s.kept) AppSettings.pictureShape.set(s.id);
    if (note) {
      _switch('Aspect ratio: ${s.label}', () => _shape = s);
    } else {
      _set(() => _shape = s);
    }
    unawaited(_applyShape());
    unawaited(_applyPicture()); // ambient lighting goes with Fit only
  }

  /// Tells the engine the shape, as upstream's player does: Media3's picture frame first, then
  /// mpv's properties (which Media3's plugin also takes the forced shape from, and keeps for the
  /// mpv it may hand the video to). [fresh]: a new file is open, so everything is said again.
  Future<void> _applyShape({bool fresh = false}) async {
    if (fresh) _shapeSent.clear();
    final s = _shapeNow;
    final box = (_videoKey.currentContext?.findRenderObject() as RenderBox?)?.size;
    _shapeBox = box;
    final want = {
      'fit': '${s.boxFit}',
      'video-aspect-override': s.aspectOverride(box),
      'panscan': s.panscan,
      'sub-ass-force-margins': s.forceMargins(zoomPercent: _zoom) ? 'yes' : 'no',
    };
    for (final MapEntry(:key, :value) in want.entries) {
      if (_shapeSent[key] == value) continue;
      _shapeSent.remove(key); // (a write that fails is tried again next time)
      try {
        if (key == 'fit') {
          await _player.setBoxFitMode(s.boxFit);
        } else {
          await _player.setProperty(key, value);
        }
        _shapeSent[key] = value;
      } catch (_) {}
    }
  }

  /// On a phone: the screen turns the other way and stays there while the player is open, even
  /// with the phone's rotation lock on (people watch with it on, and wanted a button).
  void _turn() {
    final size = MediaQuery.sizeOf(context);
    _turned = true;
    unawaited(SystemChrome.setPreferredOrientations(
      size.width > size.height ? const [DeviceOrientation.portraitUp] : const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight],
    ));
    _poke();
  }

  /// Settings > Appearance, on a phone or tablet: the player opens sideways (and stays so until
  /// you turn it with the button, shrink it to the small window or leave). Off: it goes the way
  /// the device is held. Not for a player in a watch party's room until it fills the window.
  void _openSideways() {
    if (!_turnable || widget.mini || (widget.embedded && !widget.expanded) || !AppSettings.playSideways.value) return;
    _turned = true;
    unawaited(SystemChrome.setPreferredOrientations(const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]));
  }

  /// The phone follows its own rotation setting again.
  void _letGoOfTurn() {
    if (!_turned) return;
    _turned = false;
    unawaited(SystemChrome.setPreferredOrientations(const []));
  }

  /// A phone or a small tablet held in the hand, where the rotate button goes.
  bool get _turnable => (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS) && !tvMenus;

  void _setSleep(int minutes) {
    _sleepTimer?.cancel();
    _set(() {
      _sleepMinutes = minutes == 0 ? null : minutes;
      _sleepAt = minutes > 0 ? DateTime.now().add(Duration(minutes: minutes)) : null;
    });
    if (minutes > 0) _sleepTimer = Timer(Duration(minutes: minutes), _sleepNow);
  }

  void _sleepNow() {
    _sleepTimer?.cancel();
    if (!mounted) return;
    _set(() {
      _sleepMinutes = null;
      _sleepAt = null;
      _upNext = null;
    });
    _player.pause();
    showToast(context, const Text('Sleep timer: paused', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.bedtime_rounded);
  }

  String get _sleepTitle {
    final at = _sleepAt;
    if (_sleepMinutes == -1) return 'Pauses when this episode ends';
    if (at != null) return 'Pauses at ${TimeOfDay.fromDateTime(at).format(context)}';
    return 'Pause playback after';
  }

  /// Refresh-rate matching (off by default): once per video, full screen on Windows,
  /// never in a watch party (switching pauses for a moment).
  Future<void> _maybeMatchDisplay() async {
    if (!AppSettings.matchRefreshRate.value || widget.party || widget.embedded || _displayTried) return;
    if (Platform.isWindows && !_fullscreen) return;
    _displayTried = true;
    final id = _loadId;
    var fps = 0.0;
    // (Media3 works the rate out from the frames it has shown: ask again for a few seconds)
    for (var tries = 0; tries < (_notMpv ? 6 : 1) && fps <= 0; tries++) {
      if (tries > 0) await Future<void>.delayed(const Duration(seconds: 1));
      if (!mounted || id != _loadId) return;
      String? raw;
      try {
        raw = await _player.getProperty('container-fps');
      } catch (_) {}
      fps = double.tryParse(raw ?? '') ?? 0;
    }
    if (!mounted || id != _loadId || fps <= 0) return;
    await _display.match(fps: fps, duration: _duration.value, width: _videoW, height: _videoH);
  }

  /// What picture-in-picture shows: the video alone (Android, iPhone, Mac), or on Windows and
  /// Linux, where the app window itself becomes the small player, the video with a few controls.
  Widget _pipView() {
    final video = pz.VyseVideo(key: _videoKey, player: _player);
    if (kIsWeb || !(Platform.isWindows || Platform.isLinux)) return Material(color: Colors.transparent, child: video);
    return Material(
      color: Colors.transparent,
      child: CallbackShortcuts(
        bindings: {
          ...backBindings(pz.Pip.exit), // Escape, a remote's Back, a controller's B
          const SingleActivator(LogicalKeyboardKey.space): _togglePause,
        },
        child: Focus(
          autofocus: true,
          child: _MiniPlayer(video: video, playing: _playing, onTogglePause: _togglePause, onExpand: pz.Pip.exit),
        ),
      ),
    );
  }

  Future<void> _enterPip() async {
    _set(() {
      _panel = false;
      _chrome = false;
    });
    final err = await pz.Pip.enter(width: _videoW > 0 ? _videoW : 16, height: _videoH > 0 ? _videoH : 9);
    if (err != null && mounted) {
      showToast(context, Text(err, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.picture_in_picture_alt_rounded);
    }
  }
}
