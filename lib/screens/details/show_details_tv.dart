part of 'details_page.dart';

// A show's page on a TV, Didi's locked design (2026-12-18, design canvas "Locked designs" > TV
// show details, board H1; tabs and watch order 2026-12-19, boards "Show page tabs" and "Watch
// order states", spec design/watch-order-locked-spec.md). One TV screen: on the left the show's
// card (its picture, title logo, details, story, where you are, Resume or Play, Trailer, and the
// Favorite / Watch later / Watched chips); on the right tabs as plain words (Watch order, the
// seasons, Films, Specials: only the ones the show has) over the open tab's lines. Under them,
// a row at a time: Similar shows, then Cast. The ground, glass, badges, buttons and rows are the
// film page's (movie_details_tv.dart).
//
// The remote: the page opens on Resume (Play). Right goes into the list (onto the next thing to
// watch when the open tab has it); Up and Down walk the lines; Left and Right change tab (Left
// from the first tab comes back to the card). OK on an episode opens its menu (Play, Mark
// watched, Mark watched up to it); on a film or special, Play / Mark watched (in Films: Play /
// Open film page); on a block of the watch order, its season opens on its next episode. Back
// closes a menu. The card stays the show.

/// Whether [m]'s page is the locked TV design for shows: a TMDB show, on a TV, in Sunset glass.
bool lockedShowPage(Media m) => tvLook && VyseColors.sunset && m.isTv && !m.anime && !m.isAddon;

typedef _Ep = EpisodeInfo;

/// What a tab over the list holds.
enum _TabKind { order, season, films, specials }

/// A tab: its kind, its season (for a season's), its words.
typedef _Tab = ({_TabKind kind, int season, String label});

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

  /// The show's films and specials, once known (none when the lookup fails or is slow).
  ShowExtras? _extras;
  List<OrderItem>? _orderCache;

  /// The tab open over the list (its place in [_tabs]); null until everything is known, then
  /// Watch order when the show has one, else the next episode's season.
  int? _tab;

  /// The play button on the card, the list's lines (by their place in the open tab).
  final _play = FocusNode(debugLabel: 'show:play');
  final _trailer = FocusNode(debugLabel: 'show:trailer');
  final _chips = List.generate(3, (i) => FocusNode(debugLabel: 'show:chip$i'));
  final _lines = <int, FocusNode>{};
  final _list = ScrollController();

  /// The line whose menu is open (its place in the open tab).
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
        _orderCache = null;
      });
      _loadExtras();
      await Future.wait([
        for (final s in seasons)
          _store.season(s.number).then((eps) {
            if (mounted) {
              setState(() {
                _episodes[s.number] = eps;
                _orderCache = null;
              });
            }
          }),
      ]);
    } catch (_) {
      if (mounted) setState(() => _episodesFailed = true);
    }
  }

  void _loadExtras() {
    void got(ShowExtras x) {
      if (mounted) {
        setState(() {
          _extras = x;
          _orderCache = null;
        });
      }
    }

    ShowExtras.of(widget.media, _store).timeout(const Duration(seconds: 12), onTimeout: () => const ShowExtras()).then(got, onError: (Object _) => got(const ShowExtras()));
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

  // ── the show's episodes, films and specials, and the next thing to watch ──

  bool get _allIn => _seasons != null && _seasons!.every((s) => _episodes.containsKey(s.number));

  /// Everything known: the episodes, and the films and specials.
  bool get _ready => _allIn && _extras != null;

  bool get _hasOrder => _extras?.any ?? false;

  List<_Tab> get _tabs => [
        if (_hasOrder) (kind: _TabKind.order, season: 0, label: 'Watch order'),
        for (final s in _seasons ?? const <Season>[]) (kind: _TabKind.season, season: s.number, label: 'Season ${s.number}'),
        if (_extras?.films.isNotEmpty ?? false) (kind: _TabKind.films, season: 0, label: 'Films'),
        if (_extras?.specials.isNotEmpty ?? false) (kind: _TabKind.specials, season: 0, label: 'Specials'),
      ];

  /// The watch order (the seasons, with the films and specials where they fit).
  List<OrderItem> get _order => _orderCache ??= watchOrder(
        {for (final s in _seasons ?? const <Season>[]) s.number: _episodes[s.number] ?? const <_Ep>[]},
        _extras?.all ?? const [],
      );

  /// Every episode out, in watch order.
  List<_Ep> get _aired => [
        for (final s in _seasons ?? const <Season>[]) ...[
          for (final e in _episodes[s.number] ?? const <_Ep>[])
            if (!e.upcoming) e,
        ],
      ];

  static String _key(_Ep e) => WatchProgress.itemKey(season: e.season, episode: e.number);

  /// The episode the show's progress points at next (specials, films left out), and whether it
  /// was started. The one on the go if there is one; else the one after the furthest watched;
  /// the first for a show not started (or all watched: it starts again).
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

  /// What Play plays: the next thing in watch order when the show has films or specials (an
  /// episode, a film or a special), else the next episode.
  ({WatchUnit? unit, bool started}) _nextUnit(WatchEntry? entry) {
    if (_hasOrder) return nextInOrder(unitsOf(_order), entry);
    final n = _next(entry);
    return (unit: n.episode == null ? null : (episode: n.episode, film: null), started: n.started);
  }

  /// Every episode out is watched.
  bool _allWatched(WatchEntry? entry) {
    final aired = _aired;
    if (!_allIn || aired.isEmpty || entry == null) return false;
    return aired.every((e) => (entry.episodes[_key(e)] ?? 0) >= WatchProgress.finishedAt);
  }

  void _playUnit(WatchUnit u) {
    if (u.film case final f?) {
      openPlayer(context, f);
    } else {
      openPlayer(context, widget.media, episode: u.episode!.toPlayer());
    }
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

  FocusNode _line(int i) => _lines.putIfAbsent(i, () => FocusNode(debugLabel: 'show:line$i'));

  _Tab? get _openTab {
    final tabs = _tabs, t = _tab;
    if (t == null || tabs.isEmpty) return null;
    return tabs[t.clamp(0, tabs.length - 1)];
  }

  List<_Ep> _seasonEpisodes(int season) => _episodes[season] ?? const [];

  /// How many lines the open tab has.
  int get _lineCount => switch (_openTab) {
        null => 0,
        (kind: _TabKind.order, season: _, label: _) => _order.length,
        (kind: _TabKind.season, :final season, label: _) => _seasonEpisodes(season).length,
        (kind: _TabKind.films, season: _, label: _) => _extras!.films.length,
        (kind: _TabKind.specials, season: _, label: _) => _extras!.specials.length,
      };

  /// The tab the page opens on: Watch order when there is one, else the next episode's season.
  int _homeTab(WatchEntry? entry) {
    if (_hasOrder) return 0;
    final next = _next(entry).episode;
    final i = next == null ? 0 : _tabs.indexWhere((t) => t.kind == _TabKind.season && t.season == next.season);
    return i < 0 ? 0 : i;
  }

  /// Puts focus on line [i] of the open tab (once it's built).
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

  /// The line of the open tab that holds [u] (-1: none).
  int _lineOf(WatchUnit u) {
    bool sameEp(_Ep? a, _Ep? b) => a != null && b != null && a.season == b.season && a.number == b.number;
    return switch (_openTab) {
      (kind: _TabKind.order, season: _, label: _) => _order.indexWhere((item) => switch (item) {
            OrderBlock(:final episodes) => episodes.any((e) => sameEp(e, u.episode)),
            OrderExtra(:final extra) => u.film != null ? extra.film?.key == u.film!.key : sameEp(extra.special, u.episode),
          }),
      (kind: _TabKind.season, :final season, label: _) => _seasonEpisodes(season).indexWhere((e) => sameEp(e, u.episode)),
      (kind: _TabKind.films, season: _, label: _) => _extras!.films.indexWhere((x) => x.film?.key == u.film?.key),
      (kind: _TabKind.specials, season: _, label: _) => _extras!.specials.indexWhere((x) => sameEp(x.special, u.episode)),
      null => -1,
    };
  }

  /// Into the list from the card: onto the next thing to watch. With a watch order, the open
  /// tab stays (on its line holding the next thing, if any); without, its season opens.
  bool _intoList() {
    final tabs = _tabs;
    if (tabs.isEmpty) return false;
    final entry = WatchProgress.find(widget.media);
    final next = _nextUnit(entry).unit;
    if (!_hasOrder || _tab == null) setState(() => _tab = _homeTab(entry));
    if (_lineCount == 0) return true;
    final i = next == null ? 0 : _lineOf(next);
    _focusLine(i < 0 ? 0 : i);
    return true;
  }

  /// Tab [to] opens, focus on its line [line].
  void _openTabAt(int to, {int line = 0}) {
    _closeMenu(refocus: false);
    setState(() => _tab = to);
    if (_list.hasClients) _list.jumpTo(0);
    _focusLine(line);
  }

  KeyEventResult _onListKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final focused = FocusManager.instance.primaryFocus;
    final i = _lines.entries.where((x) => x.value == focused).firstOrNull?.key;
    if (i == null) return KeyEventResult.ignored; // (in the menu: it has its own keys)
    final t = _tab ?? 0, count = _lineCount;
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
        if (t > 0) {
          _openTabAt(t - 1);
        } else {
          _play.requestFocus();
        }
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowRight:
        if (t + 1 < _tabs.length) _openTabAt(t + 1);
        return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Left and Right along the card's two lines (Resume, Trailer; the chips): off the right end,
  /// into the list.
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

  // ── a line's menu ──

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
    final live = _menuNodes.where((n) => n.context != null).toList();
    final at = live.indexWhere((n) => n.hasPrimaryFocus);
    switch (e.logicalKey) {
      case LogicalKeyboardKey.arrowLeft:
        if (at > 0) live[at - 1].requestFocus();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowRight:
        if (at >= 0 && at + 1 < live.length) live[at + 1].requestFocus();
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

  /// Marks a film or special watched or not.
  void _markExtra(ShowExtra x, {required bool watched}) {
    if (x.film case final f?) {
      setFilmWatched(context, f, watched: watched, runtime: x.runtime);
    } else {
      setEpisodesWatched(context, widget.media, [x.special!.toMark()], watched: watched);
    }
    _closeMenu();
  }

  /// The whole show watched (every episode out), or none of it.
  void _markShow({required bool watched}) {
    final aired = _aired;
    if (aired.isEmpty) return;
    setEpisodesWatched(context, widget.media, [for (final x in aired) x.toMark()], watched: watched, what: 'Every episode');
  }

  /// OK on a block of the watch order: its season's tab opens, on the block's next episode.
  void _openBlock(OrderBlock b, WatchEntry? entry) {
    final to = _tabs.indexWhere((t) => t.kind == _TabKind.season && t.season == b.season);
    if (to < 0) return;
    final aired = [for (final e in b.episodes) if (!e.upcoming) e];
    final next = aired.where((e) => !unitWatched((episode: e, film: null), entry)).firstOrNull ?? b.episodes.first;
    final line = _seasonEpisodes(b.season).indexWhere((e) => e.number == next.number);
    _openTabAt(to, line: line < 0 ? 0 : line);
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
                              final next = _ready ? _nextUnit(entry) : (unit: null, started: false);
                              // (the list opens on Watch order, or the next episode's season)
                              if (_tab == null && _ready) _tab = _homeTab(entry);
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
                                      next: next.unit,
                                      started: next.started,
                                      onPlay: () {
                                        final n = next.unit;
                                        if (n != null) return _playUnit(n);
                                        // (until everything is known: the next one as Continue watching knows it)
                                        openPlayer(context, media, episode: _ready || _episodesFailed ? null : UpNext.playNext(media));
                                      },
                                      allWatched: _allWatched(entry),
                                      play: _play,
                                      trailer: _trailer,
                                      chips: _chips,
                                      onMarkShow: _markShow,
                                    ),
                                  ),
                                ),
                                SizedBox(width: 40 * u),
                                Expanded(child: _listColumn(u, entry, next.unit)),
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

  /// The tabs as plain words, and the open one's lines under them.
  Widget _listColumn(double u, WatchEntry? entry, WatchUnit? next) {
    if (_episodesFailed && !_allIn) {
      return Padding(
        padding: EdgeInsets.only(top: 8 * u),
        child: Text("Couldn't load the episodes", style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w700, fontSize: 16 * u, color: sunsetInk.withValues(alpha: .6))),
      );
    }
    final tabs = _tabs;
    final tab = _openTab;
    if (!_ready || tabs.isEmpty || tab == null) return const SizedBox();
    final count = _lineCount;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(height: 4 * u),
      _Tabs(labels: [for (final t in tabs) t.label], open: _tab!.clamp(0, tabs.length - 1)),
      SizedBox(height: 10 * u),
      Container(height: u, color: sunsetInk.withValues(alpha: .12)),
      SizedBox(height: 17 * u),
      Expanded(
        child: Focus(
          skipTraversal: true,
          onKeyEvent: _onListKey,
          child: ListView.builder(
            // (a new list for each tab: lines don't carry over)
            key: ValueKey('show:tab:${tab.label}'),
            controller: _list,
            padding: EdgeInsets.zero,
            clipBehavior: Clip.none,
            itemCount: count,
            itemBuilder: (context, i) {
              final (line, menu) = _lineAt(tab, i, entry, next);
              return Padding(
                padding: EdgeInsets.only(bottom: 4 * u),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  line,
                  if (_menu == i && menu != null)
                    Focus(
                      skipTraversal: true,
                      onKeyEvent: _onMenuKey,
                      onFocusChange: (inside) {
                        if (!inside && _menu == i) setState(() => _menu = null);
                      },
                      child: _LineMenu(nodes: _menuNodes, items: menu),
                    ),
                ]),
              );
            },
          ),
        ),
      ),
    ]);
  }

  /// Line [i] of [tab], and its menu (null: OK does something else, or nothing).
  (Widget, List<_MenuItem>?) _lineAt(_Tab tab, int i, WatchEntry? entry, WatchUnit? next) {
    final node = _line(i), open = _menu == i;
    switch (tab.kind) {
      case _TabKind.season:
        final e = _seasonEpisodes(tab.season)[i];
        final unit = (episode: e, film: null);
        final watched = unitWatched(unit, entry);
        final isNext = next?.episode != null && _key(next!.episode!) == _key(e);
        final on = _currentKey(entry) == _key(e) && !entry!.finished && entry.position > Duration.zero;
        return (
          _StateLine(
            node: node,
            code: 'E${e.number}',
            title: e.name,
            sub: on ? "You're here" : null,
            state: _stateOf(unit, entry, runtime: e.runtime, upcoming: e.upcoming ? e.aired : null),
            next: isNext,
            open: open,
            onTap: e.upcoming ? () {} : () => _openMenu(i),
          ),
          [
            (icon: Icons.play_arrow_rounded, label: 'Play E${e.number}', onTap: () => openPlayer(context, widget.media, episode: e.toPlayer())),
            (icon: watched ? Icons.remove_done_rounded : Icons.check_rounded, label: watched ? 'Mark unwatched' : 'Mark watched', onTap: () => _mark(e, watched: !watched)),
            (icon: Icons.done_all_rounded, label: 'Mark watched up to E${e.number}', onTap: () => _mark(e, watched: true, upTo: true)),
          ],
        );
      case _TabKind.order:
        return switch (_order[i]) {
          OrderBlock() && final b => (
              _StateLine(
                node: node,
                title: b.title,
                sub: _blockSub(b, entry),
                state: _blockState(b, entry),
                next: next?.episode != null && b.episodes.any((e) => _key(e) == _key(next!.episode!)),
                open: open,
                onTap: () => _openBlock(b, entry),
              ),
              null,
            ),
          OrderExtra(:final extra) => _extraLine(extra, i, node, open, entry, next, code: null),
        };
      case _TabKind.films:
        final x = _extras!.films[i];
        return _extraLine(x, i, node, open, entry, next, code: 'F${i + 1}', filmMenu: true);
      case _TabKind.specials:
        final x = _extras!.specials[i];
        return _extraLine(x, i, node, open, entry, next, code: 'SP${i + 1}');
    }
  }

  (Widget, List<_MenuItem>?) _extraLine(ShowExtra x, int i, FocusNode node, bool open, WatchEntry? entry, WatchUnit? next, {required String? code, bool filmMenu = false}) {
    final unit = (episode: x.special, film: x.film);
    final watched = unitWatched(unit, entry);
    final isNext = next != null && (x.film != null ? next.film?.key == x.film!.key : next.episode != null && next.film == null && _key(next.episode!) == _key(x.special!));
    final inOrder = code == null;
    return (
      _StateLine(
        node: node,
        code: code,
        title: x.title,
        sub: inOrder ? (x.upcoming ? 'Coming ${_soon(x.date!)}' : (x.runtime == null || x.runtime == 0 ? null : _length(x.runtime!))) : null,
        badge: x.kind,
        state: inOrder ? _stateOf(unit, entry, runtime: x.runtime, upcoming: null, notStarted: 'Not started') : _stateOf(unit, entry, runtime: x.runtime, upcoming: x.upcoming ? x.date : null),
        next: isNext,
        open: open,
        onTap: x.upcoming ? () {} : () => _openMenu(i),
      ),
      [
        (icon: Icons.play_arrow_rounded, label: 'Play', onTap: () => _playUnit(unit)),
        if (filmMenu)
          (icon: Icons.info_outline_rounded, label: 'Open film page', onTap: () => openDetails(context, x.film!))
        else
          (icon: watched ? Icons.remove_done_rounded : Icons.check_rounded, label: watched ? 'Mark unwatched' : 'Mark watched', onTap: () => _markExtra(x, watched: !watched)),
      ],
    );
  }

  static String? _currentKey(WatchEntry? e) => e == null || e.season == null || e.episode == null ? null : WatchProgress.itemKey(season: e.season, episode: e.episode);

  /// Minutes left in [u], [frac] of the way through (the saved spot's own when it is the one on
  /// the go, else from its length).
  int? _minutesLeft(WatchUnit u, double frac, WatchEntry? entry, int? runtime) {
    if (u.film case final f?) {
      final e = WatchProgress.find(f);
      if (e != null && e.duration > Duration.zero) return math.max(1, e.left.inMinutes);
    } else if (entry != null && _currentKey(entry) == _key(u.episode!) && entry.duration > Duration.zero) {
      return math.max(1, entry.left.inMinutes);
    }
    if (runtime == null || runtime == 0) return null;
    return math.max(1, (runtime * (1 - frac)).round());
  }

  /// A line's state on the right, and its bar: Watched, time left (with the bar), else its
  /// length (or when it comes out), or [notStarted] in words.
  _LineState _stateOf(WatchUnit u, WatchEntry? entry, {int? runtime, DateTime? upcoming, String? notStarted}) {
    final frac = unitDone(u, entry);
    if (frac >= WatchProgress.finishedAt) return const _LineState.watched();
    if (frac > 0) {
      final left = _minutesLeft(u, frac, entry, runtime);
      return _LineState.part(left == null ? 'Started' : _left(left), frac);
    }
    if (upcoming != null) return _LineState.text(_soon(upcoming));
    return _LineState.text(notStarted ?? (runtime == null || runtime == 0 ? '' : _length(runtime)));
  }

  /// A block's subline: how many episodes, how many watched, where you are.
  String _blockSub(OrderBlock b, WatchEntry? entry) {
    final aired = [for (final e in b.episodes) if (!e.upcoming) e];
    if (aired.isEmpty) return b.episodes.first.aired == null ? 'Coming soon' : 'Coming ${_soon(b.episodes.first.aired!)}';
    final n = aired.length, eps = n == 1 ? '1 episode' : '$n episodes';
    final w = aired.where((e) => unitWatched((episode: e, film: null), entry)).length;
    if (w == n) return '$eps · all watched';
    final on = aired.where((e) => _currentKey(entry) == _key(e) && !entry!.finished && entry.position > Duration.zero).firstOrNull;
    if (w == 0 && on == null) return eps;
    return [
      '$w of $n watched',
      if (on != null) "you're on E${on.number}",
      if (on != null) _left(math.max(1, entry!.left.inMinutes)),
    ].join(' · ');
  }

  _LineState _blockState(OrderBlock b, WatchEntry? entry) {
    final aired = [for (final e in b.episodes) if (!e.upcoming) e];
    if (aired.isEmpty) return const _LineState.text('');
    final done = [for (final e in aired) unitDone((episode: e, film: null), entry).clamp(0.0, 1.0)];
    final w = done.where((f) => f >= WatchProgress.finishedAt).length;
    if (w == aired.length) return const _LineState.watched();
    final sum = done.fold<double>(0, (a, f) => a + (f >= WatchProgress.finishedAt ? 1 : f));
    if (sum <= 0) return const _LineState.text('Not started');
    return _LineState.part('$w of ${aired.length} watched', sum / aired.length);
  }

  static String _length(int m) => m >= 60 ? '${m ~/ 60}h ${(m % 60).toString().padLeft(2, '0')}' : '${m}m';
  static String _left(int m) => m >= 60 ? '${m ~/ 60} h ${(m % 60).toString().padLeft(2, '0')} left' : '$m min left';
  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  static String _soon(DateTime d) => '${_months[d.month - 1]} ${d.day}';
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
    required this.onPlay,
    required this.allWatched,
    required this.play,
    required this.trailer,
    required this.chips,
    required this.onMarkShow,
  });
  final Media media;
  final MediaDetails? details;
  final bool failed, started, allWatched;
  final VoidCallback onRetry, onPlay;
  final WatchEntry? entry;

  /// The next thing to watch: an episode, a special or a film.
  final WatchUnit? next;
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
    final verb = started ? 'Resume' : 'Play';
    final ep = n?.episode;
    final label = switch (n) {
      null => 'Play',
      (film: final f?, episode: _) => '$verb ${f.title}',
      _ when ep!.season > 0 => '$verb S${ep.season} · E${ep.number}',
      _ => '$verb ${ep.name}',
    };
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
              if (started && n != null)
                if (_progressOf(n, entry) case final p?) ...[SizedBox(height: 14 * u), p],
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
                      onTap: onPlay,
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

/// Where you are in the next thing, started: its bar and time left (a film's own progress; an
/// episode's or special's, the show's).
Widget? _progressOf(WatchUnit n, WatchEntry? entry) {
  if (n.film case final f?) {
    final e = WatchProgress.find(f);
    if (e == null || e.duration <= Duration.zero) return null;
    return _NextProgress(fraction: e.fraction, left: e.left, what: f.title);
  }
  final ep = n.episode!;
  if (entry == null || entry.season != ep.season || entry.episode != ep.number) return null;
  return _NextProgress(fraction: entry.fraction, left: entry.left, what: '${ep.season > 0 ? 'E${ep.number}' : 'Special'} · ${ep.name}');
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


/// Where you are in the next thing to watch: a white bar, then "E5 · The Low Water · 22 min left".
class _NextProgress extends StatelessWidget {
  const _NextProgress({required this.fraction, required this.left, required this.what});
  final double fraction;
  final Duration left;
  final String what;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    final m = left.inMinutes;
    final time = m >= 60 ? '${m ~/ 60} h ${(m % 60).toString().padLeft(2, '0')} left' : '${math.max(1, m)} min left';
    return Row(children: [
      Container(
        width: 200 * u,
        height: 4 * u,
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(4 * u), color: Colors.white.withValues(alpha: .3)),
        child: FractionallySizedBox(
          widthFactor: fraction.clamp(0.0, 1.0),
          heightFactor: 1,
          child: DecoratedBox(decoration: BoxDecoration(borderRadius: BorderRadius.circular(4 * u), color: Colors.white)),
        ),
      ),
      SizedBox(width: 12 * u),
      Flexible(
        child: Text(
          '$what · $time',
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


// ───────────────────────── Tabs and lines ─────────────────────────

/// The tabs as plain words spread across the column, the open one in ink over an ember line,
/// the others faint; a faint ‹ and › at the ends. More than five: the open one and its
/// neighbours.
class _Tabs extends StatelessWidget {
  const _Tabs({required this.labels, required this.open});
  final List<String> labels;
  final int open;

  static const _shown = 5;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    final from = labels.length <= _shown ? 0 : (open - 2).clamp(0, labels.length - _shown);
    final shown = labels.sublist(from, math.min(labels.length, from + _shown));
    final faint = sunsetInk.withValues(alpha: .4);
    final arrow = TextStyle(fontWeight: FontWeight.w800, fontSize: 18 * u, height: 1, color: faint);
    return Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('‹', style: arrow),
      for (final (i, label) in shown.indexed)
        // (squeezed, not cut, when the words don't fit the column)
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: IntrinsicWidth(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w800, fontSize: 14 * u, height: 1.2, color: from + i == open ? sunsetInk : sunsetInk.withValues(alpha: .42)),
            ),
            SizedBox(height: 6 * u),
            // (the line is as wide as the words)
            Container(
              height: 3 * u,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(3 * u),
                gradient: from + i == open ? const LinearGradient(colors: [Color(0xFFE3481C), Color(0xFFFFA21F)]) : null,
              ),
            ),
          ]),
        ),
          ),
        ),
      Text('›', style: arrow),
    ]);
  }
}

/// A line's state, written out on the right (Didi found marks alone unclear): Watched (an
/// ember-tint pill with a check), part way (a white pill, "9 min left" or "2 of 3 watched", and a
/// bar under the title), else plain grey words (its length, when it comes out, Not started).
class _LineState {
  const _LineState.watched()
      : text = 'Watched',
        watched = true,
        bar = null;
  const _LineState.part(this.text, double this.bar) : watched = false;
  const _LineState.text(this.text)
      : watched = false,
        bar = null;
  final String text;
  final bool watched;

  /// How far along, for the bar (null: no bar).
  final double? bar;
}

const _ember = Color(0xFFE3481C);

/// A line of the list: an episode (of a season, or a special), a film, or a block of the watch
/// order. Its code (E3, F1, SP1; none in Watch order), title, subline, bar, badge and state; the
/// next thing to watch is softly marked; focused: solid white and the glow.
class _StateLine extends StatelessWidget {
  const _StateLine({
    required this.node,
    required this.title,
    required this.state,
    required this.next,
    required this.open,
    required this.onTap,
    this.code,
    this.sub,
    this.badge,
  });
  final FocusNode node;
  final String? code, sub;
  final String title;
  final ExtraKind? badge;
  final _LineState state;
  final bool next, open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    final bar = state.bar;
    return LockedStop(
      onTap: onTap,
      focusNode: node,
      builder: (context, focused, pressed) {
        final lit = focused || open;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          constraints: BoxConstraints(minHeight: 50 * u),
          padding: EdgeInsets.symmetric(horizontal: 14 * u, vertical: 6 * u),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12 * u),
            color: lit ? Colors.white : (next ? Colors.white.withValues(alpha: .45) : Colors.transparent),
            boxShadow: lit ? lockedGlow(u) : const [],
          ),
          child: Row(children: [
            if (code != null) ...[
              ConstrainedBox(
                constraints: BoxConstraints(minWidth: 26 * u),
                child: Text(code!, style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w800, fontSize: 13 * u, height: 1.2, color: sunsetInk.withValues(alpha: .5))),
              ),
              SizedBox(width: 12 * u),
            ],
            Expanded(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w800, fontSize: 16 * u, height: 1.25, color: sunsetInk)),
                if (sub != null) ...[
                  SizedBox(height: u),
                  Text(sub!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w700, fontSize: 12 * u, height: 1.25, color: sunsetInk.withValues(alpha: .6))),
                ],
                if (bar != null) ...[
                  SizedBox(height: 7 * u),
                  _DotBar(fraction: bar),
                  SizedBox(height: 2 * u),
                ],
              ]),
            ),
            if (badge case final b?) ...[
              SizedBox(width: 12 * u),
              _KindBadge(kind: b),
            ],
            SizedBox(width: 12 * u),
            ConstrainedBox(
              constraints: BoxConstraints(minWidth: 92 * u),
              child: Align(alignment: Alignment.centerRight, widthFactor: 1, child: _StateWords(state: state)),
            ),
          ]),
        );
      },
    );
  }
}

/// A bar of how far along: ember over a faint track, with a white dot ringed in ember at the
/// spot you stopped.
class _DotBar extends StatelessWidget {
  const _DotBar({required this.fraction});
  final double fraction;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    final f = fraction.clamp(0.0, 1.0);
    return SizedBox(
      height: 11 * u,
      child: LayoutBuilder(
        builder: (context, box) => Stack(clipBehavior: Clip.none, alignment: Alignment.centerLeft, children: [
          Container(height: 4 * u, decoration: BoxDecoration(borderRadius: BorderRadius.circular(4 * u), color: sunsetInk.withValues(alpha: .14))),
          Container(
            width: box.maxWidth * f,
            height: 4 * u,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(4 * u), gradient: const LinearGradient(colors: [_ember, Color(0xFFFF7A1F)])),
          ),
          Positioned(
            left: box.maxWidth * f - 5.5 * u,
            child: Container(
              width: 11 * u,
              height: 11 * u,
              decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white, border: Border.all(color: _ember, width: 2 * u)),
            ),
          ),
        ]),
      ),
    );
  }
}

/// A film's or special's badge: ember for Film, grey for OVA, Special, Short, Recap.
class _KindBadge extends StatelessWidget {
  const _KindBadge({required this.kind});
  final ExtraKind kind;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    final film = kind == ExtraKind.film;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 7 * u, vertical: 3 * u),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6 * u),
        gradient: film ? const LinearGradient(colors: [_ember, Color(0xFFFF7A1F)]) : null,
        color: film ? null : sunsetInk.withValues(alpha: .08),
      ),
      child: Text(kind.label, style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w800, fontSize: 10 * u, height: 1.2, color: film ? Colors.white : sunsetInk.withValues(alpha: .7))),
    );
  }
}

/// The state on the right of a line, in words.
class _StateWords extends StatelessWidget {
  const _StateWords({required this.state});
  final _LineState state;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    final pill = TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w800, fontSize: 12 * u, height: 1.2);
    if (state.watched) {
      return Container(
        padding: EdgeInsets.fromLTRB(5 * u, 4 * u, 10 * u, 4 * u),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(99 * u), color: _ember.withValues(alpha: .12)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 18 * u,
            height: 18 * u,
            decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [_ember, Color(0xFFFFA21F)])),
            child: Icon(Icons.check_rounded, size: 12 * u, color: Colors.white),
          ),
          SizedBox(width: 6 * u),
          Text('Watched', style: pill.copyWith(color: const Color(0xFFB8321A))),
        ]),
      );
    }
    if (state.bar != null) {
      return Container(
        padding: EdgeInsets.symmetric(horizontal: 10 * u, vertical: 4 * u),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(99 * u),
          color: Colors.white.withValues(alpha: .85),
          border: Border.all(color: sunsetInk.withValues(alpha: .14), width: u),
        ),
        child: Text(state.text, style: pill.copyWith(color: sunsetInk)),
      );
    }
    return Text(state.text, textAlign: TextAlign.right, style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w700, fontSize: 13 * u, height: 1.2, color: sunsetInk.withValues(alpha: .6)));
  }
}

/// A button on a line's menu.
typedef _MenuItem = ({IconData icon, String label, VoidCallback onTap});

/// A line's menu, under it: an episode's Play, Mark watched (or unwatched), Mark watched up to
/// it; a film's or special's Play and Mark watched (or Open film page).
class _LineMenu extends StatelessWidget {
  const _LineMenu({required this.nodes, required this.items});
  final List<FocusNode> nodes;
  final List<_MenuItem> items;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return Padding(
      padding: EdgeInsets.only(top: 8 * u, left: 8 * u, bottom: 4 * u),
      child: Wrap(spacing: 8 * u, runSpacing: 8 * u, children: [
        for (final (i, m) in items.indexed) _MenuPill(node: nodes[i], icon: m.icon, label: m.label, onTap: m.onTap),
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
