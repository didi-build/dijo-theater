// Account as locked on the design canvas (TV, Sunset glass; Didi 2026-12-17/18): the slim bar's
// face opens it on the menu's first item, its page beside it; Up and Down swap the page in
// place, Right goes into it and Back comes out (from Network or Player engine, back to
// Playback's row that opened it), then leaves. Its pages change the real settings; a reset
// takes three presses; Copy my settings writes another profile's settings; "Everything else"
// still reaches every other section until the Hub exists.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/data/net.dart';
import 'package:vyse_tv/data/profiles/profiles.dart';
import 'package:vyse_tv/data/subtitles/subtitles.dart' as sub;
import 'package:vyse_tv/dpad/focusable_wrapper.dart';
import 'package:vyse_tv/screens/profile/account/account_tv.dart';
import 'package:vyse_tv/widgets/dev_panel.dart';

import 'harness.dart';

/// Real time for what really waits (files), a frame after each turn.
Future<void> _until(WidgetTester t, bool Function() done, {int turns = 40}) async {
  for (var i = 0; i < turns && !done(); i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await Bed.settle(t, rounds: 1);
  }
}

/// The shell, then the slim bar's face, pressed.
Future<void> _openAccount(WidgetTester t) async {
  await Bed.pumpShell(t);
  await Bed.dpadMode(t);
  await Bed.focus(t, find.byKey(const ValueKey('slim:profile')));
  await Bed.ok(t);
  expect(find.byType(AccountTv), findsOneWidget);
}

/// Down until [label] (a control's tooltip or text) has focus.
Future<void> _downTo(WidgetTester t, String label, {int most = 14}) async {
  for (var i = 0; i < most && !Bed.focused().contains("'$label'"); i++) {
    await Bed.down(t);
  }
  expect(Bed.focused(), contains("'$label'"));
}

/// The control [text] is on.
Finder _control(Finder text) => find.ancestor(of: text, matching: find.byType(FocusableWrapper)).first;

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await TvDetectionService.getInstance(forceTv: true);
  });
  late Directory dir;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('vyse_account');
    Profiles.debugDir = dir;
    Profiles.list.value = const [];
    Profiles.active.value = null;
  });
  tearDown(() async {
    Profiles.debugDir = null;
    Profiles.list.value = const [];
    Profiles.active.value = null;
    for (final s in [AppSettings.preferredQuality, AppSettings.skipButtonsOff, AppSettings.autoSkip, AppSettings.autoNext, AppSettings.dns, AppSettings.dnsService, AppSettings.subtitleMode, AppSettings.autoSubtitles, AppSettings.seekSeconds, AppSettings.devMode]) {
      s.value = s.fallback;
    }
    await dir.delete(recursive: true);
  });

  testWidgets('the face opens it on Playback; Down swaps the page in place, Right goes in, Back comes out and then leaves', (t) async {
    expect(accountScreenLook, isTrue);
    await _openAccount(t);
    expect(Bed.focused(), contains("_MenuItem"));
    expect(Bed.focused(), contains("'Playback'"));
    expect(find.text('What matters most'), findsOneWidget, reason: 'Playback shows beside the menu');
    await Bed.down(t);
    expect(Bed.focused(), contains("'Subtitles'"));
    expect(find.text('Subtitles by default'), findsOneWidget, reason: 'the page swapped in place');
    expect(find.text('What matters most'), findsNothing);
    await Bed.right(t);
    expect(Bed.focused(), isNot(contains('_MenuItem')), reason: 'Right goes into the page');
    expect(find.text('Subtitles by default'), findsOneWidget);
    await Bed.back(t);
    expect(Bed.focused(), contains("'Subtitles'"), reason: 'Back comes out to the menu, on its item');
    expect(find.byType(AccountTv), findsOneWidget);
    await Bed.back(t);
    expect(find.byType(AccountTv), findsNothing, reason: 'from the menu, Back leaves');
  });

  testWidgets('Playback changes the real settings; Skip automatically hides with no part ticked; Network opens in its place', (t) async {
    await _openAccount(t);
    await Bed.right(t);
    expect(Bed.focused(), contains("'Picture'"));
    await Bed.right(t, times: 2);
    expect(Bed.focused(), contains("'Smooth'"));
    await Bed.ok(t);
    expect(AppSettings.preferredQuality.value, '720');
    expect(find.text('Starts fast and never stops, even if the picture is softer'), findsOneWidget);

    expect(find.text('Skip automatically'), findsOneWidget);
    AppSettings.skipButtonsOff.value = 'intro,recap,credits';
    await Bed.settle(t);
    expect(find.text('Skip automatically').hitTestable(), findsNothing, reason: 'nothing to skip (its place stays, empty)');
    AppSettings.skipButtonsOff.value = '';
    await Bed.settle(t);

    await _downTo(t, 'Player engine');
    await Bed.left(t);
    expect(Bed.focused(), contains("'Network'"));
    await Bed.ok(t);
    expect(find.text('Encrypted DNS'), findsOneWidget);
    expect(Bed.focused(), contains('_BackLink'), reason: '"‹ Playback" is its first stop');
    await Bed.down(t, times: 2);
    expect(Bed.focused(), contains("'Google'"));
    await Bed.ok(t);
    expect(AppSettings.dnsService.value, EncryptedDns.google);
    expect(AppSettings.dns.value, '', reason: 'Auto stays Auto: Google is what it falls back to');
    expect(EncryptedDns.fallbackServers.first.host, 'dns.google');
    await Bed.back(t);
    expect(Bed.focused(), contains("'Network'"), reason: 'back on the row that opened it');
    expect(find.text('What matters most'), findsOneWidget);
  });

  testWidgets('a reset takes three presses', (t) async {
    AppSettings.seekSeconds.value = 30;
    await _openAccount(t);
    await Bed.down(t, times: 4);
    expect(Bed.focused(), contains("'About'"));
    await Bed.right(t);
    // (Reset my settings: the first Reset on the page, beside Copy my settings)
    await Bed.focus(t, _control(find.text('Reset').first));
    expect(Bed.focused(), contains("'Reset'"));
    await Bed.ok(t);
    expect(find.text('Click 2 more times to reset'), findsOneWidget);
    expect(AppSettings.seekSeconds.value, 30);
    await Bed.ok(t);
    expect(find.text('Click 1 more time to reset'), findsOneWidget);
    await Bed.ok(t);
    expect(AppSettings.seekSeconds.value, AppSettings.seekSeconds.fallback);
    expect(find.textContaining('Done.'), findsOneWidget);
  });

  testWidgets('Copy my settings: pick a profile, say yes, and its Playback and Subtitles settings are yours', (t) async {
    await t.runAsync(() async {
      await Profiles.add('Sam', youName: 'Ayman', copySettings: false);
    });
    AppSettings.seekSeconds.value = 15;
    await _openAccount(t);
    await Bed.down(t, times: 4);
    await Bed.right(t);
    await Bed.focus(t, _control(find.text('Copy to…')));
    await Bed.ok(t);
    expect(find.text('Copy your settings to…'), findsOneWidget);
    expect(find.text('Guest'), findsNothing, reason: 'Guest keeps no settings: it is not offered');
    expect(Bed.focused(), contains("'Sam'"));
    await Bed.ok(t);
    expect(find.text('Replace Sam’s settings with yours?'), findsOneWidget);
    expect(Bed.focused(), contains("'Copy to Sam'"));
    await Bed.ok(t);
    await _until(t, () => find.text('Copied to Sam').evaluate().isNotEmpty);
    expect(find.text('Copied to Sam'), findsOneWidget);
    final sam = Profiles.list.value.firstWhere((p) => p.name == 'Sam');
    final saved = await t.runAsync(() => File('${dir.path}/profiles/${sam.id}.json').readAsString());
    final prefs = (json.decode(saved!) as Map)['prefs'] as Map;
    expect(prefs[AppSettings.seekSeconds.key], 15);
    expect(prefs.containsKey(AppSettings.sourcesOff.key), isFalse, reason: 'App settings are the TV\'s, not copied');
  });

  testWidgets('"Everything else" reaches the other sections until the Hub exists', (t) async {
    await _openAccount(t);
    await Bed.down(t, times: 5);
    expect(Bed.focused(), contains("'Everything else'"));
    await Bed.ok(t);
    expect(find.byKey(const ValueKey('slim-more:profile')), findsOneWidget);
  });

  test('Match audio picks subtitles in the sound\'s language; Pick a language keeps the one picked', () {
    AppSettings.subtitleLanguage.value = 'English';
    sub.playingAudioLanguage = 'French';
    AppSettings.subtitleMode.value = 'audio';
    expect(sub.preferredLang(), 'fr');
    AppSettings.subtitleMode.value = 'pick';
    expect(sub.preferredLang(), 'en');
    AppSettings.subtitleMode.value = '';
    AppSettings.autoSubtitles.value = true;
    expect(sub.subtitleMode, 'audio', reason: 'Match audio is the default');
    sub.playingAudioLanguage = null;
  });

  test('the DNS fallback goes through the service picked', () {
    AppSettings.dnsService.value = EncryptedDns.quad9;
    expect(EncryptedDns.serviceServers(AppSettings.dnsService.value).first.host, 'dns.quad9.net');
    expect(EncryptedDns.serviceServers('cloudflare').first.host, 'cloudflare-dns.com');
  });

  test('the developer panel says what the app runs with', () {
    final lines = {for (final (k, v) in devPanelLines((ms: 8.0, fps: 60))) k: v};
    expect(lines.keys, containsAll(['TMDB', 'Sources', 'Last source', 'Playing', 'Engine', 'DNS', 'Frames', 'Build']));
    expect(lines['Frames'], '8.0 ms · 60 fps');
    expect(lines['DNS'], startsWith('Auto'));
  });
}
