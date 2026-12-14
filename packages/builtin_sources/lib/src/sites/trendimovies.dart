/// The TrendiMovies (trendimovies.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';
import 'dart:convert';

import 'package:source_kit/source_kit.dart';

import '../sdk.dart';

/// trendimovies.js (download links from the page's Astro island props)
Future<List<FoundStream>> trendimovies(FilmQuery q) async {
  const base = 'https://trendimovies.com';
  const headers = {'User-Agent': sdkUA, 'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8', 'Accept-Language': 'en-US,en;q=0.9', 'Referer': '$base/'};
  const playback = {'User-Agent': sdkUA, 'Referer': '$base/'};
  const timeout = Duration(seconds: 25);

  dynamic unwrap(dynamic v) {
    if (v is List) {
      if (v.length == 2 && (v[0] == 0 || v[0] == 1)) return unwrap(v[1]);
      return v.map(unwrap).toList();
    }
    if (v is Map) return {for (final e in v.entries) e.key: unwrap(e.value)};
    return v;
  }

  String fileType(String url, dynamic item) {
    final ext = firstTruthy([dig(item, ['format']), dig(item, ['extension']), dig(item, ['ext']), dig(item, ['type'])]);
    if (ext != null) return '$ext'.toLowerCase().replaceFirst(RegExp(r'^\.'), '');
    final l = url.toLowerCase();
    if (l.contains('.m3u8')) return 'hls';
    if (l.contains('.mpd')) return 'dash';
    if (l.contains('.mp4')) return 'mp4';
    if (l.contains('.avi')) return 'avi';
    return 'mkv';
  }

  List<FoundStream> links(dynamic raw) {
    if (raw is! List) return const [];
    final seen = <String>{};
    final out = <FoundStream>[];
    for (final item in raw) {
      final url = dig(item, ['url']) ?? dig(item, ['file_url']) ?? dig(item, ['link']);
      if (url is! String || !url.startsWith('http') || !seen.add(url)) continue;
      var quality = '${item['quality'] ?? item['resolution'] ?? 'Auto'}';
      if (RegExp(r'^\d+$').hasMatch(quality.trim())) quality = '${quality}p';
      final size = item['file_size'] ?? item['size'];
      final lang = item['language'];
      var label = 'TrendiMovies - $quality';
      if (truthy(lang)) label += ' ($lang)';
      if (truthy(size)) label += ' [$size]';
      out.add(FoundStream(url: url, server: label, quality: quality, type: fileType(url, item), headers: playback, audio: audioOf(lang)));
    }
    return out;
  }

  List<dynamic> islands(String html) {
    final out = <dynamic>[];
    for (final m in RegExp(r'<astro-island[^>]*props="([^"]+)"').allMatches(html)) {
      try {
        final decoded = m[1]!.replaceAll('&quot;', '"').replaceAll('&amp;', '&').replaceAll('&#39;', "'").replaceAll('&lt;', '<').replaceAll('&gt;', '>');
        final u = unwrap(json.decode(decoded));
        if (u != null) out.add(u);
      } catch (_) {}
    }
    return out;
  }

  List<FoundStream> all = const [];
  if (!q.hasEpisode) {
    try {
      final html = await fetchText('$base/movie/${q.id}', headers: headers, timeout: timeout);
      for (final island in islands(html)) {
        final raw = dig(island, ['links']) ?? dig(island, ['movie', 'downloads']) ?? dig(island, ['downloads']) ?? dig(island, ['movie', 'links']);
        final s = links(raw);
        if (s.isNotEmpty) {
          all = s;
          break;
        }
      }
    } catch (_) {}
  } else {
    String? html;
    try {
      html = await fetchText('$base/tv/${q.id}', headers: headers, timeout: timeout);
    } catch (_) {}
    if (html == null) {
      try {
        html = await fetchText('$base/show/${q.id}', headers: headers, timeout: timeout);
      } catch (_) {}
    }
    if (html != null) {
      dynamic bySeason, byEpisode;
      for (final island in islands(html)) {
        bySeason = dig(island, ['episodesBySeason']) ?? dig(island, ['show', 'episodes']) ?? dig(island, ['episodes']) ?? bySeason;
        byEpisode = dig(island, ['downloadsByEpisode']) ?? dig(island, ['downloads']) ?? byEpisode;
        if (bySeason != null && byEpisode != null) break;
      }
      final eps = dig(bySeason, ['${q.season}']);
      if (eps is List && byEpisode != null) {
        final ep = eps.firstWhere((x) => '${dig(x, ['episode_number'])}' == '${q.episode}', orElse: () => null);
        if (ep != null && ep['id'] != null) all = links(dig(byEpisode, ['${ep['id']}']));
      }
    }
  }
  return [...all]..sort((a, b) => qualityWeight(b.quality) - qualityWeight(a.quality));
}
