part of 'details_page.dart';

// A film's page on a TV, Didi's locked design (2026-12-16, design canvas "Locked designs" >
// Movie details screen + Movie details states). On the sunset under one sheet of glass: a big
// picture holding the title logo, the details line, the story and the buttons (Play, Trailer,
// Add to favorites, Add to watch later), then "More from this collection" (or "Similar titles")
// and Cast. The page steps a row at a time. Laid out on a 1280 x 720 board: every size is the
// board's times [_u] (the screen's short side over 720).
//
// States: in progress (Resume + Start over, a white bar and the time left), finished (a
// "Watched · date" badge, Watch again), in favorites / in watch later (that button solid white,
// its icon filled in ember). Focus is a soft warm glow, never a ring; every card not focused is
// dimmed to .55.

/// Whether [m]'s page is the locked TV design: a TMDB film, on a TV, in Sunset glass. Shows,
/// anime and addon titles keep the page they had until their own designs are locked.
bool lockedFilmPage(Media m) => tvLook && VyseColors.sunset && !m.isTv && !m.anime && !m.isAddon;

class _FilmPageTv extends StatefulWidget {
  const _FilmPageTv({required this.media});
  final Media media;

  @override
  State<_FilmPageTv> createState() => _FilmPageTvState();
}

class _FilmPageTvState extends State<_FilmPageTv> {
  final _scroll = ScrollController();
  late Future<MediaDetails> _details = HomeFeed.instance.details(widget.media);

  /// Each row's top on the board (the picture's row, then the rows under it): where the page
  /// steps to as focus comes into the row, its heading 60 from the top of the screen.
  static const _rowTops = [0.0, 620.0, 920.0];

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _back() => Navigator.of(context).maybePop();

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.escape || e.logicalKey == LogicalKeyboardKey.backspace) {
      _back();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Focus came into row [row]: the page steps there.
  void _stepTo(int row) {
    if (!_scroll.hasClients) return;
    final to = (_rowTops[row] * lockedU(context)).clamp(0.0, _scroll.position.maxScrollExtent);
    if ((_scroll.offset - to).abs() < 1 && !_scroll.position.isScrollingNotifier.value) return;
    if (Lean.on) {
      _scroll.jumpTo(to);
    } else {
      _scroll.animateTo(to, duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic);
    }
  }

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    final screen = MediaQuery.sizeOf(context);
    return Focus(
      onKeyEvent: _onKey,
      skipTraversal: true,
      child: PageGround(
        cover: sunsetGlass,
        child: FutureBuilder<MediaDetails>(
          future: _details,
          builder: (context, snap) {
            final d = snap.data;
            final media = d?.media ?? widget.media;
            final rows = <Widget>[
              if (d != null) ...[
                _MoreRow(details: d, onFocus: () => _stepTo(1)),
                if (d.cast.isNotEmpty) _CastRow(cast: d.cast, onFocus: () => _stepTo(2)),
              ],
            ];
            return SingleChildScrollView(
              controller: _scroll,
              // (a remote steps the rows; a wheel or a finger scrolls as usual)
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: screen.height),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LockedRowFocus(
                      onFocus: () => _stepTo(0),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(104 * u, 40 * u, 56 * u, 20 * u),
                        child: SizedBox(
                          height: 560 * u,
                          child: _FilmPicture(
                            media: media,
                            details: d,
                            failed: snap.hasError,
                            onRetry: () => setState(() => _details = HomeFeed.instance.details(widget.media)),
                          ),
                        ),
                      ),
                    ),
                    ...rows,
                    // (room under the last row, so it too can step up to the top)
                    SizedBox(height: rows.isEmpty ? 0 : screen.height - 300 * u),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

// ───────────────────────── The picture ─────────────────────────

/// The big picture: the film's backdrop, darkened to the left and the bottom, with the badges
/// at its top corners, the logo, details, story and buttons at its bottom left, and the
/// keep-it buttons stacked at its bottom right.
class _FilmPicture extends StatefulWidget {
  const _FilmPicture({required this.media, required this.details, required this.failed, required this.onRetry});
  final Media media;
  final MediaDetails? details;
  final bool failed;
  final VoidCallback onRetry;

  @override
  State<_FilmPicture> createState() => _FilmPictureState();
}

class _FilmPictureState extends State<_FilmPicture> {
  /// Hold the two groups of buttons, so Right off the end of the row reaches the stack and
  /// Left off the stack comes back: they are far apart, with nothing between to step on.
  final _buttons = FocusNode(skipTraversal: true, canRequestFocus: false, debugLabel: 'film buttons');
  final _keeps = FocusNode(skipTraversal: true, canRequestFocus: false, debugLabel: 'film keeps');

  /// To the last of [group]'s buttons, the one nearest the other group (for the stack, the
  /// bottom one, level with the row).
  bool _across(FocusNode group) {
    final to = group.traversalDescendants.where((n) => n.canRequestFocus).lastOrNull;
    to?.requestFocus();
    return to != null;
  }

  @override
  void dispose() {
    _buttons.dispose();
    _keeps.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final MediaDetails? details = widget.details;
    final media = widget.media, failed = widget.failed, onRetry = widget.onRetry;
    final u = lockedU(context);
    final url = media.backdrop(backdropSize);
    final radius = BorderRadius.circular(24 * u);
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: radius, boxShadow: lockedGlow(u)),
      child: ClipRRect(
        borderRadius: radius,
        child: Stack(fit: StackFit.expand, children: [
          const ColoredBox(color: lockedShade),
          if (url != null)
            CachedNetworkImage(
              imageUrl: url,
              fit: BoxFit.cover,
              alignment: const Alignment(.4, -.3),
              memCacheWidth: screenDecodeWidth(context),
              fadeInDuration: Lean.on ? Duration.zero : const Duration(milliseconds: 400),
              placeholder: (_, _) => const SizedBox(),
              errorWidget: (_, _, _) => const SizedBox(),
            ),
          // darker to the left, behind the words, and at the bottom (each only as far as it
          // reaches, and on a TV from a picture of itself)
          const Scrim.left(color: lockedNight, alphas: [.72, .35, 0], stops: [0, .45, .7]),
          const Scrim.bottom(color: lockedNight, alphas: [.55, 0], stops: [0, .45]),
          Positioned(left: 28 * u, top: 24 * u, child: _RankBadge(media: media)),
          if (details?.certification case final c? when c.isNotEmpty) Positioned(right: 28 * u, top: 24 * u, child: _Badge(text: c)),
          Positioned(
            left: 40 * u,
            bottom: 40 * u,
            width: 720 * u,
            child: _FilmInfo(
              media: media,
              details: details,
              failed: failed,
              onRetry: onRetry,
              group: _buttons,
              onEdge: (d) => d == TraversalDirection.right && _across(_keeps),
            ),
          ),
          // keeping it: one above another in the bottom right corner (Didi), so every button
          // keeps its words and the row on the left stays one line (none for Guest: nothing is
          // kept for a visitor)
          if (!failed && !Profiles.isGuest)
            Positioned(
              right: 40 * u,
              bottom: 40 * u,
              child: Focus(
                focusNode: _keeps,
                child: _FilmKeeps(media: media, runtime: details?.runtime, onEdge: (d) => d == TraversalDirection.left && _across(_buttons)),
              ),
            ),
        ]),
      ),
    );
  }
}

/// "#2 today": the film's place among today's most watched films (TMDB's trending), when it
/// is in the top 10.
class _RankBadge extends StatelessWidget {
  const _RankBadge({required this.media});
  final Media media;

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Media>>(
        future: HomeFeed.instance.topMoviesToday(),
        builder: (context, snap) {
          final i = snap.data?.take(10).toList().indexWhere((m) => m.key == media.key) ?? -1;
          if (i < 0) return const SizedBox();
          return _Badge(text: '#${i + 1} today', ember: true);
        },
      );
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text, this.ember = false, this.icon, this.strength = 1});
  final String text;
  final bool ember;
  final IconData? icon;

  /// How strong it is painted (a dimmed card's).
  final double strength;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return Container(
      padding: EdgeInsets.fromLTRB((icon == null ? 11 : 9) * u, 5 * u, 11 * u, 5 * u),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8 * u),
        gradient: ember ? const LinearGradient(colors: [Color(0xFFE3481C), Color(0xFFFF7A1F)]) : null,
        color: ember ? null : Colors.white.withValues(alpha: .2 * strength),
        border: ember ? null : Border.all(color: Colors.white.withValues(alpha: .38 * strength), width: u),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, size: 16 * u, color: Colors.white), SizedBox(width: 7 * u)],
        Text(text, style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w800, fontSize: 13 * u, height: 1.2, color: Colors.white.withValues(alpha: strength))),
      ]),
    );
  }
}

/// The words over the picture: logo (or the title typed), details, how far you are, story,
/// buttons.
class _FilmInfo extends StatelessWidget {
  const _FilmInfo({required this.media, required this.details, required this.failed, required this.onRetry, required this.group, required this.onEdge});
  final FocusNode group;
  final DpadExit onEdge;
  final Media media;
  final MediaDetails? details;
  final bool failed;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    final d = details;
    final white = TextStyle(fontFamily: brandTitleFont, color: Colors.white, height: 1.5);
    final runtime = d?.runtime;
    final facts = [
      ?media.year,
      if (runtime != null && runtime > 0) runtime >= 60 ? '${runtime ~/ 60} h ${(runtime % 60).toString().padLeft(2, '0')}' : '$runtime min',
      if (d != null && d.genres.isNotEmpty) d.genres.first,
      if (media.rating > 0) '★ ${media.rating.toStringAsFixed(1)}',
    ];
    return ListenableBuilder(
      listenable: WatchProgress.entries,
      builder: (context, _) {
        final saved = WatchProgress.find(media);
        final finished = saved != null && !saved.blank && saved.finished;
        final going = saved != null && !saved.blank && !finished && saved.position > Duration.zero;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TitleArt(media: media),
            SizedBox(height: 12 * u),
            Text(facts.join(' · '), style: white.copyWith(fontSize: 17 * u, fontWeight: FontWeight.w600, color: Colors.white.withValues(alpha: .92))),
            if (going) ...[
              SizedBox(height: 18 * u),
              _Progress(entry: saved),
            ],
            if (finished) ...[
              SizedBox(height: 18 * u),
              _Badge(text: 'Watched · ${_monthDay(saved.updated)}', icon: Icons.check_rounded),
            ],
            if (media.overview.isNotEmpty) ...[
              SizedBox(height: 18 * u),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: 560 * u),
                child: Text(
                  media.overview,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: white.copyWith(fontSize: 17 * u, fontWeight: FontWeight.w500, color: Colors.white.withValues(alpha: .9)),
                ),
              ),
            ],
            SizedBox(height: 18 * u),
            if (failed)
              _PagePill(icon: Icons.refresh_rounded, label: "Couldn't load it · Try again", onTap: onRetry, autofocus: true)
            else
              Focus(focusNode: group, child: _FilmButtons(media: media, details: details, going: going, finished: finished, onEdge: onEdge)),
          ],
        );
      },
    );
  }

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  static String _monthDay(DateTime t) => '${_months[t.month - 1]} ${t.day}';
}

/// How far you are: a white bar and the time left.
class _Progress extends StatelessWidget {
  const _Progress({required this.entry});
  final WatchEntry entry;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    final left = entry.left.inMinutes;
    final words = left >= 60 ? '${left ~/ 60} h ${(left % 60).toString().padLeft(2, '0')} left' : '${math.max(1, left)} min left';
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(
        width: 320 * u,
        height: 6 * u,
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(3 * u), color: Colors.white.withValues(alpha: .3)),
        child: FractionallySizedBox(
          widthFactor: entry.fraction,
          heightFactor: 1,
          child: DecoratedBox(decoration: BoxDecoration(borderRadius: BorderRadius.circular(3 * u), color: Colors.white)),
        ),
      ),
      SizedBox(width: 14 * u),
      Text(words, style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w700, fontSize: 15 * u, color: Colors.white)),
    ]);
  }
}

// ───────────────────────── Buttons ─────────────────────────

/// Play (or Resume and Start over, or Watch again), Trailer, Add to favorites, Add to watch
/// later. The page starts on the first.
class _FilmButtons extends StatelessWidget {
  const _FilmButtons({required this.media, required this.details, required this.going, required this.finished, required this.onEdge});
  final DpadExit onEdge;
  final Media media;
  final MediaDetails? details;
  final bool going, finished;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    final trailer = details?.trailer;
    final runtime = details?.runtime;
    return DpadRail(
      onEdge: onEdge,
      child: Wrap(spacing: 12 * u, runSpacing: 12 * u, crossAxisAlignment: WrapCrossAlignment.center, children: [
        _PagePill(
          icon: Icons.play_arrow_rounded,
          label: going ? 'Resume' : (finished ? 'Watch again' : 'Play'),
          primary: true,
          autofocus: true,
          onTap: () => openPlayer(context, media, runtime: runtime, fromStart: finished),
        ),
        if (going) _PagePill(icon: Icons.replay_rounded, label: 'Start over', onTap: () => openPlayer(context, media, runtime: runtime, fromStart: true)),
        if (trailer != null) _PagePill(icon: Icons.smart_display_outlined, label: 'Trailer', onTap: () => _open(context, trailer.url)),
      ]),
    );
  }
}

/// Favorites, Watch later and Mark watched, one above another, all as wide as the widest.
class _FilmKeeps extends StatelessWidget {
  const _FilmKeeps({required this.media, required this.runtime, required this.onEdge});
  final Media media;
  final int? runtime;
  final DpadExit onEdge;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return DpadRail(
      axis: Axis.vertical,
      onEdge: onEdge,
      child: IntrinsicWidth(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 12 * u, children: [
        ValueListenableBuilder<Set<String>>(
            valueListenable: Favorites.saved,
            builder: (context, saved, _) {
              final on = saved.contains(media.key);
              return _PagePill(
                icon: on ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                label: on ? 'In favorites' : 'Add to favorites',
                on: on,
              tag: true,
                onTap: () => Favorites.toggle(media),
              );
            },
          ),
          // (My List: the trackers' watchlists follow it)
          ValueListenableBuilder<Set<String>>(
            valueListenable: MyList.saved,
            builder: (context, saved, _) {
              final on = saved.contains(media.key);
              return _PagePill(
                icon: on ? Icons.watch_later_rounded : Icons.schedule_rounded,
                label: on ? 'In watch later' : 'Add to watch later',
                on: on,
              tag: true,
                onTap: () => TrackerHub.myListToggle(media),
              );
            },
          ),
          // (not on the board: Didi asked for it back; Trakt and Simkl are told, as from the old page)
          ValueListenableBuilder<List<WatchEntry>>(
            valueListenable: WatchProgress.entries,
            builder: (context, _, _) {
              final on = WatchProgress.isSeen(media);
              return _PagePill(
                icon: on ? Icons.check_circle_rounded : Icons.check_circle_outline_rounded,
                label: on ? 'Watched' : 'Mark watched',
                on: on,
              tag: true,
                onTap: () => setFilmWatched(context, media, watched: !on, runtime: runtime),
              );
            },
          ),
        ]),
      ),
    );
  }
}

/// A round-ended button on the picture: [primary] in the ember gradient (Play), the others
/// white glass with white words, solid white with an ember icon when [on]. Focused: the soft
/// warm glow, the glass a little brighter.
class _PagePill extends StatelessWidget {
  const _PagePill({required this.icon, required this.label, required this.onTap, this.primary = false, this.on = false, this.autofocus = false, this.tag = false, this.focusNode});
  final IconData icon;
  final FocusNode? focusNode;
  final String label;
  final VoidCallback onTap;
  final bool primary, on, autofocus;

  /// Drawn like the "Watched · date" badge (Didi): squarer, the subtle see-through white with
  /// its thin white edge, white words; [on] shows only in the icon (filled) and the words.
  final bool tag;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return LockedStop(
      onTap: onTap,
      autofocus: autofocus,
      focusNode: focusNode,
      builder: (context, focused, pressed) {
        final ink = on && !tag ? sunsetInk : Colors.white;
        return AnimatedScale(
          scale: pressed ? .96 : 1,
          duration: const Duration(milliseconds: 120),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            padding: primary
                ? EdgeInsets.symmetric(horizontal: 30 * u, vertical: 13 * u)
                : (tag ? EdgeInsets.fromLTRB(14 * u, 10 * u, 18 * u, 10 * u) : EdgeInsets.fromLTRB(18 * u, 12 * u, 22 * u, 12 * u)),
            decoration: tag
                ? BoxDecoration(
                    borderRadius: BorderRadius.circular(10 * u),
                    color: Colors.white.withValues(alpha: focused ? .34 : .2),
                    border: Border.all(color: Colors.white.withValues(alpha: focused ? .7 : .38), width: u),
                    boxShadow: focused ? lockedGlow(u) : const [],
                  )
                : BoxDecoration(
              borderRadius: BorderRadius.circular(99),
              gradient: primary ? const LinearGradient(colors: emberGradientColors, stops: emberGradientStops) : null,
              color: primary ? null : (on ? Colors.white.withValues(alpha: .92) : Colors.white.withValues(alpha: focused ? .32 : .18)),
              boxShadow: focused ? lockedGlow(u) : const [],
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: (primary ? 24 : (tag ? 19 : 20)) * u, color: on && !tag ? const Color(0xFFD8361A) : ink),
              SizedBox(width: (primary ? 8 : 9) * u),
              Text(
                label,
                style: TextStyle(
                  fontFamily: brandTitleFont,
                  fontWeight: primary || on || tag ? FontWeight.w800 : FontWeight.w700,
                  fontSize: (primary ? 18 : (tag ? 15 : 16)) * u,
                  height: 1.2,
                  color: ink,
                ),
              ),
            ]),
          ),
        );
      },
    );
  }
}

// ───────────────────────── Rows ─────────────────────────

/// A row under the picture: 60 of room above its heading (where the page steps to), the
/// heading, then its cards in a line that a remote walks.
class _Row extends StatefulWidget {
  const _Row({required this.title, required this.height, required this.count, required this.gap, required this.item, required this.onFocus});
  final String title;
  final double height, gap;
  final int count;
  final Widget Function(BuildContext context, int i) item;
  final VoidCallback onFocus;

  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> {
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
      child: Padding(
        padding: EdgeInsets.only(top: 40 * u),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Padding(padding: EdgeInsets.only(left: 104 * u), child: LockedHeading(widget.title)),
          SizedBox(
            height: widget.height,
            child: DpadRail(
              child: ListView.separated(
                controller: _line,
                scrollDirection: Axis.horizontal,
                // (room for the glow round the focused card)
                clipBehavior: Clip.none,
                padding: EdgeInsets.fromLTRB(104 * u, 16 * u, 56 * u, 0),
                itemCount: widget.count,
                separatorBuilder: (_, _) => SizedBox(width: widget.gap),
                itemBuilder: widget.item,
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// "More from this collection" (the films of its series, in order, this one marked "You're
/// here"), or "Similar titles" for a film in none.
class _MoreRow extends StatelessWidget {
  const _MoreRow({required this.details, required this.onFocus});
  final MediaDetails details;
  final VoidCallback onFocus;

  @override
  Widget build(BuildContext context) {
    final c = details.collection;
    return FutureBuilder<List<Media>>(
      future: c == null ? Future.value(const <Media>[]) : HomeFeed.instance.collection(c.id),
      builder: (context, snap) {
        if (c != null && snap.connectionState != ConnectionState.done) return SizedBox(height: 300 * lockedU(context));
        final films = snap.data ?? const <Media>[];
        final series = films.length > 1;
        final list = series ? films : details.recommendations.take(20).toList();
        if (list.isEmpty) return const SizedBox();
        final u = lockedU(context);
        return _Row(
          title: series ? 'More from this collection' : 'Similar titles',
          height: (16 + 180 + 8 + 22 + 14) * u,
          count: list.length,
          gap: 20 * u,
          onFocus: onFocus,
          item: (context, i) {
            final m = list[i];
            final here = series && m.key == details.media.key;
            final caption = series ? ['Part ${i + 1}', ?m.year].join(' · ') : (m.year ?? '');
            return _FilmCard(media: m, here: here, caption: caption);
          },
        );
      },
    );
  }
}

/// A landscape card: the film's picture with its logo (or title) at the bottom left, a caption
/// under it.
class _FilmCard extends StatelessWidget {
  const _FilmCard({required this.media, required this.here, required this.caption});
  final Media media;
  final bool here;
  final String caption;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    final url = media.backdrop('w780');
    final radius = BorderRadius.circular(16 * u);
    return SizedBox(
      width: 320 * u,
      child: LockedDimCard(
        // (the film you are on: nothing to open)
        onTap: () {
          if (!here) openDetails(context, media);
        },
        builder: (context, focused, a) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Container(
            height: 180 * u,
            decoration: BoxDecoration(borderRadius: radius, boxShadow: focused ? lockedGlow(u) : const [], color: lockedShade.withValues(alpha: a)),
            child: ClipRRect(
              borderRadius: radius,
              child: Stack(fit: StackFit.expand, children: [
                if (url != null)
                  CachedNetworkImage(
                    imageUrl: url,
                    fit: BoxFit.cover,
                    color: lockedModulate(a),
                    colorBlendMode: BlendMode.modulate,
                    memCacheWidth: (320 * u * MediaQuery.devicePixelRatioOf(context)).round(),
                    fadeInDuration: Duration.zero,
                    placeholder: (_, _) => const SizedBox(),
                    errorWidget: (_, _, _) => const SizedBox(),
                  ),
                Scrim.bottom(color: lockedNight, alphas: [.6 * a, 0], stops: const [0, .62]),
                if (here) Positioned(right: 12 * u, top: 12 * u, child: _Badge(text: 'You’re here', strength: a)),
                if (!here) Positioned(right: 10 * u, top: 10 * u, child: TitleMarks(media: media, strength: a)),
                Positioned(left: 16 * u, bottom: 14 * u, child: TitleArt(media: media, small: true, strength: a)),
              ]),
            ),
          ),
          SizedBox(height: 8 * u),
          Text(caption, style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w700, fontSize: 14 * u, height: 1.5, color: sunsetInk.withValues(alpha: a))),
        ]),
      ),
    );
  }
}

/// Cast: round photos, the name and the part under each. OK opens the person's page.
class _CastRow extends StatelessWidget {
  const _CastRow({required this.cast, required this.onFocus});
  final List<CastMember> cast;
  final VoidCallback onFocus;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    final list = cast.take(16).toList();
    return _Row(
      title: 'Cast',
      height: (16 + 128 + 10 + 22 + 20 + 14) * u,
      count: list.length,
      gap: 18 * u,
      onFocus: onFocus,
      item: (context, i) {
        final c = list[i];
        return SizedBox(
          width: 140 * u,
          child: LockedDimCard(
            onTap: () => openPerson(context, id: c.id, name: c.name, profilePath: c.profilePath),
            builder: (context, focused, a) => Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 128 * u,
                height: 128 * u,
                decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: focused ? lockedGlow(u) : const [], color: lockedShade.withValues(alpha: a)),
                child: ClipOval(
                  child: c.photo == null
                      ? Icon(Icons.person_rounded, color: Colors.white.withValues(alpha: .7 * a), size: 48 * u)
                      : CachedNetworkImage(
                          imageUrl: c.photo!,
                          fit: BoxFit.cover,
                          color: lockedModulate(a),
                          colorBlendMode: BlendMode.modulate,
                          alignment: Alignment.topCenter,
                          memCacheWidth: (128 * u * MediaQuery.devicePixelRatioOf(context)).round(),
                          fadeInDuration: Duration.zero,
                          placeholder: (_, _) => const SizedBox(),
                          errorWidget: (_, _, _) => const SizedBox(),
                        ),
                ),
              ),
              SizedBox(height: 10 * u),
              Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w800, fontSize: 15 * u, height: 1.4, color: sunsetInk.withValues(alpha: a))),
              Text(
                c.character,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w600, fontSize: 13 * u, height: 1.4, color: sunsetInk.withValues(alpha: .62 * a)),
              ),
            ]),
          ),
        );
      },
    );
  }
}
