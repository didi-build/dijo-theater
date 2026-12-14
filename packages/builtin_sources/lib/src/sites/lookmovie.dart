/// The LookMovie (lookmovie.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';
import 'dart:convert';

import 'package:source_kit/source_kit.dart';

/// lookmovie.js (the SDK only runs it with your own TMDB key; VyseTV has one)
Future<List<FoundStream>> lookmovie(FilmQuery q) async {
  const domains = ['https://www.lookmovie2.to', 'https://lookmovie2.to', 'https://lookmovie.foundation'];
  const headersBase = {'User-Agent': sdkUA, 'Accept-Language': 'en-US,en;q=0.9'};
  final storageRe = RegExp(r'''window\[['"](?:movie|show)_storage['"]\]\s*=\s*\{([^}]+)\}''', dotAll: true);
  final idMovieRe = RegExp(r'''['"]?(?:id_movie|movieId)['"]?\s*[:=]\s*['"]?(\d+)['"]?''', caseSensitive: false);
  final seasonsRe = RegExp(r'seasons\s*:\s*(\[[\s\S]+?\])\s*[,}]');
  final tv = q.hasEpisode;
  final typeStr = tv ? 'shows' : 'movies';
  final s = '${q.season}', e = '${q.episode}';

  String? episodeIdFast(String html) {
    final sm = storageRe.firstMatch(html);
    if (sm != null) {
      final ss = seasonsRe.firstMatch(sm[1]!);
      if (ss != null) {
        try {
          final seasons = json.decode(ss[1]!) as List;
          final season = seasons.firstWhere((x) => '${dig(x, ['season']) ?? dig(x, ['meta', 'season'])}' == s, orElse: () => null);
          if (season != null) {
            final eps = season['episodes'];
            dynamic ep;
            if (eps is List) {
              ep = eps.firstWhere((x) => '${dig(x, ['episode'])}' == e, orElse: () => null);
            } else if (eps is Map) {
              ep = eps[e] ?? eps.values.firstWhere((x) => '${dig(x, ['episode'])}' == e, orElse: () => null);
            }
            if (ep != null) return '${ep['id_episode'] ?? ep['id']}';
          }
        } catch (_) {}
      }
    }
    final splitRe = RegExp(r'''id_episode['"]?\s*[:=]\s*['"]?(\d+)['"]?''', caseSensitive: false);
    final ms = splitRe.allMatches(html).toList();
    for (var i = 0; i < ms.length; i++) {
      final before = html.substring(i == 0 ? 0 : ms[i - 1].end, ms[i].start);
      final after = html.substring(ms[i].end, i + 1 < ms.length ? ms[i + 1].start : html.length);
      final context = (before.length > 300 ? before.substring(before.length - 300) : before) + (after.length > 300 ? after.substring(0, 300) : after);
      if (RegExp('[\'"]?episode[\'"]?\\s*[:=]\\s*[\'"]?$e[\'"]?', caseSensitive: false).hasMatch(context) &&
          RegExp('[\'"]?season[\'"]?\\s*[:=]\\s*[\'"]?$s[\'"]?', caseSensitive: false).hasMatch(context)) {
        return ms[i][1];
      }
    }
    final am = RegExp('data-season=["\']$s["\'][^>]*?data-episode=["\']$e["\'][^>]*?data-id=["\'](\\d+)["\']', caseSensitive: false).firstMatch(html) ??
        RegExp('data-episode=["\']$e["\'][^>]*?data-season=["\']$s["\'][^>]*?data-id=["\'](\\d+)["\']', caseSensitive: false).firstMatch(html);
    return am?[1];
  }

  try {
    final tmdb = await tmdbJson('/${tv ? 'tv' : 'movie'}/${q.id}', timeout: const Duration(seconds: 3));
    final title = (firstTruthy([dig(tmdb, ['title']), dig(tmdb, ['name'])]) as String?) ?? '';
    final date = '${firstTruthy([dig(tmdb, ['first_air_date']), dig(tmdb, ['release_date'])]) ?? ''}';
    final year = date.length >= 4 ? date.substring(0, 4) : date;
    if (title.isEmpty) return const [];

    Map? match;
    String? base;
    for (final b in domains) {
      try {
        final h = {...headersBase, 'Accept': 'application/json', 'Referer': '$b/', 'X-Requested-With': 'XMLHttpRequest'};
        final data = await fetchJson('$b/api/v1/$typeStr/do-search/?q=${Uri.encodeComponent(title)}', headers: h, timeout: const Duration(seconds: 4));
        final results = dig(data, ['result']);
        if (results is List && results.isNotEmpty) {
          match = (results.firstWhere((r) => '${dig(r, ['year'])}' == year, orElse: () => null) ??
              results.firstWhere((r) => (dig(r, ['title']) as String?)?.toLowerCase() == title.toLowerCase(), orElse: () => null) ??
              results.first) as Map?;
          if (match != null) {
            base = b;
            break;
          }
        }
      } catch (_) {}
    }
    if (match == null || base == null || !truthy(match['slug'])) return const [];

    final headers = {...headersBase, 'Accept': 'text/html', 'Referer': '$base/'};
    final html = await fetchText('$base/$typeStr/play/${match['slug']}', headers: headers, timeout: const Duration(seconds: 8));
    final storage = storageRe.firstMatch(html);
    if (storage == null) return const [];
    final hash = RegExp(r'''hash\s*:\s*['"]([^'"]+)['"]''').firstMatch(storage[1]!);
    final expires = RegExp(r'expires\s*:\s*(\d+)').firstMatch(storage[1]!);
    if (hash == null || expires == null) return const [];
    final streamId = tv ? episodeIdFast(html) : (firstTruthy([match['id_movie'], match['id']]) ?? idMovieRe.firstMatch(html)?[1]);
    if (streamId == null) return const [];

    final access = {...headersBase, 'Accept': 'application/json', 'Referer': '$base/', 'X-Requested-With': 'XMLHttpRequest'};
    final kind = tv ? 'episode' : 'movie';
    final data = await fetchJson('$base/api/v1/security/$kind-access?id_$kind=$streamId&hash=${hash[1]}&expires=${expires[1]}', headers: access, timeout: const Duration(seconds: 8));
    final streams = dig(data, ['streams']) ?? dig(data, ['result', 'streams']) ?? dig(data, ['data', 'streams']) ?? data;
    if (streams is! Map) return const [];
    return [
      for (final en in streams.entries)
        if (en.value is String && (en.value as String).contains('.m3u8')) FoundStream(url: en.value as String, server: 'LookMovie - ${en.key}', quality: '${en.key}', type: 'hls', headers: access),
    ];
  } catch (_) {
    return const [];
  }
}
