/// The HDHub (hdhub.js) scraper, ported from the Vyla SDK by upstream VyseTV (1.1.0, batch 2).
library;

import 'dart:async';
import 'dart:convert';

import 'package:source_kit/source_kit.dart';

import '../sdk.dart';

Future<List<FoundStream>> hdhub(FilmQuery q) async {
  const base = 'https://hdhub.thevolecitor.qzz.io';
  final imdb = await resolveImdbId(q.id, q.isTv);
  if (imdb.isEmpty) return const [];
  final config = base64.encode(utf8.encode(json.encode({'torbox': 'unset', 'qualities': '2160p,1080p,720p', 'sort': 'desc', 'catalogs': 'featured,popular'})));
  final type = q.isTv ? 'series' : 'movie';
  final url = '$base/$config/stream/$type/$imdb${q.hasEpisode ? ':${q.season}:${q.episode}' : ''}.json';
  try {
    final data = await fetchJson(url);
    if (data?['streams'] is! List) return const [];
    final out = <FoundStream>[];
    for (final st in data['streams'] as List) {
      final u = '${st['url'] ?? ''}'.trim();
      if (u.isEmpty) continue;
      final lower = u.toLowerCase();
      if (lower.contains('hubcloud') || lower.contains('pixeldrain.dev') || lower.endsWith('.zip')) continue;
      final bh = st['behaviorHints'];
      final rh = bh is Map ? (bh['proxyHeaders'] is Map ? (bh['proxyHeaders']['request'] as Map?)?.map((k, v) => MapEntry('$k', '$v')) : null) : null;
      out.add(FoundStream(url: u, server: 'HDHub - ${st['name'] ?? 'Server'}', quality: 'Auto', type: u.contains('.m3u8') ? 'hls' : 'mp4', headers: rh ?? const {}));
    }
    return out;
  } catch (_) {
    return const [];
  }
}
