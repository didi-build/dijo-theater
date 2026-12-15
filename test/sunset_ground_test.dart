// The lava lamp under Sunset glass (lib/core/sunset_ground.dart): the glows drift where motion is
// welcome, and hold still where the interface is lean (a TV), so a page at rest draws nothing.
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/core/lean.dart';
import 'package:vyse_tv/core/sunset_ground.dart';
import 'package:vyse_tv/core/theme.dart' show sunsetGradient;

void main() {
  tearDown(() => Lean.debugOn = null);

  Future<void> show(WidgetTester t, {bool reduceMotion = false}) => t.pumpWidget(
    MediaQuery(
      data: MediaQueryData(disableAnimations: reduceMotion),
      child: const Directionality(
        textDirection: TextDirection.ltr,
        child: SunsetGround(gradient: sunsetGradient, child: SizedBox(width: 640, height: 360)),
      ),
    ),
  );

  testWidgets('the glows drift: a frame is always coming', (t) async {
    Lean.debugOn = false;
    await show(t);
    await t.pump(const Duration(seconds: 3));
    expect(SchedulerBinding.instance.transientCallbackCount, greaterThan(0));
    await t.pumpWidget(const SizedBox()); // (and stop once it is gone)
    expect(SchedulerBinding.instance.transientCallbackCount, 0);
  });

  testWidgets('lean (off a TV): still, nothing ticking', (t) async {
    Lean.debugOn = true;
    await show(t);
    await t.pump(const Duration(seconds: 3));
    expect(SchedulerBinding.instance.transientCallbackCount, 0);
  });

  testWidgets('the system asks for less motion: still', (t) async {
    Lean.debugOn = false;
    await show(t, reduceMotion: true);
    await t.pump(const Duration(seconds: 3));
    expect(SchedulerBinding.instance.transientCallbackCount, 0);
  });
}
