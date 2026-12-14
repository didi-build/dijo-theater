import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/screens/shell/bar_fit.dart';

void main() {
  group('splitForMore', () {
    test('everything fits beside Profile: no More', () {
      final s = splitForMore([1, 2, 3, 4], 5);
      expect(s.shown, [1, 2, 3, 4]);
      expect(s.more, isEmpty);
    });

    test('one too many: More takes a place, so two go behind it', () {
      final s = splitForMore([1, 2, 3, 4, 5], 5);
      expect(s.shown, [1, 2, 3]);
      expect(s.more, [4, 5]);
    });

    test('order is kept and nothing is lost', () {
      final items = List.generate(9, (i) => i);
      final s = splitForMore(items, 5);
      expect([...s.shown, ...s.more], items);
    });

    test('no sections', () {
      final s = splitForMore(<int>[], 5);
      expect(s.shown, isEmpty);
      expect(s.more, isEmpty);
    });
  });

  group('centeredOffset', () {
    test('centres an item in the middle of the bar', () {
      // item 5 starts at 370; centring a 74-wide item in a 300-wide bar leaves 113 either side
      expect(centeredOffset(5, 74, 300, 1000), 370 - 113);
    });

    test('never scrolls before the start', () {
      expect(centeredOffset(0, 74, 300, 1000), 0);
    });

    test('never scrolls past the end', () {
      expect(centeredOffset(20, 74, 300, 500), 500);
    });
  });
}
