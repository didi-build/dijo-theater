// T4: the locked TV show details page (design canvas "Locked designs" > TV show details, board
// H1), walked with the remote: it opens on Resume (the next episode), Right goes into the
// episode list onto that episode, Left and Right there change season, OK opens an episode's
// menu (Play, Mark watched, Mark watched up to it), Back closes it onto its line.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/data/catalog/tmdb.dart';
import 'package:vyse_tv/data/playback/watch_progress.dart';
import 'package:vyse_tv/screens/details/details_page.dart';
import 'package:vyse_tv/screens/player/player_page.dart';

import 'harness.dart';

Media _show(int i) => Media.fromJson(fakeTitle(i, tv: true), tv: true);

const _hour = Duration(minutes: 50);

/// Lets the seasons' episodes come back (the fake catalogue answers on real time).
Future<void> _answers(WidgetTester t) async {
  for (var i = 0; i < 40; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await t.pump();
  }
}

Future<void> _open(WidgetTester t, Media show) async {
  await Bed.pumpShell(t);
  await Bed.dpadMode(t);
  await Bed.push(t, DetailsPage(media: show));
  await _answers(t);
  await Bed.settle(t, rounds: 4);
}

/// Show 1 watched through S2 E4 and part-way into S2 E5.
void _watchedTo(WidgetTester t, Media show) {
  WatchProgress.markEpisodes(show, [
    for (var s = 1; s <= 2; s++)
      for (var e = 1; e <= (s == 1 ? 8 : 4); e++) (season: s, number: e, name: null, runtime: 50),
  ], watched: true);
  WatchProgress.record(show, season: 2, episode: 5, position: _hour * .6, duration: _hour);
  addTearDown(() => WatchProgress.remove(show));
}

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await TvDetectionService.getInstance(forceTv: true);
  });
  final tv = OnScreens([Screens.tv]);

  testWidgets('a show not started opens on "Play S1 · E1", with Season 1 open and no Episodes heading', (t) async {
    await _open(t, _show(3));
    expect(Bed.focused(), contains('Play S1 · E1'));
    expect(find.text('Season 1'), findsOneWidget);
    expect(find.text('Episodes'), findsNothing);
    expect(find.textContaining('Chapter 1:'), findsOneWidget);
    await Bed.ok(t);
    expect(t.widget<PlayerPage>(find.byType(PlayerPage)).episode?.code, 'S01E01');
    await Bed.closePlayer(t);
    t.takeException();
  }, variant: tv);

  testWidgets('part-way into S2 E5: Resume S2 · E5 with its time left; Right, Right lands on E5 in Season 2', (t) async {
    final show = _show(1);
    _watchedTo(t, show);
    await _open(t, show);
    expect(Bed.focused(), contains('Resume S2 · E5'));
    expect(find.textContaining('E5 · Chapter 5'), findsOneWidget, reason: 'the progress line under the story');
    await Bed.right(t);
    await Bed.right(t);
    expect(Bed.focused(), contains("_EpisodeLine '5'"));
    await Bed.right(t);
    expect(Bed.focused(), contains("_EpisodeLine '1'"), reason: 'Right in the list: Season 3, its first episode');
    await Bed.left(t, times: 2);
    expect(Bed.focused(), contains("_EpisodeLine '1'"), reason: 'back to Season 1');
    await Bed.left(t);
    expect(Bed.focused(), contains('Resume S2 · E5'), reason: 'Left from the first season: back to the card');
  }, variant: tv);

  testWidgets("OK on an episode opens its menu: Play first; Mark watched up to it ticks the ones before; Back closes it", (t) async {
    final show = _show(1);
    _watchedTo(t, show);
    await _open(t, show);
    await Bed.right(t, times: 2);
    await Bed.down(t, times: 2); // E7
    await Bed.ok(t);
    expect(Bed.focused(), contains('Play E7'));
    expect(find.text('Mark watched'), findsOneWidget);
    await Bed.back(t);
    expect(find.text('Play E7'), findsNothing);
    expect(Bed.focused(), contains("_EpisodeLine '7'"), reason: 'Back: onto its line');
    await Bed.ok(t);
    await Bed.right(t, times: 2);
    expect(Bed.focused(), contains('Mark watched up to E7'));
    await Bed.ok(t);
    for (final e in [5, 6, 7]) {
      expect(WatchProgress.isSeen(show, season: 2, episode: e), isTrue, reason: 'S2 E$e');
    }
    expect(WatchProgress.isSeen(show, season: 2, episode: 8), isFalse);
    expect(find.text('Play S2 · E8'), findsOneWidget, reason: 'Play moves on to the next unwatched one');
  }, variant: tv);

  testWidgets('the Watched chip marks every episode out; Favorite and Watch later keep the whole show', (t) async {
    final show = _show(5);
    addTearDown(() {
      WatchProgress.remove(show);
      if (Favorites.saved.value.contains(show.key)) Favorites.toggle(show);
      if (MyList.saved.value.contains(show.key)) MyList.toggle(show);
    });
    await _open(t, show);
    await Bed.down(t);
    expect(Bed.focused(), contains('_Chip'));
    for (var i = 0; i < 3 && !Bed.focused().contains("'Favorite'"); i++) {
      await Bed.left(t);
    }
    await Bed.ok(t);
    expect(Favorites.saved.value, contains(show.key));
    await Bed.right(t);
    await Bed.ok(t);
    expect(MyList.saved.value, contains(show.key));
    await Bed.right(t);
    await Bed.ok(t);
    expect(WatchProgress.isSeen(show, season: 3, episode: 8), isTrue);
    expect(WatchProgress.isSeen(show, season: 1, episode: 1), isTrue);
  }, variant: tv);
}
