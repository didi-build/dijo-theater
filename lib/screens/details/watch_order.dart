// A show's films and specials, and its watch order (Didi's locked design, 2026-12-19, design
// canvas "Locked designs" > Show page tabs and Watch order states; spec
// design/watch-order-locked-spec.md).
//
// Where they come from:
// - Specials: TMDB's season 0 (OVAs, specials, shorts, recaps), each with a badge read from its
//   name (Recap, OVA, Short, else Special).
// - Films: for an anime (TMDB: Animation, Japanese), AniList's related titles (sequels, side
//   stories... followed a few steps) that are films, matched back to TMDB's film through
//   ani.zip, so they play as any film. TMDB doesn't link a show to its films, so other shows have
//   none for now.
// - The order: the seasons' episodes in turn, with each film or special after the last episode
//   out before it (by date). The episodes run in blocks that end wherever one fits.

import 'dart:async';

import '../../data/anime/anilist.dart';
import '../../data/app_settings.dart';
import '../../data/catalog/tmdb.dart';
import '../../data/playback/watch_progress.dart';
import '../player/player_episodes.dart';

/// What kind of extra a film or special is (its badge).
enum ExtraKind { film, ova, special, short, recap }

extension ExtraKindLabel on ExtraKind {
  String get label => switch (this) {
        ExtraKind.film => 'Film',
        ExtraKind.ova => 'OVA',
        ExtraKind.special => 'Special',
        ExtraKind.short => 'Short',
        ExtraKind.recap => 'Recap',
      };
}

/// A film or a special of a show.
class ShowExtra {
  const ShowExtra.film(Media this.film, {this.date, this.runtime})
      : kind = ExtraKind.film,
        special = null;
  ShowExtra.special(EpisodeInfo this.special)
      : kind = specialKind(special.name),
        film = null,
        date = special.aired,
        runtime = special.runtime;

  final ExtraKind kind;
  final Media? film;
  final EpisodeInfo? special;
  final DateTime? date;
  final int? runtime;

  String get title => film?.title ?? special!.name;
  bool get upcoming => date != null && date!.isAfter(DateTime.now());

  /// The same extra, whatever list it's in.
  String get key => film != null ? 'film:${film!.key}' : 'special:${special!.number}';

  /// A special's badge, from its name: a recap is marked so it can be skipped.
  static ExtraKind specialKind(String name) {
    final n = name.toLowerCase();
    if (RegExp(r'\brecap\b|\bsummary\b|\brecapitulation\b').hasMatch(n)) return ExtraKind.recap;
    if (RegExp(r'\bova\b|\boad\b').hasMatch(n)) return ExtraKind.ova;
    if (RegExp(r'\bshorts?\b|\bmini\b|\bchibi\b').hasMatch(n)) return ExtraKind.short;
    return ExtraKind.special;
  }
}

/// A line of the watch order: a run of one season's episodes, or a film or special.
sealed class OrderItem {
  const OrderItem();
}

/// Episodes [episodes] of season [season], in a row (the whole season, or part of it).
class OrderBlock extends OrderItem {
  const OrderBlock(this.season, this.episodes, {required this.whole});
  final int season;
  final List<EpisodeInfo> episodes;

  /// The whole season (written "Season 1"), not part of it ("Season 2 · E1–E3").
  final bool whole;

  String get title => whole ? 'Season $season' : 'Season $season · E${episodes.first.number}–E${episodes.last.number}';
}

class OrderExtra extends OrderItem {
  const OrderExtra(this.extra);
  final ShowExtra extra;
}

/// The watch order of a show's [seasons] (season number → its episodes; specials left out),
/// with [extras] each after the last episode out before its date (before everything if it
/// came first, at the end if it has no date). Episodes still to come stay in their blocks.
List<OrderItem> watchOrder(Map<int, List<EpisodeInfo>> seasons, List<ShowExtra> extras) {
  final numbers = seasons.keys.where((n) => n > 0).toList()..sort();
  final episodes = [for (final n in numbers) ...seasons[n]!];
  // where each extra goes: after episode index i (-1: before them all)
  final after = <int, List<ShowExtra>>{};
  final sorted = [...extras]..sort((a, b) => (a.date ?? DateTime(9999)).compareTo(b.date ?? DateTime(9999)));
  for (final x in sorted) {
    var at = episodes.length - 1;
    final d = x.date;
    if (d != null) {
      at = -1;
      for (var i = 0; i < episodes.length; i++) {
        final a = episodes[i].aired;
        if (a != null && !a.isAfter(d)) at = i;
      }
    }
    (after[at] ??= []).add(x);
  }
  final out = <OrderItem>[for (final x in after[-1] ?? const <ShowExtra>[]) OrderExtra(x)];
  var run = <EpisodeInfo>[];
  void flush() {
    if (run.isEmpty) return;
    final s = run.first.season;
    out.add(OrderBlock(s, run, whole: run.length == seasons[s]!.length));
    run = [];
  }

  for (var i = 0; i < episodes.length; i++) {
    final e = episodes[i];
    if (run.isNotEmpty && run.first.season != e.season) flush();
    run.add(e);
    final here = after[i];
    if (here != null) {
      flush();
      out.addAll([for (final x in here) OrderExtra(x)]);
    }
  }
  flush();
  return out;
}

/// One thing to watch in the order: an episode (of a season, or a special) or a film.
typedef WatchUnit = ({EpisodeInfo? episode, Media? film});

/// The watch order, one thing at a time: every episode out of each block, then each extra out.
List<WatchUnit> unitsOf(List<OrderItem> order) => [
      for (final item in order)
        ...switch (item) {
          OrderBlock(:final episodes) => [for (final e in episodes) if (!e.upcoming) (episode: e, film: null)],
          OrderExtra(:final extra) when extra.upcoming => const <WatchUnit>[],
          OrderExtra(:final extra) => [(episode: extra.special, film: extra.film)],
        },
    ];

/// How far into [u] you are: 1 watched, 0 not started (the show's [entry] for its episodes,
/// the film's own for a film).
double unitDone(WatchUnit u, WatchEntry? entry) {
  if (u.film case final f?) {
    if (WatchProgress.isSeen(f)) return 1;
    final e = WatchProgress.find(f);
    return e == null || e.blank ? 0 : (e.finished ? 1 : e.fraction);
  }
  final e = u.episode!;
  return entry?.episodes[WatchProgress.itemKey(season: e.season, episode: e.number)] ?? 0;
}

bool unitWatched(WatchUnit u, WatchEntry? entry) => unitDone(u, entry) >= WatchProgress.finishedAt;

/// What Play plays: the next unwatched thing in watch order. The one on the go if any; else the
/// one after the furthest watched; else (none watched, or all) the first.
({WatchUnit? unit, bool started}) nextInOrder(List<WatchUnit> units, WatchEntry? entry) {
  if (units.isEmpty) return (unit: null, started: false);
  for (final u in units) {
    final d = unitDone(u, entry);
    if (d > 0 && d < WatchProgress.finishedAt && _onTheGo(u, entry)) return (unit: u, started: true);
  }
  var furthest = -1;
  for (var i = 0; i < units.length; i++) {
    if (unitWatched(units[i], entry)) furthest = i;
  }
  if (furthest + 1 < units.length) return (unit: units[furthest + 1], started: false);
  return (unit: units.first, started: false);
}

/// Whether [u] is the one left part way (the show's current episode, or a film started).
bool _onTheGo(WatchUnit u, WatchEntry? entry) {
  if (u.film != null) return true;
  final e = u.episode!;
  return entry != null && entry.season == e.season && entry.episode == e.number && !entry.finished && entry.position > Duration.zero;
}

/// The thing after [current] in watch order, with Autoplay next (Settings › Playback) on Next in
/// watch order; else null (the next episode, as ever).
WatchUnit? afterInOrder(List<WatchUnit> units, {int? season, int? number, Media? film}) {
  if (!AppSettings.nextInWatchOrder.value) return null;
  final i = units.indexWhere((u) => film != null ? u.film?.key == film.key : (u.film == null && u.episode?.season == season && u.episode?.number == number));
  if (i < 0 || i + 1 >= units.length) return null;
  return units[i + 1];
}

/// What plays after episode [season]·[number] of [show] (or after its film [film]) when it ends,
/// with Autoplay next on Next in watch order and the show having films or specials; else null
/// (the next episode, as ever).
Future<WatchUnit?> nextInWatchOrder(Media show, EpisodeStore store, {int? season, int? number, Media? film}) async {
  if (!AppSettings.nextInWatchOrder.value) return null;
  final extras = await ShowExtras.of(show, store);
  if (!extras.any) return null;
  final seasons = [for (final s in await store.seasons) if (s.number > 0) s.number];
  final map = {for (final n in seasons) n: await store.season(n)};
  return afterInOrder(unitsOf(watchOrder(map, extras.all)), season: season, number: number, film: film);
}

/// A show's films and specials, worked out once per show.
class ShowExtras {
  const ShowExtras({this.films = const [], this.specials = const []});
  final List<ShowExtra> films;
  final List<ShowExtra> specials;

  bool get any => films.isNotEmpty || specials.isNotEmpty;
  List<ShowExtra> get all => [...films, ...specials];

  static final _known = <String, Future<ShowExtras>>{};
  static final _showOf = <String, Media>{};

  /// The show a film belongs to, once that show's films were looked up (its page was opened).
  static Media? showOf(Media film) => _showOf[film.key];

  static ShowExtras _noted(Media show, ShowExtras x) {
    for (final f in x.films) {
      _showOf[f.film!.key] = show;
    }
    return x;
  }

  /// For tests: what [of] answers for a show, by its key.
  static final debugAnswers = <String, ShowExtras>{};

  /// [show]'s extras (none for a title from an addon). A lookup that fails counts as none, and is
  /// tried again next time.
  static Future<ShowExtras> of(Media show, EpisodeStore store) {
    if (debugAnswers[show.key] case final a?) return Future.value(_noted(show, a));
    if (show.isAddon || !show.isTv) return Future.value(const ShowExtras());
    return _known[show.key] ??= _find(show, store).then((x) => _noted(show, x)).catchError((Object _) {
      _known.remove(show.key);
      return const ShowExtras();
    });
  }

  static Future<ShowExtras> _find(Media show, EpisodeStore store) async {
    final seasons = await store.seasons;
    final specials = seasons.any((s) => s.number == 0)
        ? [for (final e in await store.season(0).catchError((Object _) => <EpisodeInfo>[])) ShowExtra.special(e)]
        : const <ShowExtra>[];
    final d = await HomeFeed.instance.details(show);
    final anime = d.genres.contains('Animation') && (d.language ?? '').toUpperCase().startsWith('JA');
    final films = anime ? await _animeFilms(show).catchError((Object _) => <ShowExtra>[]) : const <ShowExtra>[];
    return ShowExtras(films: films, specials: specials);
  }

  /// The films of an anime: its AniList title (the one ani.zip ties to this TMDB show), then
  /// AniList's related titles a few steps out, kept when they are films TMDB knows.
  static Future<List<ShowExtra>> _animeFilms(Media show) async {
    final found = await AniList.browse(AnimeQuery(search: show.title, formats: const {'TV'}));
    Anime? root;
    for (final a in found.items.take(5)) {
      if ((await AnimeExtras.of(a.id)).tmdbId == show.id) {
        root = a;
        break;
      }
    }
    if (root == null) return const [];
    const follow = {'PREQUEL', 'SEQUEL', 'SIDE_STORY', 'PARENT'};
    final seen = <int>{root.id};
    final films = <Anime>[];
    var ring = [root];
    for (var step = 0; step < 3 && ring.isNotEmpty; step++) {
      final next = <Anime>[];
      for (final a in ring) {
        final full = await AniList.details(a.id);
        for (final r in full.relations) {
          if (!follow.contains(r.type) || r.anime.type != 'ANIME' || !seen.add(r.anime.id)) continue;
          if (r.anime.isMovie) {
            films.add(r.anime);
          } else if (r.anime.format == 'TV' || r.anime.format == 'TV_SHORT') {
            next.add(r.anime);
          }
        }
      }
      ring = next;
    }
    final out = <ShowExtra>[];
    for (final f in films) {
      final id = (await AnimeExtras.of(f.id)).tmdbId;
      if (id == null) continue;
      final MediaDetails m;
      try {
        m = await HomeFeed.instance.details(Media(id: id, title: f.title, isTv: false));
      } catch (_) {
        continue;
      }
      out.add(ShowExtra.film(m.media, date: m.released ?? f.started, runtime: m.runtime));
    }
    return out;
  }
}
