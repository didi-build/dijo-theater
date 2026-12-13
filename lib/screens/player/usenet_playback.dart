/// A Usenet release playing through this device's Usenet engine (lib/data/usenet), for the
/// player page: opening the picked release (and, with Automatic Usenet fallback on, the
/// results listed after it), its first frame, what a stop means, and letting the engine go.
///
/// It decides and keeps the release's state; the page shows what it says and plays the stream.
library;

import 'dart:async';

import '../../data/sources/addons.dart';
import '../../data/sources/sources.dart';
import '../../data/subtitles/subtitles.dart' as sub;
import '../../data/usenet/usenet_engine.dart';
import '../../data/usenet/usenet_play.dart';
import '../../data/usenet/usenet_stats.dart' show UsenetDiagnostics, UsenetStartupTrace;

/// How opening a release ended.
sealed class UsenetOpen {
  const UsenetOpen();
}

/// A release opened: [source] is its stream from the engine, [pick] the release (it may be one
/// listed after the one picked).
class UsenetOpened extends UsenetOpen {
  const UsenetOpened(this.source, this.pick, this.subtitles);
  final StreamSource source;
  final AddonPick pick;

  /// Subtitle files that came in the release, served by the engine.
  final List<sub.SubtitleTrack> subtitles;
}

/// Nothing opened. [message] says why, for the middle of the screen. [othersMayPlay]: another
/// kind of source may still be tried (the page's own next best).
class UsenetGaveUp extends UsenetOpen {
  const UsenetGaveUp(this.message, {required this.othersMayPlay});
  final String message;
  final bool othersMayPlay;
}

/// The load was replaced while it opened: nothing to say.
class UsenetStale extends UsenetOpen {
  const UsenetStale();
}

/// What a release that stopped means.
sealed class UsenetStop {
  const UsenetStop();
}

/// Not the release's own trouble: the player's usual failure handling applies.
class UsenetNotTheRelease extends UsenetStop {
  const UsenetNotTheRelease();
}

/// The release is unplayable and nothing is left to follow it: [message] says why.
class UsenetStopped extends UsenetStop {
  const UsenetStopped(this.message);
  final String message;
}

/// The release is unplayable; [next] plays in its place. [why]: a short reason, for a note.
class UsenetNext extends UsenetStop {
  const UsenetNext(this.next, this.why);
  final AddonStream next;
  final String why;
}

class UsenetPlayback {
  UsenetSession? _session; // ours, let go when another source plays or the page goes
  UsenetFallback? _fallback; // the Usenet results after the one picked, should it not play
  bool _goesOn = false; // the next open carries on down [_fallback], not afresh
  bool _frameShown = false; // its first frame has shown
  UsenetStartupTrace? _trace; // how its start went (Settings > Usenet > Diagnostics)
  bool _replacing = false; // a release that stopped for good is being replaced

  /// The release open in the engine, if one is.
  UsenetSession? get session => _session;

  /// A release that stopped for good is being replaced.
  bool get replacing => _replacing;

  /// The player is on the release's engine address: [url] is the source playing.
  bool playing(String? url) => _session != null && url == _session!.url;

  /// Opens [picked] in the engine, which the player then streams from 127.0.0.1. One that won't
  /// open is followed, with Automatic Usenet fallback on (Settings > Usenet), by the Usenet
  /// results listed after it, within the tries and the time allowed. [note] says what it is
  /// doing; [stale]: the load was replaced (or the page has gone).
  Future<UsenetOpen> open(
    AddonPick picked, {
    int? season,
    int? episode,
    required void Function(String note) note,
    required bool Function() stale,
  }) async {
    final goesOn = _goesOn && _fallback != null;
    _goesOn = false;
    final fb = goesOn ? _fallback! : (_fallback = UsenetFallback.take(picked.stream));
    var pick = picked;
    var first = !goesOn;
    while (true) {
      final st = pick.stream;
      note(first ? 'Opening Usenet stream…' : fb.nextMessage());
      final clock = Stopwatch()..start();
      final trace = UsenetStartupTrace();
      try {
        final session = await UsenetPlay.open(st, season: season, episode: episode, allowance: fb.allowance(initial: first), trace: trace);
        // (a replacement opened after Automatic Usenet fallback was turned off isn't played)
        if (stale() || (!first && !fb.enabled)) {
          if (UsenetEngine.instance.owned == session.id) unawaited(UsenetEngine.instance.release(session.id));
          if (stale()) return const UsenetStale();
          return UsenetGaveUp('No more working Usenet releases. Pick another source.\n${fb.failureMessage}', othersMayPlay: false);
        }
        fb.opened(clock.elapsed);
        _session = session;
        _frameShown = false;
        _trace = trace
          ..mark('resolved')
          ..mark('prepare');
        return UsenetOpened(
          StreamSource(url: session.url, server: st.addon.name, quality: st.quality, referrer: '', userAgent: '', hls: false),
          pick,
          subtitlesOf(session),
        );
      } catch (e) {
        if (stale()) return const UsenetStale();
        fb.failed(st, e, clock.elapsed);
        final next = fb.next();
        if (next != null) {
          pick = AddonPick(next, pick.target);
          first = false;
          continue;
        }
        return UsenetGaveUp(_why(e, fb), othersMayPlay: true);
      }
    }
  }

  /// Why no Usenet release played, for the middle of the screen.
  static String _why(Object e, UsenetFallback fb) {
    final why = UsenetPlay.explanation(e is UsenetEngineError ? e.kind : null);
    if (fb.attempts > 0) return 'No more working Usenet releases. Pick another source.\n${why ?? fb.failureMessage}';
    return why ?? '${UsenetPlay.shortReason(e).replaceAll(RegExp(r'[.\s]+$'), '')}. Try another source.';
  }

  /// Subtitle files that came in [session]'s release, served by the engine.
  static List<sub.SubtitleTrack> subtitlesOf(UsenetSession session) => [
    for (final (i, f) in session.subtitles.indexed)
      sub.subtitleTrack(
        'usenet-$i',
        'Built in',
        sub.exactLanguage(f.lang) ?? (f.lang.isEmpty ? 'und' : f.lang),
        f.url,
        release: f.filename,
        format: _subFormat(f.filename),
      ),
  ];

  static String _subFormat(String name) {
    final ext = name.split('.').last.toLowerCase();
    return ext == 'ssa' ? 'ass' : ext;
  }

  /// The first frame of the release, [s] (the stream picked): it plays with your providers
  /// (AVAILABLE on the sources list for two weeks, and counted in Settings > Usenet's statistics).
  void firstFrame(AddonStream? s) {
    if (_frameShown) return;
    _frameShown = true;
    if (s != null && s.usenet) UsenetPlay.played(s);
    final trace = _trace, session = _session;
    _trace = null;
    if (trace != null && session != null) unawaited(UsenetDiagnostics.instance.record(session, trace..mark('first_frame')));
  }

  /// The player gave the release, [s] (the stream picked), up. The engine says whether the
  /// release itself is the trouble (articles gone or damaged on your providers, a provider
  /// refusing): then it is remembered as unplayable and, with Automatic Usenet fallback on, the
  /// next Usenet result follows ([canReplace]: there is a pick to put it in). Null when the
  /// answer came too late ([stale]: the load was replaced; or another release by then) or one
  /// is already being replaced.
  Future<UsenetStop?> stopped(AddonStream? s, {required bool canReplace, required bool Function() stale}) async {
    final session = _session!;
    final d = await UsenetEngine.instance.diagnostics(session.id);
    if (stale() || _session?.id != session.id) return null;
    final kind = '${d?['streamFailure'] ?? ''}';
    if (s == null || !s.usenet || !UsenetPlay.permanentKinds.contains(kind)) return const UsenetNotTheRelease();
    if (_replacing) return null;
    UsenetPlay.unplayable(s, kind);
    final fb = _fallback;
    fb?.failed(s, UsenetEngineError('Usenet stream stopped', kind: kind, scope: kind.startsWith('provider') ? UsenetFailureScope.provider : UsenetFailureScope.source), Duration.zero);
    final next = fb?.next();
    if (next == null || !canReplace) return UsenetStopped(UsenetPlay.explanation(kind) ?? 'This Usenet release stopped. Try another source.');
    return UsenetNext(next, UsenetPlay.shortReason(UsenetEngineError('', kind: kind)).replaceAll(RegExp(r'[.\s]+$'), ''));
  }

  /// Plays the next release ([UsenetNext]) by [load]: the open carries on down the fallback.
  Future<void> replace(Future<void> Function() load) async {
    _replacing = true;
    _goesOn = true;
    try {
      await load();
    } finally {
      _replacing = false;
    }
  }

  /// Lets the release go (another source plays, or the page goes).
  void release() {
    final u = _session;
    _session = null;
    _frameShown = false;
    if (u != null && UsenetEngine.instance.owned == u.id) unawaited(UsenetEngine.instance.release(u.id));
  }
}
