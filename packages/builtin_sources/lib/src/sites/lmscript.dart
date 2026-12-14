/// The LMScript (lmscript.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';

import 'package:source_kit/source_kit.dart';

/// lmscript.js (films only)
Future<List<FoundStream>> lmscript(FilmQuery q) async {
  const base = 'https://lmscript.xyz';
  const referer = 'https://lookmovie2.to/';
  if (q.hasEpisode) return const [];
  try {
    final meta = await getTmdbMetadata(q.id, false);
    if (meta.titles.isEmpty) return const [];
    Map? movie;
    for (final title in meta.titles) {
      final data = await fetchJson('$base/v1/movies?filters[q]=${Uri.encodeComponent(title)}&expand=streams').catchError((Object _) => null);
      if (data == null) continue;
      final items = dig(data, ['items']);
      if (items is! List) continue;
      for (final item in items) {
        if (item is! Map) continue;
        if ('${item['tmdb_prefix']}' == q.id || '${item['tmdb_id']}' == q.id || (item['title'] is String && (item['title'] as String).toLowerCase() == title.toLowerCase())) {
          movie = item;
          break;
        }
      }
      if (movie != null) break;
    }
    if (movie == null) return const [];
    final streams = movie['streams'] is Map ? movie['streams'] as Map : const {};
    const order = ['1080p', '720p', '480p', '360p'];
    final keys = streams.keys.map((k) => '$k').toList()
      ..sort((a, b) {
        final ia = order.indexOf(a), ib = order.indexOf(b);
        if (ia != -1 && ib != -1) return ia - ib;
        if (ia != -1) return -1;
        if (ib != -1) return 1;
        return 0;
      });
    return [
      for (final r in keys)
        FoundStream(
          url: '${streams[r]}',
          quality: r,
          server: 'LookMovie - $r',
          type: '${streams[r]}'.contains('.m3u8') ? 'hls' : 'mp4',
          headers: const {'Referer': referer, 'User-Agent': sdkUA},
        ),
    ];
  } catch (_) {
    return const [];
  }
}
