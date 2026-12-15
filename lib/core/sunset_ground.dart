import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'baked_gradient.dart' show BakedGradient;
import 'lean.dart' show Lean;

/// Sunset glass's ground with its lava lamp (branding/README.md, "Living texture"): [gradient]
/// unchanged, five soft glows that drift over it, and a gold veil behind the left text column
/// that does not move.
///
/// The glows move only by moving, turning and stretching (one radial gradient each, drawn under
/// a transform): no shape is redrawn and nothing is blurred live. They hold still where the
/// interface is lean ([Lean], a TV's default) or the system asks for less motion; on a TV the
/// whole ground, glows and veil included, is then painted from one picture of itself made once
/// ([BakedGradient.on]), so a page at rest draws nothing and costs what the plain sunset did.
class SunsetGround extends StatefulWidget {
  const SunsetGround({super.key, required this.gradient, required this.child});
  final Gradient gradient;
  final Widget child;

  /// Tests: stands in for whether the glows move.
  @visibleForTesting
  static bool? debugMoving;

  @override
  State<SunsetGround> createState() => _SunsetGroundState();
}

class _SunsetGroundState extends State<SunsetGround> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker((e) => _seconds.value = e.inMicroseconds / 1e6);
  final _seconds = ValueNotifier<double>(0);

  @override
  void dispose() {
    _ticker.dispose();
    _seconds.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final moving = SunsetGround.debugMoving ?? (!Lean.on && !(MediaQuery.maybeDisableAnimationsOf(context) ?? false));
    if (moving && !_ticker.isActive) {
      _ticker.start();
    } else if (!moving && _ticker.isActive) {
      _ticker.stop();
      _seconds.value = 0;
    }
    final painter = _LavaPainter(
      gradient: widget.gradient,
      seconds: _seconds,
      moving: moving,
      baked: !moving && BakedGradient.on,
      textDirection: Directionality.maybeOf(context),
    );
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: RepaintBoundary(child: CustomPaint(painter: painter)),
        ),
        widget.child,
      ],
    );
  }
}

/// One glow: where it sits on a 1280 x 720 screen, its colour at the middle, and how it moves.
class _Glow {
  const _Glow(this.rect, this.color, this.period, this.keys);
  final Rect rect;
  final Color color;
  final double period; // seconds
  final List<_Key> keys;
}

/// A step of a glow's loop, as the boards' CSS has it: [at] through the loop (0 to 1), moved by
/// [dx], [dy] (on 1280 x 720), turned by [turn] degrees, stretched by [sx], [sy].
class _Key {
  const _Key(this.at, [this.dx = 0, this.dy = 0, this.turn = 0, this.sx = 1, this.sy = 1]);
  final double at, dx, dy, turn, sx, sy;
}

// The boards' "Lava lamp" (TexDrift): deep red low left, pale gold top right, hot pink low in the
// middle, red-orange low right, gold top left; loops of 17 to 25 seconds, so they never line up.
const _glows = [
  _Glow(Rect.fromLTWH(-120, 380, 620, 620), Color.fromRGBO(176, 14, 24, .75), 19, [
    _Key(0),
    _Key(.33, 140, -260, 20, .85, 1.25),
    _Key(.66, 260, -120, -10, 1.2, .9),
    _Key(1),
  ]),
  _Glow(Rect.fromLTWH(820, -220, 640, 640), Color.fromRGBO(255, 232, 120, .9), 23, [
    _Key(0),
    _Key(.4, -220, 300, -25, 1.15, .85),
    _Key(.75, -80, 160, 10, .9, 1.2),
    _Key(1),
  ]),
  _Glow(Rect.fromLTWH(420, 520, 460, 520), Color.fromRGBO(240, 69, 122, .55), 17, [
    _Key(0),
    _Key(.3, -60, -340, 15, .8, 1.35),
    _Key(.6, 180, -460, -5, 1.1, .9),
    _Key(1),
  ]),
  _Glow(Rect.fromLTWH(980, 420, 420, 460), Color.fromRGBO(227, 48, 26, .6), 21, [_Key(0), _Key(.5, -300, -280, 30, 1.25, .85), _Key(1)]),
  _Glow(Rect.fromLTWH(120, -160, 440, 420), Color.fromRGBO(255, 196, 70, .7), 25, [_Key(0), _Key(.45, 260, 360, -20, .9, 1.3), _Key(1)]),
];

/// The gold veil behind the left text column (still).
const _veil = (rect: Rect.fromLTWH(-160, 120, 1000, 560), color: Color.fromRGBO(255, 214, 130, .35));

/// A soft ellipse filling the unit square around the origin: [c] at the middle, 60% of it
/// half way out, clear at the edge (the boards' radial-gradient, closest-side).
RadialGradient _soft(Color c) => RadialGradient(
  radius: .5,
  colors: [
    c,
    c.withValues(alpha: c.a * .6),
    c.withValues(alpha: 0),
  ],
  stops: const [0, .45, 1],
);

const _unit = Rect.fromLTWH(-.5, -.5, 1, 1);
final _glowPaints = [for (final g in _glows) Paint()..shader = _soft(g.color).createShader(_unit)];
final _veilPaint = Paint()..shader = _soft(_veil.color).createShader(_unit);

class _LavaPainter extends CustomPainter {
  _LavaPainter({required this.gradient, required this.seconds, required this.moving, required this.baked, this.textDirection})
    : super(repaint: moving ? seconds : null);
  final Gradient gradient;
  final ValueNotifier<double> seconds;
  final bool moving, baked;
  final TextDirection? textDirection;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (baked) {
      final image = _Bake.of(this, size);
      if (image != null) {
        final src = Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
        canvas.drawImageRect(image, src, Offset.zero & size, Paint()..filterQuality = FilterQuality.low);
        return;
      }
    }
    paintAt(canvas, size, moving ? seconds.value : 0);
  }

  /// The ground on [size] at [t] seconds into the loops.
  void paintAt(Canvas canvas, Size size, double t) {
    final full = Offset.zero & size;
    canvas.drawRect(full, Paint()..shader = gradient.createShader(full, textDirection: textDirection));
    // (laid out on 1280 x 720; on another screen the places stretch with it and the glows keep
    // their round shape, sized by the screen's area)
    final fx = size.width / 1280, fy = size.height / 720, k = math.sqrt(fx * fy);
    canvas.save();
    canvas.clipRect(full);
    for (var i = 0; i < _glows.length; i++) {
      final g = _glows[i];
      final s = _step(g.keys, (t / g.period) % 1);
      canvas.save();
      canvas.translate(g.rect.center.dx * fx + s.dx * k, g.rect.center.dy * fy + s.dy * k);
      canvas.rotate(s.turn * math.pi / 180);
      canvas.scale(g.rect.width * k * s.sx, g.rect.height * k * s.sy);
      canvas.drawRect(_unit, _glowPaints[i]);
      canvas.restore();
    }
    canvas.save();
    canvas.translate(_veil.rect.center.dx * fx, _veil.rect.center.dy * fy);
    canvas.scale(_veil.rect.width * k, _veil.rect.height * k);
    canvas.drawRect(_unit, _veilPaint);
    canvas.restore();
    canvas.restore();
  }

  /// Where a loop is at [p] (0 to 1): eased between its two steps, as CSS eases each part.
  static _Key _step(List<_Key> keys, double p) {
    var i = 0;
    while (i < keys.length - 2 && p > keys[i + 1].at) {
      i++;
    }
    final a = keys[i], b = keys[i + 1];
    final e = Curves.easeInOut.transform(((p - a.at) / (b.at - a.at)).clamp(0.0, 1.0));
    double mix(double x, double y) => x + (y - x) * e;
    return _Key(p, mix(a.dx, b.dx), mix(a.dy, b.dy), mix(a.turn, b.turn), mix(a.sx, b.sx), mix(a.sy, b.sy));
  }

  @override
  bool shouldRepaint(_LavaPainter old) => old.gradient != gradient || old.moving != moving || old.baked != baked || old.textDirection != textDirection;
}

/// The still ground as one picture (a TV's), of at most 512 pixels on its longer side, stretched
/// with smoothing: it is all soft light, and it loses nothing by it. The last few sizes are kept.
abstract final class _Bake {
  static final _cache = <(Gradient, int, int, TextDirection?), ui.Image>{};
  static const _side = 512;

  static ui.Image? of(_LavaPainter p, Size box) {
    final scale = box.longestSide > _side ? _side / box.longestSide : 1.0;
    final w = math.max(1, (box.width * scale).round()), h = math.max(1, (box.height * scale).round());
    final key = (p.gradient, w, h, p.textDirection);
    var image = _cache.remove(key);
    if (image == null) {
      try {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        canvas.scale(w / box.width, h / box.height);
        p.paintAt(canvas, box, 0);
        final picture = recorder.endRecording();
        try {
          image = picture.toImageSync(w, h);
        } finally {
          picture.dispose();
        }
      } catch (_) {
        return null; // (drawn as it is, then)
      }
    }
    _cache[key] = image;
    while (_cache.length > 4) {
      _cache.remove(_cache.keys.first)!.dispose();
    }
    return image;
  }
}
