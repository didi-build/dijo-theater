/// The Torrentio (torrentio.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:source_kit/source_kit.dart';

import '../sdk.dart';

/// torrentio.js: reads s.torrentio.to's event stream and stops at the first batch of sources
Future<List<FoundStream>> torrentio(FilmQuery q) async {
  const ua = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/157.0.0.0 Safari/537.36 Edg/157.0.0.0';
  const playback = {'User-Agent': ua, 'Referer': 'https://stream.vidplay.to/', 'Origin': 'https://stream.vidplay.to'};
  final path = q.hasEpisode ? '/v1/sources/stream?type=tv&id=${q.id}&s=${q.season}&e=${q.episode}' : '/v1/sources/stream?type=movie&id=${q.id}';
  final rq = http.Request('GET', Uri.parse('https://s.torrentio.to$path'))
    ..headers.addAll(const {
      'Accept': 'text/event-stream',
      'Accept-Language': 'en-US,en;q=0.9',
      'Origin': 'https://stream.vidplay.to',
      'Referer': 'https://stream.vidplay.to/',
      'Sec-CH-UA': '"Not-A.Brand";v="99", "Microsoft Edge";v="157", "Chromium";v="157"',
      'Sec-CH-UA-Mobile': '?0',
      'Sec-CH-UA-Platform': '"Windows"',
      'Sec-Fetch-Dest': 'empty',
      'Sec-Fetch-Mode': 'cors',
      'Sec-Fetch-Site': 'cross-site',
      'User-Agent': ua,
      'Connection': 'keep-alive',
    });
  final out = <FoundStream>[];
  final seen = <String>{};
  try {
    final res = await netClient.send(rq).timeout(const Duration(seconds: 25));
    if (res.statusCode != 200) return const [];
    await for (final line in res.stream.transform(utf8.decoder).transform(const LineSplitter()).timeout(const Duration(seconds: 25))) {
      final t = line.trim();
      if (!t.startsWith('data: ')) continue;
      try {
        final data = json.decode(t.substring(6));
        for (final src in (dig(data, ['sources']) as List?) ?? const []) {
          final u = dig(src, ['url']);
          if (u is! String || u.isEmpty || !seen.add(u)) continue;
          final prov = firstTruthy([dig(src, ['provider', 'name']), dig(data, ['provider', 'name'])]) ?? 'Server';
          final raw = truthy(src['quality']) ? '${src['quality']}'.trim() : 'Auto';
          out.add(FoundStream(
            url: u,
            server: 'Torrentio - $prov',
            quality: RegExp(r'^\d+$').hasMatch(raw) ? '${raw}p' : raw,
            type: (firstTruthy([src['type']]) as String?) ?? (u.contains('.m3u8') ? 'hls' : 'mp4'),
            headers: playback,
          ));
        }
      } catch (_) {}
      if (out.isNotEmpty) break;
    }
  } catch (_) {}
  return out;
}
