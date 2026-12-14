// The 17 film sources upstream VyseTV ported from the Vyla SDK in 1.1.0 ("batch 2"), copied here
// into packages/builtin_sources/lib/src/sites/.
//
// Offline: each is registered once, under the id, name and note upstream gave it, between
// InsertUnit and FebBox.
//
// Live (skipped unless VYSE_LIVE_SOURCES=1; this needs the real sites, so run it on your own
// machine): each source is asked for a film and an episode and must give a playable stream.
//   VYSE_LIVE_SOURCES=1 flutter test test/upstream_sources_test.dart
//   VYSE_LIVE_SOURCES=1 VYSE_ONLY=bikiniflix,vidy flutter test test/upstream_sources_test.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/sources/film_sources/film_sources.dart';

const _added = {
  'bikiniflix': ('BikiniFlix', 'Films and shows'),
  '4movies': ('4Movies', 'Films and shows'),
  'hdhub': ('HDHub', 'Films and shows, as video files'),
  'cinezo': ('Cinezo', 'Films and shows'),
  'cyneva': ('Cyneva', 'Films and shows'),
  'streamlyfun': ('StreamlyFun', 'Films and shows'),
  'reeflix': ('ReeFlix', 'Films and shows'),
  'play4u': ('Play4u', 'Films and shows'),
  'cinemaos': ('CinemaOS', 'Films and shows, with many servers'),
  'vidy': ('Vidy', 'Films and shows'),
  'xpass': ('XPass', 'Films and shows'),
  'fusionmovies': ('FusionMovies', 'Films and shows'),
  'hicine': ('Hicine', 'Films and shows, as video files'),
  '4khdhub': ('4KHDHub', 'Films and shows, as video files up to 4K'),
  'vegamovies': ('Vegamovies', 'Films and shows, as video files up to 4K'),
  'subsl': ('SubSL', 'Films and shows, as video files'),
  'tattooin': ('Tattooin', 'Films and shows, Russian audio, as video files'),
};

void main() {
  group('registered', () {
    test('each new source once, with the name and note upstream gave it', () {
      for (final MapEntry(key: id, value: (name, note)) in _added.entries) {
        final found = filmSources.where((s) => s.id == id).toList();
        expect(found, hasLength(1), reason: id);
        expect(found.single.name, name, reason: id);
        expect(found.single.note, note, reason: id);
      }
    });

    test('in upstream order, after InsertUnit and before FebBox', () {
      final ids = [for (final s in filmSources) s.id];
      final at = ids.indexOf('insertunit');
      expect(ids.sublist(at + 1, at + 1 + _added.length), _added.keys.toList());
      expect(ids[at + 1 + _added.length], 'febbox');
    });

    test('no two sources share an id', () {
      final ids = [for (final s in filmSources) s.id];
      expect(ids.toSet(), hasLength(ids.length));
    });
  });

  group('live (VYSE_LIVE_SOURCES=1)', () {
    final live = Platform.environment['VYSE_LIVE_SOURCES'] == '1';
    final only = Platform.environment['VYSE_ONLY']?.split(',');
    for (final id in _added.keys.where((id) => only == null || only.contains(id))) {
      for (final (what, tmdb, tv) in [('Interstellar', 157336, false), ('Breaking Bad S1E1', 1396, true)]) {
        test('$id plays $what', () async {
          final source = filmSources.firstWhere((s) => s.id == id);
          final session = FilmSession(tmdbId: tmdb, isTv: tv, season: tv ? 1 : null, episode: tv ? 1 : null, order: [source]);
          final t = Stopwatch()..start();
          final hit = await session.firstHit(stop: () => false);
          final links = session.sources.single.links;
          // ignore: avoid_print
          print('$id $what: ${links.length} links in ${t.elapsedMilliseconds} ms; ${hit == null ? 'none played' : 'plays'}');
          expect(hit, isNotNull, reason: '$id returned no playable stream for $what');
        }, skip: live ? null : 'set VYSE_LIVE_SOURCES=1', timeout: const Timeout(Duration(seconds: 30)));
      }
    }
  });
}
