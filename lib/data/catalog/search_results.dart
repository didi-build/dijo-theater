/// How Search puts its results together: what your addons' catalogs found merged into TMDB's
/// rows, and the one title shown large at the top. No widgets or requests here, so it is tested
/// on its own.
library;

import 'tmdb.dart';

/// [a] and [b] in turn, the first of each, then the second of each, and so on: a row shows
/// twenty, and what [b] found mustn't all fall past the end of [a].
List<T> inTurns<T>(List<T> a, List<T> b) => [
  for (var i = 0; i < a.length || i < b.length; i++) ...[if (i < a.length) a[i], if (i < b.length) b[i]],
];

/// What your addons [found] (each with its catalog's kind: movie, series, anime, channel…) merged
/// into TMDB's [movies] and [shows]: their films and shows into TMDB's rows, in turn with TMDB's
/// best matches; other kinds in rows of their own, named by [labelOf]. A title both found comes
/// once, as TMDB's: the same key, or the same title, year and kind.
({List<Media> movies, List<Media> shows, List<(String, List<Media>)> others}) mergeSearchResults(
  List<Media> movies,
  List<Media> shows,
  List<(String, Media)> found, {
  required String Function(String kind) labelOf,
}) {
  String norm(Media m) => '${m.title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '')}|${m.year ?? ''}|${m.isTv}';
  final keys = {for (final m in [...movies, ...shows]) m.key};
  final same = {for (final m in [...movies, ...shows]) norm(m)};
  final moreMovies = <Media>[], moreShows = <Media>[], others = <String, List<Media>>{};
  for (final (kind, m) in found) {
    if (!keys.add(m.key) || !same.add(norm(m))) continue;
    switch (kind) {
      case 'movie':
        moreMovies.add(m);
      case 'series':
        moreShows.add(m);
      default:
        (others[labelOf(kind)] ??= []).add(m);
    }
  }
  return (
    movies: inTurns(movies, moreMovies),
    shows: inTurns(shows, moreShows),
    others: [for (final e in others.entries) (e.key, e.value)],
  );
}

/// The title shown large at the top for [query]: the most popular among the closest matches,
/// from the first six of each row, and only one with a backdrop to show. Null when none has one.
Media? topSearchResult(String query, List<Media> movies, List<Media> shows, [List<Media> others = const []]) {
  final q = query.toLowerCase();
  final pool = [...movies.take(6), ...shows.take(6), ...others.take(6)].where((m) => m.backdropPath != null).toList();
  if (pool.isEmpty) return null;
  int score(Media m) {
    final t = m.title.toLowerCase();
    final match = t == q ? 3 : (t.startsWith(q) ? 2 : (t.contains(q) ? 1 : 0));
    return match * 100000 + m.voteCount.clamp(0, 99999);
  }

  pool.sort((a, b) => score(b).compareTo(score(a)));
  return pool.first;
}
