/// The BraFlix (braflix.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';

import 'package:source_kit/source_kit.dart';

import '../sdk.dart';

/// braflix.js
Future<List<FoundStream>> braflix(FilmQuery q) async {
  const base = 'https://braflix.dev';
  const ua = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/137.0.0.0 Safari/537.36';
  const headers = {'Origin': base, 'Referer': '$base/', 'User-Agent': ua, 'Accept': 'application/json, text/plain, */*'};
  const playback = {'Origin': base, 'Referer': '$base/'};
  final path = q.hasEpisode ? '/api/play/tv/${q.tmdbId}/${q.season}/${q.episode}' : '/api/play/movie/${q.tmdbId}';
  try {
    final res = await fetchRaw('$base$path', headers: headers, timeout: const Duration(seconds: 10));
    if (res.statusCode >= 300) return const [];
    final data = tryJson(res.body);
    final raw = dig(data, ['result', 'file', 'stream']);
    if (dig(data, ['status']) != 'ready' || raw is! String || raw.isEmpty) return const [];
    final full = raw.startsWith('http') ? raw : '$base$raw';
    final qualityRaw = '${firstTruthy([dig(data, ['result', 'source', 'quality'])]) ?? '1080,720,480'}';
    final parts = qualityRaw.split(',').map((x) => x.trim()).where((x) => x.isNotEmpty).toList();
    final maxQ = parts.fold<int>(0, (acc, c) => (int.tryParse(RegExp(r'^\d+').stringMatch(c) ?? '') ?? 0) > acc ? int.parse(RegExp(r'^\d+').stringMatch(c)!) : acc);
    final summary = parts.isNotEmpty ? parts.map((x) => '${x}p').join('/') : 'DASH';
    final type = full.contains('.mpd') ? 'dash' : (full.contains('.m3u8') ? 'hls' : 'dash');
    return [FoundStream(url: full, server: 'Braflix - DASH ($summary)', quality: maxQ > 0 ? '${maxQ}p' : 'Auto', type: type, headers: playback)];
  } catch (_) {
    return const [];
  }
}
