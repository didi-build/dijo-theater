/// The SubSL (subsl.js) scraper, ported from the Vyla SDK by upstream VyseTV (1.1.0, batch 2).
library;

import 'dart:async';

import 'package:source_kit/source_kit.dart';

import '../sdk.dart';

String? _subSLApiBase;

Future<List<FoundStream>> subSL(FilmQuery q) async {
  const site = 'https://subsl.top';
  try {
    if (_subSLApiBase == null) {
      final siteHtml = await fetchText(site, timeout: const Duration(seconds: 8));
      final chunks = RegExp(r'/_next/static/chunks/[^"' r"'" r']+\.js').allMatches(siteHtml).map((m) => m[0]!).toSet();
      for (final ch in chunks) {
        try {
          final js = await fetchText('$site$ch', timeout: const Duration(seconds: 5));
          final m1 = RegExp(r'let r="(https://[^"]+)",a=\{getTrendingMovies').firstMatch(js);
          if (m1 != null) { _subSLApiBase = m1[1]!.replaceAll(RegExp(r'/$'), ''); break; }
          final m2 = RegExp(r'https://[a-z0-9-]+\.trycloudflare\.com').firstMatch(js);
          if (m2 != null) { _subSLApiBase = m2[0]!.replaceAll(RegExp(r'/$'), ''); break; }
        } catch (_) {}
      }
    }
    final api = _subSLApiBase;
    if (api == null) return const [];
    final meta = await getTmdbMetadata(q.id, q.isTv);
    final imdb = await resolveImdbId(q.id, q.isTv);
    final wt = cleanTitle(meta.title);
    if (!q.isTv) {
      final data = await fetchJson('$api/movies/search/?title=${Uri.encodeComponent(meta.title)}', timeout: const Duration(seconds: 8));
      final movies = (data?['movies'] as List?) ?? [];
      Map<String, dynamic>? movie;
      for (final m in movies) {
        if (imdb.isNotEmpty && '${m['imdb_code'] ?? ''}'.toLowerCase() == imdb.toLowerCase()) { movie = m as Map<String, dynamic>; break; }
        if (cleanTitle('${m['title'] ?? ''}') == wt && (meta.year == null || '${m['year']}' == '${meta.year}')) { movie = m as Map<String, dynamic>; break; }
      }
      if (movie == null) return const [];
      final out = <FoundStream>[];
      for (final link in (movie['movie_links'] as List?) ?? []) {
        final u = link?['url']?.toString();
        if (u == null || u.isEmpty) continue;
        out.add(FoundStream(url: u, server: 'SubSL - ${link['quality'] ?? 'Direct'}', quality: '${link['quality'] ?? 'Auto'}', type: u.contains('.m3u8') ? 'hls' : 'mp4', headers: const {}));
      }
      return out;
    }
    final data = await fetchJson('$api/tvshows/search/?title=${Uri.encodeComponent(meta.title)}', timeout: const Duration(seconds: 8));
    final shows = (data?['tv_shows'] as List?) ?? [];
    Map<String, dynamic>? show;
    for (final sh in shows) {
      final code = '${sh['imdb_code'] ?? ''}'.toLowerCase();
      if (imdb.isNotEmpty && code == imdb.toLowerCase()) { show = sh as Map<String, dynamic>; break; }
      if (cleanTitle('${sh['title'] ?? ''}') == wt) { show = sh as Map<String, dynamic>; break; }
    }
    if (show == null) return const [];
    var seasons = show['seasons'] as List? ?? [];
    if (seasons.isEmpty && show['id'] != null) {
      try {
        final d2 = await fetchJson('$api/tvshows/${show['id']}', timeout: const Duration(seconds: 8));
        seasons = d2?['seasons'] as List? ?? [];
      } catch (_) {}
    }
    for (final sea in seasons) {
      if ((sea['season_number'] as num?)?.toInt() != q.season) continue;
      for (final ep in (sea['episodes'] as List?) ?? []) {
        if ((ep['episode_number'] as num?)?.toInt() != q.episode) continue;
        final u = ep['video_link']?.toString();
        if (u == null || u.isEmpty) continue;
        return [FoundStream(url: u, server: 'SubSL', quality: 'Auto', type: u.contains('.m3u8') ? 'hls' : 'mp4', headers: const {})];
      }
    }
    return const [];
  } catch (_) {
    return const [];
  }
}
