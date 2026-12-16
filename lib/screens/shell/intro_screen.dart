import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import '../../data/catalog/tmdb.dart';
import 'shell.dart';
import '../../data/profiles/profiles.dart';
import '../profiles/profiles_page.dart' show WhoIsWatchingPage;

/// The splash (Didi's locked design, 2026-12-16, canvas "Locked designs" > Splash): on the
/// sunset under one full-screen sheet of frosted glass, the mark left of DIJO over THEATER, the
/// mark and DIJO in the ember gradient, the whole breathing (scale 1 to 1.07 and back, 2.4 s,
/// ease in and out; no shadow, no shimmer) while a thin bar fills under it. It keeps breathing
/// until Home's first rows have loaded (Didi, 2026-12-16), at least one breath and at most
/// [longest], and leaves at the end of a breath, at rest; a tap, OK, Space or Back skips it.
class IntroScreen extends StatefulWidget {
  const IntroScreen({super.key, this.load});

  /// What the splash waits for: Home's first rows ([HomeFeed.warmUp]) when null.
  final Future<void> Function()? load;

  /// One breath: the shortest the splash stays.
  static const breath = Duration(milliseconds: 2400);

  /// The longest it waits for Home to load (a slow or missing network): Home then shows its
  /// rows as they come, as it always has.
  static const longest = Duration(seconds: 10);

  /// The lockup as a window cut out of the glass, the sunset showing through it (Didi's idea,
  /// 2026-12-16), rather than drawn in the ember gradient on top.
  static bool cutOut = false;

  /// The glass over the sunset: warm white at 42%.
  static const glass = Color.fromRGBO(255, 246, 236, .42);

  @override
  State<IntroScreen> createState() => _IntroScreenState();
}

class _IntroScreenState extends State<IntroScreen> with TickerProviderStateMixin {
  // (the splash plays in full everywhere: it is shown once, over nothing else)
  late final _breath = AnimationController(vsync: this, duration: IntroScreen.breath, animationBehavior: AnimationBehavior.preserve);
  // (the bar creeps towards 90% while Home loads, then fills)
  late final _bar = AnimationController(vsync: this, animationBehavior: AnimationBehavior.preserve);
  Timer? _giveUp;
  bool _ready = false, _leaving = false;

  @override
  void initState() {
    super.initState();
    _bar.animateTo(.9, duration: const Duration(seconds: 6), curve: Curves.easeOutCubic);
    (widget.load ?? HomeFeed.instance.warmUp)().whenComplete(_loaded);
    _giveUp = Timer(IntroScreen.longest, _loaded);
    _breathe();
  }

  /// One breath; at its end, Home if it has loaded, else another.
  void _breathe() {
    _breath.forward(from: 0).whenComplete(() {
      if (!mounted || _leaving) return;
      _ready ? _goHome() : _breathe();
    });
  }

  void _loaded() {
    if (_ready || !mounted) return;
    _ready = true;
    _giveUp?.cancel();
    _bar.animateTo(1, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
  }

  void _goHome() {
    if (_leaving || !mounted) return;
    _leaving = true;
    Navigator.of(context).pushReplacement(PageRouteBuilder(
      transitionDuration: const Duration(milliseconds: 650),
      // Who's watching? first, with two profiles or more (and asking on)
      pageBuilder: (_, _, _) => Profiles.askNow ? WhoIsWatchingPage(atStart: true, then: () => const AppShell()) : const AppShell(),
      transitionsBuilder: (_, a, _, child) {
        final t = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: t,
          child: ScaleTransition(scale: Tween(begin: 1.03, end: 1.0).animate(t), child: child),
        );
      },
    ));
  }

  @override
  void dispose() {
    _giveUp?.cancel();
    _breath.dispose();
    _bar.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // (drawn on a 1280 x 720 board: every size scales with the screen's short side)
    final u = MediaQuery.sizeOf(context).shortestSide / 720;
    // (held still when the system asks for less motion; the breaths still keep the time)
    final calm = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return PageGround(
     material: false,
     cover: IntroScreen.cutOut ? null : IntroScreen.glass,
     child: Scaffold(
      backgroundColor: Colors.transparent,
      // A tap skips the splash; so does OK, Space or Back on a keyboard, a remote or a controller.
      body: CallbackShortcuts(
       bindings: {
         for (final key in [
           LogicalKeyboardKey.enter,
           LogicalKeyboardKey.numpadEnter,
           LogicalKeyboardKey.select,
           LogicalKeyboardKey.gameButtonA,
           LogicalKeyboardKey.space,
           LogicalKeyboardKey.escape,
           LogicalKeyboardKey.goBack,
           LogicalKeyboardKey.browserBack,
           LogicalKeyboardKey.gameButtonB,
         ])
           SingleActivator(key, includeRepeats: false): _goHome,
       },
       child: Focus(
        autofocus: true,
        skipTraversal: true, // it only listens for those keys: nothing to put a ring on
        child: GestureDetector(
         behavior: HitTestBehavior.opaque,
         onTap: _goHome,
         child: Stack(fit: StackFit.expand, alignment: Alignment.center, children: [
           if (IntroScreen.cutOut)
             CustomPaint(painter: _CutGlassPainter(breath: _breath, calm: calm, scale: u))
           else
           Center(
             child: AnimatedBuilder(
               animation: _breath,
               builder: (context, child) => Transform.scale(scale: calm ? 1 : breathScale(_breath.value), child: child),
               child: SplashLockup(scale: u),
             ),
           ),
           Positioned(
             bottom: 92 * u,
             child: AnimatedBuilder(
               animation: _bar,
               builder: (context, _) => _Bar(progress: _bar.value, scale: u),
             ),
           ),
         ]),
        ),
       ),
      ),
     ),
    );
  }
}

/// The glass over the whole screen with the lockup cut out of it, so the sunset (and its moving
/// glows) shows through the mark and the words at full strength. Laid out as [SplashLockup].
class _CutGlassPainter extends CustomPainter {
  _CutGlassPainter({required this.breath, required this.calm, required this.scale}) : super(repaint: breath);
  final Animation<double> breath;
  final bool calm;
  final double scale;

  static final _hole = Paint()..blendMode = BlendMode.dstOut;

  @override
  void paint(Canvas canvas, Size size) {
    final u = scale;
    final full = Offset.zero & size;
    TextPainter word(String text, FontWeight weight, double px, double spacing) => TextPainter(
          text: TextSpan(text: text, style: TextStyle(fontFamily: brandTitleFont, fontWeight: weight, fontSize: px, height: 1, letterSpacing: spacing, foreground: _hole)),
          textDirection: TextDirection.ltr,
        )..layout();
    final dijo = word('DIJO', FontWeight.w800, 84 * u, -.03 * 84 * u);
    final theater = word('THEATER', FontWeight.w700, 21 * u, .42 * 21 * u);
    final markH = 132 * u, markW = markH * 56 / 68, gap = 28 * u;
    final colW = math.max(dijo.width, theater.width), colH = dijo.height + 10 * u + theater.height;
    final c = full.center;
    final left = c.dx - (markW + gap + colW) / 2;

    canvas.saveLayer(full, Paint());
    canvas.drawRect(full, Paint()..color = IntroScreen.glass);
    final k = calm ? 1.0 : breathScale(breath.value);
    canvas
      ..translate(c.dx, c.dy)
      ..scale(k)
      ..translate(-c.dx, -c.dy);
    // the mark, in its own units
    canvas
      ..save()
      ..translate(left, c.dy - markH / 2)
      ..scale(markH / 68)
      ..translate(-28, -20)
      ..clipPath(_EmberPainter._d);
    for (final r in _EmberPainter._parts) {
      canvas.drawRect(r, _hole);
    }
    canvas.restore();
    final top = c.dy - colH / 2, x = left + markW + gap;
    dijo.paint(canvas, Offset(x, top));
    theater.paint(canvas, Offset(x, top + dijo.height + 10 * u));
    canvas.restore();
    dijo.dispose();
    theater.dispose();
  }

  @override
  bool shouldRepaint(_CutGlassPainter old) => old.breath != breath || old.calm != calm || old.scale != scale;
}

/// The breath at [t] (0..1 through one breath): 1 at rest, 1.07 halfway, eased in and out.
@visibleForTesting
double breathScale(double t) => 1 + .07 * (1 - math.cos(2 * math.pi * t)) / 2;

/// The mark left of DIJO over THEATER, at the locked board's sizes times [scale] (mark 132 tall,
/// DIJO 84, THEATER 21 tracked .42em, 28 between mark and words).
class SplashLockup extends StatelessWidget {
  const SplashLockup({super.key, this.scale = 1});
  final double scale;

  @override
  Widget build(BuildContext context) {
    final u = scale;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      EmberMark(height: 132 * u),
      SizedBox(width: 28 * u),
      Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        // (the gradient spans the word itself, so all three colours show)
        ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (r) => const LinearGradient(
            begin: Alignment(-1, -.18),
            end: Alignment(1, .18),
            colors: emberGradientColors,
            stops: emberGradientStops,
          ).createShader(r),
          child: Text(
            'DIJO',
            style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w800, fontSize: 84 * u, height: 1, letterSpacing: -.03 * 84 * u, color: Colors.white),
          ),
        ),
        SizedBox(height: 10 * u),
        Text(
          'THEATER',
          style: TextStyle(
            fontFamily: brandTitleFont,
            fontWeight: FontWeight.w700,
            fontSize: 21 * u,
            height: 1,
            letterSpacing: .42 * 21 * u,
            color: const Color.fromRGBO(232, 80, 28, .9),
          ),
        ),
      ]),
    ]);
  }
}

/// The Horizon D in the ember gradient (left to right), its three bands cut out so the glass
/// shows through them: assets/brand/dijo_mark.svg's shape.
class EmberMark extends StatelessWidget {
  const EmberMark({super.key, required this.height});
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: height * 56 / 68,
        height: height,
        child: CustomPaint(painter: _EmberPainter()),
      );
}

class _EmberPainter extends CustomPainter {
  // the mark's own units (its 56 x 68 box starts at 28, 20): the sun above the bands, then the
  // three bands of ground under it
  static const _parts = [Rect.fromLTWH(28, 22, 58, 38), Rect.fromLTWH(28, 63, 58, 5), Rect.fromLTWH(28, 72.5, 58, 4.5), Rect.fromLTWH(28, 83, 58, 3)];

  static final _d = Path()
    ..moveTo(30, 22)
    ..lineTo(50, 22)
    ..arcToPoint(const Offset(50, 86), radius: const Radius.circular(32))
    ..lineTo(30, 86)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.height / 68;
    canvas
      ..save()
      ..scale(k)
      ..translate(-28, -20)
      ..clipPath(_d);
    final paint = Paint()..shader = ui.Gradient.linear(const Offset(28, 0), const Offset(84, 0), emberGradientColors, emberGradientStops);
    for (final r in _parts) {
      canvas.drawRect(r, paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_EmberPainter old) => false;
}

/// The thin bar under the lockup: 220 wide, 4 tall, ember on a faint red track.
class _Bar extends StatelessWidget {
  const _Bar({required this.progress, required this.scale});
  final double progress, scale;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(4 * scale);
    return Container(
      width: 220 * scale,
      height: 4 * scale,
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(borderRadius: radius, color: const Color.fromRGBO(216, 54, 26, .15)),
      child: FractionallySizedBox(
        widthFactor: progress,
        heightFactor: 1,
        child: DecoratedBox(decoration: BoxDecoration(borderRadius: radius, color: const Color(0xFFFF7A1F))),
      ),
    );
  }
}
