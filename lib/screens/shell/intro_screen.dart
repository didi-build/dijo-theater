import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import '../../data/catalog/tmdb.dart';
import 'shell.dart';
import '../../data/profiles/profiles.dart';
import '../profiles/profiles_page.dart' show WhoIsWatchingPage;

/// Boot animation, Dijo Theater's mark coming to life (branding/README.md): on the cream ground a
/// sun rises over a thin horizon, three bands of ground sweep across it and make it the D, then
/// DIJO slides in beside it with THEATER under it, and the whole fades into Home. About two
/// seconds; a tap, OK, Space or Back skips it.
class IntroScreen extends StatefulWidget {
  const IntroScreen({super.key});

  @override
  State<IntroScreen> createState() => _IntroScreenState();
}

class _IntroScreenState extends State<IntroScreen> with SingleTickerProviderStateMixin {
  // (the boot animation plays in full everywhere: it is shown once, over nothing else)
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2000), animationBehavior: AnimationBehavior.preserve);
  bool _leaving = false;

  Animation<double> _seg(double a, double b, [Curve curve = Curves.easeOutCubic]) =>
      CurvedAnimation(parent: _c, curve: Interval(a, b, curve: curve));

  late final _horizon = _seg(0, .16);
  late final _horizonOut = _seg(.38, .52, Curves.easeIn);
  late final _rise = _seg(.04, .36);
  late final _bands = [_seg(.30, .46, Curves.easeInOutCubic), _seg(.36, .52, Curves.easeInOutCubic), _seg(.42, .58, Curves.easeInOutCubic)];
  late final _word = _seg(.52, .74);
  late final _theater = _seg(.62, .82);
  late final _exit = _seg(.92, 1, Curves.easeInCubic);

  @override
  void initState() {
    super.initState();
    HomeFeed.instance.warmUp();
    _c.forward().whenComplete(_goHome);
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
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shortest = MediaQuery.sizeOf(context).shortestSide;
    final markSize = (shortest * .3).clamp(110.0, 220.0);
    final wordSize = markSize * .74;

    // (Sunset glass: the sunset behind it, a white sun and words in ink)
    final sunset = VyseColors.sunset;
    return PageGround(
     material: false,
     child: Scaffold(
      backgroundColor: Colors.transparent,
      // A tap skips the intro; so does OK, Space or Back on a keyboard, a remote or a controller.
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
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            final exit = _exit.value;
            final word = _word.value;
            return Opacity(
              opacity: 1 - exit,
              child: Transform.scale(
                scale: 1 + exit * .04,
                child: Center(
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    _SunMark(
                      height: markSize,
                      fill: sunset ? Colors.white : null,
                      rise: _rise.value,
                      bands: [for (final b in _bands) b.value],
                      horizon: _horizon.value * (1 - _horizonOut.value),
                    ),
                    // DIJO slides out from behind the mark; THEATER follows under it
                    ClipRect(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        widthFactor: word,
                        child: Padding(
                          padding: EdgeInsets.only(left: markSize * .22),
                          child: Opacity(
                            opacity: word,
                            child: Transform.translate(
                              offset: Offset(-24 * (1 - word), 0),
                              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text('DIJO', style: TextStyle(fontFamily: brandDisplayFont, fontSize: wordSize, height: 1, color: VyseColors.text)),
                                SizedBox(height: markSize * .06),
                                Opacity(
                                  opacity: _theater.value,
                                  child: Text(
                                    'THEATER',
                                    style: TextStyle(fontSize: wordSize * .17, fontWeight: FontWeight.w700, letterSpacing: wordSize * .17 * .45, color: sunset ? VyseColors.text : VyseColors.accent),
                                  ),
                                ),
                              ]),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ]),
                ),
              ),
            );
          },
        ),
      ),
       ),
      ),
    ),
    );
  }
}

/// The Horizon D, drawn as it animates: [rise] 0..1 lifts the sun over its horizon (a thin line
/// in the accent, [horizon] its strength), and each of [bands] sweeps a band of ground across it
/// from the left. At 1, 1 and three 1s it is assets/brand/dijo_mark.svg.
class _SunMark extends StatelessWidget {
  const _SunMark({required this.height, required this.rise, required this.bands, required this.horizon, this.fill});
  final double height, rise, horizon;

  /// The sun's one colour; null for its own gradient (gold, orange, pink).
  final Color? fill;
  final List<double> bands;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: height * 56 / 68,
        height: height,
        child: CustomPaint(painter: _SunPainter(rise: rise, bands: bands, horizon: horizon, fill: fill, line: fill ?? VyseColors.accent)),
      );
}

class _SunPainter extends CustomPainter {
  _SunPainter({required this.rise, required this.bands, required this.horizon, required this.fill, required this.line});
  final double rise, horizon;
  final List<double> bands;
  final Color? fill;
  final Color line;

  // the mark's own units (its 56 x 68 box starts at 28, 20): the D, and its three bands
  static const _cuts = [(60.0, 3.0), (68.0, 4.5), (77.0, 6.0)];
  static const _sun = [Color(0xFFFFC24B), Color(0xFFFF7A45), Color(0xFFF0457A)];

  Path _d(double dy) => Path()
    ..moveTo(30, 22 + dy)
    ..lineTo(50, 22 + dy)
    ..arcToPoint(Offset(50, 86 + dy), radius: const Radius.circular(32))
    ..lineTo(30, 86 + dy)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.height / 68;
    canvas
      ..save()
      ..scale(k)
      ..translate(-28, -20);
    if (horizon > 0) {
      final p = Paint()
        ..shader = ui.Gradient.linear(const Offset(10, 86), const Offset(102, 86), [line.withValues(alpha: 0), line.withValues(alpha: horizon), line.withValues(alpha: 0)], const [0, .5, 1])
        ..strokeWidth = .8;
      canvas.drawLine(const Offset(10, 86.4), const Offset(102, 86.4), p);
    }
    canvas.clipRect(const Rect.fromLTRB(0, 0, 120, 86));
    final dy = (1 - rise) * 64;
    final d = _d(dy);
    // (the bands are cut out of the sun, so whatever ground is behind shows through them)
    canvas.saveLayer(const Rect.fromLTRB(0, 0, 120, 86), Paint());
    final sun = Paint();
    if (fill != null) {
      sun.color = fill!;
    } else {
      sun.shader = ui.Gradient.linear(Offset(0, 22 + dy), Offset(0, 86 + dy), _sun, const [0, .55, 1]);
    }
    canvas.drawPath(d, sun);
    final cut = Paint()..blendMode = BlendMode.clear;
    for (var i = 0; i < _cuts.length; i++) {
      final (y, h) = _cuts[i];
      if (bands[i] > 0) canvas.drawRect(Rect.fromLTWH(28, y + dy, 58 * bands[i], h), cut);
    }
    canvas
      ..restore()
      ..restore();
  }

  @override
  bool shouldRepaint(_SunPainter old) =>
      old.rise != rise || old.horizon != horizon || old.fill != fill || old.line != line || !_same(old.bands, bands);

  static bool _same(List<double> a, List<double> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
