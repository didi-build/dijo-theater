// The pieces Didi's locked TV screens share (design canvas "Locked designs": Movie details,
// Movies screen). Each screen is drawn on a 1280 x 720 board: every size is the board's times
// [lockedU] (the screen's short side over 720). Focus is a soft warm glow, never a ring; every
// card not focused is dimmed to [lockedDim]; titles are their title art (TMDB's logo), typed
// only when a film has none.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../core/lean.dart';
import '../core/theme.dart';
import '../data/catalog/tmdb.dart';
import '../data/playback/watch_progress.dart';
import '../screens/home/up_next.dart' show UpNext;
import 'common.dart';

/// The board's sizes on this screen.
double lockedU(BuildContext context) => MediaQuery.sizeOf(context).shortestSide / 720;

/// The soft warm glow round what is focused, at the board's scale [u].
List<BoxShadow> lockedGlow(double u) => [for (final s in emberGlow) s.scale(u)];

/// How far unfocused cards are dimmed.
const lockedDim = .55;

/// The scrims' colour: a night blue-black.
const lockedNight = Color(0xFF0A0414);

/// Behind a picture until it arrives.
const lockedShade = Color(0xFF4A3A44);

/// [a] of a picture's strength, painted with it (a modulate colour: no layer of its own).
Color lockedModulate(double a) => Colors.white.withValues(alpha: a);

/// A row of a locked page: each control in it ([LockedStop]) calls [onFocus] as it is focused,
/// after anything else that scrolled for it, so the page rests on the row. [left] is how far in
/// from the screen's left the row keeps what is focused (on the board).
class LockedRowFocus extends InheritedWidget {
  const LockedRowFocus({super.key, required this.onFocus, this.left = 104, required super.child});
  final VoidCallback onFocus;
  final double left;

  static LockedRowFocus? of(BuildContext context) => context.getInheritedWidgetOfExactType<LockedRowFocus>();

  @override
  bool updateShouldNotify(LockedRowFocus old) => false;
}

/// A control on a locked page: a [Pressable] that brings itself into view, the page's way. Up
/// and down the page steps a row at a time ([LockedRowFocus]), so the app-wide reveal, which
/// centres what is focused, leaves these alone; along a row the line moves only as far as it
/// must, keeping the row's margins ([LockedRowFocus.left] on the left, 56 on the right).
class LockedStop extends StatefulWidget {
  const LockedStop({super.key, required this.onTap, required this.builder, this.autofocus = false, this.focusNode, this.onFocusChange});
  final VoidCallback onTap;
  final bool autofocus;
  final FocusNode? focusNode;
  final ValueChanged<bool>? onFocusChange;
  final Widget Function(BuildContext context, bool focused, bool pressed) builder;

  @override
  State<LockedStop> createState() => _LockedStopState();
}

class _LockedStopState extends State<LockedStop> {
  void _alongRow() {
    final line = Scrollable.maybeOf(context, axis: Axis.horizontal);
    final box = context.findRenderObject();
    final view = line?.context.findRenderObject();
    if (line == null || box is! RenderBox || view is! RenderBox || !box.attached) return;
    final u = lockedU(context);
    final margin = (LockedRowFocus.of(context)?.left ?? 104) * u;
    final left = box.localToGlobal(Offset.zero, ancestor: view).dx;
    final right = left + box.size.width;
    final p = line.position;
    double? to;
    if (right > view.size.width - 56 * u) to = p.pixels + right - (view.size.width - 56 * u);
    if (left < margin) to = p.pixels - (margin - left);
    if (to == null) return;
    final at = to.clamp(p.minScrollExtent, p.maxScrollExtent);
    if (Lean.on) {
      p.jumpTo(at);
    } else {
      p.animateTo(at, duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic);
    }
  }

  @override
  Widget build(BuildContext context) => Pressable(
        reveal: false,
        autofocus: widget.autofocus,
        focusNode: widget.focusNode,
        onTap: widget.onTap,
        focusColor: Colors.transparent,
        focusGlow: false,
        onFocusChange: (focused) {
          widget.onFocusChange?.call(focused);
          if (!focused) return;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            LockedRowFocus.of(context)?.onFocus();
            _alongRow();
          });
        },
        builder: widget.builder,
      );
}

/// A card that is dimmed until focused, then full strength. [builder] is given how strong to
/// paint it ([lockedDim] to 1): each card paints its own parts that much see-through (a picture
/// modulated, words in a lighter ink), so no card needs a layer of its own. OK does [onTap].
class LockedDimCard extends StatelessWidget {
  const LockedDimCard({super.key, required this.onTap, required this.builder, this.focusNode, this.onFocusChange});
  final VoidCallback onTap;
  final FocusNode? focusNode;
  final ValueChanged<bool>? onFocusChange;
  final Widget Function(BuildContext context, bool focused, double strength) builder;

  @override
  Widget build(BuildContext context) => LockedStop(
        onTap: onTap,
        focusNode: focusNode,
        onFocusChange: onFocusChange,
        builder: (context, focused, pressed) => TweenAnimationBuilder<double>(
          tween: Tween(end: focused ? 1 : lockedDim),
          duration: Lean.on ? Duration.zero : const Duration(milliseconds: 180),
          builder: (context, a, _) => AnimatedScale(scale: pressed ? .97 : 1, duration: const Duration(milliseconds: 120), child: builder(context, focused, a)),
        ),
      );
}

/// A row's heading, in the ink-to-ember gradient.
class LockedHeading extends StatelessWidget {
  const LockedHeading(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return LockedGradientText(text, style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w800, fontSize: 24 * u, height: 1.25, letterSpacing: 24 * u * -.02));
  }
}

/// One line of words in the ink-to-ember gradient, the gradient spanning the words themselves,
/// painted with them (no mask). A [Text]'s shader is laid in its layer's space, so the words get
/// a layer of their own (a repaint boundary, nothing blended) that starts where they do: else a
/// heading away from the screen's left edge shows only the gradient's far end.
class LockedGradientText extends StatelessWidget {
  const LockedGradientText(this.text, {super.key, required this.style});
  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final box = (TextPainter(text: TextSpan(text: text, style: style), textDirection: TextDirection.ltr, maxLines: 1)..layout()).size;
    final shader = const LinearGradient(colors: emberInkGradientColors, stops: emberGradientStops, begin: Alignment(-1, -.18), end: Alignment(1, .18))
        .createShader(Offset.zero & box);
    return RepaintBoundary(child: Text(text, maxLines: 1, style: style.copyWith(foreground: Paint()..shader = shader)));
  }
}

/// A title's title art (TMDB's logo, Didi: every title as its picture), [maxWidth] x
/// [maxHeight] at most on the board, or its name typed in Plus Jakarta Sans when it has none.
/// [strength] is how strong it is painted (a dimmed card's).
class TitleArt extends StatelessWidget {
  const TitleArt({
    super.key,
    required this.media,
    this.small = false,
    this.strength = 1,
    this.maxWidth,
    this.maxHeight,
    this.fontSize,
    this.alignment = Alignment.bottomLeft,
  });
  final Media media;
  final double strength;

  /// A card's (smaller than a big picture's).
  final bool small;

  /// Overrides of [small]'s sizes, on the board.
  final double? maxWidth, maxHeight, fontSize;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    final maxW = (maxWidth ?? (small ? 200 : 520)) * u, maxH = (maxHeight ?? (small ? 56 : 150)) * u;
    final size = (fontSize ?? (small ? 24 : 64)) * u;
    final typed = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxW),
      child: Text(
        media.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        textAlign: alignment.x == 0 ? TextAlign.center : TextAlign.start,
        style: TextStyle(
          fontFamily: brandTitleFont,
          fontWeight: FontWeight.w800,
          fontSize: size,
          height: 1.02,
          letterSpacing: size * -.02,
          color: const Color(0xFFFFF6EA).withValues(alpha: strength),
          shadows: [Shadow(color: const Color(0x73000000).withValues(alpha: .45 * strength), blurRadius: 10, offset: const Offset(0, 2))],
        ),
      ),
    );
    return FutureBuilder<String?>(
      future: HomeFeed.instance.logo(media),
      builder: (context, snap) {
        final url = snap.data;
        if (url == null) return snap.connectionState == ConnectionState.done ? typed : SizedBox(height: maxH * .6);
        return ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxW, maxHeight: maxH),
          child: CachedNetworkImage(
            imageUrl: url,
            fit: BoxFit.contain,
            alignment: alignment,
            color: strength < 1 ? lockedModulate(strength) : null,
            colorBlendMode: strength < 1 ? BlendMode.modulate : null,
            fadeInDuration: Duration.zero,
            placeholder: (_, _) => SizedBox(height: maxH * .6),
            errorWidget: (_, _, _) => typed,
          ),
        );
      },
    );
  }
}

/// What a card shows of where its title stands with you, at its top right (Didi, 2026-12-17:
/// on every card of a title, wherever it appears): a check once watched, a clock while on
/// Watch later (My List), a heart in Favorites. Small white rounds in a pile, [strength]
/// strong.
class TitleMarks extends StatelessWidget {
  const TitleMarks({super.key, required this.media, this.strength = 1});
  final Media media;
  final double strength;

  static final _changes = LockedChanges([WatchProgress.entries, MyList.saved, Favorites.saved, UpNext.answered]);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _changes,
        builder: (context, _) {
          final marks = [
            // (a show: watched up to its newest episode, Didi's rule; a film: watched)
            if (media.isTv ? UpNext.finishedShow(WatchProgress.find(media)) : WatchProgress.isSeen(media)) (Icons.check_rounded, sunsetInk),
            if (MyList.has(media)) (Icons.schedule_rounded, sunsetInk),
            if (Favorites.has(media)) (Icons.favorite_rounded, const Color(0xFFD8361A)),
          ];
          if (marks.isEmpty) return const SizedBox();
          final u = lockedU(context);
          // (a little pile, Didi 2026-12-17: each round over the one before it, the ones under
          // it peeking out on its left; the check on top, at the corner)
          final size = 26 * u, peek = 11 * u;
          return SizedBox(
            width: size + peek * (marks.length - 1),
            height: size,
            child: Stack(children: [
              for (final (i, (icon, colour)) in marks.reversed.indexed)
                Positioned(
                  left: peek * i,
                  child: Container(
                    width: size,
                    height: size,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      // (solid, so the rounds under it don't show through; dimmed with its card by
                      // going grey, not see-through)
                      color: Color.lerp(const Color(0xFF8A7A80), Colors.white, ((strength - lockedDim) / (1 - lockedDim)).clamp(0.0, 1.0) * .7 + .3),
                      // (a soft edge on its left, so each round shows where it sits on the one under it)
                      boxShadow: i == 0 ? null : [BoxShadow(color: Colors.black.withValues(alpha: .3), offset: Offset(-1.5 * u, 0), blurRadius: 4 * u)],
                    ),
                    child: Icon(icon, size: 16 * u, color: Color.lerp(const Color(0xFF8A7A80), colour, .45 + .55 * strength)),
                  ),
                ),
            ]),
          );
        },
      );
}

/// [sources] as one [Listenable] that is safe to build from: a change made while a frame is
/// being put together (the player saving where you were as it is taken off the screen, say) is
/// passed on once that frame is done, when what listens may rebuild. Kept for the app's life.
class LockedChanges extends ChangeNotifier {
  LockedChanges(List<Listenable> sources) {
    for (final s in sources) {
      s.addListener(_changed);
    }
  }

  bool _waiting = false;

  void _changed() {
    final binding = SchedulerBinding.instance;
    if (binding.schedulerPhase != SchedulerPhase.persistentCallbacks) return notifyListeners();
    if (_waiting) return;
    _waiting = true;
    binding.addPostFrameCallback((_) {
      _waiting = false;
      notifyListeners();
    });
  }
}

/// The space's name, huge and faint behind the page's top left: Plus Jakarta Sans 800 at 188,
/// ink fading to ember across (.22 > .14 > .02) and out downwards (full to 56%, gone by 88%).
/// Both fades are one picture painted as the words' own colour, so the name is one text, with
/// no mask or layer of its own.
class LockedSpaceLabel extends StatefulWidget {
  const LockedSpaceLabel(this.text, {super.key});
  final String text;

  @override
  State<LockedSpaceLabel> createState() => _LockedSpaceLabelState();
}

class _LockedSpaceLabelState extends State<LockedSpaceLabel> {
  static ui.Image? _fade;

  @override
  void initState() {
    super.initState();
    if (_fade == null) _makeFade();
  }

  /// The two fades as a small picture: across, the colour and alpha of the board's gradient;
  /// down, its mask. Stretched over the words when painted.
  void _makeFade() {
    const w = 64, h = 64;
    final px = Uint8List(w * h * 4);
    Color across(double t) => t < .48
        ? Color.lerp(const Color.fromRGBO(42, 10, 2, .22), const Color.fromRGBO(142, 26, 6, .14), t / .48)!
        : Color.lerp(const Color.fromRGBO(142, 26, 6, .14), const Color.fromRGBO(216, 54, 26, .02), (t - .48) / .52)!;
    double down(double t) => t <= .56 ? 1 : (t >= .88 ? 0 : 1 - (t - .56) / .32);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final c = across(x / (w - 1));
        final i = (y * w + x) * 4;
        // (premultiplied: decodeImageFromPixels takes it as rgba8888 and Skia blends it so)
        final a = c.a * down(y / (h - 1));
        px[i] = (c.r * 255 * a).round();
        px[i + 1] = (c.g * 255 * a).round();
        px[i + 2] = (c.b * 255 * a).round();
        px[i + 3] = (a * 255).round();
      }
    }
    ui.decodeImageFromPixels(px, w, h, ui.PixelFormat.rgba8888, (image) {
      _fade = image;
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    final fade = _fade;
    final style = TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w800, fontSize: 188 * u, height: .72, letterSpacing: 188 * u * -.06);
    if (fade == null) return const SizedBox();
    final painter = TextPainter(text: TextSpan(text: widget.text, style: style), textDirection: TextDirection.ltr, maxLines: 1)..layout();
    // (the board's box: the words plus .12em on the right and .24em under them)
    final box = Size(painter.width + 188 * u * .12, painter.height + 188 * u * .24);
    final matrix = Matrix4.diagonal3Values(box.width / fade.width, box.height / fade.height, 1).storage;
    final shader = ImageShader(fade, TileMode.clamp, TileMode.clamp, matrix);
    return IgnorePointer(
      child: SizedBox.fromSize(
        size: box,
        child: Align(alignment: Alignment.topLeft, child: Text(widget.text, maxLines: 1, style: style.copyWith(foreground: Paint()..shader = shader))),
      ),
    );
  }
}
