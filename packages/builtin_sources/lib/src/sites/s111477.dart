/// The 111477 (111477.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';
import 'dart:convert';

import 'package:source_kit/source_kit.dart';

import '../sdk.dart';

/// 111477.js
Future<List<FoundStream>> s111477(FilmQuery q) async {
  const origin = 'https://st.111477.xyz';
  final tv = q.hasEpisode;
  final ua = getUA();
  final imdb = await resolveImdbId(q.id, tv);
  final targets = [if (imdb.startsWith('tt')) imdb, 'tmdb:${q.id}'];
  // the JS appends `::tmdb=<key>` when it has one; VyseTV doesn't hand its key to the addon
  const config = 'https://a.111477.xyz/::sort=file-desc::limit=3';
  final b64 = base64.encode(utf8.encode(config)).replaceAll('+', '-').replaceAll('/', '_').replaceAll(RegExp(r'=+$'), '');
  final addonBase = '$origin/config/$b64';
  final headers = {'User-Agent': ua, 'Accept': 'application/json, text/plain, */*'};
  final out = <FoundStream>[];
  final seen = <String>{};
  for (final t in targets) {
    final endpoint = tv ? '$addonBase/stream/series/$t:${q.season}:${q.episode}.json' : '$addonBase/stream/movie/$t.json';
    try {
      final res = await fetchRaw(endpoint, headers: headers, timeout: const Duration(seconds: 12));
      if (res.statusCode >= 300) continue;
      final streams = dig(tryJson(res.body), ['streams']);
      if (streams is List && streams.isNotEmpty) {
        for (final item in streams) {
          if (item is! Map) continue;
          final u = '${item['url'] ?? ''}'.trim();
          if (u.isEmpty || !u.startsWith('http') || !seen.add(u)) continue;
          final title = item['title'] != null ? '${item['title']}'.trim() : '';
          final name = item['name'] != null ? '${item['name']}'.trim() : '111477';
          final label = title.isNotEmpty ? title : name;
          out.add(FoundStream(url: u, label: label, server: label, type: u.contains('.m3u8') ? 'hls' : 'mp4', headers: headers));
        }
        if (out.isNotEmpty) break;
      }
    } catch (_) {}
  }
  return out;
}
