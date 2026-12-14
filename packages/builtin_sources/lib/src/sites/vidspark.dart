/// The VidSpark (vidspark.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';

import 'package:source_kit/source_kit.dart';

import '../sdk.dart';

/// vidspark.js
Future<List<FoundStream>> vidspark(FilmQuery q) async {
  const base = 'https://vidspark.to';
  const playerKey = '3a67e8866ae1d2bb9e81fe7f73315a56eb3bdf5e3e755c7554c8be6910aa6b13';
  const playback = {'User-Agent': sdkUA, 'Referer': '$base/', 'Origin': base};
  final tv = q.hasEpisode;
  final target = tv ? '$base/api/vidora/v1/tv/${q.id}/${q.season}/${q.episode}' : '$base/api/vidora/v1/movie/${q.id}';
  final referer = tv ? '$base/tv/${q.id}/${q.season}/${q.episode}' : '$base/movie/${q.id}';
  final headers = {'User-Agent': sdkUA, 'Accept': 'application/json, text/plain, */*', 'Accept-Language': 'en-US,en;q=0.9', 'Referer': referer, 'Origin': base, 'x-player-key': playerKey};

  Future<List<({String url, String quality})>?> variants(String master) async {
    try {
      final text = await fetchText(master, headers: playback, timeout: const Duration(seconds: 5));
      if (!text.contains('#EXTM3U') || !text.contains('#EXT-X-STREAM-INF')) return null;
      final baseUrl = master.substring(0, master.lastIndexOf('/') + 1);
      final lines = text.split('\n').map((l) => l.trim()).toList();
      final out = <({String url, String quality})>[];
      for (var i = 0; i < lines.length; i++) {
        if (!lines[i].startsWith('#EXT-X-STREAM-INF:')) continue;
        final m = RegExp(r'RESOLUTION=\d+x(\d+)', caseSensitive: false).firstMatch(lines[i]);
        final next = i + 1 < lines.length ? lines[i + 1] : '';
        if (next.isNotEmpty && !next.startsWith('#')) out.add((url: next.startsWith('http') ? next : '$baseUrl$next', quality: m == null ? 'Auto' : '${m[1]}p'));
      }
      return out.isEmpty ? null : out;
    } catch (_) {
      return null;
    }
  }

  try {
    final data = await fetchJson(target, headers: headers, timeout: const Duration(seconds: 25));
    final sources = dig(data, ['sources']);
    if (!truthy(dig(data, ['result'])) || sources is! List || sources.isEmpty) return const [];
    final out = <FoundStream>[];
    final seen = <String>{};
    for (final item in sources) {
      final u = dig(item, ['url']);
      if (u is! String || !u.startsWith('http')) continue;
      final src = item['source'];
      final label = src is String && src.isNotEmpty ? src[0].toUpperCase() + src.substring(1) : 'Direct';
      if (u.contains('.m3u8')) {
        for (final v in await variants(u) ?? const <({String url, String quality})>[]) {
          if (seen.add(v.url)) out.add(FoundStream(url: v.url, server: 'VidSpark - $label (${v.quality})', quality: v.quality, type: 'hls', headers: playback));
        }
      }
      if (seen.add(u)) {
        out.add(FoundStream(url: u, server: 'VidSpark - $label', type: u.contains('.m3u8') ? 'hls' : (u.contains('.mpd') ? 'dash' : 'mp4'), headers: playback));
      }
    }
    out.sort((a, b) => qualityWeight(b.quality) - qualityWeight(a.quality));
    return out;
  } catch (_) {
    return const [];
  }
}
