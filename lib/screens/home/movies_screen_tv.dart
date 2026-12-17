// The Movies screen on a TV, Didi's locked design (2026-12-17, design canvas "Locked designs" >
// Movies screen). On the sunset under one sheet of glass, beside the slim bar: a big faded
// "MOVIES" behind the page, then the rows, a remote stepping the page one row at a time:
//
//   Continue watching   landscape cards with the title art, a white bar and the time left;
//                       focus shows a play button, OK plays
//   Top 10 today        posters with their rank beside them; the focused one grows from the
//                       row's centre line and shows its details
//   Watch later, Recommended for you, Favorites, Finished watching
//                       posters that keep their size; focus shows the details, OK opens a
//                       small menu on the card (Play, Details)
//
// Every title is its title art (TMDB's logo; typed only when a film has none), on a poster with
// no words on it. Every card not focused is dimmed to .55; focus is a soft warm glow. Sizes are
// the 1280 x 720 board's times [lockedU]. Rows with nothing in them are left out.
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/lean.dart';
import '../../core/nav.dart';
import '../../core/theme.dart';
import '../../core/tv_theme.dart';
import '../../data/app_settings.dart';
import '../../data/catalog/tmdb.dart';
import '../../data/playback/watch_progress.dart';
import '../../dpad/dpad_traversal.dart';
import '../../widgets/common.dart';
import '../../widgets/locked_kit.dart';
import '../player/player_page.dart';
import 'home_page.dart';

/// Whether Home is the locked Movies screen: on a TV, in Sunset glass, with the slim bar.
bool get moviesScreenLook => tvLook && VyseColors.sunset && AppSettings.slimBar.value;

/// The Home tab: the locked Movies screen ([moviesScreenLook]), or the Home page it replaces.
class HomeRoot extends StatelessWidget {
  const HomeRoot({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: AppSettings.slimBar,
        builder: (context, _) => moviesScreenLook ? const MoviesScreenTv() : const HomePage(),
      );
}

class MoviesScreenTv extends StatefulWidget {
  const MoviesScreenTv({super.key});

  @override
  State<MoviesScreenTv> createState() => _MoviesScreenTvState();
}

/// Each row's height on the board, from its heading to the next row's heading.
const _continueHeight = 228.0, _topHeight = 408.0, _rowHeight = 310.0;

/// Where a row's heading rests once the page has stepped to it, from the top of the screen.
const _restAt = 60.0;

class _MoviesScreenTvState extends State<MoviesScreenTv> {
  final _scroll = ScrollController();
  final _content = GlobalKey();
  final _top10 = HomeFeed.instance.topMoviesToday();
  final _changes = Listenable.merge([WatchProgress.entries, MyList.items, Favorites.items]);

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Focus came into the row [row] is in: the page steps there (to the very top for the first).
  void _stepTo(BuildContext row, {required bool first}) {
    if (!_scroll.hasClients) return;
    final box = row.findRenderObject(), content = _content.currentContext?.findRenderObject();
    if (box is! RenderBox || content is! RenderBox || !box.attached) return;
    final top = box.localToGlobal(Offset.zero, ancestor: content).dy;
    final to = (first ? 0.0 : top - _restAt * lockedU(context)).clamp(0.0, _scroll.position.maxScrollExtent);
    if ((_scroll.offset - to).abs() < 1) return;
    if (Lean.on) {
      _scroll.jumpTo(to);
    } else {
      _scroll.animateTo(to, duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic);
    }
  }

  static bool _film(Media m) => !m.isTv && !m.anime;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    final screen = MediaQuery.sizeOf(context);
    return ListenableBuilder(
      listenable: _changes,
      builder: (context, _) {
        final entries = WatchProgress.entries.value;
        final going = [for (final e in WatchProgress.continueWatching) if (_film(e.media)) e];
        final finished = [for (final e in entries) if (e.finished && !e.blank && _film(e.media)) e.media];
        final later = [for (final s in MyList.items.value) if (_film(s.media)) s.media];
        final favorites = [for (final s in Favorites.items.value) if (_film(s.media)) s.media];
        final rows = <(double, Widget Function(VoidCallback onFocus, bool first))>[
          if (going.isNotEmpty) (_continueHeight, (onFocus, first) => _ContinueRow(entries: going, onFocus: onFocus, first: first)),
          (_topHeight, (onFocus, first) => _TopRow(films: _top10, onFocus: onFocus, first: first)),
          if (later.isNotEmpty) (_rowHeight, (onFocus, first) => _PosterRow(title: 'Watch later', films: later, onFocus: onFocus, first: first)),
          (_rowHeight, (onFocus, first) => _Recommended(seed: going.firstOrNull?.media ?? finished.firstOrNull, top10: _top10, onFocus: onFocus, first: first)),
          if (favorites.isNotEmpty) (_rowHeight, (onFocus, first) => _PosterRow(title: 'Favorites', films: favorites, onFocus: onFocus, first: first)),
          if (finished.isNotEmpty) (_rowHeight, (onFocus, first) => _PosterRow(title: 'Finished watching', films: finished.take(20).toList(), finished: true, onFocus: onFocus, first: first)),
        ];
        return SingleChildScrollView(
          controller: _scroll,
          // (a remote steps the rows; a wheel or a finger scrolls as usual)
          child: Stack(key: _content, clipBehavior: Clip.none, children: [
            Positioned(left: -20 * u, top: -14 * u, child: const _SpaceLabel('MOVIES')),
            Padding(
              padding: EdgeInsets.only(top: 104 * u),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final (i, (height, row)) in rows.indexed)
                  SizedBox(
                    height: height * u,
                    child: Builder(builder: (rowContext) => row(() => _stepTo(rowContext, first: i == 0), i == 0)),
                  ),
                // (room under the last row, so it too can step up to the top)
                SizedBox(height: screen.height - (_restAt + _rowHeight) * u),
              ]),
            ),
          ]),
        );
      },
    );
  }
}

// ───────────────────────── The space's name ─────────────────────────

/// The space's name, huge and faint behind the page's top left: Plus Jakarta Sans 800 at 188,
/// ink fading to ember across (.22 > .14 > .02) and out downwards (full to 56%, gone by 88%).
/// Both fades are one picture painted as the words' own colour, so the name is one text, with
/// no mask or layer of its own.
class _SpaceLabel extends StatefulWidget {
  const _SpaceLabel(this.text);
  final String text;

  @override
  State<_SpaceLabel> createState() => _SpaceLabelState();
}

class _SpaceLabelState extends State<_SpaceLabel> {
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

// ───────────────────────── Rows ─────────────────────────

/// A row's heading over its line of cards, the line [lineHeight] tall, [gap] under the heading,
/// its first card [left] in from the screen's left (the board's sizes).
class _Line extends StatefulWidget {
  const _Line({
    required this.title,
    required this.count,
    required this.item,
    required this.onFocus,
    required this.lineHeight,
    this.gap = 12,
    this.spacing = 18,
    this.left = 104,
    this.padLeft,
  });
  final String title;
  final int count;
  final Widget Function(BuildContext context, int i) item;
  final VoidCallback onFocus;
  final double lineHeight, gap, spacing, left;

  /// Where the line starts, when cards carry something to their left (the Top 10's numbers).
  final double? padLeft;

  @override
  State<_Line> createState() => _LineState();
}

class _LineState extends State<_Line> {
  final _line = ScrollController();

  @override
  void dispose() {
    _line.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return LockedRowFocus(
      onFocus: widget.onFocus,
      left: widget.left,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: EdgeInsets.only(left: 104 * u), child: LockedHeading(widget.title)),
        SizedBox(height: widget.gap * u),
        SizedBox(
          height: widget.lineHeight * u,
          child: DpadRail(
            child: ListView.separated(
              controller: _line,
              scrollDirection: Axis.horizontal,
              // (room for the glow round the focused card)
              clipBehavior: Clip.none,
              padding: EdgeInsets.fromLTRB((widget.padLeft ?? widget.left) * u, 0, 56 * u, 0),
              itemCount: widget.count,
              separatorBuilder: (_, _) => SizedBox(width: widget.spacing * u),
              itemBuilder: widget.item,
            ),
          ),
        ),
      ]),
    );
  }
}

/// Continue watching: films started and not finished, newest first. OK plays on from where you
/// left it.
class _ContinueRow extends StatelessWidget {
  const _ContinueRow({required this.entries, required this.onFocus, required this.first});
  final List<WatchEntry> entries;
  final VoidCallback onFocus;
  final bool first;

  @override
  Widget build(BuildContext context) => _Line(
        title: 'Continue watching',
        count: entries.length,
        lineHeight: 144 + 8 + 24,
        onFocus: onFocus,
        item: (context, i) => _ContinueCard(entry: entries[i], autofocus: first && i == 0),
      );
}

class _ContinueCard extends StatelessWidget {
  const _ContinueCard({required this.entry, required this.autofocus});
  final WatchEntry entry;
  final bool autofocus;

  static String _left(Duration d) {
    final m = (d.inSeconds / 60).ceil().clamp(1, 1 << 20);
    return m >= 60 ? '${m ~/ 60} h ${(m % 60).toString().padLeft(2, '0')} left' : '$m min left';
  }

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    final m = entry.media;
    final url = m.backdrop('w780');
    final radius = BorderRadius.circular(14 * u);
    return SizedBox(
      width: 256 * u,
      child: _Autofocus(
        on: autofocus,
        builder: (node) => LockedDimCard(
          focusNode: node,
          onTap: () => openPlayer(context, m),
          builder: (context, focused, a) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              height: 144 * u,
              decoration: BoxDecoration(borderRadius: radius, boxShadow: focused ? lockedGlow(u) : const [], color: lockedShade.withValues(alpha: a)),
              child: ClipRRect(
                borderRadius: radius,
                child: Stack(fit: StackFit.expand, children: [
                  if (url != null) _Picture(url: url, strength: a, width: 256),
                  Scrim.bottom(color: lockedNight, alphas: [.55 * a, 0], stops: const [0, .55]),
                  Positioned(left: 14 * u, bottom: 22 * u, child: TitleArt(media: m, strength: a, maxWidth: 170, maxHeight: 44, fontSize: 20)),
                  Positioned(left: 14 * u, right: 14 * u, bottom: 9 * u, child: _Bar(fraction: entry.fraction, strength: a)),
                  if (focused) const Align(alignment: Alignment(0, -.12), child: _PlayDisc()),
                ]),
              ),
            ),
            SizedBox(height: 8 * u),
            Text(_left(entry.left), style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w600, fontSize: 14 * u, height: 1.5, color: sunsetInk.withValues(alpha: .72 * a))),
          ]),
        ),
      ),
    );
  }
}

/// How far you are: white on a faint white track.
class _Bar extends StatelessWidget {
  const _Bar({required this.fraction, required this.strength});
  final double fraction, strength;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    final r = BorderRadius.circular(4 * u);
    return Container(
      height: 4 * u,
      decoration: BoxDecoration(borderRadius: r, color: Colors.white.withValues(alpha: .3 * strength)),
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: fraction.clamp(0.0, 1.0),
        child: DecoratedBox(decoration: BoxDecoration(borderRadius: r, color: Colors.white.withValues(alpha: strength))),
      ),
    );
  }
}

/// The white round play button on a focused Continue watching card.
class _PlayDisc extends StatelessWidget {
  const _PlayDisc();

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return Container(
      width: 52 * u,
      height: 52 * u,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white.withValues(alpha: .92),
        boxShadow: [BoxShadow(color: const Color(0x4D000000), offset: Offset(0, 6 * u), blurRadius: 18 * u)],
      ),
      child: Icon(Icons.play_arrow_rounded, color: sunsetInk, size: 32 * u),
    );
  }
}

/// "Top 10 in Canada today": the ten most watched films today, each with its rank beside it.
class _TopRow extends StatelessWidget {
  const _TopRow({required this.films, required this.onFocus, required this.first});
  final Future<List<Media>> films;
  final VoidCallback onFocus;
  final bool first;

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Media>>(
        future: films,
        builder: (context, snap) {
          final list = (snap.data ?? const <Media>[]).take(10).toList();
          if (list.isEmpty) return const SizedBox();
          return _Line(
            title: 'Top 10 in Canada today',
            count: list.length,
            // (the focused card, 315 tall, sits 40 under the heading's top: 30 of heading, 10 of gap)
            lineHeight: 315,
            gap: 10,
            spacing: 0,
            left: 144,
            padLeft: 144 - _TopCard.numberRoom,
            onFocus: onFocus,
            item: (context, i) => _TopCard(media: list[i], rank: i + 1, autofocus: first && i == 0),
          );
        },
      );
}

/// A Top 10 poster with its rank: 150 x 225, growing to 210 x 315 from the row's centre line
/// as it is focused, its details then shown on it. The number sits left of the card, touching
/// it (2 apart), its foot on the card's foot.
class _TopCard extends StatelessWidget {
  const _TopCard({required this.media, required this.rank, required this.autofocus});
  final Media media;
  final int rank;
  final bool autofocus;

  /// The room each card keeps on its left for its number (the board's 70 between cards).
  static const numberRoom = 70.0;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return _Autofocus(
      on: autofocus,
      builder: (node) => _PosterCard(
        media: media,
        focusNode: node,
        grows: true,
        leading: (focused, grown, cardHeight) => SizedBox(
          width: numberRoom * u,
          height: 315 * u,
          child: CustomPaint(painter: _RankPainter(rank: rank, foot: (315 * u + cardHeight) / 2, u: u, alpha: .5 + .25 * grown)),
        ),
      ),
    );
  }
}

/// A rank number: Plus Jakarta Sans 800 at 64, in the ember gradient top to bottom, its right
/// side 2 off the card and its baseline on [foot].
class _RankPainter extends CustomPainter {
  _RankPainter({required this.rank, required this.foot, required this.u, required this.alpha});
  final int rank;
  final double foot, u, alpha;

  @override
  void paint(Canvas canvas, Size size) {
    final h = 64 * u;
    final shader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [for (final c in const [Color(0xFF8E1A06), Color(0xFFD8361A), Color(0xFFFF7A2E)]) c.withValues(alpha: alpha)],
      stops: const [0, .55, 1],
    ).createShader(Rect.fromLTWH(0, 0, 1, h));
    final tp = TextPainter(
      text: TextSpan(
        text: '$rank',
        style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w800, fontSize: h, height: 1, letterSpacing: h * -.06, foreground: Paint()..shader = shader),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final baseline = tp.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    canvas.save();
    // (the shader's 0..64 runs from the number's top line to its baseline)
    canvas.translate(size.width - 2 * u - tp.width, foot - h);
    tp.paint(canvas, Offset(0, h - baseline));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_RankPainter old) => old.rank != rank || old.foot != foot || old.alpha != alpha || old.u != u;
}

/// "Recommended for you": films like the one you're watching (or last finished, or today's
/// number one), without what you've seen.
class _Recommended extends StatelessWidget {
  const _Recommended({required this.seed, required this.top10, required this.onFocus, required this.first});
  final Media? seed;
  final Future<List<Media>> top10;
  final VoidCallback onFocus;
  final bool first;

  Future<List<Media>> _films() async {
    final from = seed ?? (await top10).firstOrNull;
    if (from == null) return const [];
    final list = await HomeFeed.instance.because(from);
    return [for (final m in list) if (!m.isTv && !WatchProgress.isSeen(m)) m].take(20).toList();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Media>>(
        // (asked again only when the seed changes)
        key: ValueKey(seed?.key),
        future: _films(),
        builder: (context, snap) {
          final list = snap.data ?? const <Media>[];
          if (list.isEmpty) return const SizedBox();
          return _PosterRow(title: 'Recommended for you', films: list, onFocus: onFocus, first: first);
        },
      );
}

/// A row of posters that keep their size: Watch later, Recommended for you, Favorites,
/// Finished watching (with a check on each).
class _PosterRow extends StatelessWidget {
  const _PosterRow({required this.title, required this.films, required this.onFocus, required this.first, this.finished = false});
  final String title;
  final List<Media> films;
  final VoidCallback onFocus;
  final bool first, finished;

  @override
  Widget build(BuildContext context) => _Line(
        title: title,
        count: films.length,
        lineHeight: 225,
        onFocus: onFocus,
        item: (context, i) => _Autofocus(
          on: first && i == 0,
          builder: (node) => _PosterCard(media: films[i], focusNode: node, finished: finished),
        ),
      );
}

/// Gives the first card on the screen its focus as the screen opens (a node it asks for once).
class _Autofocus extends StatefulWidget {
  const _Autofocus({required this.on, required this.builder});
  final bool on;
  final Widget Function(FocusNode? node) builder;

  @override
  State<_Autofocus> createState() => _AutofocusState();
}

class _AutofocusState extends State<_Autofocus> {
  final _node = FocusNode(debugLabel: 'movies:first');

  @override
  void initState() {
    super.initState();
    if (!widget.on) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // (only when nothing on the screen has it yet: the bar keeps focus it was given)
      final now = FocusManager.instance.primaryFocus;
      if (mounted && (now == null || now.context == null || !now.context!.mounted || now == FocusManager.instance.rootScope)) _node.requestFocus();
    });
  }

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_node);
}

// ───────────────────────── Posters ─────────────────────────

/// A poster: the film's poster with no words on it, its title art at the bottom left, dimmed
/// until focused. Focused: full strength, the soft glow, and its details line under the title
/// art. OK opens the card's menu (Play, Details); OK on Play plays. [grows]: a Top 10
/// card, which grows as it is focused, with [leading] (its number) on its left.
class _PosterCard extends StatefulWidget {
  const _PosterCard({required this.media, this.focusNode, this.grows = false, this.finished = false, this.leading});
  final Media media;
  final FocusNode? focusNode;
  final bool grows, finished;
  final Widget Function(bool focused, double grown, double cardHeight)? leading;

  @override
  State<_PosterCard> createState() => _PosterCardState();
}

class _PosterCardState extends State<_PosterCard> {
  FocusNode? _own;
  FocusNode get _card => widget.focusNode ?? (_own ??= FocusNode(debugLabel: 'movies:card'));
  final _play = FocusNode(debugLabel: 'movies:menu');
  bool _menu = false;

  @override
  void dispose() {
    _own?.dispose();
    _play.dispose();
    super.dispose();
  }

  void _open() {
    setState(() => _menu = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _play.requestFocus();
    });
  }

  /// Closes the menu; [refocus]: back onto the card (Back pressed), not where focus went.
  void _close({bool refocus = false}) {
    if (!_menu) return;
    setState(() => _menu = false);
    if (refocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _card.requestFocus();
      });
    }
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.escape || k == LogicalKeyboardKey.goBack || k == LogicalKeyboardKey.backspace) {
      _close(refocus: true);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return LockedDimCard(
      focusNode: _card,
      onTap: _open,
      builder: (context, focused, a) {
        // (how far it has grown, with its strength: a Top 10 card grows as it brightens)
        final grown = widget.grows ? ((a - lockedDim) / (1 - lockedDim)).clamp(0.0, 1.0) : 0.0;
        final open = _menu;
        final w = (150 + 60 * grown) * u, h = (225 + 90 * grown) * u;
        final strength = open ? 1.0 : a;
        final lit = focused || open;
        final radius = BorderRadius.circular((16 + 2 * grown) * u);
        final card = Container(
          width: w,
          height: h,
          decoration: BoxDecoration(borderRadius: radius, boxShadow: lit ? lockedGlow(u) : const [], color: lockedShade.withValues(alpha: strength)),
          child: ClipRRect(
            borderRadius: radius,
            child: Stack(fit: StackFit.expand, children: [
              _Poster(media: widget.media, strength: strength, width: widget.grows ? 210 : 150),
              if (open)
                _Menu(media: widget.media, play: _play, onKey: _onKey, onLeave: _close)
              else ...[
                Scrim.bottom(color: lockedNight, alphas: [(lit ? .78 : .6) * strength, 0], stops: [0, lit ? .58 : .62]),
                Positioned(
                  left: (lit ? 14 + 2 * grown : 12) * u,
                  right: (lit ? 14 + 2 * grown : 12) * u,
                  bottom: (lit ? 14 + 2 * grown : 12) * u,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    TitleArt(
                      media: widget.media,
                      strength: strength,
                      maxWidth: (lit ? 122 + 60 * grown : 126),
                      maxHeight: (lit ? 50 + 20 * grown : 44),
                      fontSize: lit ? 22 + 8 * grown : 18,
                    ),
                    if (lit) ...[
                      SizedBox(height: (7 + grown) * u),
                      _Facts(media: widget.media, genre: widget.grows, size: 11 + grown),
                    ],
                  ]),
                ),
              ],
              if (widget.finished && !open) Positioned(right: 8 * u, top: 8 * u, child: _Check(strength: strength)),
            ]),
          ),
        );
        final leading = widget.leading;
        if (leading == null) return card;
        return Row(mainAxisSize: MainAxisSize.min, children: [leading(focused, grown, h), card]);
      },
    );
  }
}

/// The poster with no words on it (TMDB's; the usual poster until it's known or when there's
/// none), [strength] strong.
class _Poster extends StatelessWidget {
  const _Poster({required this.media, required this.strength, required this.width});
  final Media media;
  final double strength;

  /// How wide it is shown at most, on the board (what it is decoded at).
  final double width;

  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
        future: HomeFeed.instance.textlessPoster(media, size: 'w500'),
        builder: (context, snap) {
          final url = snap.data ?? (snap.connectionState == ConnectionState.done ? media.poster('w500') : null);
          if (url == null) return const SizedBox();
          return _Picture(url: url, strength: strength, width: width);
        },
      );
}

/// A picture filling its card, [strength] strong.
class _Picture extends StatelessWidget {
  const _Picture({required this.url, required this.strength, required this.width});
  final String url;
  final double strength, width;

  @override
  Widget build(BuildContext context) => CachedNetworkImage(
        imageUrl: url,
        fit: BoxFit.cover,
        color: lockedModulate(strength),
        colorBlendMode: BlendMode.modulate,
        memCacheWidth: (width * lockedU(context) * MediaQuery.devicePixelRatioOf(context)).round(),
        fadeInDuration: Duration.zero,
        placeholder: (_, _) => const SizedBox(),
        errorWidget: (_, _, _) => const SizedBox(),
      );
}

/// A focused card's details: year · length · genre (Top 10 only) · ★ rating. The length and
/// genre come with the film's details, asked as it is focused.
class _Facts extends StatelessWidget {
  const _Facts({required this.media, required this.genre, required this.size});
  final Media media;
  final bool genre;
  final double size;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return FutureBuilder<MediaDetails>(
      future: HomeFeed.instance.details(media),
      builder: (context, snap) {
        final d = snap.data;
        final runtime = d?.runtime;
        final words = [
          ?media.year,
          if (runtime != null && runtime > 0) runtime >= 60 ? '${runtime ~/ 60} h ${(runtime % 60).toString().padLeft(2, '0')}' : '$runtime min',
          if (genre && d != null && d.genres.isNotEmpty) d.genres.first,
          if (media.rating > 0) '★ ${media.rating.toStringAsFixed(1)}',
        ].join(' · ');
        return Text(
          words,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w600, fontSize: size * u, height: 1.3, color: Colors.white.withValues(alpha: .9)),
        );
      },
    );
  }
}

/// Finished watching's check, at a card's top right.
class _Check extends StatelessWidget {
  const _Check({required this.strength});
  final double strength;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return Container(
      width: 26 * u,
      height: 26 * u,
      decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: .92 * strength)),
      child: Icon(Icons.check_rounded, size: 17 * u, color: sunsetInk.withValues(alpha: strength)),
    );
  }
}

// ───────────────────────── The card's menu ─────────────────────────

/// What OK opens on a poster: the card darkened, its title art at the top, and Play and
/// Details under it. Back closes it, onto the card; leaving it (up, down, to another card)
/// closes it too.
class _Menu extends StatelessWidget {
  const _Menu({required this.media, required this.play, required this.onKey, required this.onLeave});
  final Media media;
  final FocusNode play;
  final FocusOnKeyEventCallback onKey;
  final VoidCallback onLeave;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return Focus(
      skipTraversal: true,
      onKeyEvent: onKey,
      onFocusChange: (inside) {
        if (!inside) onLeave();
      },
      child: Stack(fit: StackFit.expand, children: [
        const ColoredBox(color: Color.fromRGBO(20, 8, 30, .62)),
        Positioned(left: 14 * u, right: 14 * u, top: 18 * u, child: Center(child: TitleArt(media: media, maxWidth: 122, maxHeight: 48, fontSize: 18, alignment: Alignment.topCenter))),
        Positioned(
          left: 0,
          right: 0,
          bottom: 16 * u,
          child: DpadRail(
            axis: Axis.vertical,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              _MenuButton(icon: Icons.play_arrow_rounded, label: 'Play', focusNode: play, onTap: () => openPlayer(context, media)),
              SizedBox(height: 8 * u),
              _MenuButton(icon: Icons.info_outline_rounded, label: 'Details', onTap: () => openDetails(context, media)),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// A button on a card's menu: 122 wide, white when focused, a white wash when not.
class _MenuButton extends StatelessWidget {
  const _MenuButton({required this.icon, required this.label, required this.onTap, this.focusNode});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return Pressable(
      reveal: false,
      focusNode: focusNode,
      onTap: onTap,
      focusColor: Colors.transparent,
      focusGlow: false,
      builder: (context, focused, pressed) {
        final ink = focused ? sunsetInk : Colors.white;
        return Container(
          width: 122 * u,
          padding: EdgeInsets.symmetric(horizontal: 12 * u, vertical: 8 * u),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11 * u),
            color: focused ? Colors.white : Colors.white.withValues(alpha: .2),
          ),
          child: Row(children: [
            Icon(icon, size: 17 * u, color: ink),
            SizedBox(width: 8 * u),
            Text(label, style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w700, fontSize: 14 * u, height: 1.25, color: ink)),
          ]),
        );
      },
    );
  }
}
