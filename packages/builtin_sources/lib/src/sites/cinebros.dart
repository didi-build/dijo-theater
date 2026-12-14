/// The CineBros (cinebros.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';
import 'dart:convert';

import 'package:source_kit/source_kit.dart';

/// cinebros.js (a stream of JSON objects, split by brace depth)
Future<List<FoundStream>> cinebros(FilmQuery q) async {
  const base = 'https://cinebros.net';
  const headers = {'User-Agent': sdkUA, 'Accept': '*/*', 'Accept-Language': 'en-US,en;q=0.9', 'Origin': base, 'Referer': '$base/'};
  const playback = {'User-Agent': sdkUA, 'Referer': '$base/', 'Origin': base};
  List<dynamic> parse(String text) {
    final items = <dynamic>[];
    var depth = 0, start = -1;
    var inString = false, escape = false;
    for (var i = 0; i < text.length; i++) {
      final c = text[i];
      if (escape) {
        escape = false;
        continue;
      }
      if (c == r'\') {
        escape = true;
        continue;
      }
      if (c == '"') {
        inString = !inString;
        continue;
      }
      if (inString) continue;
      if (c == '{') {
        if (depth == 0) start = i;
        depth++;
      } else if (c == '}') {
        depth--;
        if (depth == 0 && start != -1) {
          try {
            items.add(json.decode(text.substring(start, i + 1)));
          } catch (_) {}
          start = -1;
        }
      }
    }
    return items;
  }

  int score(FoundStream s) {
    var n = 0;
    final m = RegExp(r'\d+').firstMatch(s.quality);
    if (m != null) n += int.parse(m[0]!);
    if (s.url.contains('/stream/')) n += 10000;
    if (s.url.contains('blob=')) n -= 5000;
    return n;
  }

  final tv = q.hasEpisode;
  final meta = await getTmdbMetadata(q.id, tv);
  final runtime = meta.runtime != 0 ? '${meta.runtime}' : (tv ? '24' : '90');
  final params = {
    'tmdbId': q.id,
    'type': tv ? 'tv' : 'movie',
    'title': meta.title.isNotEmpty ? meta.title : q.id,
    if (tv) ...{'seasonId': '${q.season}', 'episodeId': '${q.episode}'},
    if (meta.year != null) 'year': '${meta.year}',
    'runtime': runtime,
  };
  final referer = tv ? '$base/watch/tv/${q.id}/${q.season}/${q.episode}' : '$base/watch/movie/${q.id}';
  try {
    final res = await fetchRaw('$base/api/streams?${Uri(queryParameters: params).query}', headers: {...headers, 'Referer': referer}, timeout: const Duration(seconds: 25));
    if (res.statusCode >= 300) return const [];
    final out = <FoundStream>[];
    final seen = <String>{};
    for (final item in parse(utf8.decode(res.bodyBytes, allowMalformed: true))) {
      final u = dig(item, ['url']);
      if (u is! String || !u.startsWith('http') || !seen.add(u)) continue;
      var quality = 'Auto';
      if (truthy(item['quality'])) {
        final q2 = '${item['quality']}'.trim();
        quality = RegExp(r'^\d+$').hasMatch(q2) ? '${q2}p' : q2;
      }
      final label = truthy(item['name']) ? 'CineBros - ${item['name']}' : 'CineBros ($quality)';
      final type = (firstTruthy([item['type']]) as String?) ?? (u.contains('.m3u8') || u.contains('/stream/') ? 'hls' : (u.contains('.mpd') ? 'dash' : 'mp4'));
      out.add(FoundStream(url: u, server: label, quality: quality, type: type, headers: playback));
    }
    out.sort((a, b) => score(b) - score(a));
    return out;
  } catch (_) {
    return const [];
  }
}
