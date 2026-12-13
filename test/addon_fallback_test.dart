// What plays when a stream picked from your addons doesn't (lib/data/sources/addon_fallback.dart):
// the next best by your autoplay order, a party guest's next closest from the host's plugin, and
// the next episode staying with the release you were watching.
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/sources/addon_fallback.dart';
import 'package:vyse_tv/data/sources/addons.dart';

const _addon = Addon(manifestUrl: 'https://addon.test/manifest.json', id: 'test', name: 'Test');
const _target = AddonTarget(type: 'movie', imdb: 'tt0000001');

AddonStream stream(String name, {String quality = '1080p', String? group}) =>
    AddonStream(addon: _addon, url: 'https://cdn.test/$name.mkv', text: '$name\n$quality', name: name, bingeGroup: group);

List<AddonPick> picks(List<String> names) => [for (final n in names) AddonPick(stream(n), _target)];

String? nextName(AddonFallback f, {bool follower = false, bool fromPlugin = false, bool autoplayBest = true}) =>
    f.next(follower: follower, fromPlugin: fromPlugin, autoplayBest: autoplayBest)?.pick.stream.name;

void main() {
  group('the next best', () {
    test('after the best: the rest in order, four at most', () {
      final f = AddonFallback()..best(picks(['1', '2', '3', '4', '5', '6']));
      expect([for (var i = 0; i < 6; i++) nextName(f)], ['2', '3', '4', '5', null, null]);
    });

    test('says what it is doing', () {
      final f = AddonFallback()..best(picks(['1', '2']));
      expect(f.next(follower: false, fromPlugin: false, autoplayBest: true)?.note, "That one didn't play. Trying the next best…");
    });

    test('nothing with "Autoplay the best source" off', () {
      final f = AddonFallback()..best(picks(['1', '2']));
      expect(nextName(f, autoplayBest: false), isNull);
    });

    test('nothing once a stream is picked by hand (or followed from the last episode)', () {
      final f = AddonFallback()..best(picks(['1', '2']));
      f.picked();
      expect(f.bestPicked, isFalse);
      expect(nextName(f), isNull);
    });

    test('a new best list starts the count again', () {
      final f = AddonFallback()..best(picks(['1', '2', '3', '4', '5']));
      for (var i = 0; i < 4; i++) {
        nextName(f);
      }
      f.best(picks(['a', 'b']));
      expect(nextName(f), 'b');
    });
  });

  group("a party guest's next closest", () {
    test("from the host's plugin: the next closest first, three at most, then the next best", () {
      final f = AddonFallback()
        ..best(picks(['best', 'next best']))
        ..closest(picks(['c1', 'c2', 'c3', 'c4', 'c5']));
      final got = [for (var i = 0; i < 5; i++) nextName(f, follower: true, fromPlugin: true)];
      expect(got, ['c2', 'c3', 'c4', 'next best', null]);
    });

    test('not for the host, nor for a link that did not come from a plugin', () {
      final f = AddonFallback()..closest(picks(['c1', 'c2']));
      expect(nextName(f, follower: false, fromPlugin: true), isNull);
      expect(nextName(f, follower: true, fromPlugin: false), isNull);
    });
  });

  group('the next episode stays with your release', () {
    final a = stream('a', group: 'x'), b = stream('b', group: 'y'), low = stream('low', quality: '480p', group: 'z');

    test('moved first when it ranks as well as the best', () {
      expect(AddonFallback.sameReleaseFirst([a, b, low], 'y').map((s) => s.name), ['b', 'a', 'low']);
    });

    test('left where it is when it ranks lower', () {
      expect(AddonFallback.sameReleaseFirst([a, b, low], 'z').map((s) => s.name), ['a', 'b', 'low']);
    });

    test('no release to stay with: the order as it is', () {
      expect(AddonFallback.sameReleaseFirst([a, b], null).map((s) => s.name), ['a', 'b']);
    });
  });
}
