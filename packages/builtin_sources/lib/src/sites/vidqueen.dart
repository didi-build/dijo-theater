/// The VidQueen (vidqueen.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';
import 'dart:convert';

import 'package:source_kit/source_kit.dart';

String _normQ(dynamic v) {
  if (!truthy(v)) return '1080p';
  final s = '$v'.trim();
  return RegExp(r'^\d+$').hasMatch(s) ? '${s}p' : s;
}

/// vidqueen.js
Future<List<FoundStream>> vidqueen(FilmQuery q) async {
  const base = 'https://api.vidqueen.st';
  const origin = 'https://vidqueen.st';
  const ua = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/157.0.0.0 Safari/537.36';
  const headers = {
    'User-Agent': ua,
    'Accept': 'application/json',
    'Accept-Language': 'en-US,en;q=0.9',
    'Origin': origin,
    'Referer': '$origin/',
    'Sec-Fetch-Site': 'same-site',
    'Sec-Fetch-Mode': 'cors',
    'Sec-Fetch-Dest': 'empty',
    'sec-ch-ua': '"Not-A.Brand";v="99", "Google Chrome";v="157", "Chromium";v="157"',
    'sec-ch-ua-mobile': '?0',
    'sec-ch-ua-platform': '"Windows"',
  };
  const playback = {'User-Agent': ua, 'Origin': origin, 'Referer': '$origin/'};
  const servers = [
    ('Bloodstone', 'sources=s1&hevc=1'),
    ('Garnet', 'sources=s2&hevc=1&vh=1'),
    ('Ruby', 'sources=s3&hevc=1&vh=1'),
    ('Obsidian', 'sources=s4&sw=1'),
    ('Jet', 'sources=s5&hevc=1&vh=1'),
  ];
  final prefix = q.hasEpisode ? 'tv?id=${q.id}&season=${q.season}&episode=${q.episode}&mode=json' : 'movie?id=${q.id}&mode=json';
  final responses = await Future.wait([
    for (final s in servers)
      fetchRaw('$base/$prefix&${s.$2}', headers: headers, timeout: const Duration(seconds: 10)).then<(String, dynamic)?>((r) {
        if (r.statusCode >= 300) return null;
        final d = json.decode(r.body);
        return truthy(dig(d, ['source'])) ? (s.$1, d) : null;
      }, onError: (Object _) => null),
  ]);
  final out = <FoundStream>[];
  final seen = <String>{};
  for (final r in responses) {
    if (r == null) continue;
    final src = r.$2['source'];
    final label = '${firstTruthy([src['label']]) ?? r.$1}';
    final manifest = src['manifest'];
    if (manifest is String && manifest.isNotEmpty) {
      final lines = manifest.split('\n').map((l) => l.trim()).toList();
      for (var i = 0; i < lines.length; i++) {
        if (!lines[i].startsWith('#EXT-X-STREAM-INF')) continue;
        final u = i + 1 < lines.length ? lines[i + 1] : '';
        if (u.startsWith('http') && seen.add(u)) {
          final m = RegExp(r'RESOLUTION=\d+x(\d+)', caseSensitive: false).firstMatch(lines[i]);
          out.add(FoundStream(url: u, server: 'Vidqueen - $label', quality: m == null ? '1080p' : '${m[1]}p', type: 'hls', headers: playback));
        }
      }
    }
    final qs = src['qualities'];
    final hasMp4 = qs is List && qs.any((x) => dig(x, ['type']) == 'mp4');
    if (hasMp4) {
      for (final x in qs) {
        final u = dig(x, ['url']);
        if (u is! String || u.isEmpty || !seen.add(u)) continue;
        out.add(FoundStream(url: u, server: 'Vidqueen - $label', quality: _normQ(x['quality']), type: 'mp4', headers: playback));
      }
    }
    final u = src['url'];
    if (truthy(u) && !hasMp4 && !truthy(manifest) && seen.add('$u')) {
      var raw = '1080p';
      if (truthy(src['h'])) {
        raw = '${src['h']}p';
      } else if (truthy(dig(qs, [0, 'quality'])) && dig(qs, [0, 'quality']) != 'Auto') {
        raw = '${dig(qs, [0, 'quality'])}';
      }
      out.add(FoundStream(url: '$u', server: 'Vidqueen - $label', quality: _normQ(raw), type: '$u'.contains('.m3u8') ? 'hls' : 'mp4', headers: playback));
    }
  }
  return out;
}
