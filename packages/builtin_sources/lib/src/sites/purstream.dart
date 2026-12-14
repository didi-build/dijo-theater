/// The PurStream (purstream.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';

import 'package:source_kit/source_kit.dart';

/// purstream.js
Future<List<FoundStream>> purstream(FilmQuery q) async {
  const domain = 'https://purstream.ad';
  const apiBase = 'https://api.purstream.ad/api/v1';
  const headers = {
    'User-Agent': sdkUA,
    'Accept': 'application/json, text/plain, */*',
    'Referer': '$domain/',
    'Origin': domain,
    'X-Requested-With': 'XMLHttpRequest',
    'Sec-Fetch-Dest': 'empty',
    'Sec-Fetch-Mode': 'cors',
    'Sec-Fetch-Site': 'same-site',
  };
  final tv = q.hasEpisode;
  final type = tv ? 'tv' : 'movie';
  try {
    final meta = await getTmdbMetadata(q.id, tv);
    if (meta.titles.isEmpty) return const [];
    final title = meta.titles.first;
    final search = await fetchJson('$apiBase/search-bar/search/${Uri.encodeComponent(title)}', headers: headers, timeout: const Duration(seconds: 10));
    final items = (dig(search, ['data', 'items', 'movies', 'items']) as List?) ?? const [];
    final lower = title.toLowerCase();
    var match = items.cast<dynamic>().firstWhere(
          (i) =>
              dig(i, ['type']) == type &&
              (dig(i, ['title']) as String?)?.toLowerCase() == lower &&
              (meta.year == null || ((dig(i, ['release_date']) as String?)?.startsWith('${meta.year}') ?? false)),
          orElse: () => null,
        );
    match ??= items.cast<dynamic>().firstWhere((i) => dig(i, ['type']) == type, orElse: () => null);
    if (!truthy(dig(match, ['id']))) return const [];
    final url = tv ? '$apiBase/stream/${match['id']}/episode?season=${q.season}&episode=${q.episode}' : '$apiBase/stream/${match['id']}';
    final js = await fetchJson(url, headers: headers, timeout: const Duration(seconds: 10));
    final sources = dig(js, ['data', 'items', 'sources']);
    if (dig(js, ['type']) != 'success' || sources is! List || sources.isEmpty) return const [];
    final chosen = sources.firstWhere((s) => truthy(dig(s, ['stream_url'])), orElse: () => null);
    if (chosen == null) return const [];
    return [
      FoundStream(
        url: chosen['stream_url'] as String,
        headers: const {'User-Agent': sdkUA, 'Referer': '$domain/'},
        server: 'purstream',
        quality: '${firstTruthy([chosen['source_name']]) ?? 'Auto'}',
        type: (firstTruthy([chosen['format']]) as String?) ?? 'hls',
      ),
    ];
  } catch (_) {
    return const [];
  }
}
