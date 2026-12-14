/// The MovieBox (moviebox.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';

import 'package:source_kit/source_kit.dart';

/// moviebox.js (the same net79.cc API as net79.js, played with an mzfi.me referer)
Future<List<FoundStream>> moviebox(FilmQuery q) async {
  const base = 'https://net79.cc';
  const headers = {'Accept': 'application/json', 'Referer': '$base/', 'Origin': base, 'User-Agent': sdkUA};
  const playback = {'Referer': 'https://mzfi.me/'};
  final url = q.hasEpisode ? '$base/api/embed-tmdb/${q.id}?type=tv&se=${q.season}&ep=${q.episode}' : '$base/api/embed-tmdb/${q.id}?type=movie';
  String size(dynamic b) {
    final n = b is num ? b : int.tryParse('$b');
    if (n == null || n == 0) return '';
    final gb = n / (1024 * 1024 * 1024);
    return gb >= 1 ? '${gb.toStringAsFixed(2)} GB' : '${(n / (1024 * 1024)).round()} MB';
  }

  try {
    final payload = await fetchJson(url, headers: headers, timeout: const Duration(seconds: 8));
    if (!truthy(dig(payload, ['ok'])) || truthy(payload['noSource'])) return const [];
    final list = payload['streams'] is List && (payload['streams'] as List).isNotEmpty
        ? payload['streams'] as List
        : (truthy(payload['mp4']) ? [{'url': payload['mp4'], 'resolution': firstTruthy([payload['resolution']]) ?? 720}] : const []);
    final out = <FoundStream>[];
    final seen = <String>{};
    for (final item in list) {
      final u = dig(item, ['url']);
      if (u is! String || !u.startsWith('http') || !seen.add(u)) continue;
      final res = truthy(item['resolution']) ? '${item['resolution']}p' : '720p';
      final s = truthy(item['size']) ? size(item['size']) : '';
      out.add(FoundStream(url: u, server: 'MovieBox $res${s.isEmpty ? '' : ' [$s]'}', quality: res, type: u.contains('.m3u8') ? 'hls' : 'mp4', headers: playback));
    }
    return out;
  } catch (_) {
    return const [];
  }
}
