// TV, Sunset glass: Search (the locked board "Search · locked", Didi 2026-12-18; spec
// design/search-locked-spec.md). Pressing the slim bar's magnifier grows only that row into a
// white pill search bar; the page stays where it is under a strong light glass, and the
// Android TV keyboard covers the bottom, so everything sits above it:
//
// - a list rising from the bar's height (left 600): your recent searches while the bar is
//   empty, the matches while you type (up to 5, the best closest to the bar, the typed letters
//   in ember, a Film or Show tag). Titles match by name, and an actor's name finds their
//   best-known titles too;
// - on the right a preview card: the title's logo on its poster, "year · length (or seasons) ·
//   ★ rating", and its story under it. Trending while the bar is empty, the best match while
//   typing, and the focused title in the list ("Selected", bigger, with the glow).
//
// Up from the bar moves into the list (the keyboard goes); Down from its first row goes back to
// the bar (and the keyboard). OK on a title opens its details page. Back closes Search.

import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/nav.dart';
import '../../core/theme.dart';
import '../../data/catalog/tmdb.dart';
import '../../dpad/dpad_root.dart' show backBindings;
import '../../widgets/common.dart' show Pressable;
import '../../widgets/locked_kit.dart';
import '../home/movies_screen_tv.dart' show LockedFacts, LockedPoster;

/// The glass over the page while Search is open: under the slim bar (which stays), over the
/// page. One flat colour, no blur (a TV's budget).
class SearchGlassTv extends StatelessWidget {
  const SearchGlassTv({super.key});

  @override
  Widget build(BuildContext context) => const ColoredBox(color: Color(0xF0FFF0E4));
}

/// Search, over the page and the slim bar. [onClose] takes it away (Back, or a title opened);
/// [shows] puts shows first (opened in the TV Shows space).
class SearchTv extends StatefulWidget {
  const SearchTv({super.key, required this.onClose, this.shows = false});
  final VoidCallback onClose;
  final bool shows;

  @override
  State<SearchTv> createState() => _SearchTvState();
}

/// The board's places, at 1280 × 720.
const _barLeft = 18.0, _barTop = 338.0, _barW = 560.0, _barH = 48.0;
const _listLeft = 600.0, _listW = 330.0, _rowH = 46.0, _rowStep = 52.0, _firstRowTop = 274.0;
const _previewLeft = 960.0;

/// The most rows the list shows.
const _most = 5;

class _SearchTvState extends State<SearchTv> {
  final _text = TextEditingController();
  final _field = FocusNode(debugLabel: 'search field');
  final _rows = [for (var i = 0; i < _most; i++) FocusNode(debugLabel: 'search row $i')];
  Timer? _debounce;

  /// What was searched for ('' = the bar is empty).
  String _query = '';

  /// Its matches, best first (null while they are coming).
  List<Media>? _found;

  /// Trending, for the preview while the bar is empty.
  Media? _trending;

  /// The row with focus (null while the bar has it).
  int? _at;

  @override
  void initState() {
    super.initState();
    _text.addListener(_typed);
    for (final (i, n) in _rows.indexed) {
      n.addListener(() {
        if (n.hasFocus && _at != i) setState(() => _at = i);
      });
    }
    _field.addListener(() {
      if (_field.hasFocus && _at != null) setState(() => _at = null);
    });
    HomeFeed.instance.trendingToday().then((all) {
      final first = all.where((m) => !m.anime && m.posterPath != null).firstOrNull;
      if (mounted && first != null) setState(() => _trending = first);
    }, onError: (Object _) {});
    // the bar takes focus as it opens, and with it the keyboard
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _field.requestFocus();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _text.dispose();
    _field.dispose();
    for (final n in _rows) {
      n.dispose();
    }
    super.dispose();
  }

  void _typed() {
    final q = _text.text.trim();
    if (q == _query) {
      setState(() {}); // the clear mark
      return;
    }
    _debounce?.cancel();
    if (q.isEmpty) {
      setState(() {
        _query = '';
        _found = null;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 280), () => _search(q));
    setState(() {});
  }

  Future<void> _search(String q) async {
    setState(() => _query = q);
    try {
      final feed = HomeFeed.instance;
      final (films, shows, people) = await (
        feed.searchMedia(q, tv: false),
        feed.searchMedia(q, tv: true),
        // (an actor's name finds their best-known titles too: Didi, 2026-12-18)
        feed.searchPeople(q).catchError((Object _) => <Person>[]),
      ).wait;
      final actor = _actorFor(q, people);
      final known = actor == null ? const <Media>[] : await feed.person(actor.id).then((p) => p.knownFor, onError: (Object _) => const <Media>[]);
      if (!mounted || _query != q) return;
      setState(() => _found = mergeActor(q, rankSearch(q, films, shows, showsFirst: widget.shows), known).take(_most).toList());
      // remembered once it has been settled on for a moment
      Timer(const Duration(milliseconds: 1600), () {
        if (mounted && _query == q) RecentSearches.add(q);
      });
    } catch (_) {
      if (mounted && _query == q) setState(() => _found = const []);
    }
  }

  /// What the list shows: the matches, or your recent searches while the bar is empty.
  List<Object> get _lines {
    if (_text.text.trim().isEmpty) return RecentSearches.items.value.take(_most).toList();
    return _found ?? const [];
  }

  void _clear() {
    _text.clear();
    _field.requestFocus();
  }

  void _close() {
    // (the keyboard goes with the bar)
    _field.unfocus();
    widget.onClose();
  }

  void _pick(Object line) {
    switch (line) {
      case final String recent:
        _text.value = TextEditingValue(text: recent, selection: TextSelection.collapsed(offset: recent.length));
        _field.requestFocus();
      case final Media media:
        RecentSearches.add(_query);
        _close();
        unawaited(openDetails(context, media));
    }
  }

  /// Up from the bar: into the list, on the row closest to it (the keyboard goes as the bar
  /// loses focus).
  KeyEventResult _onFieldKey(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.arrowUp) {
      if (_lines.isNotEmpty) _rows.first.requestFocus();
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.arrowDown) return KeyEventResult.handled;
    return KeyEventResult.ignored;
  }

  /// In the list: Up and Down walk it (Down from the closest row goes back to the bar), Left
  /// and Right stay.
  KeyEventResult _onRowKey(int i, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.arrowUp) {
      if (i + 1 < _lines.length) _rows[i + 1].requestFocus();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowDown) {
      i == 0 ? _field.requestFocus() : _rows[i - 1].requestFocus();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight) return KeyEventResult.handled;
    return KeyEventResult.ignored; // (OK: the row's own tap)
  }

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    final empty = _text.text.trim().isEmpty;
    final lines = _lines;
    final inList = _at != null;
    final none = !empty && _found != null && _found!.isEmpty && _query == _text.text.trim();
    final Media? preview = empty
        ? _trending
        : (inList && _at! < lines.length ? lines[_at!] as Media : (_found?.firstOrNull));
    return CallbackShortcuts(
      bindings: backBindings(_close),
      child: FocusScope(
        child: Stack(children: [
          // the list, rising from the bar's height
          if (none)
            Positioned(left: _listLeft * u, top: 250 * u, width: 600 * u, child: _NoMatches(query: _text.text.trim()))
          else ...[
            if (empty && lines.isNotEmpty)
              Positioned(
                left: (_listLeft + 4) * u,
                top: (_firstRowTop - _rowStep * (lines.length - 1) - 26) * u,
                child: Text('Recent searches', style: _small(u, .6)),
              ),
            for (final (i, line) in lines.indexed)
              Positioned(
                left: _listLeft * u,
                top: (_firstRowTop - _rowStep * i) * u,
                width: _listW * u,
                height: _rowH * u,
                child: Focus(
                  canRequestFocus: false,
                  skipTraversal: true,
                  onKeyEvent: (_, e) => _onRowKey(i, e),
                  child: Pressable(
                    focusNode: _rows[i],
                    onTap: () => _pick(line),
                    focusGlow: false,
                    focusColor: Colors.transparent,
                    reveal: false,
                    builder: (context, _, _) => _Row(
                      line: line,
                      query: _query,
                      focused: _at == i,
                      // the closest line (the best match), softly marked until you move in
                      marked: !inList && i == 0,
                    ),
                  ),
                ),
              ),
          ],
          // the preview
          if (preview != null && !none)
            Positioned(
              left: _previewLeft * u,
              top: 40 * u,
              width: 280 * u,
              child: _Preview(
                key: ValueKey(preview.key),
                media: preview,
                heading: inList ? 'Selected' : (empty ? 'Trending' : 'Top match'),
                big: inList,
              ),
            ),
          // the bar: grown from the slim bar's magnifier
          Positioned(
            left: _barLeft * u,
            top: _barTop * u,
            height: _barH * u,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              builder: (context, t, child) => SizedBox(width: (_barH + (_barW - _barH) * t) * u, child: Opacity(opacity: t, child: child)),
              child: _Bar(text: _text, focus: _field, onKey: _onFieldKey, onClear: _clear, onSubmit: (_) => _lines.isEmpty ? null : _rows.first.requestFocus()),
            ),
          ),
        ]),
      ),
    );
  }
}

TextStyle _small(double u, double alpha) =>
    TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w700, fontSize: 13 * u, height: 1.3, color: sunsetInk.withValues(alpha: alpha));

/// The person [q] most likely names: an actor whose name has the words, the best known first
/// (null for words of one or two letters, which would name half of TMDB).
Person? _actorFor(String q, List<Person> people) {
  final words = q.toLowerCase().trim();
  if (words.length < 3) return null;
  final named = people.where((p) => p.department == 'Acting' && p.name.toLowerCase().contains(words)).toList()
    ..sort((a, b) => b.popularity.compareTo(a.popularity));
  return named.firstOrNull;
}

/// Titles that match [q] by name, with the [known] titles of the actor it names: the actor's
/// lead when their name fits the words better than any title does ("zendaya"), else follow the
/// titles ("night" finds The Long Night before an actor called Knight). A title comes once.
List<Media> mergeActor(String q, List<Media> titles, List<Media> known) {
  if (known.isEmpty) return titles;
  final words = q.toLowerCase().trim();
  final best = titles.isEmpty ? 0 : _match(titles.first.title, words);
  final theirs = [for (final m in known) if (!m.anime) m];
  final lead = best < 2; // no title starts with the words: they are most likely a name
  final first = lead ? theirs : titles, then = lead ? titles : theirs;
  final seen = <String>{};
  return [for (final m in [...first, ...then]) if (seen.add(m.key)) m];
}

/// How well a title fits the words: 3 it is them, 2 it starts with them, 1 it has them.
int _match(String title, String words) {
  final t = title.toLowerCase();
  if (t == words) return 3;
  if (t.startsWith(words)) return 2;
  return t.contains(words) ? 1 : 0;
}

/// The matches for [q], best first: a title that is the words, then one that starts with them,
/// then one that has them, each by how many voted; films first, or shows ([showsFirst], in the
/// TV Shows space) when it's otherwise even.
List<Media> rankSearch(String q, List<Media> films, List<Media> shows, {bool showsFirst = false}) {
  final words = q.toLowerCase().trim();
  int match(Media m) => _match(m.title, words);

  final all = [...films, ...shows].where((m) => !m.anime).toList();
  final order = {for (final (i, m) in all.indexed) m.key: i};
  all.sort((a, b) {
    final byMatch = match(b).compareTo(match(a));
    if (byMatch != 0) return byMatch;
    final space = (a.isTv == showsFirst ? 0 : 1).compareTo(b.isTv == showsFirst ? 0 : 1);
    if (space != 0) return space;
    final votes = b.voteCount.compareTo(a.voteCount);
    return votes != 0 ? votes : order[a.key]!.compareTo(order[b.key]!);
  });
  return all;
}

/// The white pill: magnifier, the words with an ember caret, and a faint ✕ that clears them.
class _Bar extends StatelessWidget {
  const _Bar({required this.text, required this.focus, required this.onKey, required this.onClear, required this.onSubmit});
  final TextEditingController text;
  final FocusNode focus;
  final FocusOnKeyEventCallback onKey;
  final VoidCallback onClear;
  final ValueChanged<String> onSubmit;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return Container(
      padding: EdgeInsets.fromLTRB(13 * u, 0, 18 * u, 0),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24 * u), boxShadow: lockedGlow(u)),
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.centerLeft,
          minWidth: (_barW - 31) * u,
          maxWidth: (_barW - 31) * u,
          child: Row(children: [
            Icon(Icons.search_rounded, size: 22 * u, color: sunsetInk),
            SizedBox(width: 12 * u),
            Expanded(
              child: Focus(
                onKeyEvent: onKey,
                canRequestFocus: false,
                skipTraversal: true,
                child: TextField(
                  key: const ValueKey('search:field'),
                  controller: text,
                  focusNode: focus,
                  textInputAction: TextInputAction.search,
                  onSubmitted: onSubmit,
                  cursorColor: const Color(0xFFD8361A),
                  cursorWidth: 2,
                  style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w700, fontSize: 20 * u, height: 1.2, color: sunsetInk),
                  decoration: const InputDecoration.collapsed(hintText: ''),
                ),
              ),
            ),
            // (a pointer's: on a remote the keyboard's own delete clears)
            Pressable(
              onTap: onClear,
              focusable: false,
              builder: (_, _, _) => Icon(Icons.close_rounded, size: 18 * u, color: sunsetInk.withValues(alpha: .5)),
            ),
          ]),
        ),
      ),
    );
  }
}

/// One line of the list: a recent search (clock, "Recent") or a title (small poster, the typed
/// letters in ember, Film or Show). White with the glow while focused; the best match softly
/// marked while you type.
class _Row extends StatelessWidget {
  const _Row({required this.line, required this.query, required this.focused, required this.marked});
  final Object line;
  final String query;
  final bool focused, marked;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    final title = TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w800, fontSize: 16 * u, height: 1.25, color: sunsetInk);
    final tag = TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w800, fontSize: 12 * u, height: 1.2, color: sunsetInk.withValues(alpha: .5));
    final (Widget lead, Widget words, String kind) = switch (line) {
      final Media m => (
          _Thumb(media: m),
          Text.rich(_lit(m.title, query, title), maxLines: 1, overflow: TextOverflow.ellipsis),
          m.isTv ? 'Show' : 'Film',
        ),
      final String recent => (
          SizedBox(width: 28 * u, child: Icon(Icons.schedule_rounded, size: 16 * u, color: sunsetInk.withValues(alpha: .5))),
          Text(recent, maxLines: 1, overflow: TextOverflow.ellipsis, style: title),
          'Recent',
        ),
      _ => (const SizedBox(), const SizedBox(), ''),
    };
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      padding: EdgeInsets.symmetric(horizontal: 12 * u),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12 * u),
        color: focused ? Colors.white : (marked ? Colors.white.withValues(alpha: .6) : Colors.white.withValues(alpha: 0)),
        boxShadow: focused ? lockedGlow(u) : const [],
      ),
      child: Row(children: [
        lead,
        SizedBox(width: 12 * u),
        Expanded(child: words),
        SizedBox(width: 12 * u),
        Text(kind, style: tag),
      ]),
    );
  }

  /// [title] with the first place it has [query] in ember.
  static TextSpan _lit(String title, String query, TextStyle style) {
    final at = query.isEmpty ? -1 : title.toLowerCase().indexOf(query.toLowerCase());
    if (at < 0) return TextSpan(text: title, style: style);
    return TextSpan(style: style, children: [
      TextSpan(text: title.substring(0, at)),
      TextSpan(text: title.substring(at, at + query.length), style: const TextStyle(color: Color(0xFFD8361A))),
      TextSpan(text: title.substring(at + query.length)),
    ]);
  }
}

/// A row's small poster (28 × 40).
class _Thumb extends StatelessWidget {
  const _Thumb({required this.media});
  final Media media;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    final url = media.poster('w92');
    return ClipRRect(
      borderRadius: BorderRadius.circular(6 * u),
      child: SizedBox(
        width: 28 * u,
        height: 40 * u,
        child: ColoredBox(
          color: lockedShade,
          child: url == null
              ? null
              : CachedNetworkImage(imageUrl: url, fit: BoxFit.cover, memCacheWidth: (28 * u * MediaQuery.devicePixelRatioOf(context)).round(), fadeInDuration: Duration.zero, errorWidget: (_, _, _) => const SizedBox()),
        ),
      ),
    );
  }
}

/// The right side: a heading, the poster card (logo, facts, Film/Show tag) and the story under
/// it. [big] while it follows the focused title: 220 × 330 with the glow, and 4 lines of story.
class _Preview extends StatelessWidget {
  const _Preview({super.key, required this.media, required this.heading, required this.big});
  final Media media;
  final String heading;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    final w = big ? 220.0 : 170.0, h = big ? 330.0 : 255.0;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      LockedGradientText(heading, style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w800, fontSize: 20 * u, height: 1.25, letterSpacing: 20 * u * -.02)),
      SizedBox(height: 14 * u),
      AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        width: w * u,
        height: h * u,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(16 * u), color: lockedShade, boxShadow: big ? lockedGlow(u) : const []),
        clipBehavior: Clip.antiAlias,
        child: Stack(fit: StackFit.expand, children: [
          LockedPoster(media: media, width: 220),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [Color(0xCC0A0414), Color(0x000A0414)],
                stops: [0, .58],
              ),
            ),
          ),
          Positioned(
            right: 8 * u,
            top: 8 * u,
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 7 * u, vertical: 3 * u),
              decoration: BoxDecoration(color: const Color(0x730A0414), borderRadius: BorderRadius.circular(6 * u)),
              child: Text(media.isTv ? 'Show' : 'Film', style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w800, fontSize: 10 * u, color: Colors.white)),
            ),
          ),
          Positioned(
            left: 12 * u,
            right: 12 * u,
            bottom: 12 * u,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              TitleArt(media: media, small: true, maxWidth: w - 24, maxHeight: big ? 64 : 48, fontSize: big ? 22 : 18),
              SizedBox(height: 6 * u),
              LockedFacts(media: media, size: 11),
            ]),
          ),
        ]),
      ),
      SizedBox(height: 10 * u),
      SizedBox(
        width: 270 * u,
        child: Text(
          media.overview,
          maxLines: big ? 4 : 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w600, fontSize: 13 * u, height: 1.45, color: sunsetInk.withValues(alpha: .8)),
        ),
      ),
    ]);
  }
}

/// No matches: a short line in place of the list.
class _NoMatches extends StatelessWidget {
  const _NoMatches({required this.query});
  final String query;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('No matches for “$query”', style: TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w800, fontSize: 22 * u, height: 1.25, color: const Color(0xFFD8361A))),
      SizedBox(height: 6 * u),
      Text('Check the spelling, or try a shorter name, an actor or a genre.', style: _small(u, .7)),
    ]);
  }
}
