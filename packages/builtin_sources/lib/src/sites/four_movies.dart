/// The 4Movies (4movies.js) scraper, ported from the Vyla SDK by upstream VyseTV (1.1.0, batch 2).
library;

import 'dart:async';

import 'package:source_kit/source_kit.dart';

Future<List<FoundStream>> fourMovies(FilmQuery q) async {
  const base = 'https://4movie.in';
  const ua = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/137.0.0.0 Safari/537.36';
  const headers = {'User-Agent': ua, 'Referer': '$base/', 'Origin': base, 'Accept': 'application/json, text/plain, */*'};
  const playback = {'User-Agent': ua, 'Referer': '$base/', 'Origin': base};
  final query = q.hasEpisode
      ? 'tmdb=${q.id}&type=tv&season=${q.season}&episode=${q.episode}'
      : 'tmdb=${q.id}&type=movie';
  try {
    final data = await fetchJson('$base/api/hubcloud?$query', headers: headers);
    if (data?['ok'] != true || data?['streams'] is! List) return const [];
    final seen = <String>{};
    final out = <FoundStream>[];
    for (final s in data['streams'] as List) {
      final raw = s['rawUrl'] as String?;
      if (raw != null && raw.isNotEmpty && seen.add(raw)) {
        out.add(FoundStream(
          url: raw, server: '4Movies - ${s['name'] ?? 'Direct'}',
          quality: '${s['quality'] ?? 'Auto'}',
          type: '${s['type'] ?? (raw.contains('.m3u8') ? 'hls' : 'mp4')}', headers: playback));
      }
      final proxy = s['url'] as String?;
      if (proxy != null) {
        final full = proxy.startsWith('http') ? proxy : '$base${proxy.startsWith('/') ? '' : '/'}$proxy';
        if (seen.add(full)) {
          out.add(FoundStream(
            url: full, server: '4Movies - ${s['name'] != null ? '${s['name']} (Proxy)' : 'Proxy'}',
            quality: '${s['quality'] ?? 'Auto'}', type: '${s['type'] ?? 'hls'}', headers: playback));
        }
      }
    }
    return out;
  } catch (_) {
    return const [];
  }
}
