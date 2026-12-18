// T4: the locked Hub (design canvas "Locked designs" > Hub, bento K2), the lobby a TV in Sunset
// glass opens on: Continue watching for films and shows together (the latest big, the rest
// small under it), the space tiles on the right (Movies, TV Shows; Live TV, Manga and Music
// Coming soon), and a first-time panel.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/data/catalog/tmdb.dart';
import 'package:vyse_tv/data/playback/watch_progress.dart';
import 'package:vyse_tv/screens/home/movies_screen_tv.dart';
import 'package:vyse_tv/screens/player/player_page.dart';
import 'package:vyse_tv/widgets/common.dart';

import 'harness.dart';

Media _film(int i) => Media.fromJson(fakeTitle(i, tv: false), tv: false);
Media _show(int i) => Media.fromJson(fakeTitle(i, tv: true), tv: true);

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await TvDetectionService.getInstance(forceTv: true);
  });
  final tv = OnScreens([Screens.tv]);

  /// What the bed has saved, put back after a test that clears it.
  late List<WatchEntry> saved;
  setUp(() => saved = WatchProgress.entries.value);
  tearDown(() {
    WatchProgress.clear();
    WatchProgress.merge(saved);
  });

  testWidgets('a TV opens on the Hub: the latest big with its play button, films and episodes together', (t) async {
    WatchProgress.record(_film(40), position: const Duration(minutes: 30), duration: const Duration(minutes: 100));
    WatchProgress.record(_show(1), season: 2, episode: 5, position: const Duration(minutes: 20), duration: const Duration(minutes: 50));
    await Bed.pumpShell(t);
    await Bed.dpadMode(t);
    await Bed.settle(t, rounds: 4);
    expect(find.byType(HubTv), findsOneWidget);
    expect(find.byType(MoviesScreenTv), findsNothing);
    expect(find.text('Continue watching'), findsOneWidget);
    expect(find.textContaining('S2 · E5'), findsOneWidget, reason: 'the show, newest, on the big card');
    expect(find.text('Show'), findsWidgets);
    expect(find.text('Film'), findsWidgets);
    expect(Bed.focused(), contains("'Show'"), reason: 'focus starts on the big card');
    final cards = find.byWidgetPredicate((w) => w.runtimeType.toString() == '_HubCard');
    expect(find.descendant(of: cards, matching: find.byIcon(Icons.play_arrow_rounded)), findsOneWidget, reason: 'only the focused card shows Play');
    await Bed.ok(t);
    expect(t.widget<PlayerPage>(find.byType(PlayerPage)).episode?.code, 'S02E05', reason: 'OK plays it straight away');
    await Bed.closePlayer(t);
    t.takeException();
  }, variant: tv);

  testWidgets('Right goes to the space tiles; OK on Movies opens the Movies screen, on TV Shows the shows one', (t) async {
    WatchProgress.record(_film(40), position: const Duration(minutes: 30), duration: const Duration(minutes: 100));
    await Bed.pumpShell(t);
    await Bed.dpadMode(t);
    await Bed.settle(t, rounds: 4);
    await Bed.right(t);
    expect(Bed.focused(), contains("'Movies'"));
    await Bed.right(t);
    expect(Bed.focused(), contains("'TV Shows'"));
    await Bed.down(t);
    expect(Bed.focused(), contains("'TV Shows'"), reason: 'Live TV, Manga and Music are Coming soon, not reached');
    await Bed.ok(t);
    await Bed.settle(t, rounds: 4);
    expect(find.byWidgetPredicate((w) => w is MoviesScreenTv && w.shows), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('slim:home')));
    await Bed.settle(t, rounds: 4);
    expect(find.byType(HubTv), findsOneWidget, reason: 'the bar\'s Hub comes back to it');
    await Bed.dpadMode(t);
    await Bed.focus(t, find.widgetWithText(Pressable, 'Movies'));
    await Bed.ok(t);
    await Bed.settle(t, rounds: 4);
    expect(find.byWidgetPredicate((w) => w is MoviesScreenTv && !w.shows), findsOneWidget);
  }, variant: tv);

  testWidgets('nothing started: "Nothing to continue yet", and focus starts on Movies', (t) async {
    WatchProgress.clear();
    await Bed.pumpShell(t);
    await Bed.dpadMode(t);
    await Bed.settle(t, rounds: 4);
    expect(find.text('Nothing to continue yet'), findsOneWidget);
    expect(find.text('Continue watching'), findsNothing);
    expect(Bed.focused(), contains("'Movies'"));
    for (final name in ['Live TV', 'Manga', 'Music']) {
      expect(find.text(name), findsOneWidget, reason: '$name shows as Coming soon');
    }
    expect(find.text('Coming soon'), findsNWidgets(3));
  }, variant: tv);
}
