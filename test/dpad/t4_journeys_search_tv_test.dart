// T4: the locked Search (design canvas "Locked designs" > Search, option B): the slim bar's
// magnifier grows into a search bar over the page; recent searches, then matches, rise from it,
// with a preview of the best (or the focused) title on the right. Up goes into the list, Down
// back to the bar, OK opens the title's details page, Back closes Search. (The test catalogue
// answers every search with its whole list, so "No matches" is seen only in the previews.)
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/data/catalog/tmdb.dart';
import 'package:vyse_tv/screens/details/details_page.dart';
import 'package:vyse_tv/screens/search/search_tv.dart';

import 'harness.dart';

Media _film(int i) => Media.fromJson(fakeTitle(i, tv: false), tv: false);
Media _show(int i) => Media.fromJson(fakeTitle(i, tv: true), tv: true);

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await TvDetectionService.getInstance(forceTv: true);
  });
  final tv = OnScreens([Screens.tv]);
  setUp(() => RecentSearches.items.value = const []);

  Future<void> openSearch(WidgetTester t) async {
    await Bed.pumpShell(t);
    await Bed.dpadMode(t);
    await Bed.settle(t, rounds: 4);
    await Bed.focus(t, find.byKey(const ValueKey('slim:search')));
    await Bed.ok(t);
  }

  Future<void> type(WidgetTester t, String words) async {
    await t.enterText(find.byKey(const ValueKey('search:field')), words);
    for (var i = 0; i < 20; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 100));
    }
    await Bed.settle(t, rounds: 2);
  }

  testWidgets('the magnifier opens Search over the page: the bar has focus, recent searches rise from it', (t) async {
    RecentSearches.items.value = const ['comedy', 'night shift'];
    await openSearch(t);
    expect(find.byType(SearchTv), findsOneWidget);
    expect(find.byType(SearchGlassTv), findsOneWidget);
    expect(Bed.focused(), contains('SearchTv'));
    expect(find.text('Recent searches'), findsOneWidget);
    expect(find.text('comedy'), findsOneWidget);
    expect(find.text('Recent'), findsNWidgets(2));
    await Bed.up(t);
    expect(Bed.focused(), contains("'comedy'"), reason: 'the newest is closest to the bar');
    await Bed.ok(t);
    expect(t.widget<TextField>(find.byKey(const ValueKey('search:field'))).controller!.text, 'comedy', reason: 'OK on a recent search searches it again');
    expect(Bed.focused(), contains('_Bar'), reason: 'back on the bar');
  }, variant: tv);

  testWidgets('typing lists the matches (best closest to the bar) with a Top match preview; Up walks the list, the preview follows; OK opens the details page', (t) async {
    await openSearch(t);
    await type(t, 'the');
    expect(find.text('Top match'), findsOneWidget);
    expect(find.text('Film'), findsWidgets);
    await Bed.up(t);
    expect(find.text('Selected'), findsOneWidget, reason: 'in the list the preview follows the focused title');
    await Bed.up(t);
    await Bed.down(t, times: 2);
    expect(Bed.focused(), contains('_Bar'), reason: 'Down from the closest row goes back to the bar');
    await Bed.up(t);
    final picked = Bed.focused();
    await Bed.ok(t);
    await Bed.settle(t, rounds: 4);
    expect(find.byType(SearchTv), findsNothing, reason: 'Search closes as the title opens');
    expect(find.byType(DetailsPage), findsOneWidget);
    expect(picked, isNot(contains('_Bar')));
  }, variant: tv);

  testWidgets('Back closes Search onto the magnifier, mid-typing too', (t) async {
    await openSearch(t);
    await type(t, 'xqzt');
    await Bed.back(t);
    expect(find.byType(SearchTv), findsNothing);
    expect(Bed.focused(), contains("'Search'"));
  }, variant: tv);

  test('the ranking: the words themselves, then a start, then anywhere; shows first in the TV Shows space', () {
    final a = _film(0), b = _film(7), c = _show(17); // The Long Night, The Cartographer, The Orchard
    expect(rankSearch('the long night', [b, a], [c]).first, a);
    expect(rankSearch('cart', [a, b], [c]).first, b);
    final tie = rankSearch('the', [a], [c], showsFirst: true);
    expect(tie.first.isTv, isTrue);
  });

  test("an actor's name finds their best-known titles: first when no title starts with the words, else after the titles", () {
    final a = _film(0), b = _film(7), c = _show(17); // The Long Night, The Cartographer, The Orchard
    expect(mergeActor('zendaya', const [], [b, c]), [b, c], reason: 'no title by that name: the actor\'s');
    expect(mergeActor('zendaya', [a], [b, c]), [b, c, a], reason: 'a title only has the words somewhere: the actor leads');
    expect(mergeActor('the long', [a], [b, a]), [a, b], reason: 'a title starts with the words: titles first, each once');
  });
}
