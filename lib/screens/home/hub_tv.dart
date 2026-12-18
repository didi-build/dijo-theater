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
          Positioned(
            left: 808 * u,
            top: 56 * u,
            width: 416 * u,
            height: 300 * u,
            child: _Autofocus(
              on: going.isEmpty,
              builder: (node) => _SpaceTile(
                focusNode: node,
                name: 'Movies',
                line: 'Films · Top 10 · your lists',
                colors: const [Color(0xFF8E1A06), Color(0xFF2A0A12)],
                posters: HomeFeed.instance.topMoviesToday(),
                onTap: () => widget.onSpace('movies'),
              ),
            ),
          ),
          Positioned(
            left: 808 * u,
            top: 380 * u,
            width: 416 * u,
            height: 300 * u,
            child: _SpaceTile(
              name: 'TV Shows',
              line: 'Shows · new episodes',
              colors: const [Color(0xFF5A1A48), Color(0xFF2A0A12)],
              posters: HomeFeed.instance.topTvToday(),
              onTap: () => widget.onSpace('tv'),
            ),
          ),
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
                  bottom: 22 * u,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    TitleArt(media: m, strength: a, maxWidth: 420, maxHeight: 110, fontSize: 40),
                    SizedBox(height: 8 * u),
                    Text(_line, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w700, fontSize: 15 * u, height: 1.4, color: Colors.white.withValues(alpha: .9 * a))),
                    if (bar) ...[SizedBox(height: 8 * u), _Bar(fraction: item.entry.fraction, strength: a)],
                  ]),
                )
              else ...[
                Positioned(left: 12 * u, bottom: (bar ? 20 : 12) * u, child: TitleArt(media: m, strength: a, maxWidth: 150, maxHeight: 40, fontSize: 16)),
                if (bar) Positioned(left: 12 * u, right: 12 * u, bottom: 9 * u, child: _Bar(fraction: item.entry.fraction, strength: a)),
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

/// A space's tile: its dark gradient, a fan of three of its posters top right, its name big and
/// white at the bottom left with a short line under it. OK opens the space.
class _SpaceTile extends StatelessWidget {
  const _SpaceTile({required this.name, required this.line, required this.colors, required this.posters, required this.onTap, this.focusNode});
  final String name, line;
  final List<Color> colors;
  final Future<List<Media>> posters;
  final VoidCallback onTap;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    final radius = BorderRadius.circular(24 * u);
    return LockedDimCard(
      focusNode: focusNode,
      onTap: onTap,
      builder: (context, focused, a) => Container(
        decoration: BoxDecoration(borderRadius: radius, boxShadow: focused ? lockedGlow(u) : const []),
        child: ClipRRect(
          borderRadius: radius,
          child: Stack(fit: StackFit.expand, children: [
            // (both gradients drawn from pictures of themselves on a TV: the tiles are half the
            // screen; dimmed or not, no in-between, so there are only two pictures each)
            GradientBox(
              gradient: LinearGradient(
                begin: const Alignment(-.8, -1),
                end: const Alignment(.8, 1),
                colors: [for (final c in colors) c.withValues(alpha: focused ? 1 : lockedDim)],
              ),
            ),
            FutureBuilder<List<Media>>(
              future: posters,
              builder: (context, snap) {
                final three = (snap.data ?? const <Media>[]).where((m) => m.poster('w185') != null).take(3).toList();
                if (three.length < 3) return const SizedBox();
                // (left, top, turn) of each, the middle one on top
                const at = [(190.0, 52.0, -7.0), (300.0, 52.0, 7.0), (245.0, 42.0, 0.0)];
                final order = [three[0], three[2], three[1]];
                return Stack(children: [
                  for (final (i, (x, y, turn)) in at.indexed)
                    Positioned(
                      left: x * u,
                      top: y * u,
                      width: 90 * u,
                      height: 135 * u,
                      child: Transform.rotate(
                        angle: turn * 3.14159265 / 180,
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12 * u),
                            color: lockedShade.withValues(alpha: a),
                            boxShadow: [BoxShadow(color: lockedNight.withValues(alpha: .35 * a), offset: Offset(0, 10 * u), blurRadius: 24 * u)],
                          ),
                          child: ClipRRect(borderRadius: BorderRadius.circular(12 * u), child: _Picture(url: order[i].poster('w185')!, strength: a, width: 90)),
                        ),
                      ),
                    ),
                ]);
              },
            ),
            // darker towards the bottom left, behind the name
            GradientBox(
              gradient: LinearGradient(
                begin: const Alignment(-.6, 1),
                end: const Alignment(.4, -1),
                colors: [lockedNight.withValues(alpha: focused ? .7 : .7 * lockedDim), lockedNight.withValues(alpha: 0)],
                stops: const [0, .6],
              ),
            ),
            Positioned(
              left: 28 * u,
              bottom: 24 * u,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(name, style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w800, fontSize: 52 * u, height: 1, letterSpacing: -.03 * 52 * u, color: Colors.white.withValues(alpha: a))),
                SizedBox(height: 4 * u),
                Text(line, style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w700, fontSize: 15 * u, height: 1.4, color: Colors.white.withValues(alpha: .85 * a))),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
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
