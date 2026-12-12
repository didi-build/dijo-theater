/// Times a downloaded subtitle file by the video itself, so the player page only has to apply
/// the delay it finds. The file is lined up by the video's own subtitles, read from the video
/// file's index (whatever the engine) or followed as the film plays (on mpv, with the video's
/// own track on as a hidden second subtitle), and with none of those, by the speech in the
/// film's sound.
///
/// The page decides *whether* a file is timed (Settings, a party guest, a timing of your own)
/// and what a found timing does on screen. This class finds the timing. It reads the playback
/// through [AutoSyncPlayback] and reports a fit through `onFit`.
library;

import 'dart:async';
import 'dart:math' as math;

import '../../core/logs/sub_log.dart';
import '../../core/platform/platform_detector.dart' show PlatformDetector;
import '../../data/playback/stream_proxy.dart';
import '../../data/sources/sources.dart';
import '../../data/subtitles/auto_sync.dart';
import '../../data/subtitles/mkv_subtitle_index.dart';
import '../../data/subtitles/sound_listener.dart';
import '../../data/subtitles/sound_sync.dart';
import '../../data/subtitles/subtitles.dart' as sub;
import '../../mpv/mpv.dart' as pz;
import 'subtitle_sync_panel.dart' show SyncCue;

/// What the automatic sync reads of the playback, as it is right now.
abstract class AutoSyncPlayback {
  pz.Player get player;

  /// Media3 or a TV's own player: no mpv properties, no hidden second subtitle.
  bool get notMpv;

  /// An LG or Samsung TV's player: its one decoder shows the film, none is left to hear it.
  bool get tvPlayer;

  /// The upstream stream being played (the source, or one of its variants).
  String get playUrl;

  /// The source being played, if any.
  StreamSource? get source;

  /// Renditions of the current server; empty when there is just one.
  List<StreamVariant> get variants;

  /// The height of the picture playing, in lines (0 when not known yet).
  int get pictureLines;

  /// Where in the film the stream starts (a stream opened part way along counts from there).
  double get offset;
  Duration get duration;
  Duration get position;
  bool get started;
  bool get reopening;

  /// A torrent is playing: its sound would come from its peers.
  bool get torrent;

  /// What the player opened last (the sound is heard from it).
  pz.Media? get lastOpened;

  /// The subtitles inside the video file, and files in its torrent.
  List<sub.SubtitleTrack> get builtIn;

  /// The subtitle on screen (its language picks the video's own track to go by).
  sub.SubtitleTrack? get activeTrack;

  /// The lines of the file being timed.
  List<SyncCue> get cues;
}

class SubtitleAutoSync {
  SubtitleAutoSync(this._playback, {required this.onFit});

  final AutoSyncPlayback _playback;

  /// A clear fit was found: follow [map] from now on (see [map]).
  final void Function(SyncMap map) onFit;

  List<Span>? _file; // the file being timed; null when nothing is
  int _run = 0; // the newest attempt: an older one that answers late is dropped
  SyncMap? _map; // where the file's lines belong, followed as the film plays
  String? _indexFor; // the video whose index was read for this file
  AutoSync? _listener; // listening as it plays, for the file in use; null when not
  String? _sid; // the video's own track listened to (mpv's number for it)
  String? _listenUrl; // the video listened on: another one starts it over
  int _looked = 0; // lines heard at the last look
  bool _busy = false; // a look is under way
  final _ear = SoundListener(); // hears stretches of its sound (sound_listener.dart)
  String? _earFor; // the video listened to by ear for this file
  bool _earAtWork = false; // a stretch of the film's sound is being fetched and heard right now
  String? _earGaveWayFor; // the video whose listening was stopped because the film had to load

  /// A file is being timed.
  bool get active => _file != null;

  /// The timing found for the file, followed as the film plays; null until one is found.
  SyncMap? get map => _map;

  /// Listening for the video's own lines as it plays (they come to [heard]).
  bool get listening => _listener != null;

  /// A stretch of the film's sound is being fetched and heard right now.
  bool get earAtWork => _earAtWork;

  /// Starts timing [cues], the file just put on. Whatever was timed before stops.
  void start(List<SyncCue> cues) {
    stop();
    final file = _file = [for (final c in cues) (c.start, c.end)];
    if (!_playback.notMpv) {
      _listener = AutoSync(file);
      _listenUrl = _playback.playUrl;
      _looked = 0;
    }
    unawaited(arm());
  }

  /// Stops timing: nothing late from an earlier attempt is followed.
  void stop() {
    _run++;
    _file = null;
    _map = null;
    _indexFor = null;
    _ear.stop();
    _earFor = null;
    _stopListening();
  }

  /// The page has gone.
  void dispose() {
    _run++;
    _ear.stop();
  }

  /// Where the film is now [secs], for the lines heard as it plays.
  void position(double secs) => _listener?.position(secs);

  /// Looks for the video's own subtitles, again after each open: in the file's index (once for
  /// each video), and on mpv as it plays, with the video's own track as its hidden second subtitle
  /// (every open starts with none). Another video (a source or server switch) starts over.
  Future<void> arm() async {
    final file = _file;
    if (file == null) return;
    final p = _playback;
    final src = p.source;
    if (src != null && !src.hls && p.playUrl.isNotEmpty && _indexFor != p.playUrl) {
      _indexFor = p.playUrl;
      unawaited(_fromIndex(_run, p.playUrl, src.headers, file));
    }
    // a website's stream keeps no index (and rarely subtitles of its own): by ear
    if (src != null && src.hls) unawaited(_byEar());
    if (_listener == null || p.notMpv) return;
    final ref = _reference();
    if (ref == null) return; // nothing of the video's own to go by (yet)
    if (_listenUrl != p.playUrl) {
      _listener = AutoSync(file);
      _listenUrl = p.playUrl;
      _looked = 0;
    }
    final sid = ref.url.substring('mpv-sid:'.length);
    if (sid == _sid && p.player.state.track.secondarySubtitle?.id == sid) return;
    _sid = sid;
    SubLog.line('AUTO-SYNC listening to built-in #$sid (${ref.language}${ref.release.isEmpty ? '' : ' · ${ref.release}'}, ${ref.format})');
    try {
      await p.player.setProperty('secondary-sub-visibility', 'no'); // first: it never shows
      await p.player.setProperty('secondary-sub-delay', '0');
      if (_sid != sid) return; // stopped meanwhile (another subtitle, your own timing)
      await p.player.setProperty('secondary-sid', sid);
    } catch (e) {
      SubLog.line('  AUTO-SYNC could not put it on: $e');
    }
  }

  /// The video's own text subtitle to time a file by: a full one (not only the forced lines),
  /// plain before styled (ASS signs and songs blur the timing), without sound descriptions when
  /// there is a choice, in the file's language first, then English.
  sub.SubtitleTrack? _reference() {
    final want = _playback.activeTrack?.lang;
    int rank(sub.SubtitleTrack t) =>
        (t.format == 'ass' ? 8 : 0) + (RegExp(r'\b(SDH|CC)\b').hasMatch(t.release) ? 4 : 0) + (t.lang == want ? 0 : (t.lang == 'en' ? 1 : 2));
    sub.SubtitleTrack? best;
    for (final t in _playback.builtIn) {
      if (!t.url.startsWith('mpv-sid:') || t.release.contains('Forced')) continue;
      if (best == null || rank(t) < rank(best)) best = t;
    }
    return best;
  }

  /// The video's own subtitles from the file's index: the whole film at once. A fit is followed
  /// from then on, and the hidden track is taken off (there is nothing more to learn). With no
  /// index, by ear.
  Future<void> _fromIndex(int run, String url, Map<String, String> headers, List<Span> file) async {
    final tracks = await MkvSubtitleIndex.read(url, headers: headers);
    if (run != _run) return;
    // a full text track (not only the forced lines), plain before styled (ASS signs and songs
    // blur the timing), without sound descriptions when there is a choice, in the file's
    // language first, then English
    final want = (_playback.activeTrack?.lang ?? '').toLowerCase();
    bool same(String a, String b) => a.length >= 2 && b.length >= 2 && a.substring(0, 2) == b.substring(0, 2);
    int rank(MkvSubtitleTrack t) =>
        (t.codec.contains('ASS') || t.codec.contains('SSA') ? 8 : 0) +
        (t.hearingImpaired || RegExp(r'\b(SDH|CC)\b').hasMatch(t.name) ? 4 : 0) +
        (same(t.lang.toLowerCase(), want) ? 0 : (t.lang.toLowerCase().startsWith('en') ? 1 : 2));
    MkvSubtitleTrack? ref;
    for (final t in tracks ?? const <MkvSubtitleTrack>[]) {
      if (!t.text || t.forced || t.lines.length < 50) continue;
      if (ref == null || rank(t) < rank(ref)) ref = t;
    }
    if (ref == null) {
      SubLog.line('AUTO-SYNC no index of the video\'s own subtitles${tracks == null ? '' : ' (${tracks.length} subtitle tracks indexed)'}');
      return _byEar();
    }
    final end = math.max(ref.lines.last.$2, _playback.duration.inMilliseconds / 1000);
    final v = await fitInBackground(ref.lines, file, [(0, end + 1)], whole: true);
    if (run != _run) return;
    SubLog.line('AUTO-SYNC from the index ($ref): ${v.kind.name}: ${v.why}');
    if (v.kind != AutoSyncKind.fits) return; // (mpv may still hear something as it plays)
    _stopListening();
    _follow(v.map!);
  }

  /// Takes the video's own track off mpv's second subtitle.
  void _stopListening() {
    _listener = null;
    final sid = _sid;
    _sid = null;
    if (sid != null && !_playback.notMpv) unawaited(_playback.player.setProperty('secondary-sid', 'no').catchError((Object _) {}));
  }

  /// The file timed by the film's speech (sound_sync.dart), for a video with nothing of its own
  /// to go by: no index, and on mpv no text subtitles to follow as it plays. Once the film is
  /// playing, two stretches of its sound, where the file has dialogue, are decoded ahead by
  /// mpv's listener core (nothing is played out loud) and heard for speech; then two more if
  /// that wasn't clear. Only a clear fit is followed. Not for a torrent: the stretches would
  /// come from its peers, taking from the film's own download.
  Future<void> _byEar() async {
    final p = _playback;
    final media = p.lastOpened;
    if (_file == null || media == null || _earFor == media.uri || _map != null) return;
    _earFor = media.uri;
    final run = _run;
    // the film playing, its length and tracks known (and not competing with its start)
    for (var i = 0; i < 90 && (!p.started || p.duration <= Duration.zero || p.reopening); i++) {
      await Future<void>.delayed(const Duration(seconds: 1));
      if (run != _run) return;
    }
    if (!p.started || _map != null || p.torrent) return;
    // (an LG TV has no second player to hear the film with: its one decoder is showing it)
    if (p.tvPlayer) return;
    if (!p.notMpv && _reference() != null) return; // its own subtitles, followed as it plays
    if (_earGaveWayFor == media.uri) return; // (the film had to stop for it once: not again)
    final lines = spokenLines([for (final c in p.cues) (c.start, c.end, c.text)]);
    // What is listened to: the smallest version of the stream there is. The sound is the same in
    // every size and comes inside the picture's own pieces, so the 4K one costs ten times the
    // 480p one for nothing. With no smaller version it is the film's own stream.
    var url = media.uri, headers = media.headers ?? const <String, String>{};
    var offset = p.offset; // (a stream opened part way along counts its time from there)
    var tall = p.pictureLines;
    final src = p.source;
    final light = p.variants.length > 1 ? StreamVariant.lightest(p.variants) : null;
    if (src != null && light != null && light.url != p.playUrl) {
      try {
        url = src.hls ? await StreamProxy.instance.wrap(light.url) : light.url;
        headers = src.hls ? const {} : src.headers;
        offset = 0;
        tall = light.lines;
      } catch (_) {}
      if (run != _run) return;
    }
    if (tooHeavyToHear(lines: tall, tv: PlatformDetector.isTV())) {
      SubLog.line('AUTO-SYNC by ear: not on a TV for a ${tall}p stream with no smaller version (it would take from the film)');
      return;
    }
    final spots = listenAt(lines, p.duration.inMilliseconds / 1000, p.position.inMilliseconds / 1000);
    SubLog.line('AUTO-SYNC by ear: listening at ${spots.map((s) => '${s.round()}s').join(', ')}${light != null && offset == 0 && url != media.uri ? ' (to the ${light.label} version)' : ''}');
    final heard = <Heard>[];
    try {
      for (var k = 0; k < spots.length; k++) {
        _earAtWork = true;
        final h = await _ear.hear(url, headers, spots[k] - offset);
        _earAtWork = false;
        if (_earGaveWayFor == media.uri) return;
        if (run != _run || _map != null) return;
        SubLog.line('  heard ${spots[k].round()}s: ${h == null ? 'nothing' : '${(h.speech.where((x) => x == 1).length / h.speech.length * 100).round()}% speech'}');
        if (h != null) heard.add(Heard(spots[k], h.speech));
        if (heard.length < 2 || (k != 1 && k != spots.length - 1)) continue;
        final v = await fitToSpeechInBackground(heard, lines);
        if (run != _run) return;
        SubLog.line('AUTO-SYNC by ear: ${v.kind.name}: ${v.why}');
        if (v.kind == AutoSyncKind.fits) return _follow(v.map!);
      }
    } finally {
      _earAtWork = false;
      if (run == _run) _ear.stop(); // nothing more to hear
    }
  }

  /// The film stopped to load while its sound was being listened to: the listening ends there,
  /// for this video. Timing the subtitles is not worth a film that stutters; they keep the
  /// timing they have.
  void earGivesWay() {
    _earAtWork = false;
    _earGaveWayFor = _playback.lastOpened?.uri;
    _ear.stop();
    SubLog.line('AUTO-SYNC by ear: the film stopped to load, so the listening stops for this video');
  }

  /// A line of the video's own track, as it shows (hidden). Every 8 lines once there are enough
  /// (every 40 after a couple of hundred), a look at where the file fits, away from the screen's
  /// thread. A fit is followed, and the listening goes on, so a part further on that needs
  /// another shift is found too. Only a clear answer changes anything.
  void heard((double, double) line) {
    final a = _listener;
    if (a == null || _playback.reopening) return;
    final offset = _playback.offset;
    a.line(line.$1 + offset, line.$2 + offset);
    final every = a.lineCount < AutoSync.maxLines ? 8 : 40;
    if (_busy || a.lineCount < minLines || a.lineCount - _looked < every) return;
    _looked = a.lineCount;
    _busy = true;
    final run = _run, heard = a.lineCount;
    fitInBackground(a.heard, a.file, a.played).then((v) {
      _busy = false;
      if (run != _run || _listener != a) return;
      SubLog.line('AUTO-SYNC as it plays: ${v.kind.name}: ${v.why}');
      if (v.kind == AutoSyncKind.fits) return _follow(v.map!);
      // nothing clear after a couple of hundred lines, and nothing found before: let it go
      if (heard >= AutoSync.maxLines && _map == null) _stopListening();
    }, onError: (Object e) {
      _busy = false;
      SubLog.line('AUTO-SYNC failed: $e');
    });
  }

  void _follow(SyncMap m) {
    _map = m;
    onFit(m);
  }
}
