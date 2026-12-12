/// How a watch party's guest keeps up with the host, on Syncplay's thresholds: over 5 s behind
/// or 4 s ahead jumps (the room waits while that loads), and a smaller gap closes by playing a
/// touch faster or slower. Never while buffering or just after it, and not again until a jump
/// has landed.
///
/// It only decides; the player page seeks and sets the rate.
library;

/// What the guest's player does next: jump to [seekTo] (seconds into the film) when it is set,
/// and play at [rate].
typedef PartyMove = ({double? seekTo, double rate});

class PartyCatchUp {
  PartyCatchUp({DateTime Function()? clock}) : _now = clock ?? DateTime.now {
    _steadyAt = _now();
  }

  final DateTime Function() _now;
  DateTime? _jumpAt; // when the guest last jumped to catch up
  late DateTime _steadyAt; // when playback last came back from buffering

  /// A gap smaller than this (seconds) is left alone.
  static const close = .3;

  /// Playback came back from buffering: whatever jump was under way has landed.
  void loaded() {
    _steadyAt = _now();
    _jumpAt = null;
  }

  /// The move that brings the guest, at [here] seconds, to the host, who is at [hostAt]
  /// ([hostPlaying] at [hostRate]). [canSeek]: the guest's video is open and not already
  /// seeking or reopening.
  PartyMove next({
    required double hostAt,
    required bool hostPlaying,
    required double hostRate,
    required double here,
    required bool buffering,
    required bool canSeek,
  }) {
    final now = _now(), jump = _jumpAt;
    // landed in what was already loaded (no buffering to say so)
    if (jump != null && !buffering && now.difference(jump) > const Duration(seconds: 4)) _jumpAt = null;
    final steady = !buffering && _jumpAt == null && now.difference(_steadyAt) > const Duration(milliseconds: 1500);
    if (!canSeek || !steady) return (seekTo: null, rate: hostRate);
    final want = hostAt + (hostPlaying ? .1 : 0); // ~what the message took to arrive
    final diff = want - here; // > 0: behind the host
    if (hostPlaying ? (diff > 5 || diff < -4) : diff.abs() > 1.5) {
      _jumpAt = now;
      return (seekTo: want, rate: hostRate);
    }
    if (hostPlaying && diff.abs() > close) {
      return (seekTo: null, rate: hostRate * (1 + (diff > 0 ? 1 : -1) * (diff.abs() > 2 ? .1 : .05)));
    }
    return (seekTo: null, rate: hostRate);
  }
}
