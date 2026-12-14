/// The Vegamovies (vegamovies.js) scraper, ported from the Vyla SDK by upstream VyseTV (1.1.0, batch 2).
library;

import 'dart:async';

import 'package:source_kit/source_kit.dart';

Future<List<FoundStream>> vegamovies(FilmQuery q) async {
  const seeds = ['https://vegamovies.latino', 'https://new1.vegamovies.lease', 'https://new2.vegamovies.futbol', 'https://vegamovies.im'];
  const ua = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/137.0.0.0 Safari/537.36';
  try {
    final meta = await getTmdbMetadata(q.id, q.isTv);
    if (meta.title.isEmpty) return const [];
    var siteBase = seeds[0];
    for (final seed in seeds) {
      try {
        final data = await fetchJson('$seed/ts-search.php?q=avengers&page=1', headers: {'User-Agent': ua, 'Referer': '$seed/', 'Accept': 'application/json'}, timeout: const Duration(seconds: 4));
        if (data?['hits'] != null || data?['found'] != null) { siteBase = seed; break; }
      } catch (_) {}
    }
    final searchData = await fetchJson('$siteBase/ts-search.php?q=${Uri.encodeComponent(meta.title)}&page=1', headers: {'User-Agent': ua, 'Referer': '$siteBase/', 'Accept': 'application/json'}, timeout: const Duration(seconds: 5));
    final hits = searchData?['hits'] as List?;
    if (hits == null || hits.isEmpty) return const [];
    String? postUrl;
    for (final h in hits) {
      final doc = h?['document'] as Map?;
      if (doc == null) continue;
      final postTitle = '${doc['post_title'] ?? ''}'.trim();
      final permalink = '${doc['permalink'] ?? ''}'.trim();
      if (postTitle.isEmpty || permalink.isEmpty) continue;
      final tokens = meta.title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\s]'), ' ').split(RegExp(r'\s+')).where((t) => t.isNotEmpty);
      final target = postTitle.toLowerCase();
      final ratio = tokens.where((t) => target.contains(t)).length / (tokens.length.clamp(1, 999));
      if (ratio < 0.5) continue;
      postUrl = permalink.startsWith('http') ? permalink : '$siteBase/${permalink.replaceAll(RegExp(r'^/+'), '')}';
      break;
    }
    if (postUrl == null) return const [];
    final postHtml = await fetchText(postUrl, headers: {'User-Agent': ua, 'Referer': '$siteBase/'}, timeout: const Duration(seconds: 5));
    final fastdlRe = RegExp(r'https?://fastdl\.[a-z]{2,10}/embed(?:\.php)?\?download=[A-Za-z0-9_\-]+', caseSensitive: false);
    final r2Re = RegExp(r'https?://[^"' r"'" r'\s<>]*r2\.cloudflarestorage\.com/[^"' r"'" r'\s<>]+', caseSensitive: false);
    final gdRe = RegExp(r'https?://video-downloads\.googleusercontent\.com/[^"' r"'" r'\s<>]+', caseSensitive: false);
    final out = <FoundStream>[];
    final seenV = <String>{};
    for (final target in fastdlRe.allMatches(postHtml).map((m) => m[0]!).take(4)) {
      try {
        final fHtml = await fetchText(target, headers: {'User-Agent': ua, 'Referer': postUrl}, timeout: const Duration(seconds: 5));
        for (final m in gdRe.allMatches(fHtml)) {
          final u = m[0]!;
          if (seenV.add(u)) out.add(FoundStream(url: u, server: 'Vegamovies - Google Drive', quality: '1080p', type: 'mp4', headers: {'User-Agent': ua}));
        }
      } catch (_) {}
    }
    for (final m in r2Re.allMatches(postHtml)) {
      final u = m[0]!;
      if (seenV.add(u)) out.add(FoundStream(url: u, server: 'Vegamovies - Cloudflare R2', quality: '1080p', type: 'mp4', headers: {'User-Agent': ua}));
    }
    return out;
  } catch (_) {
    return const [];
  }
}
