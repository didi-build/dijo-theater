part of '../player_page.dart';

/// Automatic subtitle sync: the page's side of it (SubtitleAutoSync finds the timing; this applies it).
extension _PlayerAutoSync on _PlayerPageState {
  /// Starts timing the downloaded file just put on. Not when it is off in Settings, for a party
  /// guest on the host's subtitles (the host's timing comes with them), or when the timing is
  /// yours: set by hand, or remembered that way. And never for a subtitle that came with the
  /// video (inside its file, or a file in its torrent): that one is in time already.
  void _autoSyncStart() {
    if (_cameWithVideo(_activeSubTrack)) return _autoSyncLeaves();
    _autoSyncStop();
    if (!AppSettings.autoSyncSubtitles.value || (_follower && !_ownSubs) || _subPath == null || _cues.isEmpty) return;
    if (_subOffset != 0 && _subOffset != _autoOffset) return;
    _syncSaid = false;
    _autoSync.start(_cues);
  }

  /// A subtitle that came with the video is on: nothing times it, and a delay the automatic sync
  /// set for the file before it doesn't stay on it. (A delay you set yourself does.)
  void _autoSyncLeaves() {
    _autoSyncStop();
    final its = _autoOffset != null && (_subOffset - _autoOffset!).abs() < .01;
    _autoOffset = null;
    if (!its || _subOffset == 0 || !mounted) return;
    SubLog.line('AUTO-SYNC leaves it alone: it came with the video (the ${_subOffset}s set for the file before is taken off)');
    _set(() => _subOffset = 0);
    _applySubDelay();
  }

  /// What "Sync automatically" is doing for this video, under it in the subtitle menu.
  String get _autoSyncNote {
    final on = AppSettings.autoSyncSubtitles.value;
    if (on && _autoSync.map != null) return 'Synced to the video';
    if (on && _cameWithVideo(_activeSubTrack)) return 'Not for built-in subtitles';
    if (on && _follower && !_ownSubs) return "The host's timing is used";
    if (on && _subPath != null && _subOffset != 0 && _subOffset != _autoOffset) return 'Your own timing comes first';
    return 'Lines them up with the video';
  }

  void _autoSyncStop() => _autoSync.stop();

  /// A line of the video's own track, as it shows (hidden), for the sync listening as it plays.
  void _autoSyncHeard((double, double) line) {
    if (!_autoSync.listening) return;
    if (!AppSettings.autoSyncSubtitles.value) return _autoSyncStop();
    _autoSync.heard(line);
  }

  /// The file's delay for this moment of the film [t], by the map being followed. The first
  /// change says so; the ones after (a file that slides, a part with another shift) are quiet.
  void _applySyncMap(double t) {
    final m = _autoSync.map;
    if (m == null || !mounted) return;
    final d = (m.delayAt(t) * 100).round() / 100;
    if ((d - _subOffset).abs() < .05) return;
    _autoOffset = d;
    _set(() => _subOffset = d);
    _applySubDelay();
    // (a party's guests on the host's subtitles follow the host's delay)
    if (widget.party && DateTime.now().difference(_syncReported) > const Duration(seconds: 5)) {
      _syncReported = DateTime.now();
      _partyReport();
    }
    if (_syncSaid) return;
    _syncSaid = true;
    showToast(
      context,
      Text(
        m.simple ? 'Subtitles synced to the video (${d >= 0 ? '+' : '−'}${d.abs().toStringAsFixed(1)}s)' : 'Subtitles synced to the video, all the way through',
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
      icon: Icons.subtitles_rounded,
    );
  }

  /// Every few seconds while a subtitle file is on: the line mpv shows next to the line the file
  /// says should be up now, and how far off it is when they differ.
  Future<void> _syncProbe() async {
    if (_notMpv || !mounted || _subPath == null || _cues.isEmpty || !_started || !_playing || _reopening) return;
    try {
      final tp = double.tryParse(await _player.getProperty('time-pos') ?? '');
      if (tp == null) return;
      final shown = await _player.getProperty('sub-text') ?? '';
      final film = tp + _offset; // where we are in the film
      final at = film - _subOffset; // the file's clock
      final want = _cues.where((c) => c.start <= at && at < c.end).map((c) => c.text).join(' / ');
      if (shown.trim().isEmpty && want.trim().isEmpty) return;
      final same = _plain(shown) == _plain(want) || (_plain(want).isNotEmpty && _plain(shown).contains(_plain(want)));
      var drift = '';
      if (!same && shown.trim().isNotEmpty) {
        final p = _plain(shown);
        SyncCue? best;
        for (final c in _cues) {
          if (_plain(c.text) == p && (best == null || (c.start - at).abs() < (best.start - at).abs())) best = c;
        }
        if (best != null) drift = ' · mpv is showing the line from ${best.start.toStringAsFixed(1)}s, ${(at - best.start).toStringAsFixed(1)}s off';
      }
      SubLog.line('SYNC film ${film.toStringAsFixed(1)}s (mpv ${tp.toStringAsFixed(1)} + offset ${_offset.toStringAsFixed(1)}): '
          'shows "${SubLog.clip(shown, 45)}" · file says "${SubLog.clip(want, 45)}"${same ? '' : '  <-- DIFFERENT$drift'}');
    } catch (_) {}
  }
}

/// What the automatic subtitle sync reads of the playback (see [AutoSyncPlayback]).
class _AutoSyncPlayback implements AutoSyncPlayback {
  _AutoSyncPlayback(this._s);
  final _PlayerPageState _s;

  @override
  pz.Player get player => _s._player;
  @override
  bool get notMpv => _s._notMpv;
  @override
  bool get tvPlayer => _s._tvPlayer;
  @override
  String get playUrl => _s._playUrl;
  @override
  StreamSource? get source => _s._source < _s._sources.length ? _s._sources[_s._source] : null;
  @override
  List<StreamVariant> get variants => _s._variants;
  @override
  int get pictureLines => StreamVariant.linesOf(qualityLabel(_s._videoW, _s._videoH));
  @override
  double get offset => _s._offset;
  @override
  Duration get duration => _s._duration.value;
  @override
  Duration get position => _s._position.value;
  @override
  bool get started => _s._started;
  @override
  bool get reopening => _s._reopening;
  @override
  bool get torrent => _s._torrent != null;
  @override
  pz.Media? get lastOpened => _s._lastOpened;
  @override
  List<sub.SubtitleTrack> get builtIn => _s._builtIn;
  @override
  sub.SubtitleTrack? get activeTrack => _s._activeSubTrack;
  @override
  List<SyncCue> get cues => _s._cues;
}
