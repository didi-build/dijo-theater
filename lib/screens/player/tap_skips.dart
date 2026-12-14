/// Double-tap skipping on a phone or a tablet: which taps on the picture skip, and the run of
/// skips the badge counts. The time of each tap is passed in, so it is tested without waiting.
library;

/// The side of the picture a tap at [x] is on: -1 the left half (back), 1 the right (forward).
int tapSide(double x, double width) => x < width / 2 ? -1 : 1;

class TapSkips {
  /// Two taps on one side within this make a double tap.
  static const doubleTap = Duration(milliseconds: 300);

  /// The side being skipped: -1 back, 1 forward; 0 none.
  int side = 0;

  /// Skips in this run of taps.
  int count = 0;

  int _lastSide = 0; // the side of the last single tap, and when it was
  DateTime? _lastAt;

  /// A tap on [side] at [now]: whether it skips. It does when a run is already skipping that
  /// side, or when it is the second tap on one side within [doubleTap]. One that doesn't is kept
  /// as the first of a double tap that may follow.
  bool tap(int side, DateTime now) {
    if (this.side == side) return true;
    final last = _lastAt;
    if (last != null && side == _lastSide && now.difference(last) < doubleTap) {
      _lastAt = null;
      return true;
    }
    _lastAt = now;
    _lastSide = side;
    return false;
  }

  /// A skip to [side] was made: the run goes on, or starts afresh on the other side.
  void skipped(int side) {
    if (this.side != side) count = 0;
    this.side = side;
    count++;
  }

  /// The run is over (a moment with no taps).
  void end() => side = count = 0;
}
