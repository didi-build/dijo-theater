/// The FusionMovies (fusionmovies.js) scraper, ported from the Vyla SDK by upstream VyseTV (1.1.0, batch 2).
library;

// ignore_for_file: curly_braces_in_flow_control_structures, prefer_function_declarations_over_variables (kept as upstream wrote it)

import 'dart:async';

import 'package:source_kit/source_kit.dart';

import '../sdk.dart';
import '../html_text.dart';

Future<List<FoundStream>> fusionMovies(FilmQuery q) async {
  const base = 'https://www4.fusionmovies.to';
  const ua = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/137.0.0.0 Safari/537.36';
  try {
    final meta = await getTmdbMetadata(q.id, q.isTv);
    final titles = meta.title.isNotEmpty ? [meta.title] : <String>[];
    if (titles.isEmpty) return const [];
    final searchQuery = q.hasEpisode && (q.season ?? 1) > 1 ? '${titles[0]} Season ${q.season}' : titles[0];
    final searchUrl = '$base/get_search/${Uri.encodeComponent(searchQuery)}';
    final searchHtml = await fetchText(searchUrl, headers: {'User-Agent': ua, 'Referer': '$base/'}, timeout: const Duration(seconds: 8));
    final cards = <({String href, String name, int? year, bool isSeries})>[];
    for (final m in RegExp(r'<div\b[^>]*\bdata-href\s*=\s*"([^"]*)"[^>]*\bdata-name\s*=\s*"([^"]*)"[^>]*(?:\bdata-year\s*=\s*"([^"]*)")?[^>]*(?:\bclass\s*=\s*"([^"]*)")?[^>]*>', caseSensitive: false).allMatches(searchHtml)) {
      final href = decodeHtml(m[1] ?? '');
      final cardName = decodeHtml(m[2] ?? '');
      if (href.isEmpty || cardName.isEmpty) continue;
      final fullHref = href.startsWith('http') ? href : '$base${href.startsWith('/') ? '' : '/'}$href';
      cards.add((href: fullHref, name: cardName, year: int.tryParse(m[3] ?? ''), isSeries: (m[4] ?? '').contains('series') || href.contains('/tv-series/')));
    }
    if (cards.isEmpty) return const [];
    final norm = (String s) => cleanTitle(s.replaceAll(RegExp(r'\(\d{4}\)'), '').replaceAll(RegExp(r'\s*-\s*Season\s*\d+', caseSensitive: false), '').replaceAll(RegExp(r'\[[^\]]*\]'), ''));
    var bestCard = cards[0];
    var bestScore = -1;
    for (final card in cards) {
      if (card.isSeries != q.isTv) continue;
      final cardNorm = norm(card.name);
      var score = 0;
      for (final t in titles) {
        final tn = cleanTitle(t);
        if (cardNorm == tn) score = 100;
        else if (cardNorm.startsWith(tn) || tn.startsWith(cardNorm)) score = score < 60 ? 60 : score;
      }
      if (score <= 0) continue;
      if (!q.isTv && meta.year != null && card.year != null) {
        final diff = (card.year! - meta.year!).abs();
        if (diff == 0) score += 40; else if (diff == 1) score += 15; else score -= 40;
      }
      if (score > bestScore) { bestScore = score; bestCard = card; }
    }
    if (bestScore <= 0) return const [];
    final detailHtml = await fetchText(bestCard.href, headers: {'User-Agent': ua, 'Referer': '$base/'}, timeout: const Duration(seconds: 8));
    var watchUrl = bestCard.href;
    if (!watchUrl.endsWith('-watch.html')) {
      final watchMatch = RegExp(r'''href\s*=\s*["']([^"']*-watch\.html)["']''', caseSensitive: false).firstMatch(detailHtml);
      if (watchMatch != null) watchUrl = watchMatch[1]!.startsWith('http') ? watchMatch[1]! : '$base${watchMatch[1]!}';
    }
    final clean = watchUrl.split('#')[0].split('?')[0];
    final ajaxUrl = clean.endsWith('-watch.html') ? clean : '${clean.replaceAll(RegExp(r'/+$'), '')}-watch.html';
    final serverMatches = RegExp(r'\bserver_\d+\b', caseSensitive: false).allMatches(detailHtml).map((m) => m[0]!.toLowerCase()).toSet();
    final servers = serverMatches.isNotEmpty ? serverMatches.toList() : ['server_2', 'server_1', 'server_3'];
    final out = <FoundStream>[];
    final seenUrls = <String>{};
    final serverResults = await Future.wait([
      for (final serverName in servers)
        (() async {
          try {
            final data = await fetchJson('$ajaxUrl?server=${Uri.encodeComponent(serverName)}&_=${DateTime.now().millisecondsSinceEpoch}',
                headers: {'User-Agent': ua, 'Accept': 'application/json', 'Referer': ajaxUrl, 'X-Requested-With': 'XMLHttpRequest'}, timeout: const Duration(seconds: 8));
            if (data is! List) return const <FoundStream>[];
            final list = <FoundStream>[];
            for (final item in data) {
              final u = (item?['src'] ?? item?['file'])?.toString();
              if (u == null || !u.startsWith('http') || !seenUrls.add(u)) continue;
              final qNum = int.tryParse('${item['label'] ?? ''}');
              final quality = qNum != null && qNum > 0 ? '${qNum}p' : (item['label']?.toString() ?? 'Auto');
              list.add(FoundStream(url: u, server: 'FusionMovies - ${serverName.replaceAll('_', ' ').toUpperCase()}', quality: quality, type: item['type']?.toString() ?? (u.contains('.m3u8') ? 'hls' : 'mp4'), headers: {'User-Agent': ua, 'Referer': '$base/', 'Origin': base}));
            }
            return list;
          } catch (_) { return const <FoundStream>[]; }
        })(),
    ]);
    for (final list in serverResults) out.addAll(list);
    return out;
  } catch (_) {
    return const [];
  }
}
