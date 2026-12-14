/// The FrameXTV (framextv.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';
import 'dart:convert';

import 'package:source_kit/source_kit.dart';

/// framextv.js (FrameX's API and the StreamOS relay)
Future<List<FoundStream>> framextv(FilmQuery q) async {
  const framexBase = 'https://api.framextv.cc';
  const streamOsBase = 'https://api.streamos.top';
  const ua = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/137.0.0.0 Safari/537.36';
  const framexHeaders = {'User-Agent': ua, 'Referer': 'https://framextv.cc/', 'Origin': 'https://framextv.cc', 'Accept': 'application/json, text/plain, */*', 'Accept-Language': 'en-US,en;q=0.9'};
  const streamOsHeaders = {'User-Agent': ua, 'Referer': 'https://streamos.top/', 'Origin': 'https://streamos.top'};
  const servers = ['auto', 'miami', 'boise', 'vegas', 'reno', 'oakland', 'seattle', 'phoenix']; // STREAMOS_SERVERS.slice(0, 8)
  final tv = q.hasEpisode;
  final fq = tv ? 'type=tv&id=${q.id}&season=${q.season}&episode=${q.episode}&codecs=hevc' : 'type=movie&id=${q.id}&codecs=hevc';
  final sq = tv ? 'id=${q.id}&season=${q.season}&episode=${q.episode}&kind=tv' : 'id=${q.id}&kind=movie';
  final framex = Future.wait([
    for (final u in ['$framexBase/api/stream?$fq', '$framexBase/api/stream?$fq&provider=sparky', '$framexBase/api/stream?$fq&provider=titan'])
      fetchRaw(u, headers: framexHeaders, timeout: const Duration(seconds: 25)).then<dynamic>((r) => r.statusCode < 300 ? json.decode(r.body) : null, onError: (Object _) => null),
  ]);
  final streamOs = Future.wait([
    for (final server in servers)
      () async {
        final url = '$streamOsBase/api/relay/hls?$sq${server == 'auto' ? '' : '&server=$server'}';
        try {
          final r = await fetchRaw(url, method: 'HEAD', headers: streamOsHeaders, timeout: const Duration(seconds: 25));
          if (r.statusCode < 300) return FoundStream(url: url, server: 'StreamOS - ${server.toUpperCase()}', quality: '1080p', type: 'hls', headers: streamOsHeaders);
        } catch (_) {}
        return null;
      }(),
  ]);
  final (fr, sr) = await (framex, streamOs).wait;
  final out = <FoundStream>[];
  final seen = <String>{};
  for (final data in fr) {
    if (!truthy(dig(data, ['success'])) || data['sources'] is! List) continue;
    for (final src in data['sources'] as List) {
      final u = dig(src, ['url']);
      if (u is! String || u.isEmpty || !seen.add(u)) continue;
      out.add(FoundStream(
        url: u,
        server: 'FrameX - ${firstTruthy([src['server'], data['provider']]) ?? 'Direct'}',
        quality: '${firstTruthy([src['quality']]) ?? 'Auto'}',
        type: (firstTruthy([src['type']]) as String?) ?? (u.contains('.m3u8') ? 'hls' : 'mp4'),
        headers: const {'User-Agent': ua, 'Referer': 'https://framextv.cc/', 'Origin': 'https://framextv.cc'},
      ));
    }
  }
  for (final s in sr) {
    if (s != null && seen.add(s.url)) out.add(s);
  }
  return out;
}
