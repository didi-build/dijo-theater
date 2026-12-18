part of 'details_page.dart';

// A show's page on a TV, Didi's locked design (2026-12-18, design canvas "Locked designs" > TV
// show details, board H1). One TV screen: on the left the show's card (its picture, title logo,
// details, story, where you are, Resume or Play, Trailer, and the Favorite / Watch later /
// Watched chips); on the right the seasons as plain words over the season's episodes, one line
// each. Under them, a row at a time: Similar shows, then Cast. The ground, glass, badges,
// buttons and rows are the film page's (movie_details_tv.dart).
//
// The remote: the page opens on Resume (Play). Right goes into the episode list, onto the next
// episode; Up and Down walk the episodes; Left and Right in the list change season (Left from
// the first season comes back to the card). OK on an episode opens its menu (Play, Mark
// watched, Mark watched up to it); OK again plays, Back closes it. The card stays the show.

/// Whether [m]'s page is the locked TV design for shows: a TMDB show, on a TV, in Sunset glass.
bool lockedShowPage(Media m) => tvLook && VyseColors.sunset && m.isTv && !m.anime && !m.isAddon;

/// An episode in watch order: the seasons in turn (specials left out), each one's episodes.
typedef _Ep = EpisodeInfo;

class _ShowPageTv extends StatefulWidget {
  const _ShowPageTv({required this.media});
  final Media media;

  @override
  State<_ShowPageTv> createState() => _ShowPageTvState();
}

class _ShowPageTvState extends State<_ShowPageTv> {
  final _scroll = ScrollController();
  late Future<MediaDetails> _details = HomeFeed.instance.details(widget.media);
  late final _store = EpisodeStore(widget.media);

  /// The seasons (specials left out), and each one's episodes once they come.
  List<Season>? _seasons;
  final _episodes = <int, List<_Ep>>{};
  bool _episodesFailed = false;

  /// The season open in the list (its place in [_seasons]); null until the next episode is
  /// known, then the next episode's season.
  int? _open;

  /// The play button on the card, the episode list's lines (by their place in the open season).
  final _play = FocusNode(debugLabel: 'show:play');
  final _trailer = FocusNode(debugLabel: 'show:trailer');
  final _chips = List.generate(3, (i) => FocusNode(debugLabel: 'show:chip$i'));
  final _lines = <int, FocusNode>{};
  final _list = ScrollController();

  /// The episode whose menu is open (its place in the open season).
  int? _menu;
  final _menuNodes = List.generate(3, (i) => FocusNode(debugLabel: 'show:menu$i'));

  /// Each row's top on the board: the first screen, then Similar shows and Cast.
  static const _rowTops = [0.0, 700.0, 1000.0];

  @override
  void initState() {
    super.initState();
    _loadEpisodes();
  }

  Future<void> _loadEpisodes() async {
    try {
      final seasons = [for (final s in await _store.seasons) if (s.number > 0) s];
      if (!mounted) return;
      setState(() {
        _seasons = seasons;
        _episodesFailed = false;
      });
      await Future.wait([
        for (final s in seasons)
          _store.season(s.number).then((eps) {
            if (mounted) setState(() => _episodes[s.number] = eps);
          }),
      ]);
    } catch (_) {
      if (mounted) setState(() => _episodesFailed = true);
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _list.dispose();
    _play.dispose();
    for (final n in [..._lines.values, ..._menuNodes, _trailer, ..._chips]) {
      n.dispose();
    }
    super.dispose();
  }

  // ── the show's episodes, and the next one ──

  bool get _allIn => _seasons != null && _seasons!.every((s) => _episodes.containsKey(s.number));

  /// Every episode out, in watch order.
  List<_Ep> get _aired => [
        for (final s in _seasons ?? const <Season>[]) ...[
          for (final e in _episodes[s.number] ?? const <_Ep>[])
            if (!e.upcoming) e,
        ],
      ];

  static String _key(_Ep e) => WatchProgress.itemKey(season: e.season, episode: e.number);

  /// The episode Play plays (the next unwatched one), and whether it was started. The one on the
  /// go if there is one; else the one after the furthest watched; the first for a show not
  /// started (or all watched: it starts again).
  ({_Ep? episode, bool started}) _next(WatchEntry? entry) {
    final aired = _aired;
    if (aired.isEmpty) return (episode: null, started: false);
    if (entry == null || entry.blank) return (episode: aired.first, started: false);
    final on = entry.season == null || entry.episode == null ? null : WatchProgress.itemKey(season: entry.season, episode: entry.episode);
    if (on != null && !entry.finished && entry.position > Duration.zero) {
      final i = aired.indexWhere((e) => _key(e) == on);
      if (i >= 0) return (episode: aired[i], started: true);
    }
    var furthest = -1;
    for (var i = 0; i < aired.length; i++) {
      final k = _key(aired[i]);
      if ((entry.episodes[k] ?? 0) >= WatchProgress.finishedAt || (k == on && entry.finished)) furthest = i;
    }
    if (furthest + 1 < aired.length) return (episode: aired[furthest + 1], started: false);
    return (episode: aired.first, started: false);
  }

  /// Every episode out is watched.
  bool _allWatched(WatchEntry? entry) {
    final aired = _aired;
    if (!_allIn || aired.isEmpty || entry == null) return false;
    return aired.every((e) => (entry.episodes[_key(e)] ?? 0) >= WatchProgress.finishedAt);
  }

  // ── moving about ──

  void _back() {
    if (_menu != null) return _closeMenu();
    Navigator.of(context).maybePop();
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.escape || k == LogicalKeyboardKey.backspace || k == LogicalKeyboardKey.goBack) {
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

  FocusNode _line(int i) => _lines.putIfAbsent(i, () => FocusNode(debugLabel: 'show:episode$i'));

  List<_Ep> get _openEpisodes {
    final s = _seasons, o = _open;
    if (s == null || o == null || o >= s.length) return const [];
    return _episodes[s[o].number] ?? const [];
  }

  /// Puts focus on line [i] of the open season (once it's built).
  void _focusLine(int i) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final n = _lines[i];
      if (n == null || n.context == null) return;
      n.requestFocus();
      final box = n.context!.findRenderObject();
      if (box != null) _list.position.ensureVisible(box, alignment: .5, duration: Lean.on ? Duration.zero : const Duration(milliseconds: 200));
    });
  }

  /// Into the list from the card: onto the next episode (opening its season).
  bool _intoList() {
    final s = _seasons;
    if (s == null || s.isEmpty) return false;
    final next = _next(WatchProgress.find(widget.media)).episode;
    final season = next == null ? (_open ?? 0) : s.indexWhere((x) => x.number == next.season);
    setState(() => _open = season < 0 ? 0 : season);
    final eps = _openEpisodes;
    if (eps.isEmpty) return true;
    final i = next == null ? 0 : eps.indexWhere((e) => e.number == next.number && e.season == next.season);
    _focusLine(i < 0 ? 0 : i);
    return true;
  }

  /// Season [to] opens, focus on its first episode.
  void _openSeason(int to) {
    _closeMenu(refocus: false);
    setState(() => _open = to);
    if (_list.hasClients) _list.jumpTo(0);
    _focusLine(0);
  }

  KeyEventResult _onListKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final focused = FocusManager.instance.primaryFocus;
    final i = _lines.entries.where((x) => x.value == focused).firstOrNull?.key;
    if (i == null) return KeyEventResult.ignored; // (in the menu: it has its own keys)
    final s = _seasons!, o = _open ?? 0, count = _openEpisodes.length;
    switch (e.logicalKey) {
      case LogicalKeyboardKey.arrowUp:
        if (i > 0) _focusLine(i - 1);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowDown:
        if (i + 1 < count) {
          _focusLine(i + 1);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored; // off the bottom: the next row
      case LogicalKeyboardKey.arrowLeft:
        if (o > 0) {
          _openSeason(o - 1);
        } else {
          _play.requestFocus();
        }
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowRight:
        if (o + 1 < s.length) _openSeason(o + 1);
        return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Left and Right along the card's two lines (Resume, Trailer; the chips): off the right end,
  /// into the episode list.
  KeyEventResult _onCardKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final right = e.logicalKey == LogicalKeyboardKey.arrowRight, left = e.logicalKey == LogicalKeyboardKey.arrowLeft;
    if (!right && !left) return KeyEventResult.ignored;
    for (final line in [
      [_play, _trailer],
      _chips,
    ]) {
      final live = line.where((n) => n.context != null).toList();
      final i = live.indexWhere((n) => n.hasPrimaryFocus);
      if (i < 0) continue;
      if (left) {
        if (i == 0) return KeyEventResult.ignored; // (on to the slim bar)
        live[i - 1].requestFocus();
      } else if (i + 1 < live.length) {
        live[i + 1].requestFocus();
      } else {
        _intoList();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  // ── an episode's menu ──

  void _openMenu(int i) {
    setState(() => _menu = i);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _menuNodes.first.requestFocus();
    });
  }

  void _closeMenu({bool refocus = true}) {
    final i = _menu;
    if (i == null) return;
    // (onto the line first: a focused menu taken away would hand focus to a neighbour)
    if (refocus) _lines[i]?.requestFocus();
    setState(() => _menu = null);
  }

  KeyEventResult _onMenuKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final at = _menuNodes.indexWhere((n) => n.hasPrimaryFocus);
    switch (e.logicalKey) {
      case LogicalKeyboardKey.arrowLeft:
        if (at > 0) _menuNodes[at - 1].requestFocus();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowRight:
        if (at >= 0 && at + 1 < _menuNodes.length) _menuNodes[at + 1].requestFocus();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowUp:
      case LogicalKeyboardKey.arrowDown:
      case LogicalKeyboardKey.escape:
      case LogicalKeyboardKey.backspace:
      case LogicalKeyboardKey.goBack:
        _closeMenu();
        return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Marks [e] watched or not, or every episode out up to it (and through the seasons before).
  void _mark(_Ep e, {required bool watched, bool upTo = false}) {
    final list = upTo ? _aired.takeWhile((x) => _key(x) != _key(e)).followedBy([e]).toList() : [e];
    setEpisodesWatched(context, widget.media, [for (final x in list) x.toMark()], watched: watched);
    _closeMenu();
  }

  /// The whole show watched (every episode out), or none of it.
  void _markShow({required bool watched}) {
    final aired = _aired;
    if (aired.isEmpty) return;
    setEpisodesWatched(context, widget.media, [for (final x in aired) x.toMark()], watched: watched, what: 'Every episode');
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
                if (d.recommendations.isNotEmpty) _SimilarRow(list: d.recommendations.take(20).toList(), onFocus: () => _stepTo(1)),
                if (d.cast.isNotEmpty) _CastRow(cast: d.cast, onFocus: () => _stepTo(2)),
              ],
            ];
            return SingleChildScrollView(
              controller: _scroll,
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
                          height: 640 * u,
                          child: ListenableBuilder(
                            listenable: WatchProgress.entries,
                            builder: (context, _) {
                              final entry = WatchProgress.find(media);
                              final next = _next(entry);
                              // (the list opens on the next episode's season)
                              if (_open == null && _allIn && next.episode != null) {
                                final i = _seasons!.indexWhere((s) => s.number == next.episode!.season);
                                _open = i < 0 ? 0 : i;
                              }
                              return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                SizedBox(
                                  width: 600 * u,
                                  child: Focus(
                                    skipTraversal: true,
                                    onKeyEvent: _onCardKey,
                                    child: _ShowCard(
                                    media: media,
                                    details: d,
                                    failed: snap.hasError,
                                    onRetry: () => setState(() => _details = HomeFeed.instance.details(widget.media)),
                                    entry: entry,
                                    next: next.episode,
                                    started: next.started,
                                    ready: _allIn || _episodesFailed,
                                    allWatched: _allWatched(entry),
                                    play: _play,
                                    trailer: _trailer,
                                    chips: _chips,
                                    onMarkShow: _markShow,
                                  ),
                                  ),
                                ),
                                SizedBox(width: 40 * u),
                                Expanded(child: _episodeColumn(u, entry, next.episode)),
                              ]);
                            },
                          ),
                        ),
                      ),
                    ),
                    ...rows,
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

  /// The seasons as plain words, and the open one's episodes under them.
  Widget _episodeColumn(double u, WatchEntry? entry, _Ep? next) {
    final seasons = _seasons;
    if (_episodesFailed && !_allIn) {
      return Padding(
        padding: EdgeInsets.only(top: 8 * u),
        child: Text("Couldn't load the episodes", style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w700, fontSize: 16 * u, color: sunsetInk.withValues(alpha: .6))),
      );
    }
    if (seasons == null || seasons.isEmpty) return const SizedBox();
    final o = (_open ?? 0).clamp(0, seasons.length - 1);
    final eps = _openEpisodes;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(height: 4 * u),
      _SeasonTabs(seasons: seasons, open: o),
      SizedBox(height: 10 * u),
      Container(height: u, color: sunsetInk.withValues(alpha: .12)),
      SizedBox(height: 17 * u),
      Expanded(
        child: Focus(
          skipTraversal: true,
          onKeyEvent: _onListKey,
          child: ListView.builder(
            controller: _list,
            padding: EdgeInsets.zero,
            clipBehavior: Clip.none,
            itemCount: eps.length,
            itemBuilder: (context, i) {
              final e = eps[i];
              final frac = entry?.episodes[_key(e)] ?? 0;
              final isNext = next != null && _key(next) == _key(e);
              return Padding(
                padding: EdgeInsets.only(bottom: 6 * u),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _EpisodeLine(
                    episode: e,
                    focusNode: _line(i),
                    watched: frac >= WatchProgress.finishedAt,
                    progress: frac > 0 && frac < WatchProgress.finishedAt ? frac : (isNext && entry != null && !entry.finished && _key(e) == _currentKey(entry) ? entry.fraction : 0),
                    next: isNext,
                    open: _menu == i,
                    onTap: e.upcoming ? () {} : () => _openMenu(i),
                  ),
                  if (_menu == i)
                    Focus(
                      skipTraversal: true,
                      onKeyEvent: _onMenuKey,
                      onFocusChange: (inside) {
                        if (!inside && _menu == i) setState(() => _menu = null);
                      },
                      child: _EpisodeMenu(
                        episode: e,
                        nodes: _menuNodes,
                        watched: frac >= WatchProgress.finishedAt,
                        onPlay: () => openPlayer(context, widget.media, episode: e.toPlayer()),
                        onMark: (watched) => _mark(e, watched: watched),
                        onMarkUpTo: () => _mark(e, watched: true, upTo: true),
                      ),
                    ),
                ]),
              );
            },
          ),
        ),
      ),
    ]);
  }

  static String? _currentKey(WatchEntry e) => e.season == null || e.episode == null ? null : WatchProgress.itemKey(season: e.season, episode: e.episode);
}

// ───────────────────────── The show's card ─────────────────────────

/// The show's card: its picture, darkened at the bottom, the badges at its top corners, and at
/// its bottom the logo, details, story, where you are, the buttons and the chips.
class _ShowCard extends StatelessWidget {
  const _ShowCard({
    required this.media,
    required this.details,
    required this.failed,
    required this.onRetry,
    required this.entry,
    required this.next,
    required this.started,
    required this.ready,
    required this.allWatched,
    required this.play,
    required this.trailer,
    required this.chips,
    required this.onMarkShow,
  });
  final Media media;
  final MediaDetails? details;
  final bool failed, started, ready, allWatched;
  final VoidCallback onRetry;
  final WatchEntry? entry;
  final EpisodeInfo? next;
  final FocusNode play, trailer;
  final List<FocusNode> chips;
  final void Function({required bool watched}) onMarkShow;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    final d = details;
    final url = media.backdrop(backdropSize);
    final radius = BorderRadius.circular(24 * u);
    final white = TextStyle(fontFamily: brandTitleFont, color: Colors.white, height: 1.5);
    final seasons = d?.seasonCount;
    final facts = [
      ?media.year,
      if (seasons != null && seasons > 0) seasons == 1 ? '1 season' : '$seasons seasons',
      if (d != null && d.genres.isNotEmpty) d.genres.first,
      if (media.rating > 0) '★ ${media.rating.toStringAsFixed(1)}',
    ];
    final n = next;
    final label = n == null ? 'Play' : '${started ? 'Resume' : 'Play'} S${n.season} · E${n.number}';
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
              memCacheWidth: screenDecodeWidth(context),
              fadeInDuration: Lean.on ? Duration.zero : const Duration(milliseconds: 400),
              placeholder: (_, _) => const SizedBox(),
              errorWidget: (_, _, _) => const SizedBox(),
            ),
          const Scrim.bottom(color: lockedNight, alphas: [.85, .45, 0], stops: [0, .5, .75]),
          Positioned(left: 28 * u, top: 24 * u, child: _ShowRank(media: media)),
          if (d?.certification case final c? when c.isNotEmpty) Positioned(right: 28 * u, top: 24 * u, child: _Badge(text: c)),
          Positioned(
            left: 32 * u,
            right: 32 * u,
            bottom: 32 * u,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              TitleArt(media: media, maxWidth: 500, maxHeight: 130),
              SizedBox(height: 10 * u),
              Text(facts.join(' · '), style: white.copyWith(fontSize: 17 * u, fontWeight: FontWeight.w600, color: Colors.white.withValues(alpha: .92))),
              if (media.overview.isNotEmpty) ...[
                SizedBox(height: 14 * u),
                Text(media.overview, maxLines: 3, overflow: TextOverflow.ellipsis, style: white.copyWith(fontSize: 15 * u, fontWeight: FontWeight.w500, color: Colors.white.withValues(alpha: .9))),
              ],
              if (started && n != null && entry != null) ...[
                SizedBox(height: 14 * u),
                _EpisodeProgress(entry: entry!, episode: n),
              ],
              SizedBox(height: 14 * u),
              if (failed)
                _PagePill(icon: Icons.refresh_rounded, label: "Couldn't load it · Try again", onTap: onRetry, autofocus: true)
              else
                Wrap(spacing: 10 * u, runSpacing: 10 * u, children: [
                    _PagePill(
                      icon: Icons.play_arrow_rounded,
                      label: label,
                      primary: true,
                      autofocus: true,
                      focusNode: play,
                      // (until the episodes are known: the next one as Continue watching knows it)
                      onTap: () => openPlayer(context, media, episode: n?.toPlayer() ?? (ready ? null : UpNext.playNext(media))),
                    ),
                    if (d?.trailer case final v?) _PagePill(icon: Icons.smart_display_outlined, label: 'Trailer', focusNode: trailer, onTap: () => _open(context, v.url)),
                  ]),
              // keeping it (none for Guest: nothing is kept for a visitor)
              if (!failed && !Profiles.isGuest) ...[
                SizedBox(height: 14 * u),
                Row(mainAxisSize: MainAxisSize.min, spacing: 8 * u, children: [
                    ValueListenableBuilder<Set<String>>(
                      valueListenable: Favorites.saved,
                      builder: (context, saved, _) {
                        final on = saved.contains(media.key);
                        return _Chip(node: chips[0], icon: on ? Icons.favorite_rounded : Icons.favorite_border_rounded, label: 'Favorite', on: on, onTap: () => Favorites.toggle(media));
                      },
                    ),
                    ValueListenableBuilder<Set<String>>(
                      valueListenable: MyList.saved,
                      builder: (context, saved, _) {
                        final on = saved.contains(media.key);
                        return _Chip(node: chips[1], icon: on ? Icons.watch_later_rounded : Icons.schedule_rounded, label: 'Watch later', on: on, onTap: () => TrackerHub.myListToggle(media));
                      },
                    ),
                    _Chip(
                      node: chips[2],
                      icon: allWatched ? Icons.check_circle_rounded : Icons.check_circle_outline_rounded,
                      label: 'Watched',
                      on: allWatched,
                      onTap: () => onMarkShow(watched: !allWatched),
                    ),
                  ]),
              ],
            ]),
          ),
        ]),
      ),
    );
  }
}

/// "#2 shows today": the show's place among today's most watched shows, when in the top 10.
class _ShowRank extends StatelessWidget {
  const _ShowRank({required this.media});
  final Media media;

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Media>>(
        future: HomeFeed.instance.topTvToday(),
        builder: (context, snap) {
          final i = snap.data?.take(10).toList().indexWhere((m) => m.key == media.key) ?? -1;
          if (i < 0) return const SizedBox();
          return _Badge(text: '#${i + 1} shows today', ember: true);
        },
      );
}

/// Where you are in the next episode: a white bar, then "E5 · The Low Water · 22 min left".
class _EpisodeProgress extends StatelessWidget {
  const _EpisodeProgress({required this.entry, required this.episode});
  final WatchEntry entry;
  final EpisodeInfo episode;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    final left = entry.left.inMinutes;
    final time = left >= 60 ? '${left ~/ 60} h ${(left % 60).toString().padLeft(2, '0')} left' : '${math.max(1, left)} min left';
    return Row(children: [
      Container(
        width: 200 * u,
        height: 4 * u,
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(4 * u), color: Colors.white.withValues(alpha: .3)),
        child: FractionallySizedBox(
          widthFactor: entry.fraction.clamp(0.0, 1.0),
          heightFactor: 1,
          child: DecoratedBox(decoration: BoxDecoration(borderRadius: BorderRadius.circular(4 * u), color: Colors.white)),
        ),
      ),
      SizedBox(width: 12 * u),
      Flexible(
        child: Text(
          'E${episode.number} · ${episode.name} · $time',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w700, fontSize: 14 * u, color: Colors.white.withValues(alpha: .9)),
        ),
      ),
    ]);
  }
}

/// A small chip under the buttons (Favorite, Watch later, Watched): the film page's side
/// stack's style, smaller; on: a brighter fill and the icon filled in ember.
class _Chip extends StatelessWidget {
  const _Chip({required this.node, required this.icon, required this.label, required this.on, required this.onTap});
  final FocusNode node;
  final IconData icon;
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return LockedStop(
      onTap: onTap,
      focusNode: node,
      builder: (context, focused, pressed) => AnimatedScale(
        scale: pressed ? .96 : 1,
        duration: const Duration(milliseconds: 120),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: EdgeInsets.symmetric(horizontal: 11 * u, vertical: 8 * u),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10 * u),
            color: Colors.white.withValues(alpha: focused ? .34 : (on ? .28 : .16)),
            border: Border.all(color: Colors.white.withValues(alpha: focused ? .7 : .32), width: u),
            boxShadow: focused ? lockedGlow(u) : const [],
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 17 * u, color: on ? const Color(0xFFFF7A1F) : Colors.white),
            SizedBox(width: 8 * u),
            Text(label, style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w800, fontSize: 13 * u, height: 1.2, color: Colors.white)),
          ]),
        ),
      ),
    );
  }
}

// ───────────────────────── Seasons and episodes ─────────────────────────

/// The seasons as plain words spread across the column, the open one in ink over an ember line,
/// the others faint; a faint ‹ and › at the ends. More than three: the open one and its
/// neighbours.
class _SeasonTabs extends StatelessWidget {
  const _SeasonTabs({required this.seasons, required this.open});
  final List<Season> seasons;
  final int open;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    final from = seasons.length <= 3 ? 0 : (open - 1).clamp(0, seasons.length - 3);
    final shown = seasons.sublist(from, math.min(seasons.length, from + 3));
    final faint = sunsetInk.withValues(alpha: .4);
    final arrow = TextStyle(fontWeight: FontWeight.w800, fontSize: 18 * u, height: 1, color: faint);
    return Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('‹', style: arrow),
      for (final (i, s) in shown.indexed)
        Column(mainAxisSize: MainAxisSize.min, children: [
          Text(
            'Season ${s.number}',
            style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w800, fontSize: 17 * u, height: 1.2, color: from + i == open ? sunsetInk : sunsetInk.withValues(alpha: .42)),
          ),
          SizedBox(height: 6 * u),
          // (the line is as wide as the words: drawn under them, in a box their width)
          IntrinsicWidth(
            child: Container(
              height: 3 * u,
              constraints: BoxConstraints(minWidth: 70 * u),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(3 * u),
                gradient: from + i == open ? const LinearGradient(colors: [Color(0xFFE3481C), Color(0xFFFFA21F)]) : null,
              ),
            ),
          ),
        ]),
      Text('›', style: arrow),
    ]);
  }
}

/// An episode, one line: number, title, a check (watched) or a small bar (started), runtime.
/// Watched lines are fainter; the next one is softly marked; focused: solid white and the glow.
class _EpisodeLine extends StatelessWidget {
  const _EpisodeLine({
    required this.episode,
    required this.focusNode,
    required this.watched,
    required this.progress,
    required this.next,
    required this.open,
    required this.onTap,
  });
  final EpisodeInfo episode;
  final FocusNode focusNode;
  final bool watched, next, open;
  final double progress;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    final e = episode;
    final small = TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w700, fontSize: 13 * u, height: 1.2, color: sunsetInk.withValues(alpha: .6));
    return LockedStop(
      onTap: onTap,
      focusNode: focusNode,
      builder: (context, focused, pressed) {
        final lit = focused || open;
        return Opacity(
          opacity: watched && !lit ? .6 : 1,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            height: 46 * u,
            padding: EdgeInsets.symmetric(horizontal: 14 * u),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12 * u),
              color: lit ? Colors.white : (next ? Colors.white.withValues(alpha: .45) : Colors.transparent),
              boxShadow: lit ? lockedGlow(u) : const [],
            ),
            child: Row(children: [
              SizedBox(
                width: 22 * u,
                child: Text('${e.number}', style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w800, fontSize: 15 * u, height: 1.2, color: sunsetInk.withValues(alpha: .5))),
              ),
              SizedBox(width: 12 * u),
              Expanded(
                child: Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w800, fontSize: 16 * u, height: 1.2, color: sunsetInk)),
              ),
              if (watched) ...[
                SizedBox(width: 12 * u),
                Icon(Icons.check_rounded, size: 17 * u, color: const Color(0xFFD8361A)),
              ] else if (progress > 0) ...[
                SizedBox(width: 12 * u),
                Container(
                  width: 40 * u,
                  height: 4 * u,
                  alignment: Alignment.centerLeft,
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(4 * u), color: sunsetInk.withValues(alpha: .18)),
                  child: FractionallySizedBox(
                    widthFactor: progress.clamp(0.0, 1.0),
                    heightFactor: 1,
                    child: DecoratedBox(decoration: BoxDecoration(borderRadius: BorderRadius.circular(4 * u), color: const Color(0xFFD8361A))),
                  ),
                ),
              ],
              SizedBox(width: 12 * u),
              SizedBox(
                width: 64 * u,
                child: Text(
                  e.upcoming ? _soon(e.aired!) : (e.runtime == null || e.runtime == 0 ? '' : '${e.runtime}m'),
                  textAlign: TextAlign.right,
                  style: small,
                ),
              ),
            ]),
          ),
        );
      },
    );
  }

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  static String _soon(DateTime d) => '${_months[d.month - 1]} ${d.day}';
}

/// An episode's menu, under its line: Play, Mark watched (or unwatched), Mark watched up to it.
class _EpisodeMenu extends StatelessWidget {
  const _EpisodeMenu({required this.episode, required this.nodes, required this.watched, required this.onPlay, required this.onMark, required this.onMarkUpTo});
  final EpisodeInfo episode;
  final List<FocusNode> nodes;
  final bool watched;
  final VoidCallback onPlay, onMarkUpTo;
  final ValueChanged<bool> onMark;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    final e = 'E${episode.number}';
    return Padding(
      padding: EdgeInsets.only(top: 8 * u, left: 8 * u),
      child: Wrap(spacing: 8 * u, runSpacing: 8 * u, children: [
        _MenuPill(node: nodes[0], icon: Icons.play_arrow_rounded, label: 'Play $e', onTap: onPlay),
        _MenuPill(node: nodes[1], icon: watched ? Icons.remove_done_rounded : Icons.check_rounded, label: watched ? 'Mark unwatched' : 'Mark watched', onTap: () => onMark(!watched)),
        _MenuPill(node: nodes[2], icon: Icons.done_all_rounded, label: 'Mark watched up to $e', onTap: onMarkUpTo),
      ]),
    );
  }
}

/// A button on an episode's menu: white when focused, the glass's white wash when not.
class _MenuPill extends StatelessWidget {
  const _MenuPill({required this.node, required this.icon, required this.label, required this.onTap});
  final FocusNode node;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return Pressable(
      reveal: false,
      focusNode: node,
      onTap: onTap,
      focusColor: Colors.transparent,
      focusGlow: false,
      builder: (context, focused, pressed) => Container(
        padding: EdgeInsets.fromLTRB(10 * u, 7 * u, 13 * u, 7 * u),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10 * u),
          color: focused ? Colors.white : Colors.white.withValues(alpha: .4),
          boxShadow: focused ? lockedGlow(u) : const [],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 16 * u, color: focused ? const Color(0xFFD8361A) : sunsetInk),
          SizedBox(width: 6 * u),
          Text(label, style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w800, fontSize: 13 * u, height: 1.2, color: sunsetInk)),
        ]),
      ),
    );
  }
}

/// Similar shows: landscape cards with their logos, as the film page's collection row.
class _SimilarRow extends StatelessWidget {
  const _SimilarRow({required this.list, required this.onFocus});
  final List<Media> list;
  final VoidCallback onFocus;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return _Row(
      title: 'Similar shows',
      height: (16 + 180 + 8 + 22 + 14) * u,
      count: list.length,
      gap: 20 * u,
      onFocus: onFocus,
      item: (context, i) => _FilmCard(media: list[i], here: false, caption: list[i].year ?? ''),
    );
  }
}
