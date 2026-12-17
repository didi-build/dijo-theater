// Who's watching? as locked on the design canvas (TV, Sunset glass; Didi 2026-12-16/17): the
// profiles' doodle faces, Guest and Add profile in a row; the profile in use is focused as it
// opens and its face plays; Add profile makes one right in the row (a face, a name, Save) and
// it lands before Guest, focused; with one profile it asks once whether to skip the screen;
// Guest starts fresh each visit but keeps its Continue watching; the slim bar wears your face.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/profiles/profiles.dart';
import 'package:vyse_tv/screens/profiles/profiles_page.dart';
import 'package:vyse_tv/screens/shell/shell.dart';
import 'package:vyse_tv/widgets/common.dart';
import 'package:vyse_tv/widgets/doodle_face.dart';

import 'harness.dart';

/// Real time for what really waits (files, saved settings), a frame after each turn.
Future<void> _until(WidgetTester t, bool Function() done, {int turns = 40}) async {
  for (var i = 0; i < turns && !done(); i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await Bed.settle(t, rounds: 1);
  }
}

Future<void> _openAtStart(WidgetTester t) async {
  await Bed.dpadMode(t);
  await t.pumpWidget(Bed.app(WhoIsWatchingPage(atStart: true, then: () => const AppShell())));
  await Bed.settle(t, rounds: 4);
}

/// The doodle face drawn last: the profile being made (it is painted over the row).
DoodleFace _lastFace(WidgetTester t) => t.widgetList<DoodleFace>(find.byType(DoodleFace)).last;

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await TvDetectionService.getInstance(forceTv: true);
  });
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('vyse_picker');
    Profiles.debugDir = dir;
    Profiles.list.value = const [];
    Profiles.active.value = null;
    Profiles.ask.value = true;
    Profiles.skipOffered.value = false;
    AppSettings.displayName.set('Ayman');
  });
  tearDown(() async {
    Profiles.debugDir = null;
    Profiles.list.value = const [];
    Profiles.active.value = null;
    Profiles.ask.value = true;
    Profiles.skipOffered.value = false;
    AppSettings.displayName.set('Guest');
    await dir.delete(recursive: true);
  });

  testWidgets('it opens as the app does on the profile in use, its face playing; one profile: asked once to skip it', (t) async {
    expect(lockedPickerLook, isTrue);
    expect(askAtStart, isTrue, reason: 'in the locked look Who\'s watching? always shows (Didi), even with one profile');
    await _openAtStart(t);
    expect(find.text('Who\u2019s watching?'), findsOneWidget);
    for (final name in ['Ayman', 'Guest', 'Add profile']) {
      expect(find.text(name), findsOneWidget);
    }
    expect(Bed.focused(), contains("'Ayman'"), reason: 'the profile in use is focused');
    expect(t.widget<DoodleFace>(find.byType(DoodleFace).first).play, isTrue, reason: 'its face plays as the screen opens');
    expect(find.text('Only one profile here. Skip this screen next time?'), findsOneWidget);
    await Bed.down(t);
    expect(Bed.focused(), contains("'Yes, skip it'"));
    await Bed.ok(t);
    await _until(t, () => Profiles.skipOffered.value);
    expect(Profiles.ask.value, isFalse);
    expect(askAtStart, isFalse, reason: 'skipped next time');
    expect(find.text('Only one profile here. Skip this screen next time?'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('Add profile makes one in the row: a face (shuffle for another), a name, Save; it lands before Guest, focused', (t) async {
    Profiles.skipOffered.value = true;
    await _openAtStart(t);
    expect(find.text('Only one profile here. Skip this screen next time?'), findsNothing, reason: 'asked once only');
    await Bed.right(t, times: 2);
    expect(Bed.focused(), contains("'Add profile'"));
    await Bed.ok(t);
    expect(find.byType(TextField), findsOneWidget, reason: 'the tile is now the new profile, with a name box');
    expect(find.text('Add profile'), findsNothing);
    expect(Bed.focused(), contains('_MakingTile'), reason: 'the name box is focused');
    final face = _lastFace(t).face;
    await Bed.up(t);
    expect(FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<Pressable>()?.tooltip, 'Another face');
    await Bed.ok(t);
    expect(_lastFace(t).face, isNot(face), reason: 'shuffle: another face');
    final chosen = (_lastFace(t).face, _lastFace(t).color);
    await t.enterText(find.byType(TextField), 'Mia');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await Bed.settle(t, rounds: 2);
    expect(Bed.focused(), contains("'Save'"), reason: 'done on the keyboard goes on to Save');
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await _until(t, () => Profiles.list.value.length == 2);
    await Bed.settle(t, rounds: 4);
    expect([for (final p in Profiles.list.value) p.name], ['Ayman', 'Mia'], reason: 'before it, "you" became a profile');
    final mia = Profiles.list.value.last;
    expect((mia.doodleFace, mia.doodleColor), chosen, reason: 'it keeps the face and colour it was made with');
    expect(find.byType(TextField), findsNothing);
    expect(Bed.focused(), contains("'Mia'"), reason: 'the new profile is focused');
    expect(t.getCenter(find.text('Mia')).dx, lessThan(t.getCenter(find.text('Guest')).dx), reason: 'it lands before Guest');
    expect(find.text('Add profile'), findsOneWidget, reason: 'Add profile is back');
    expect(t.takeException(), isNull);
  });

  testWidgets('Back while making a profile leaves it: nothing made, back on Add profile', (t) async {
    Profiles.skipOffered.value = true;
    await _openAtStart(t);
    await Bed.right(t, times: 2);
    await Bed.ok(t);
    expect(find.byType(TextField), findsOneWidget);
    await Bed.back(t);
    expect(find.byType(TextField), findsNothing);
    expect(Profiles.list.value, isEmpty);
    expect(Bed.focused(), contains("'Add profile'"));
    expect(find.byType(WhoIsWatchingPage), findsOneWidget, reason: 'Back left the new profile, not the screen');
  });

  testWidgets('Guest: a visitor starts fresh each time but keeps Continue watching; the slim bar wears your face', (t) async {
    Profiles.skipOffered.value = true;
    await _openAtStart(t);
    await Bed.right(t);
    expect(Bed.focused(), contains("'Guest'"));
    await Bed.ok(t);
    await _until(t, () => Profiles.isGuest && find.byType(AppShell).evaluate().isNotEmpty);
    expect(Profiles.isGuest, isTrue);
    expect([for (final p in Profiles.list.value) p.name], ['Ayman'], reason: 'what was here became "you" first; Guest is no profile of the list');
    expect(find.byType(ActiveProfileFace), findsWidgets, reason: "the slim bar's face");
    // what the visitor leaves: a film in progress, and a favourite
    final prefs = await SharedPreferences.getInstance();
    await t.runAsync(() async {
      await prefs.setString('watch.progress', '[]');
      await prefs.setString('favorites.items', '["kept?"]');
      await Profiles.swapTo(Profiles.list.value.first.id);
      expect(prefs.getString('favorites.items'), isNull, reason: "Ayman's own data is back");
      await Profiles.swapTo(Profiles.guestId);
    });
    expect(prefs.getString('watch.progress'), '[]', reason: 'Continue watching stays for the next visit (Didi)');
    expect(prefs.getString('favorites.items'), isNull, reason: 'everything else starts fresh');
  });
}
