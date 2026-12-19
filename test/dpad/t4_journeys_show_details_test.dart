// T4: the locked TV show details page (design canvas "Locked designs" > TV show details, board
// H1), walked with the remote: it opens on Resume (the next episode), Right goes into the
// episode list onto that episode, Left and Right there change season, OK opens an episode's
// menu (Play, Mark watched, Mark watched up to it), Back closes it onto its line. With films or
// specials (design board "Watch order states"): it opens on the Watch order tab, Play follows
// the watch order, OK on a block opens its season, Films and Specials have their own tabs.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/catalog/tmdb.dart';
import 'package:vyse_tv/data/playback/watch_progress.dart';
import 'package:vyse_tv/screens/details/details_page.dart';
import 'package:vyse_tv/screens/details/watch_order.dart';
import 'package:vyse_tv/screens/player/player_episodes.dart' show EpisodeInfo;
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
    expect(Bed.focused(), contains("_StateLine 'E5'"));
    await Bed.right(t);
    expect(Bed.focused(), contains("_StateLine 'E1'"), reason: 'Right in the list: Season 3, its first episode');
    await Bed.left(t, times: 2);
    expect(Bed.focused(), contains("_StateLine 'E1'"), reason: 'back to Season 1');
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
    expect(Bed.focused(), contains("_StateLine 'E7'"), reason: 'Back: onto its line');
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

  /// Show 3 with a film after its first season and a special in its second (stand-ins: the
  /// test catalogue has none).
  ShowExtras extrasFor(Media show) {
    final x = ShowExtras(
      films: [ShowExtra.film(const Media(id: 1005, title: 'Ash Road', isTv: false), date: DateTime(2020, 6, 1), runtime: 112)],
      specials: [ShowExtra.special(EpisodeInfo(0, 1, 'Recap: Year One', '', null, 23, DateTime(2021, 3, 10)))],
    );
    ShowExtras.debugAnswers[show.key] = x;
    addTearDown(() => ShowExtras.debugAnswers.remove(show.key));
    return x;
  }

  testWidgets('with films or specials: opens on Watch order, Play follows it ("Play Ash Road" after Season 1)', (t) async {
    final show = _show(3);
    extrasFor(show);
    WatchProgress.markEpisodes(show, [for (var e = 1; e <= 8; e++) (season: 1, number: e, name: null, runtime: 50)], watched: true);
    addTearDown(() => WatchProgress.remove(show));
    await _open(t, show);
    expect(Bed.focused(), contains('Play Ash Road'));
    expect(find.text('Watch order'), findsOneWidget);
    expect(find.text('Films'), findsOneWidget);
    expect(find.text('Specials'), findsNothing, reason: 'six tabs: the sixth is past the window of five');
    expect(find.text('Season 2 · E1–E3'), findsOneWidget, reason: 'the special (Mar 10) splits Season 2 after E3');
    expect(find.text('Recap'), findsOneWidget, reason: 'its badge');
    await Bed.right(t, times: 2);
    expect(Bed.focused(), contains("_StateLine 'Ash Road'"), reason: 'into the list: onto the next thing to watch');
    await Bed.ok(t);
    expect(Bed.focused(), contains("'Play'"));
    expect(find.text('Mark watched'), findsOneWidget);
    await Bed.back(t);
    await Bed.down(t);
    expect(Bed.focused(), contains("'Season 2 · E1–E3'"));
    await Bed.ok(t);
    expect(Bed.focused(), contains("_StateLine 'E1'"), reason: 'OK on a block: its season, on its next episode');
  }, variant: tv);

  testWidgets('Films tab: Play / Open film page; Specials tab rows carry their badge', (t) async {
    final show = _show(3);
    extrasFor(show);
    addTearDown(() => WatchProgress.remove(show));
    await _open(t, show);
    await Bed.right(t, times: 2);
    for (var i = 0; i < 4; i++) {
      await Bed.right(t);
    }
    expect(Bed.focused(), contains("_StateLine 'F1'"));
    await Bed.ok(t);
    expect(find.text('Open film page'), findsOneWidget);
    await Bed.back(t);
    await Bed.right(t);
    expect(Bed.focused(), contains("_StateLine 'SP1'"));
    expect(find.text('Recap'), findsOneWidget);
  }, variant: tv);

  test('next in watch order follows Autoplay next', () {
    final s1 = [for (var e = 1; e <= 2; e++) EpisodeInfo(1, e, 'E$e', '', null, 30, DateTime(2020, 1, e))];
    final film = ShowExtra.film(const Media(id: 1005, title: 'Ash Road', isTv: false), date: DateTime(2020, 1, 1, 12));
    final units = unitsOf(watchOrder({1: s1}, [film]));
    expect(afterInOrder(units, season: 1, number: 1)?.film?.title, 'Ash Road');
    expect(afterInOrder(units, film: film.film)?.episode?.number, 2);
    AppSettings.nextInWatchOrder.value = false;
    addTearDown(() => AppSettings.nextInWatchOrder.value = true);
    expect(afterInOrder(units, season: 1, number: 1), isNull, reason: 'Next episode: the old way');
  });
}
