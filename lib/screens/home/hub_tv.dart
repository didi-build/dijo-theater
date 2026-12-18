part of 'movies_screen_tv.dart';

// The Hub on a TV, Didi's locked design (2026-12-18, design canvas "Locked designs" > Hub, bento
// K2): the lobby, on every launch after Who's watching and from the slim bar's Hub. One TV
// screen, nothing scrolls:
//
//   left    Continue watching, films and episodes together, newest first: the latest as one
//           big card, the rest as small cards in a row under it that slides along. OK plays.
//   right   the spaces, stacked: Movies and TV Shows, each a dark gradient with a fan of three
//           of its posters and its name. OK opens the space.
//
// Nothing started yet: the left is a light glass panel ("Nothing to continue yet") and focus
// starts on Movies. Every card or tile not focused is at .55; focus is the soft warm glow.

/// The Hub ([moviesScreenLook]): opens [onSpace] with a space's section id ('movies', 'tv').
class HubTv extends StatefulWidget {
  const HubTv({super.key, required this.onSpace});
  final ValueChanged<String> onSpace;

  @override
  State<HubTv> createState() => _HubTvState();
}

class _HubTvState extends State<HubTv> {
  static final _changes = LockedChanges([WatchProgress.entries, UpNext.answered]);
  final _line = ScrollController();

  @override
  void initState() {
    super.initState();
    // shows watched to the end of an episode: the one after, asked for where it isn't known yet
    WatchProgress.entries.addListener(_lookUp);
    _lookUp();
  }

  void _lookUp() => UpNext.lookUp(WatchProgress.entries.value);

  @override
  void dispose() {
    WatchProgress.entries.removeListener(_lookUp);
    _line.dispose();
    super.dispose();
  }

  /// Films and shows (not anime) in Continue watching, newest first; a show watched to the end
  /// of an episode with the next one out comes with it ("New: S3 · E1").
  static List<({WatchEntry entry, PlayerEpisode? next})> _going() => [
        for (final e in WatchProgress.entries.value)
          if (!e.media.anime)
            if (e.inContinue) (entry: e, next: null) else if (e.media.isTv ? UpNext.of(e) : null case final next?) (entry: e, next: next),
      ];

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return ListenableBuilder(
      listenable: _changes,
      builder: (context, _) {
        final going = _going();
        final rest = going.skip(1).toList();
        return Stack(clipBehavior: Clip.none, children: [
          if (going.isEmpty)
            Positioned(left: 104 * u, top: 56 * u, width: 680 * u, height: 624 * u, child: const _NothingYet())
          else ...[
            Positioned(left: 104 * u, top: 40 * u, child: const LockedHeading('Continue watching')),
            Positioned(
              left: 104 * u,
              top: 86 * u,
              width: 680 * u,
              height: 370 * u,
              child: _Autofocus(on: true, builder: (node) => _HubCard(item: going.first, big: true, focusNode: node)),
            ),
            if (rest.isNotEmpty)
              Positioned(
                left: 104 * u,
                top: 480 * u,
                width: 680 * u,
                height: (122 + 7 + 22) * u,
                // (three show; the row slides along for more, cut at the column's right edge,
                // with room past it so the line moves only as the next card needs it)
                child: ClipRect(
                  clipper: _RightEdge(),
                  child: OverflowBox(
                    alignment: Alignment.centerLeft,
                    minWidth: (680 + 56) * u,
                    maxWidth: (680 + 56) * u,
                    child: LockedRowFocus(
                      left: 0,
                      onFocus: () {},
                      child: DpadRail(
                        child: ListView.separated(
                          controller: _line,
                          scrollDirection: Axis.horizontal,
                          clipBehavior: Clip.none,
                          padding: EdgeInsets.only(right: 56 * u),
                          itemCount: rest.length,
                          separatorBuilder: (_, _) => SizedBox(width: 16 * u),
                          itemBuilder: (context, i) => SizedBox(width: 216 * u, child: _HubCard(item: rest[i], big: false)),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
          // the spaces: a grid lined up with Continue watching (40 to 627); Live TV, Manga and
          // Music are Coming soon, seen but not reached
          Positioned(
            left: 808 * u,
            top: 40 * u,
            width: 200 * u,
            height: 185 * u,
            child: _Autofocus(
              on: going.isEmpty,
              builder: (node) => _SpaceTile(focusNode: node, name: 'Movies', color: const Color(0xFFB8321A), icon: _Icons.movies, onTap: () => widget.onSpace('movies')),
            ),
          ),
          Positioned(
            left: 1024 * u,
            top: 40 * u,
            width: 200 * u,
            height: 185 * u,
            child: _SpaceTile(name: 'TV Shows', color: const Color(0xFF6A2058), icon: _Icons.tv, onTap: () => widget.onSpace('tv')),
          ),
          Positioned(left: 808 * u, top: 241 * u, width: 200 * u, height: 185 * u, child: _SoonTile(name: 'Live TV', color: const Color(0xFF2E7A5A), icon: _Icons.live)),
          Positioned(left: 1024 * u, top: 241 * u, width: 200 * u, height: 185 * u, child: _SoonTile(name: 'Manga', color: const Color(0xFF7A5A1A), icon: _Icons.manga)),
          Positioned(left: 808 * u, top: 442 * u, width: 416 * u, height: 185 * u, child: const _MusicSoon()),
        ]);
      },
    );
  }
}

/// Cuts the small cards' row at the column's right edge only: the focused card's glow still
/// shows above, below and to the left.
class _RightEdge extends CustomClipper<Rect> {
  @override
  Rect getClip(Size size) => Rect.fromLTRB(-200, -200, size.width, size.height + 200);

  @override
  bool shouldReclip(_RightEdge old) => false;
}

/// A Continue watching card on the Hub: the latest [big] (680 x 370, its line on the picture),
/// or a small one (216 x 122, its line under it). The title art, a "Film" or "Show" tag, a white
/// bar (none for a new episode); focused: the play button. OK plays.
class _HubCard extends StatelessWidget {
  const _HubCard({required this.item, required this.big, this.focusNode});
  final ({WatchEntry entry, PlayerEpisode? next}) item;
  final bool big;
  final FocusNode? focusNode;

  /// "S2 · E5 · The Low Water · 22 min left" (the big card names the episode), "22 min left" for
  /// a film, "New: S3 · E1" for a show's next episode.
  String get _line {
    final e = item.entry, n = item.next;
    if (n != null) return 'New: S${n.season} · E${n.number}';
    final name = e.episodeName;
    return [
      if (e.media.isTv && e.season != null && e.episode != null) 'S${e.season} · E${e.episode}',
      if (big && e.media.isTv && name != null && name.isNotEmpty) name,
      _ContinueCard._left(e.left),
    ].join(' · ');
  }

  void _play(BuildContext context) {
    final e = item.entry, n = item.next;
    final episode = n ?? (e.season != null && e.episode != null ? PlayerEpisode(season: e.season!, number: e.episode!, name: e.episodeName) : null);
    openPlayer(context, e.media, episode: episode);
  }

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    final m = item.entry.media;
    final url = m.backdrop(big ? 'w1280' : 'w780');
    final radius = BorderRadius.circular((big ? 20 : 14) * u);
    final bar = item.next == null;
    return LockedDimCard(
      focusNode: focusNode,
      onTap: () => _play(context),
      builder: (context, focused, a) {
        final picture = Container(
          height: big ? null : 122 * u,
          decoration: BoxDecoration(borderRadius: radius, boxShadow: focused ? lockedGlow(u) : const [], color: lockedShade.withValues(alpha: a)),
          child: ClipRRect(
            borderRadius: radius,
            child: Stack(fit: StackFit.expand, children: [
              if (url != null) _Picture(url: url, strength: a, width: big ? 680 : 216),
              Scrim.bottom(color: lockedNight, alphas: [(big ? .75 : .6) * a, 0], stops: [0, big ? .6 : .55]),
              Positioned(right: 10 * u, top: 10 * u, child: _Tag(text: m.isTv ? 'Show' : 'Film', strength: a)),
              if (focused) Align(alignment: Alignment(0, big ? -.2 : -.16), child: _PlayDisc(size: big ? 60 : 46)),
              if (big)
                Positioned(
                  left: 24 * u,
                  right: 24 * u,
                  bottom: (bar ? 34 : 22) * u,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    TitleArt(media: m, strength: a, maxWidth: 440, maxHeight: 110, fontSize: 44),
                    SizedBox(height: 8 * u),
                    Text(_line, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w700, fontSize: 15 * u, height: 1.4, color: Colors.white.withValues(alpha: .9 * a))),
                  ]),
                ),
              if (big && bar) Positioned(left: 24 * u, right: 24 * u, bottom: 16 * u, child: _Bar(fraction: item.entry.fraction, strength: a)),
              if (!big) ...[
                Positioned(left: 12 * u, bottom: (bar ? 24 : 12) * u, child: TitleArt(media: m, strength: a, maxWidth: 160, maxHeight: 40, fontSize: 18)),
                if (bar) Positioned(left: 12 * u, right: 12 * u, bottom: 8 * u, child: _Bar(fraction: item.entry.fraction, strength: a)),
              ],
            ]),
          ),
        );
        if (big) return picture;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          picture,
          SizedBox(height: 7 * u),
          Text(_line, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w700, fontSize: 13 * u, height: 1.5, color: sunsetInk.withValues(alpha: .72 * a))),
        ]);
      },
    );
  }
}

/// "Film" or "Show", small, on a dark wash in a card's top right corner.
class _Tag extends StatelessWidget {
  const _Tag({required this.text, required this.strength});
  final String text;
  final double strength;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 8 * u, vertical: 3 * u),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(7 * u), color: lockedNight.withValues(alpha: .45 * strength)),
      child: Text(text, style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w800, fontSize: 11 * u, height: 1.3, color: Colors.white.withValues(alpha: strength))),
    );
  }
}

/// A space's tile (C2): its own gradient, its name top left, its line icon oversized and
/// bleeding off the bottom right as a soft watermark. OK opens the space.
class _SpaceTile extends StatelessWidget {
  const _SpaceTile({required this.name, required this.color, required this.icon, required this.onTap, this.focusNode});
  final String name;
  final Color color;
  final List<_Stroke> icon;
  final VoidCallback onTap;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => Focus(
        canRequestFocus: false,
        skipTraversal: true,
        // the tiles below are Coming soon, so Down stays put rather than jumping to the cards
        onKeyEvent: (_, e) => e is! KeyUpEvent && e.logicalKey == LogicalKeyboardKey.arrowDown ? KeyEventResult.handled : KeyEventResult.ignored,
        child: LockedDimCard(
          focusNode: focusNode,
          onTap: onTap,
          builder: (context, focused, a) => _TileFace(name: name, color: color, icon: icon, strength: focused ? 1 : lockedDim, words: a, glow: focused),
        ),
      );
}

/// A space that is coming: seen at .32 with a "Coming soon" tag, never focused (v1).
class _SoonTile extends StatelessWidget {
  const _SoonTile({required this.name, required this.color, required this.icon});
  final String name;
  final Color color;
  final List<_Stroke> icon;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return Stack(fit: StackFit.expand, children: [
      _TileFace(name: name, color: color, icon: icon, strength: _soon, words: _soon, glow: false),
      Positioned(left: 20 * u, bottom: 10 * u, child: const _SoonTag(small: true)),
    ]);
  }
}

/// How strong a Coming soon tile is painted.
const _soon = .32;

/// A tile's face: the gradient ([strength] strong; only two pictures of it on a TV, so it
/// changes in one step), the watermark icon and the name ([words] strong, which may ease).
class _TileFace extends StatelessWidget {
  const _TileFace({required this.name, required this.color, required this.icon, required this.strength, required this.words, required this.glow});
  final String name;
  final Color color;
  final List<_Stroke> icon;
  final double strength, words;
  final bool glow;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    final radius = BorderRadius.circular(20 * u);
    return Container(
      decoration: BoxDecoration(borderRadius: radius, boxShadow: glow ? lockedGlow(u) : const []),
      child: ClipRRect(
        borderRadius: radius,
        child: Stack(fit: StackFit.expand, children: [
          _TileGround(color: color, strength: strength),
          Positioned(
            right: -26 * u,
            bottom: -30 * u,
            width: 150 * u,
            height: 150 * u,
            child: CustomPaint(painter: _LinePainter(icon, Colors.white.withValues(alpha: .28 * words), 2.4)),
          ),
          Positioned(
            left: 20 * u,
            top: 18 * u,
            child: Text(name, style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w800, fontSize: 28 * u, height: 1, letterSpacing: -.03 * 28 * u, color: Colors.white.withValues(alpha: words))),
          ),
        ]),
      ),
    );
  }
}

/// A tile's gradient, [color] to the night plum, drawn from a picture of itself on a TV.
class _TileGround extends StatelessWidget {
  const _TileGround({required this.color, required this.strength});
  final Color color;
  final double strength;

  @override
  Widget build(BuildContext context) => GradientBox(
        gradient: LinearGradient(
          begin: const Alignment(-.8, -1),
          end: const Alignment(.8, 1),
          colors: [color.withValues(alpha: strength), const Color(0xFF2A0A12).withValues(alpha: strength)],
        ),
      );
}

/// "Coming soon", small, on a white wash with a thin white edge.
class _SoonTag extends StatelessWidget {
  const _SoonTag({this.small = false});
  final bool small;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: (small ? 7 : 8) * u, vertical: 3 * u),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(7 * u),
        color: Colors.white.withValues(alpha: .2),
        border: Border.all(color: Colors.white.withValues(alpha: .35), width: u),
      ),
      child: Text('Coming soon', style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w800, fontSize: (small ? 10 : 11) * u, height: 1.3, color: Colors.white)),
    );
  }
}

/// Music, coming: a paused track (cover with a note, "Paused · Track name · Artist", a seek bar
/// with its marker, previous / play / next), the start of a future now-playing widget.
class _MusicSoon extends StatelessWidget {
  const _MusicSoon();

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    final radius = BorderRadius.circular(20 * u);
    const a = _soon;
    final white = Colors.white.withValues(alpha: a);
    final small = TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w700, color: Colors.white.withValues(alpha: .7 * a));
    return ClipRRect(
      borderRadius: radius,
      child: Stack(fit: StackFit.expand, children: [
        const _TileGround(color: Color(0xFF2F5A8E), strength: a),
        Padding(
          padding: EdgeInsets.all(18 * u),
          child: Row(children: [
            Container(
              width: 149 * u,
              height: 149 * u,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14 * u),
                gradient: LinearGradient(begin: const Alignment(-.8, -1), end: const Alignment(.8, 1), colors: [const Color(0xFF4A7AC0).withValues(alpha: a), const Color(0xFF1D2A50).withValues(alpha: a)]),
              ),
              alignment: Alignment.center,
              child: SizedBox(width: 56 * u, height: 56 * u, child: CustomPaint(painter: _LinePainter(_Icons.note, white, 3))),
            ),
            SizedBox(width: 18 * u),
            Expanded(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('Music', style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w800, fontSize: 22 * u, height: 1, letterSpacing: -.02 * 22 * u, color: white)),
                SizedBox(height: 6 * u),
                Text('Paused · Track name · Artist', maxLines: 1, overflow: TextOverflow.ellipsis, style: small.copyWith(fontSize: 13 * u, height: 1.3, color: Colors.white.withValues(alpha: .75 * a))),
                SizedBox(height: 10 * u),
                _Bar(fraction: .38, strength: a, ring: false),
                SizedBox(height: 6 * u),
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  Text('1:24', style: small.copyWith(fontSize: 11 * u, height: 1.2)),
                  Text('3:41', style: small.copyWith(fontSize: 11 * u, height: 1.2)),
                ]),
                SizedBox(height: 8 * u),
                Row(children: [
                  Icon(Icons.skip_previous_rounded, size: 24 * u, color: white),
                  SizedBox(width: 16 * u),
                  Container(
                    width: 40 * u,
                    height: 40 * u,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: white),
                    child: Icon(Icons.play_arrow_rounded, size: 24 * u, color: sunsetInk.withValues(alpha: a)),
                  ),
                  SizedBox(width: 16 * u),
                  Icon(Icons.skip_next_rounded, size: 24 * u, color: white),
                ]),
              ]),
            ),
          ]),
        ),
        Positioned(right: 10 * u, top: 10 * u, child: const _SoonTag()),
      ]),
    );
  }
}

/// A part of a line icon: a path on a 64 board, stroked (or [fill]ed).
typedef _Stroke = ({Path path, bool fill});

/// The spaces' line icons (the board's drawings, on a 64 x 64 board).
abstract final class _Icons {
  static _Stroke _p(String d, {bool fill = false}) => (path: svgPathOf(d), fill: fill);
  static _Stroke _box(double x, double y, double w, double h, double r) => (path: Path()..addRRect(RRect.fromLTRBR(x, y, x + w, y + h, Radius.circular(r))), fill: false);
  static _Stroke _dot(double x, double y, double r, {bool fill = false}) => (path: Path()..addOval(Rect.fromCircle(center: Offset(x, y), radius: r)), fill: fill);

  /// A clapperboard with a play mark.
  static final movies = [
    _box(8, 24, 48, 30, 4),
    _p('M8 24l46-10 2 8'),
    _p('M18 21.5l6 4M30 19l6 4M42 16.5l6 4'),
    _p('M28 33v12l10-6z', fill: true),
  ];

  /// A TV set showing lines of a page.
  static final tv = [
    _box(7, 12, 50, 34, 5),
    _p('M24 54h16M32 46v8'),
    _p('M15 22h14M15 29h20M15 36h10'),
    _dot(46, 30, 5),
  ];

  /// Broadcast waves round a dot.
  static final live = [
    _dot(32, 34, 5, fill: true),
    _p('M22 24a14 14 0 0 0 0 20M42 24a14 14 0 0 1 0 20M15 17a24 24 0 0 0 0 34M49 17a24 24 0 0 1 0 34'),
  ];

  /// An open book.
  static final manga = [
    _p('M32 16c-6-4-14-5-22-4v38c8-1 16 0 22 4 6-4 14-5 22-4V12c-8-1-16 0-22 4z'),
    _p('M32 16v38'),
    _p('M16 22h10M16 29h10M38 22h10v12H38z'),
  ];

  /// A pair of notes.
  static final note = [
    _p('M24 46V16l26-6v30'),
    _dot(18, 46, 6),
    _dot(44, 40, 6),
    _p('M24 24l26-6'),
  ];
}

/// Draws a line icon to fill its box: round ends and joins, [width] wide on the 64 board.
class _LinePainter extends CustomPainter {
  _LinePainter(this.parts, this.color, this.width);
  final List<_Stroke> parts;
  final Color color;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 64, size.height / 64);
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()..color = color;
    for (final p in parts) {
      canvas.drawPath(p.path, line);
      if (p.fill) canvas.drawPath(p.path, fill);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.color != color || old.parts != parts || old.width != width;
}

/// The left before anything is started: one light glass panel and a word on what goes there.
class _NothingYet extends StatelessWidget {
  const _NothingYet();

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 56 * u),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(24 * u), color: Colors.white.withValues(alpha: .4)),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
        LockedGradientText('Nothing to continue yet', style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w800, fontSize: 40 * u, height: 1.15, letterSpacing: -.02 * 40 * u)),
        SizedBox(height: 12 * u),
        Text(
          'Pick a space on the right. Anything you start shows up here, films and episodes together, so you can jump back in.',
          style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w600, fontSize: 18 * u, height: 1.5, color: sunsetInk.withValues(alpha: .75)),
        ),
      ]),
    );
  }
}
