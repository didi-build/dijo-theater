part of '../player_page.dart';

/// The controls: keys and focus, the panels, full screen, leaving and the small window, the lock, swipes and taps on the picture, and when the controls show.
extension _PlayerControls on _PlayerPageState {
  FocusNode get _keys => _picture.node;

  /// The menu that is open over the picture, if one is.
  DpadRegionNode? get _openMenu => _sourcesOverlay ? _sourcesRegion : (_panel ? _panelRegion : (_sync ? _syncRegion : (_episodes ? _episodesRegion : null)));

  /// Focus back onto the picture, if it is on one of the player's controls. (Not in a room's
  /// tile: there focus is the room's, and stays on the tile.)
  void _focusPicture() {
    if (!_tile) _picture.toPicture();
  }

  bool get _tile => widget.embedded && !widget.expanded && !widget.mini;

  bool get _tileHeld => _tile && DpadPicture.dpad && _keys.hasFocus && !_keys.hasPrimaryFocus;

  /// OK, Up or Down on the picture: the controls come up and, with a D-pad, focus goes onto
  /// them, Play first (or into the menu a mouse or a letter key opened).
  void _enterControls() {
    if (_locked) return;
    _poke();
    _picture.toControls(shown: () => mounted && _chromeUp);
  }

  /// OK on the picture. If the picture is offering something (Skip intro, the next episode),
  /// OK takes it: on a remote that is the one button under your thumb when the offer comes
  /// up. Otherwise it brings the controls up.
  void _okOnPicture() {
    if (_openMenu == null && !_locked) {
      final next = _upNext;
      if (next != null) return _goTo(next, next: true);
      if (_segNow != null) return _skipSegment();
    }
    _enterControls();
  }

  /// Back by key. One thing per press: close the menu that is open; else, with a D-pad on
  /// the controls, hide them and return to the picture; else what Back always did (leave
  /// full screen, then leave the player).
  void _backKey() {
    if (!_locked && _chrome && _picture.backToPicture()) {
      _hide?.cancel();
      _set(() => _chrome = false);
      return;
    }
    _back();
  }

  void _switch(String note, VoidCallback change, {Duration hold = const Duration(milliseconds: 2400)}) {
    _set(() {
      change();
      _note = note;
    });
    _noteTimer?.cancel();
    _noteTimer = Timer(hold, () {
      if (mounted) _set(() => _note = null);
    });
  }

  void _openPanel([_Tab? tab]) {
    // On a TV each menu is a screen of its own, and Settings is three of them side by side
    // (tv_menus.dart): asked for by itself, it opens on the first of the three.
    if (tvMenus) tab ??= _Tab.quality;
    _set(() {
      if (_panel && (tab == null || tab == _tab)) {
        _panel = false;
      } else {
        _panel = true;
        if (tab != null) _tab = tab;
      }
    });
    _poke();
  }

  Future<void> _toggleFullscreen() async {
    if (widget.embedded) return widget.onExpand?.call(); // the room fills the window with it
    if (!isDesktopNative) return;
    _fullscreen = !_fullscreen;
    await windowManager.setFullScreen(_fullscreen);
    if (mounted) _set(() {});
    // refresh-rate matching only holds while full screen
    if (_fullscreen) {
      _displayTried = false;
      unawaited(_maybeMatchDisplay());
    } else {
      unawaited(_display.restore());
    }
  }

  void _openSync() {
    _set(() {
      _panel = false;
      _episodes = false;
      _sync = true;
    });
  }

  void _toggleEpisodes() {
    if (_store == null) return;
    _set(() {
      _panel = false;
      _sync = false;
      _episodes = !_episodes;
    });
  }

  void _back() {
    if (_sourcesOverlay) {
      _set(() => _sourcesOverlay = false); // back to the video, still playing
      return;
    }
    if (_locked) {
      _setLocked(false);
    } else if (_episodes) {
      _set(() => _episodes = false);
    } else if (_sync) {
      _set(() => _sync = false);
    } else if (_panel) {
      _set(() => _panel = false);
    } else if (_fullscreen) {
      _toggleFullscreen();
    } else if (widget.embedded) {
      if (widget.expanded) widget.onExpand?.call(); // back to the room
    } else {
      _leave();
    }
  }

  /// Closes the player: its page, or the small window when it's minimized.
  void _leave() {
    if (widget.mini) return widget.onClose?.call();
    Navigator.of(context).maybePop();
  }

  /// Shrinks the player to a small window over the app. It keeps playing there while you do
  /// something else; its page closes.
  void _minimize() {
    final go = widget.onMinimize;
    if (go == null || _locked || pz.Pip.active.value) return;
    if (_fullscreen) unawaited(_toggleFullscreen());
    _set(() => _panel = _sync = _episodes = _sourcesOverlay = false);
    _saveProgress();
    go();
  }

  /// Minimized: the picture in a small window, with play/pause, back to full size and close on
  /// it. Where the window sits, and dragging it, are the floating layer's.
  Widget _miniView() {
    final next = _follower ? null : _upNext;
    return Material(
      color: Colors.transparent,
      child: _MiniWindow(
        video: pz.VyseVideo(key: _videoKey, player: _player),
        cover: _veil ? const ColoredBox(color: Colors.black) : (_started ? null : RepaintBoundary(child: PlayerBackdrop(media: widget.media))),
        busy: _loadingSources || _buffering,
        error: _error,
        playing: _playing,
        position: _position,
        duration: _duration,
        onTogglePause: _togglePause,
        onRestore: () => widget.onRestore?.call(),
        onClose: () => widget.onClose?.call(),
        next: next == null
            ? null
            : _MiniNext(
                key: ValueKey('${next.season}/${next.number}'),
                label: _nextLabel?.replaceFirst('UP NEXT  ·  ', '') ?? episodeLabel(next.season, next.number),
                auto: _upNextAtEnd,
                onPlay: () => _goTo(next, next: true),
              ),
      ),
    );
  }

  void _setLocked(bool locked) {
    _lockTimer?.cancel();
    _hide?.cancel();
    _set(() {
      _locked = locked;
      _chrome = !locked;
      _panel = false;
    });
    if (locked) {
      _flashUnlock();
    } else {
      _lockHint = false;
      _poke();
    }
  }

  void _flashUnlock() {
    _lockTimer?.cancel();
    _set(() => _lockHint = true);
    _lockTimer = Timer(const Duration(milliseconds: 2500), () {
      if (mounted) _set(() => _lockHint = false);
    });
  }

  bool get _canSwipe => _touch && !_locked && !_panel && !_sync && !_episodes && (!widget.embedded || widget.expanded);

  void _swipeStart(DragStartDetails d, double width) {
    _dragBrightness = d.localPosition.dx < width / 2;
    _swipeLevel = _volume;
    _showHud();
  }

  /// A swipe across 70% of the screen's height covers the whole range (the volume's: 0 to 130%,
  /// the boost included, where the player has one).
  void _swipeUpdate(DragUpdateDetails d, double height) {
    final step = -d.delta.dy / (height * .7);
    if (_dragBrightness) {
      final b = ((_brightness ?? .5) + step).clamp(0.0, 1.0);
      _brightness = b;
      _brightnessChanged = true;
      ScreenBrightness.instance.setApplicationScreenBrightness(b).catchError((Object _) {});
    } else {
      final top = volumeTopOf(_player);
      _swipeLevel = (_swipeLevel + step * top).clamp(0.0, top);
      _volume = snapToFullVolume(_swipeLevel, top);
      _player.setVolume(_volume);
    }
    _showHud();
  }

  void _swipeEnd() {
    _hudTimer?.cancel();
    _hudTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted) _set(() => _hud = null);
    });
  }

  void _showHud() {
    _hudTimer?.cancel();
    _set(() {
      _hud = _dragBrightness ? 'brightness' : 'volume';
      _hudValue = _dragBrightness ? (_brightness ?? .5) : _volume;
    });
  }

  bool _isDoubleTap() {
    final now = DateTime.now();
    final hit = _lastTap != null && now.difference(_lastTap!) < const Duration(milliseconds: 300);
    _lastTap = hit ? null : now;
    return hit;
  }

  /// A tap on the picture. On a phone or a tablet, a double tap on the left or right half skips
  /// back or forward, and while that goes on each tap on the same side skips again (the first
  /// tap's showing or hiding of the controls is undone). Otherwise: the controls, the panels,
  /// and a double click for full screen, as before.
  void _pictureTap(double x, double width) {
    _keys.requestFocus(); // clicking the picture leaves any text field
    if (_locked) return _flashUnlock();
    if (_touch && _canSwipe) {
      final side = tapSide(x, width);
      if (_taps.tap(side, DateTime.now())) return _skipByTap(side);
      _chromeBeforeTaps = _chrome;
    }
    if (_sync || _episodes) {
      _set(() => _sync = _episodes = false);
    } else if (!_touch && _isDoubleTap()) {
      _toggleFullscreen();
    } else if (_panel) {
      _set(() => _panel = false);
    } else if (_chrome) {
      _set(() => _chrome = false);
    } else {
      _poke();
    }
  }

  void _skipByTap(int side) {
    if (_follower && !WatchParty.canCommand) return _hostOnly();
    _seek(_position.value + Duration(seconds: AppSettings.seekSeconds.value * side));
    // (the controls stay as they were before the taps)
    if (!_chromeBeforeTaps) _hide?.cancel();
    _set(() {
      _chrome = _chromeBeforeTaps;
      _taps.skipped(side);
    });
    if (_chromeBeforeTaps) _poke();
    _tapSkipTimer?.cancel();
    _tapSkipTimer = Timer(const Duration(milliseconds: 800), () {
      if (mounted) _set(_taps.end);
    });
  }

  /// Held down on the picture: 2x until let go (playing, and not in a watch party, where the
  /// room keeps everyone at one speed).
  void _holdStart() {
    if (!_canSwipe || _locked || widget.party || !_playing) return;
    HapticFeedback.lightImpact();
    _player.setRate(2);
    _set(() => _held = true);
  }

  void _holdEnd() {
    if (!_held) return;
    _player.setRate(_speed);
    if (mounted) _set(() => _held = false);
  }

  /// Shows the controls and restarts the idle timer. They stay while the panel is open.
  void _poke() {
    if (_locked) return;
    _hide?.cancel();
    if (!_chrome) _set(() => _chrome = true);
    _hide = Timer(const Duration(seconds: 4), () {
      if (mounted && !_panel && !_sync && !_episodes && !_tileHeld) {
        _set(() => _chrome = false);
        _focusPicture(); // a control that is no longer shown must not keep focus
      }
    });
  }
}
