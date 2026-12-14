/// The 3EyedRaven (3eyedraven.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';
import 'dart:convert';

import 'package:source_kit/source_kit.dart';

import '../sdk.dart';

/// 3eyedraven.js
Future<List<FoundStream>> threeEyedRaven(FilmQuery q) async {
  const base = 'https://3eyedraven.watch';
  const apiBase = 'https://3eyedraven.watch/api';
  String absolute(String url) {
    if (url.isEmpty) return '';
    if (RegExp(r'^https?://').hasMatch(url)) return url;
    return '$base${url.startsWith('/') ? '' : '/'}$url';
  }

  final meta = await getTmdbMetadata(q.id, q.hasEpisode);
  if (meta.title.isEmpty) return const [];
  final identifier = '${slugify(meta.title)}-${q.id}';
  final url = q.hasEpisode ? '$apiBase/stream/$identifier?season=${q.season}&episode=${q.episode}' : '$apiBase/stream/$identifier';
  final headers = {'User-Agent': getUA(), 'Accept': 'application/json', 'Referer': '$base/', 'Origin': base};
  try {
    final res = await fetchRaw(url, headers: headers, timeout: const Duration(seconds: 15));
    if (res.statusCode >= 300) return const [];
    final stream = dig(json.decode(res.body), ['stream']);
    final u = dig(stream, ['url']);
    if (u is! String || u.isEmpty) return const [];
    final streamUrl = absolute(u);
    if (!RegExp(r'^https?://').hasMatch(streamUrl)) return const [];
    return [FoundStream(url: streamUrl, headers: headers, server: '3eyedraven', quality: '1080p', type: stream['format'] == 'hls' ? 'hls' : 'mp4')];
  } catch (_) {
    return const [];
  }
}
