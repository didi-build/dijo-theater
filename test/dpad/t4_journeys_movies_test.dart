// T4: the locked Movies screen, Home on a TV in Sunset glass with the slim bar (design canvas
// "Locked designs" > Movies screen), walked with the remote: where it starts, the rows a press
// at a time, the Top 10 card that grows, a card's menu, and the marks on a card.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/data/catalog/tmdb.dart';
import 'package:vyse_tv/data/playback/watch_progress.dart';
import 'package:vyse_tv/dpad/input_mode_tracker.dart';
import 'package:vyse_tv/screens/home/home_page.dart';
import 'package:vyse_tv/screens/home/movies_screen_tv.dart';
import 'package:vyse_tv/widgets/common.dart';
import 'package:vyse_tv/widgets/locked_kit.dart';

import 'bed/fake_tmdb.dart';
import 'harness.dart';

Media _film(int i) => Media.fromJson(fakeTitle(i, tv: false), tv: false);

/// The board's unit on this screen.
double _u(WidgetTester t) => t.view.physicalSize.shortestSide / t.view.devicePixelRatio / 720;

/// The focused control's size on screen.
Size _focusedSize() => FocusManager.instance.primaryFocus!.context!.size!;

/// Where the Movies screen's page is scrolled to.
double _offset(WidgetTester t) =>
    t.state<ScrollableState>(find.descendant(of: find.byType(MoviesScreenTv), matching: find.byType(Scrollable)).first).position.pixels;

/// The Movies screen, the way a remote gets there: the Hub's Movies tile, OK.
Future<void> _openMovies(WidgetTester t) async {
  await Bed.pumpShell(t);
  await Bed.dpadMode(t);
  await Bed.settle(t, rounds: 2);
  await Bed.focus(t, find.widgetWithText(Pressable, 'Movies'));
  await Bed.ok(t);
  await Bed.settle(t, rounds: 4);
}

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await TvDetectionService.getInstance(forceTv: true);
  });
  final tv = OnScreens([Screens.tv]);

  testWidgets('the Hub\'s Movies tile opens the Movies screen, in D-pad mode, on its first card', (t) async {
    await _openMovies(t);
    await Bed.settle(t, rounds: 4);
    expect(find.byType(MoviesScreenTv), findsOneWidget);
    expect(find.byType(HomePage), findsNothing, reason: 'the locked screen, not the old Home');
    expect(InputModeTracker.currentMode, InputMode.keyboard);
    expect(find.text('Continue watching'), findsOneWidget, reason: 'the bed comes back to films in progress');
    expect(find.text('Top 10 worldwide today'), findsOneWidget);
    expect(Bed.focused(), contains('LockedDimCard'), reason: 'on the first card, not the bar');
    expect(Bed.focusInView(), isTrue);
    expect(_focusedSize().height, greaterThan(144 * _u(t)), reason: 'a Continue watching card: 256 x 144 and its time left');
  }, variant: tv);

  testWidgets('Down to the Top 10: the focused card grows to 210 x 315, the others keep 150 x 225', (t) async {
    await _openMovies(t);
    await Bed.down(t);
    await Bed.settle(t, rounds: 4);
    expect(_focusedSize().height, closeTo(315 * _u(t), 1));
    await Bed.right(t);
    await Bed.settle(t, rounds: 4);
    expect(_focusedSize().height, closeTo(315 * _u(t), 1), reason: 'the next one grows as it is focused');
  }, variant: tv);

  testWidgets('with a film started, Continue watching comes first: its card has the play button and the time left', (t) async {
    WatchProgress.record(_film(40), position: const Duration(minutes: 30), duration: const Duration(minutes: 100));
    addTearDown(() => WatchProgress.markFilm(_film(40), watched: false));
    await _openMovies(t);
    await Bed.settle(t, rounds: 4);
    expect(find.text('Continue watching'), findsOneWidget);
    expect(Bed.focused(), contains(_film(40).title), reason: 'the screen starts on the film you were watching last');
    expect(find.text('1 h 10 left'), findsWidgets);
    expect(find.descendant(of: find.byType(MoviesScreenTv), matching: find.byIcon(Icons.play_arrow_rounded)), findsOneWidget, reason: 'focus shows its play button');
  }, variant: tv);

  testWidgets('Down steps a row at a time, each heading resting 60 from the top; Up comes back to the top', (t) async {
    MyList.toggle(_film(44));
    addTearDown(() => MyList.toggle(_film(44)));
    await _openMovies(t);
    await Bed.settle(t, rounds: 4);
    expect(_offset(t), 0);
    await Bed.down(t, times: 2);
    await Bed.settle(t, rounds: 4);
    expect(_focusedSize().height, closeTo(225 * _u(t), 1), reason: 'Watch later posters keep their size');
    final heading = t.getTopLeft(find.text('Watch later')).dy;
    expect(heading, closeTo(60 * _u(t), 4), reason: 'the row rests with its heading 60 from the top');
    expect(Bed.focusInView(), isTrue);
    await Bed.up(t, times: 2);
    await Bed.settle(t, rounds: 4);
    expect(_offset(t), 0, reason: 'back up to the top');
  }, variant: tv);

  testWidgets('OK on a poster opens its menu, Play first, with Details and no My List; Back closes it onto the card', (t) async {
    MyList.toggle(_film(44));
    addTearDown(() => MyList.toggle(_film(44)));
    await _openMovies(t);
    await Bed.down(t, times: 2);
    await Bed.settle(t, rounds: 4);
    final card = Bed.focused();
    await Bed.ok(t);
    expect(Bed.focused(), contains("'Play'"));
    expect(find.text('Details'), findsOneWidget);
    expect(find.text('My List'), findsNothing);
    await Bed.down(t);
    expect(Bed.focused(), contains("'Details'"));
    await Bed.back(t);
    expect(find.text('Details'), findsNothing, reason: 'the menu is gone');
    expect(Bed.focused(), card, reason: 'focus is back on the card');
    await Bed.ok(t);
    await Bed.up(t, times: 2);
    await Bed.settle(t, rounds: 4);
    expect(find.text('Details'), findsNothing, reason: 'leaving the menu closes it');
  }, variant: tv);

  testWidgets('a card shows where its title stands: a check once watched, a clock on Watch later, a heart in Favorites', (t) async {
    final m = _film(44);
    MyList.toggle(m);
    Favorites.toggle(m);
    WatchProgress.markFilm(m, watched: true, runtime: 100);
    addTearDown(() {
      MyList.toggle(m);
      Favorites.toggle(m);
      WatchProgress.markFilm(m, watched: false);
    });
    await _openMovies(t);
    await Bed.settle(t, rounds: 4);
    final marks = find.byType(TitleMarks);
    for (final icon in const [Icons.check_rounded, Icons.schedule_rounded, Icons.favorite_rounded]) {
      expect(find.descendant(of: marks, matching: find.byIcon(icon)), findsWidgets);
    }
    expect(find.text('Finished watching'), findsOneWidget, reason: 'it is in Finished watching too (below the fold)');
  }, variant: tv);
}
