// T4: the locked TV Shows screen (design canvas "Locked designs" > TV Shows screen): the
// Movies screen in shows mode, walked with the remote. What Play picks for a show, the
// Continue watching lines ("S2 · E5 · 30 min left", "New: S1 · E4"), and a Finished row that
// holds only shows watched up to their newest episode.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/data/catalog/tmdb.dart';
import 'package:vyse_tv/data/playback/watch_progress.dart';
import 'package:vyse_tv/screens/home/movies_screen_tv.dart';
import 'package:vyse_tv/screens/home/up_next.dart';
import 'package:vyse_tv/screens/player/player_page.dart';
import 'package:vyse_tv/widgets/locked_kit.dart';

import 'harness.dart';

/// A made-up show: three seasons of eight episodes (show 7 is the one with six of ten).
Media _show(int i) => Media.fromJson(fakeTitle(i, tv: true), tv: true);

const _hour = Duration(minutes: 50);

/// Show 1 part-way into S2 E5, show 3 done with S1 E3 (E4 is out), show 9 done with its
/// last episode (S3 E8): the next episodes asked for, as the screen does.
Future<void> _watch(WidgetTester t) async {
  WatchProgress.record(_show(1), season: 2, episode: 5, position: _hour * .4, duration: _hour);
  WatchProgress.record(_show(3), season: 1, episode: 3, position: _hour, duration: _hour);
  WatchProgress.record(_show(9), season: 3, episode: 8, position: _hour, duration: _hour);
  addTearDown(() {
    for (final i in [1, 3, 9]) {
      WatchProgress.remove(_show(i));
    }
    UpNext.debugReset();
  });
  UpNext.lookUp(WatchProgress.entries.value);
  await _answers(t);
}

/// Lets the episode questions come back (the fake catalogue answers on real time).
Future<void> _answers(WidgetTester t) async {
  for (var i = 0; i < 60; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await t.pump();
  }
}

Future<void> _openShows(WidgetTester t) async {
  await Bed.pumpShell(t);
  // (the way a remote gets there until the Hub exists: face, Everything else, then the
  // TV Shows tile, its OK pressed)
  await t.tap(find.byKey(const ValueKey('slim:profile')));
  await Bed.settle(t);
  await t.tap(find.byKey(const ValueKey('account:more')));
  await Bed.settle(t);
  await Bed.dpadMode(t);
  await Bed.focus(t, find.byKey(const ValueKey('slim-more:tv')));
  await Bed.ok(t);
  await _answers(t);
  await Bed.settle(t, rounds: 4);
}

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await TvDetectionService.getInstance(forceTv: true);
  });
  final tv = OnScreens([Screens.tv]);

  test('Play on a show picks the next unwatched episode: E1 if never started, the one on the go, else the one after', () async {
    expect(UpNext.playNext(_show(21))?.code, 'S01E01', reason: 'never started');
    WatchProgress.record(_show(1), season: 2, episode: 5, position: _hour * .4, duration: _hour);
    addTearDown(() => WatchProgress.remove(_show(1)));
    expect(UpNext.playNext(_show(1))?.code, 'S02E05', reason: 'part-way through an episode: that one');
  });

  testWidgets('TV Shows is the Movies screen in shows mode: SHOWS, the shows Top 10, and only shows in Continue watching', (t) async {
    WatchProgress.record(Media.fromJson(fakeTitle(40, tv: false), tv: false), position: const Duration(minutes: 30), duration: const Duration(minutes: 100));
    addTearDown(() => WatchProgress.markFilm(Media.fromJson(fakeTitle(40, tv: false), tv: false), watched: false));
    await _watch(t);
    await _openShows(t);
    final screen = find.byWidgetPredicate((w) => w is MoviesScreenTv && w.shows);
    expect(screen, findsOneWidget);
    expect(find.descendant(of: screen, matching: find.text('SHOWS')), findsWidgets);
    expect(find.text('Top 10 shows worldwide today'), findsOneWidget);
    expect(find.text('S2 · E5 · 30 min left'), findsOneWidget, reason: 'the episode on the go and its time left');
    expect(find.text('New: S1 · E4'), findsOneWidget, reason: 'done with S1 E3, so the next one is offered');
    expect(find.text('1 h 10 left'), findsNothing, reason: 'films stay in the Movies screen');
    expect(Bed.focused(), contains('LockedDimCard'), reason: 'the screen starts on a card');
  }, variant: tv);

  testWidgets('OK on a "New" card plays that next episode', (t) async {
    await _watch(t);
    await _openShows(t);
    for (var i = 0; i < 3 && !Bed.focused().contains(_show(3).title); i++) {
      await Bed.right(t);
    }
    expect(Bed.focused(), contains(_show(3).title));
    await Bed.ok(t);
    final player = t.widget<PlayerPage>(find.byType(PlayerPage));
    expect(player.episode?.code, 'S01E04');
    await Bed.closePlayer(t);
    t.takeException();
  }, variant: tv);

  testWidgets('Finished watching holds a show only once its newest episode is watched, with the check mark', (t) async {
    await _watch(t);
    await _openShows(t);
    expect(UpNext.finishedShow(WatchProgress.find(_show(9))), isTrue);
    expect(UpNext.finishedShow(WatchProgress.find(_show(3))), isFalse, reason: 'S1 E4 is out and not watched');
    expect(find.text('Finished watching'), findsOneWidget);
    expect(UpNext.playNext(_show(9)), isNull, reason: 'nothing left to watch');
    final marks = find.byType(TitleMarks);
    expect(find.descendant(of: marks, matching: find.byIcon(Icons.check_rounded)), findsOneWidget, reason: 'only the finished show has the check');
  }, variant: tv);
}
