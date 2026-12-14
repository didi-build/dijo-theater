/// The Play4u (play4u.js) scraper, ported from the Vyla SDK by upstream VyseTV (1.1.0, batch 2).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:source_kit/source_kit.dart';

import '../sdk.dart';

Uint8List _play4uXorDecode(String sealed, String key) {
  final raw = base64Url.decode(base64Url.normalize(sealed));
  final keyBytes = utf8.encode(key);
  return Uint8List.fromList([for (var i = 0; i < raw.length; i++) raw[i] ^ keyBytes[i % keyBytes.length]]);
}

Future<List<FoundStream>> play4u(FilmQuery q) async {
  const base = 'https://play4u.org';
  const fallbackKey = 'pa4u-stream-seal-v1';
  final imdb = await resolveImdbId(q.id, q.isTv);
  if (imdb.isEmpty) return const [];
  String pad(int n) => '$n'.padLeft(2, '0');
  final pageUrl = q.hasEpisode ? '$base/series/$imdb/s-${pad(q.season!)}/ep-${pad(q.episode!)}' : '$base/watch/$imdb';
  try {
    final html = await fetchText(pageUrl, headers: {'User-Agent': sdkUA, 'Referer': '$base/'}, timeout: const Duration(seconds: 10));
    if (html.isEmpty) return const [];
    final marker = html.indexOf('window.__PA_PLAY__');
    if (marker < 0) return const [];
    final start = html.indexOf('{', marker);
    if (start < 0) return const [];
    Map<String, dynamic>? state;
    for (var end = html.indexOf('}', start); end >= 0; end = html.indexOf('}', end + 1)) {
      try { state = json.decode(html.substring(start, end + 1)) as Map<String, dynamic>; break; } catch (_) {}
    }
    if (state == null || state['ok'] != true || state['streams'] is! List) return const [];
    final keyMatch = RegExp(r'window\.__PA_SEAL_KEY__\s*=\s*"([^"]+)"').firstMatch(html);
    final siteKey = keyMatch?[1];
    const playbackHeaders = {'User-Agent': sdkUA, 'Referer': '$base/', 'Origin': base};
    final seen = <String>{};
    final candidates = <({String url, int height, List<String> langs})>[];
    for (final item in state['streams'] as List) {
      if (item is! Map || item['m3u8_url'] == null) continue;
      final sealedUrl = item['m3u8_url'] as String;
      String? decoded;
      if (sealedUrl.startsWith('pa!~')) {
        try { decoded = utf8.decode(_play4uXorDecode(sealedUrl.substring(4), siteKey ?? fallbackKey)); } catch (_) {}
        if (decoded == null || !decoded.startsWith('http')) {
          try { decoded = utf8.decode(_play4uXorDecode(sealedUrl.substring(4), fallbackKey)); } catch (_) {}
        }
      } else {
        decoded = sealedUrl;
      }
      if (decoded == null || !decoded.startsWith('http') || !seen.add(decoded)) continue;
      final heights = <int>[for (final qItem in (item['qualities'] as List?) ?? []) int.tryParse('${qItem?['height'] ?? ''}') ?? (int.tryParse(RegExp(r'\d{3,4}').firstMatch('${qItem?['label'] ?? qItem?['slug'] ?? ''}')?.group(0) ?? '') ?? 0)];
      final height = heights.fold<int>(0, (a, b) => b > a ? b : a);
      final langs = <String>[for (final l in (item['languages'] as List?) ?? []) if (l?['name'] is String) l['name'] as String];
      candidates.add((url: decoded, height: height, langs: langs));
    }
    candidates.sort((a, b) => b.height.compareTo(a.height));
    return [for (var i = 0; i < candidates.length; i++)
      FoundStream(
        url: candidates[i].url,
        server: 'Play4u - ${candidates[i].langs.length > 2 ? 'Multi-Dub' : (candidates[i].langs.isNotEmpty ? candidates[i].langs.join(' / ') : 'Server ${i + 1}')}',
        quality: candidates[i].height >= 2160 ? '2160p' : (candidates[i].height > 0 ? '${candidates[i].height}p' : 'Auto'),
        type: 'hls', headers: playbackHeaders)];
  } catch (_) {
    return const [];
  }
}
