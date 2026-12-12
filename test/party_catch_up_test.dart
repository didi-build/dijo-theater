// How a watch party's guest keeps up with the host (lib/data/party/party_catch_up.dart): the
// decision alone, on a clock the test moves, with no player behind it.
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/party/party_catch_up.dart';

void main() {
  late DateTime now;
  late PartyCatchUp catchUp;

  setUp(() {
    now = DateTime(2026);
    catchUp = PartyCatchUp(clock: () => now);
    now = now.add(const Duration(seconds: 2)); // steady: past the settling time after the start
  });

  PartyMove next({double hostAt = 100, bool playing = true, double rate = 1, required double here, bool buffering = false, bool canSeek = true}) =>
      catchUp.next(hostAt: hostAt, hostPlaying: playing, hostRate: rate, here: here, buffering: buffering, canSeek: canSeek);

  group('a playing host', () {
    test('a small gap is left alone', () {
      expect(next(here: 99.9), (seekTo: null, rate: 1.0));
    });

    test('a little behind plays 5% faster, over 2 s behind 10% faster', () {
      expect(next(here: 99).rate, closeTo(1.05, 1e-9));
      expect(next(here: 97.5).rate, closeTo(1.1, 1e-9));
    });

    test('a little ahead plays slower, by the host\'s own speed', () {
      expect(next(here: 101, rate: 1.5).rate, closeTo(1.5 * .95, 1e-9));
    });

    test('over 5 s behind or 4 s ahead jumps to the host, plus the message\'s time', () {
      expect(next(here: 94).seekTo, closeTo(100.1, 1e-9));
      now = now.add(const Duration(seconds: 5));
      expect(next(here: 104.2).seekTo, closeTo(100.1, 1e-9));
    });
  });

  test('a paused host: over 1.5 s off jumps, anything less waits, never a speed change', () {
    expect(next(playing: false, here: 99), (seekTo: null, rate: 1.0));
    expect(next(playing: false, here: 98).seekTo, 100);
  });

  group('when it holds back', () {
    test('not while buffering', () {
      expect(next(here: 50, buffering: true), (seekTo: null, rate: 1.0));
    });

    test('not when the guest cannot seek', () {
      expect(next(here: 50, canSeek: false), (seekTo: null, rate: 1.0));
    });

    test('not in the moment after coming back from buffering', () {
      catchUp.loaded();
      now = now.add(const Duration(seconds: 1));
      expect(next(here: 50).seekTo, isNull);
      now = now.add(const Duration(seconds: 1));
      expect(next(here: 50).seekTo, isNotNull);
    });

    test('not again until a jump has landed: buffering ends, or 4 s without any', () {
      expect(next(here: 50).seekTo, isNotNull);
      now = now.add(const Duration(seconds: 3));
      expect(next(here: 50).seekTo, isNull, reason: 'still landing');
      now = now.add(const Duration(seconds: 2));
      expect(next(here: 50).seekTo, isNotNull, reason: 'landed in what was already loaded');
    });
  });
}
