// T4: the slim side bar, a TV's frame in Sunset glass (the locked Movies screen board): Hub,
// Search and your face, pressed out with the remote.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/platform/platform_detector.dart';
import 'package:vyse_tv/data/app_settings.dart';
import 'package:vyse_tv/screens/profile/account/account_tv.dart';
import 'package:vyse_tv/screens/profile/profile_page.dart';
import 'package:vyse_tv/screens/search/search_page.dart';
import 'package:vyse_tv/screens/search/search_tv.dart';
import 'package:vyse_tv/screens/library/history_page.dart';
import 'package:vyse_tv/screens/shell/shell.dart';

import 'harness.dart';

bool _inBar() => Bed.focused().contains('SlimBar');

/// Which of the bar's entries is lit (white behind its icon), by its key: while focus is off
/// the bar, only the lit one is.
String? _lit(WidgetTester t) {
  for (final id in const ['home', 'search', 'profile']) {
    final box = find.descendant(of: find.byKey(ValueKey('slim:$id')), matching: find.byType(AnimatedContainer));
    final c = (t.widget<AnimatedContainer>(box.first).decoration as BoxDecoration?)?.color;
    if (c != null && c.a > 0) return id;
  }
  return null;
}

void main() {
  setUpAll(() async {
    await Bed.boot(as: TargetPlatform.android);
    await TvDetectionService.getInstance(forceTv: true);
  });
  final tv = OnScreens([Screens.tv]);

  testWidgets('a TV in Sunset glass has the slim bar, not the rail: Hub, Search and the face', (t) async {
    await Bed.pumpShell(t);
    expect(find.byType(SlimBar), findsOneWidget);
    expect(find.byType(SideRail), findsNothing);
    for (final id in const ['home', 'search', 'profile']) {
      expect(find.byKey(ValueKey('slim:$id')), findsOneWidget);
    }
    expect(_lit(t), 'home', reason: 'Home is on screen: Hub is lit');
  }, variant: tv);

  testWidgets('Left from the page reaches the bar on Hub; Down to Search, OK opens Search over the page; Back closes it onto the magnifier', (t) async {
    await Bed.pumpShell(t);
    await Bed.dpadMode(t);
    for (var i = 0; i < 6 && !_inBar(); i++) {
      await Bed.left(t);
    }
    expect(Bed.focused(), contains("'Hub'"), reason: 'the bar is entered on the entry for the page on screen');
    expect(find.text('Hub'), findsOneWidget, reason: 'its name shows beside the bar while it has focus');
    await Bed.down(t);
    expect(Bed.focused(), contains("'Search'"));
    await Bed.ok(t);
    expect(find.byType(SearchTv), findsOneWidget, reason: 'Search grows out of the bar, over the page');
    expect(find.byType(SearchPage), findsNothing);
    expect(Bed.focused(), contains('SearchTv'), reason: 'the search bar has focus');
    expect(_lit(t), 'home', reason: 'the page under it is still the Hub');
    await Bed.back(t);
    expect(find.byType(SearchTv), findsNothing);
    expect(Bed.focused(), contains("'Search'"), reason: 'back on the magnifier it grew from');
  }, variant: tv);

  testWidgets('the face opens Account, whose "Everything else" lists the other sections: Profile & settings first; one opens its section and both go', (t) async {
    await Bed.pumpShell(t);
    await Bed.dpadMode(t);
    for (var i = 0; i < 6 && !_inBar(); i++) {
      await Bed.left(t);
    }
    await Bed.down(t);
    await Bed.down(t);
    expect(Bed.focused(), contains('_SlimEntry'));
    await Bed.ok(t);
    expect(find.byType(AccountTv), findsOneWidget, reason: 'the face opens Account (Didi\'s locked screen)');
    expect(_lit(t), 'profile', reason: 'the face is lit while Account is open');
    await Bed.down(t, times: 5);
    expect(Bed.focused(), contains("'Everything else'"));
    await Bed.ok(t);
    expect(Bed.focused(), contains('Profile & settings'), reason: 'the list starts on its first tile');
    expect(find.byKey(const ValueKey('slim-more:history')), findsOneWidget);
    expect(find.byKey(const ValueKey('slim-more:home')), findsNothing, reason: 'Hub and Search are on the bar already');
    expect(_lit(t), 'profile', reason: 'the face is lit while its list is open');

    await Bed.ok(t);
    expect(find.byType(ProfilePage), findsOneWidget, reason: 'Profile & settings opens on top of the list');
    await Bed.back(t);
    expect(Bed.focused(), contains('Profile & settings'), reason: 'Back comes back to the list');

    await Bed.openSection(t, 'history');
    expect(find.byType(HistoryPage), findsOneWidget);
    expect(find.byKey(const ValueKey('slim-more:history')), findsNothing, reason: 'the list leaves with the choice');
    expect(find.byType(AccountTv), findsNothing, reason: 'and Account with it');
    expect(_lit(t), 'profile', reason: 'a section behind the face lights the face');
  }, variant: tv);

  testWidgets('the slim bar switched off in Settings: the rail comes back', (t) async {
    AppSettings.slimBar.value = false;
    addTearDown(() => AppSettings.slimBar.value = true);
    await Bed.pumpShell(t);
    expect(find.byType(SideRail), findsOneWidget);
    expect(find.byType(SlimBar), findsNothing);
  }, variant: tv);

  testWidgets('the Solid look keeps the rail', (t) async {
    AppSettings.themeStyle.value = 'solid';
    addTearDown(() => AppSettings.themeStyle.value = 'glow');
    await Bed.pumpShell(t);
    expect(find.byType(SideRail), findsOneWidget);
    expect(find.byType(SlimBar), findsNothing);
  }, variant: tv);
}
