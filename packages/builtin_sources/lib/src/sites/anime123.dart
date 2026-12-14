/// The 123Anime (123anime.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';

import 'package:source_kit/source_kit.dart';

/// 123anime.js (anime only, by TMDB title)
Future<List<FoundStream>> anime123(FilmQuery q) async {
  const base = 'https://123animehub.cc';
  const cdnOrigin = 'https://play2.echovideo.ru';
  if (q.season == null) return const [];
  final meta = await getTmdbMetadata(q.id, q.hasEpisode);
  if (!meta.isAnime) return const [];

  final keywords = <String>[];
  for (final title in meta.titles) {
    final t = title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\s]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (!keywords.contains(t)) keywords.add(t);
    final words = title.split(RegExp(r'[\s:]+')).where((w) => w.length > 2).toList();
    if (words.length >= 2) {
      final short = words.take(3).join(' ').toLowerCase();
      if (!keywords.contains(short)) keywords.add(short);
    }
  }
  final slugs = <String>[];
  for (final k in keywords) {
    try {
      final data = await fetchJson('$base/ajax/film/search?keyword=${Uri.encodeComponent(k)}&_=${DateTime.now().millisecondsSinceEpoch}',
          headers: const {'X-Requested-With': 'XMLHttpRequest', 'Referer': '$base/', 'Accept': 'application/json', 'User-Agent': sdkUA},
          timeout: const Duration(seconds: 8));
      final html = '${dig(data, ['html']) ?? ''}';
      var idx = 0;
      while ((idx = html.indexOf('href="/anime/', idx)) != -1) {
        final start = idx + 13;
        final end = html.indexOf('"', start);
        final slug = html.substring(start, end);
        if (!slugs.contains(slug)) slugs.add(slug);
        idx = end;
      }
    } catch (_) {}
    if (slugs.isNotEmpty) break;
  }
  String? target;
  for (final slug in slugs) {
    try {
      final epr = q.season != null ? '$slug/${q.season}/${q.episode}' : '$slug/1';
      final data = await fetchJson('$base/ajax/episode/info?epr=${Uri.encodeComponent(epr)}&ts=1&_=${DateTime.now().millisecondsSinceEpoch}',
          headers: {'Referer': '$base/anime/$slug', 'X-Requested-With': 'XMLHttpRequest', 'Accept': 'application/json, text/javascript, */*; q=0.01', 'User-Agent': sdkUA},
          timeout: const Duration(seconds: 10));
      if (truthy(dig(data, ['target']))) {
        target = '${data['target']}';
        break;
      }
    } catch (_) {}
  }
  if (target == null) return const [];
  final embed = RegExp(r'/embed-[^/]+/([A-Za-z0-9+/=]+)$').firstMatch(target);
  if (embed == null) return const [];
  final origin = Uri.parse(target).origin;
  try {
    final embedRes = await fetchRaw(target, headers: const {'User-Agent': sdkUA}, timeout: const Duration(seconds: 10));
    if (embedRes.statusCode >= 300) return const [];
    final setCookie = embedRes.headers['set-cookie'];
    final data = await fetchJson('$origin/hs/getSources?id=${embed[1]}',
        headers: {'Referer': target, 'Accept': '*/*', 'User-Agent': sdkUA, if (setCookie != null) 'Cookie': setCookie.split(';').first.trim()},
        timeout: const Duration(seconds: 10));
    final srcs = dig(data, ['sources']);
    final url = srcs is String && srcs.isNotEmpty ? srcs : (srcs is List && srcs.isNotEmpty ? firstTruthy([dig(srcs, [0, 'file']), dig(srcs, [0, 'src']), dig(srcs, [0, 'url'])]) : null);
    if (url is! String) return const [];
    return [FoundStream(url: url, server: '123Anime', type: url.contains('.m3u8') ? 'hls' : 'mp4', headers: const {'Referer': '$cdnOrigin/', 'Origin': cdnOrigin})];
  } catch (_) {
    return const [];
  }
}
