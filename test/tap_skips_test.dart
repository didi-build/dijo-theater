// Double-tap skipping on a phone or a tablet (lib/screens/player/tap_skips.dart).
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/screens/player/tap_skips.dart';

final _t0 = DateTime(2026, 1, 1, 20);
DateTime _at(int ms) => _t0.add(Duration(milliseconds: ms));

void main() {
  test('the left half skips back, the right half forward', () {
    expect(tapSide(10, 400), -1);
    expect(tapSide(199.9, 400), -1);
    expect(tapSide(200, 400), 1);
    expect(tapSide(390, 400), 1);
  });

  test('one tap does not skip; a second on the same side in time does', () {
    final t = TapSkips();
    expect(t.tap(1, _at(0)), isFalse);
    expect(t.tap(1, _at(250)), isTrue);
  });

  test('a second tap too late, or on the other side, is a new first tap', () {
    final t = TapSkips();
    expect(t.tap(1, _at(0)), isFalse);
    expect(t.tap(1, _at(300)), isFalse); // (the window is under 300 ms)
    expect(t.tap(-1, _at(400)), isFalse);
    expect(t.tap(-1, _at(500)), isTrue);
  });

  test('a double tap is used up: a third quick tap starts again unless a run is skipping', () {
    final t = TapSkips();
    t.tap(1, _at(0));
    expect(t.tap(1, _at(100)), isTrue);
    // (the page made no skip: nothing is running)
    expect(t.tap(1, _at(200)), isFalse);
  });

  test('while a run skips one side, every tap on it skips again and is counted', () {
    final t = TapSkips();
    t.tap(1, _at(0));
    expect(t.tap(1, _at(100)), isTrue);
    t.skipped(1);
    expect(t.tap(1, _at(2000)), isTrue);
    t.skipped(1);
    expect((t.side, t.count), (1, 2));
  });

  test('skipping the other side starts the count afresh', () {
    final t = TapSkips()
      ..skipped(1)
      ..skipped(1)
      ..skipped(-1);
    expect((t.side, t.count), (-1, 1));
  });

  test('the end of a run clears it, and taps need doubling again', () {
    final t = TapSkips()..skipped(1);
    t.end();
    expect((t.side, t.count), (0, 0));
    expect(t.tap(1, _at(0)), isFalse);
  });
}
