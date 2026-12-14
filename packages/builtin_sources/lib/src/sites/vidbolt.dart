/// The VidBolt (vidbolt.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';
import 'dart:convert';

import 'package:source_kit/source_kit.dart';

/// vidbolt.js
Future<List<FoundStream>> vidbolt(FilmQuery q) async {
  const base = 'https://vidbolt.xyz';
  const ua = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/137.0.0.0 Safari/537.36';
  const headers = {'User-Agent': ua, 'Referer': '$base/', 'Origin': base, 'Accept': 'application/json, text/plain, */*', 'Accept-Language': 'en-US,en;q=0.9'};
  const playback = {'User-Agent': ua, 'Referer': '$base/', 'Origin': base};
  final target = q.hasEpisode ? '$base/api/resolve?type=tv&id=${q.id}&season=${q.season}&episode=${q.episode}' : '$base/api/resolve?type=movie&id=${q.id}';
  String kind(dynamic k, String u) => (firstTruthy([k]) as String?) ?? (u.contains('.m3u8') ? 'hls' : (u.contains('.mpd') ? 'dash' : 'mp4'));
  try {
    final res = await fetchRaw(target, headers: headers, timeout: const Duration(seconds: 25));
    if (res.statusCode >= 300) return const [];
    final data = (() {
      try {
        return json.decode(res.body);
      } catch (_) {
        return null;
      }
    })();
    final stream = dig(data, ['stream']);
    if (!truthy(stream)) return const [];
    final sv = stream['server'];
    final name = sv is String && sv.isNotEmpty ? sv[0].toUpperCase() + sv.substring(1) : 'Direct';
    final out = <FoundStream>[];
    final seen = <String>{};
    if (stream['sources'] is List) {
      for (final item in stream['sources'] as List) {
        final u = dig(item, ['url']);
        if (u is! String || u.isEmpty || !seen.add(u)) continue;
        var quality = truthy(item['quality']) ? '${item['quality']}'.trim() : 'Auto';
        if (RegExp(r'^\d+$').hasMatch(quality)) quality = '${quality}p';
        out.add(FoundStream(url: u, server: 'VidBolt - $name', quality: quality, type: kind(item['kind'], u), headers: playback, audio: audioOf(item['language'])));
      }
    }
    final u = stream['url'];
    if (u is String && u.isNotEmpty && seen.add(u)) {
      out.add(FoundStream(
        url: u,
        server: 'VidBolt - $name',
        quality: '${firstTruthy([stream['quality']]) ?? 'Auto'}',
        type: kind(stream['kind'], u),
        headers: playback,
        audio: audioOf(stream['language']),
      ));
    }
    return out;
  } catch (_) {
    return const [];
  }
}
