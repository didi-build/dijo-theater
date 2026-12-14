/// The YaStream (yastream.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';

import 'package:source_kit/source_kit.dart';

Map<String, String> _proxyHeaders(dynamic item) {
  final h = dig(item, ['behaviorHints', 'proxyHeaders', 'request']);
  return h is Map ? {for (final e in h.entries) '${e.key}': '${e.value}'} : const {};
}

String _type(String url) => url.contains('.m3u8') ? 'hls' : 'mp4';

/// yastream.js
Future<List<FoundStream>> yastream(FilmQuery q) async {
  const base = 'https://yastream.tamthai.de';
  final path = q.hasEpisode ? '/stream/series/tmdb:${q.id}:${q.season}:${q.episode}.json' : '/stream/movie/tmdb:${q.id}.json';
  final res = await fetchJson('$base$path').catchError((Object _) => null);
  final streams = dig(res, ['streams']);
  if (streams is! List || streams.isEmpty) return const [];
  return [
    for (final item in streams)
      if (truthy(dig(item, ['url'])))
        FoundStream(
          url: item['url'] as String,
          server: 'YaStream - ${truthy(item['name']) ? '${item['name']}'.replaceAll('\n', ' ') : 'Server'}',
          type: _type(item['url'] as String),
          headers: _proxyHeaders(item),
        ),
  ];
}
