/// The ThugTV (thugtv.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';

import 'package:source_kit/source_kit.dart';

/// thugtv.js
Future<List<FoundStream>> thugtv(FilmQuery q) async {
  const base = 'https://thugtv.online';
  const apiBase = 'https://api.thugtv.online/api';
  final path = q.hasEpisode ? '/stream/tv/${q.id}/${q.season}/${q.episode}' : '/stream/movie/${q.id}';
  const headers = {
    'Accept': 'application/json',
    'Referer': '$base/',
    'Origin': base,
    'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/137.0.0.0 Safari/537.36',
  };
  const play = {'Referer': '$base/', 'Origin': base};
  final res = await fetchJson('$apiBase$path', headers: headers).catchError((Object _) => null);
  final sources = dig(res, ['sources']);
  if (sources is! List || sources.isEmpty) return const [];
  final out = <FoundStream>[];
  for (final src in sources) {
    if (src is! Map || src['type'] == 'embed') continue;
    final u = src['url'];
    if (u is String && u.startsWith('http')) {
      out.add(FoundStream(
        url: u,
        server: 'ThugTV - ${firstTruthy([src['name'], src['label']]) ?? 'Direct'} (${firstTruthy([src['quality']]) ?? 'Auto'})',
        quality: '${firstTruthy([src['quality']]) ?? 'Auto'}',
        type: u.contains('.m3u8') ? 'hls' : 'mp4',
        headers: play,
      ));
      continue;
    }
    final rp = src['resolvePath'];
    if (rp is String && rp.isNotEmpty) {
      final clean = rp.startsWith('/') ? rp : '/$rp';
      try {
        final resolved = await fetchJson('$base/api$clean', headers: headers);
        final direct = dig(resolved, ['source', 'url']);
        if (direct is String && direct.startsWith('http')) {
          final s = resolved['source'];
          out.add(FoundStream(
            url: direct,
            server: 'ThugTV - ${firstTruthy([s['name'], s['label'], src['name']]) ?? 'Direct'}',
            quality: '${firstTruthy([s['quality'], src['quality']]) ?? 'Auto'}',
            type: direct.contains('.m3u8') ? 'hls' : 'mp4',
            headers: play,
          ));
        }
      } catch (_) {}
    }
  }
  return out;
}
