// A profile's picture: one of six doodle faces in white hand-drawn strokes on a round of one of
// six gradients (Didi's locked set, 2026-12-17: design canvas "Locked designs" > Profile face
// set and Doodle face animations). Drawn from the design's own SVG paths, on a 100 x 100 board.
//
// [DoodleFace.play] makes the face once (about 2.9 s), then it rests on the finished expression:
// the strokes jitter a little like a marker sketch, the features draw in (strokes along their
// path, eyes popping in with an overshoot), then the face acts itself out. With animations
// turned off (accessibility), it is simply the finished face.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path_parsing/path_parsing.dart';

import '../data/profiles/profiles.dart';

/// The faces, in the set's order.
const doodleFaceNames = ['Smile', 'Laugh', 'Wacky', 'Tongue out', 'Surprised', 'Cool'];

/// The rounds' gradients (top left to bottom right), in the set's order.
const doodleColors = [
  [Color(0xFFFF9A1F), Color(0xFFE3481C)],
  [Color(0xFFF0457A), Color(0xFF7A3AA5)],
  [Color(0xFF8ED16A), Color(0xFF1D7A6A)],
  [Color(0xFF4FB3F0), Color(0xFF3A4AA5)],
  [Color(0xFFFFCB2E), Color(0xFFF2601E)],
  [Color(0xFFC77DFF), Color(0xFFE3481C)],
];

/// The face of the profile in use (the slim bar's, Didi 2026-12-17): its doodle face in its
/// colour, at rest. Before any profile is made, "you"'s.
class ActiveProfileFace extends StatelessWidget {
  const ActiveProfileFace({super.key, required this.size});
  final double size;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([Profiles.active, Profiles.list]),
        builder: (context, _) {
          final p = Profiles.current ?? Profiles.you;
          return DoodleFace(face: p.doodleFace, color: p.doodleColor, size: size);
        },
      );
}

/// A face of [face] on a round of [color] (indexes into [doodleFaceNames] and [doodleColors]),
/// [size] across, [strength] strong (a dimmed tile's: painted that see-through, no layer).
/// [play]: each time it changes to true, the face makes itself once.
class DoodleFace extends StatefulWidget {
  const DoodleFace({super.key, required this.face, required this.color, required this.size, this.play = false, this.strength = 1});
  final int face, color;
  final double size, strength;
  final bool play;

  /// How long the face takes to make itself, from the first stroke to the last part resting.
  static const playTime = Duration(milliseconds: 3150);

  @override
  State<DoodleFace> createState() => _DoodleFaceState();
}

class _DoodleFaceState extends State<DoodleFace> with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(vsync: this, duration: DoodleFace.playTime, value: 1);

  @override
  void initState() {
    super.initState();
    if (widget.play) _start();
  }

  @override
  void didUpdateWidget(DoodleFace old) {
    super.didUpdateWidget(old);
    if (widget.play && (!old.play || old.face != widget.face)) _start();
  }

  void _start() {
    // (accessibility: no motion, the finished face)
    if (WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations) return;
    _clock.forward(from: 0);
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: widget.size,
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _FacePainter(
              face: _faces[widget.face % _faces.length],
              colors: doodleColors[widget.color % doodleColors.length],
              clock: _clock,
              strength: widget.strength,
            ),
          ),
        ),
      );
}

// ───────────────────────── Timing ─────────────────────────

/// One go of the design's animations: 3.4 s, of which the first .85 is played (the rest of the
/// design's loop undraws the face again).
const _cycle = 3.4;
const _restAt = .85;

/// CSS's default easing between keyframes, and the pop and the shades' overshoots.
const _ease = Cubic(.25, .1, .25, 1);
const _popEase = Cubic(.34, 1.8, .5, 1);
const _shadesEase = Cubic(.34, 1.6, .5, 1);

/// [p] (a fraction of the design's 3.4 s) through keyframes [k] ((at, value), sorted), each
/// step eased by [curve].
double _kf(double p, List<(double, double)> k, [Curve curve = _ease]) {
  if (p <= k.first.$1) return k.first.$2;
  for (var i = 1; i < k.length; i++) {
    final (at, v) = k[i];
    if (p <= at) {
      final (from, u) = k[i - 1];
      return ui.lerpDouble(u, v, curve.transform((p - from) / (at - from)))!;
    }
  }
  return k.last.$2;
}

// ───────────────────────── The faces ─────────────────────────

/// How a part moves, given [p] (its own time, a fraction of 3.4 s): a transform about its box
/// ([_Moves.matrix]), how much of its stroke is drawn, how strong it is.
typedef _Move = _State Function(double p);

class _State {
  const _State({this.sx = 1, this.sy = 1, this.dx = 0, this.dy = 0, this.turn = 0, this.drawn = 1, this.alpha = 1, this.fromTop = false});
  final double sx, sy, dx, dy, turn, drawn, alpha;

  /// Scaled from its box's top edge (a mouth opening, a tongue dropping), not its centre.
  final bool fromTop;

  _State then(_State o) => _State(
        sx: sx * o.sx,
        sy: sy * o.sy,
        dx: dx + o.dx,
        dy: dy + o.dy,
        turn: turn + o.turn,
        drawn: math.min(drawn, o.drawn),
        alpha: alpha * o.alpha,
        fromTop: fromTop || o.fromTop,
      );
}

_State _draw(double p) => _State(drawn: _kf(p, const [(0, 0), (.06, 0), (.22, 1)]));
_State _pop(double p) {
  final s = _kf(p, const [(0, 0), (.06, 0), (.18, 1.35), (.26, 1)], _popEase);
  return _State(sx: s, sy: s);
}

_State _grow(double p) => _State(sy: _kf(p, const [(0, 0), (.14, 0), (.24, 1.25), (.30, .85), (.36, 1.1), (.42, 1)]), fromTop: true);
_State _tongue(double p) => _State(
      sy: _kf(p, const [(0, 0), (.20, 0), (.30, 1.4), (.38, .9), (.46, 1.15), (.54, 1)]),
      turn: _kf(p, const [(0, 0), (.20, 0), (.30, 8), (.38, -8), (.46, 5), (.54, 0)]),
      fromTop: true,
    );
_State _gasp(double p) {
  final s = _kf(p, const [(0, 0), (.06, 0), (.16, 1.8), (.24, 1.15)]);
  return _State(sx: s, sy: s);
}

_State _ooh(double p) {
  final s = _kf(p, const [(0, 0), (.14, 0), (.24, 1.6), (.32, .9), (.40, 1.2), (.48, 1)]);
  return _State(sx: s, sy: s);
}

_State _shades(double p) => _State(
      dy: _kf(p, const [(0, -70), (.06, -70), (.26, 0)], _shadesEase),
      turn: _kf(p, const [(0, -14), (.06, -14), (.26, 0)], _shadesEase),
    );
_State _shine(double p) {
  final s = _kf(p, const [(0, .4), (.40, .4), (.46, 1.5), (.54, .4)]);
  return _State(sx: s, sy: s, alpha: _kf(p, const [(0, 0), (.40, 0), (.46, 1), (.54, 0)]));
}

_State _spin(double p) => _pop(p).then(_State(turn: _kf(p, const [(0, 0), (.24, 0), (.40, 360)])));
_State _wiggle(double p) => _draw(p).then(_State(dx: _kf(p, const [(0, 0), (.28, 0), (.34, -4), (.40, 4), (.46, -3), (.52, 2), (.58, 0)])));
_State _bounce(double p) => _draw(p).then(_State(
      sx: _kf(p, const [(0, 1), (.26, 1), (.32, 1.18), (.38, .95), (.44, 1)]),
      sy: _kf(p, const [(0, 1), (.26, 1), (.32, .85), (.38, 1.08), (.44, 1)]),
    ));

// the whole face's acting, about the board's centre
_State _tilt(double p) => _State(turn: _kf(p, const [(0, 0), (.26, 0), (.36, -7), (.48, 0)]));
_State _tilt2(double p) => _State(turn: _kf(p, const [(0, 0), (.26, 0), (.36, 9), (.50, 0)]));
_State _bob(double p) => _State(dy: _kf(p, const [(0, 0), (.24, 0), (.30, -4), (.36, 1), (.42, -4), (.48, 1), (.54, -3), (.60, 0)]));
_State _wobble(double p) => _State(turn: _kf(p, const [(0, 0), (.24, 0), (.32, 10), (.40, -8), (.48, 5), (.56, 0)]));
_State _jump(double p) {
  final s = _kf(p, const [(0, 1), (.06, 1), (.12, 1.04), (.22, 1)]);
  return _State(dy: _kf(p, const [(0, 0), (.06, 0), (.12, -8), (.22, 0)]), sx: s, sy: s);
}

_State _nod(double p) => _State(dy: _kf(p, const [(0, 0), (.26, 0), (.32, 3), (.38, 0)]));

/// A stroke or a filled shape of a face, from the design's SVG path [d].
class _Part {
  _Part(String d, this.move, {this.width, this.delay = 0, this.tint = false}) : path = svgPathOf(d);
  final Path path;
  final _Move move;

  /// A stroke this wide (on the 100 board); a filled shape when null.
  final double? width;

  /// When it starts after the face does, in seconds.
  final double delay;

  /// Drawn in the round's first colour, not white (Cool's glint).
  final bool tint;
}

class _Face {
  const _Face(this.act, this.parts);
  final _Move act;
  final List<_Part> parts;
}

const _d2 = .12, _d3 = .26, _d4 = .1;

final _faces = [
  // Smile: squash and stretch, a small tilt
  _Face(_tilt, [
    _Part('M37 40q2 4 0 6', _pop, width: 6),
    _Part('M62 39q2 4 0 7', _pop, width: 6, delay: _d2),
    _Part('M31 58q8 13 20 11t17-13', _bounce, width: 5, delay: _d3),
  ]),
  // Laugh: the mouth springs open, the face bobs
  _Face(_bob, [
    _Part('M30 46q6-9 13 1', _draw, width: 5),
    _Part('M56 44q8-9 14 2', _draw, width: 5, delay: _d2),
    _Part('M31 56q19-3 38 2q-4 17-19 16q-16-1-19-18z', _grow, delay: _d3),
  ]),
  // Wacky: the big eye spins once, the mouth wiggles
  _Face(_wobble, [
    _Part('M30 42q1-9 8-8t7 8q-1 8-8 8t-7-8z', _spin),
    _Part('M63 42q1 3 0 5', _pop, width: 6, delay: _d2),
    _Part('M31 66q5-8 11-1t12-2t13 1', _wiggle, width: 5, delay: _d3),
  ]),
  // Tongue out: the tongue drops out and wags, the head tilts
  _Face(_tilt2, [
    _Part('M31 44q6-2 12 1', _draw, width: 6),
    _Part('M62 39q2 4 0 6', _pop, width: 6),
    _Part('M33 58q18 13 35-2', _draw, width: 5, delay: _d2),
    _Part('M50 64q-1 13 7 12t6-13', _tongue, delay: _d3),
  ]),
  // Surprised: the eyes pop wide, the O pops, a little jump
  _Face(_jump, [
    _Part('M37 37q2 4 0 7', _gasp, width: 6),
    _Part('M62 38q2 4 0 7', _gasp, width: 6),
    _Part('M44 63q1-8 7-7t6 7q-1 7-7 7t-6-7z', _ooh, width: 5, delay: _d2),
  ]),
  // Cool: the shades slide down, a glint, a nod
  _Face(_nod, [
    _Part('M27 39q23-4 47 0q-2 12-11 12q-9-1-11-9h-4q-2 9-11 9q-9-1-10-12z', _shades),
    _Part('M37 65q13 5 25-4', _draw, width: 5, delay: _d3),
    _Part('M33 41l4 4', _shine, width: 2.5, delay: _d4, tint: true),
  ]),
];

/// An SVG path's `d` as a [Path] (the faces' strokes; the picker's line icons).
Path svgPathOf(String d) {
  final out = _PathOut();
  writeSvgPathDataToPath(d, out);
  return out.path;
}

class _PathOut extends PathProxy {
  final path = Path();
  @override
  void moveTo(double x, double y) => path.moveTo(x, y);
  @override
  void lineTo(double x, double y) => path.lineTo(x, y);
  @override
  void cubicTo(double x1, double y1, double x2, double y2, double x3, double y3) => path.cubicTo(x1, y1, x2, y2, x3, y3);
  @override
  void close() => path.close();
}

// ───────────────────────── Painting ─────────────────────────

class _FacePainter extends CustomPainter {
  _FacePainter({required this.face, required this.colors, required this.clock, required this.strength}) : super(repaint: clock);
  final _Face face;
  final List<Color> colors;
  final AnimationController clock;
  final double strength;

  /// The design's tile pop and boil, which only run while the face is being made.
  static double _tile(double p) => _kf(p, const [(0, .94), (.04, .94), (.14, 1.04), (.22, 1)]);

  /// The marker-sketch jitter: three steps every .36 s, eight times over.
  static (double, double, double) _boil(double seconds) {
    if (seconds >= .36 * 8) return (0, 0, 0);
    return switch (((seconds % .36) / .12).floor()) {
      0 => (-1.2, .4, 0),
      1 => (.8, -.4, .3),
      _ => (-.4, 0, -.4),
    };
  }

  @override
  void paint(Canvas canvas, Size size) {
    final seconds = clock.value * DoodleFace.playTime.inMilliseconds / 1000;
    final playing = clock.value < 1;
    double at(double delay) => playing ? ((seconds - delay) / _cycle).clamp(0.0, _restAt) : _restAt;

    canvas.save();
    canvas.scale(size.width / 100);
    // the round (the design's tile scales itself a little as the face starts)
    final t = playing ? _tile(at(0)) : 1.0;
    canvas.translate(50, 50);
    canvas.scale(t);
    canvas.translate(-50, -50);
    final round = Rect.fromLTWH(0, 0, 100, 100);
    canvas.clipPath(Path()..addOval(round));
    canvas.drawRect(
      round,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [for (final c in colors) c.withValues(alpha: c.a * strength)],
        ).createShader(round),
    );

    // the jitter, then the face's own acting, about the board's centre
    final (bt, bx, by) = playing ? _boil(seconds) : (0.0, 0.0, 0.0);
    final act = face.act(at(0));
    canvas.translate(50 + bx + act.dx, 50 + by + act.dy);
    canvas.rotate((bt + act.turn) * math.pi / 180);
    canvas.scale(act.sx, act.sy);
    canvas.translate(-50, -50);

    for (final part in face.parts) {
      final s = part.move(at(part.delay));
      if (s.alpha <= 0 || s.drawn <= 0 || s.sx == 0 || s.sy == 0) continue;
      final box = part.path.getBounds();
      final pivot = s.fromTop ? box.topCenter : box.center;
      canvas.save();
      canvas.translate(pivot.dx + s.dx, pivot.dy + s.dy);
      canvas.rotate(s.turn * math.pi / 180);
      canvas.scale(s.sx, s.sy);
      canvas.translate(-pivot.dx, -pivot.dy);
      final colour = (part.tint ? colors.first : Colors.white).withValues(alpha: strength * s.alpha);
      final paint = Paint()..color = colour;
      var path = part.path;
      if (part.width != null) {
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = part.width!
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
        if (s.drawn < 1) path = _partly(path, s.drawn);
      }
      canvas.drawPath(path, paint);
      canvas.restore();
    }
    canvas.restore();
  }

  /// The first [f] of [path]'s length (its stroke drawn that far).
  static Path _partly(Path path, double f) {
    final out = Path();
    final metrics = path.computeMetrics().toList();
    var left = f * metrics.fold<double>(0, (a, m) => a + m.length);
    for (final m in metrics) {
      if (left <= 0) break;
      out.addPath(m.extractPath(0, math.min(left, m.length)), Offset.zero);
      left -= m.length;
    }
    return out;
  }

  @override
  bool shouldRepaint(_FacePainter old) => old.face != face || old.colors != colors || old.strength != strength || old.clock != clock;
}
