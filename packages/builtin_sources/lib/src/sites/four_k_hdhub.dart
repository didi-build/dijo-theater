/// The 4KHDHub (4khdhub.js) scraper, ported from the Vyla SDK by upstream VyseTV (1.1.0, batch 2).
library;

import 'dart:async';
import 'dart:convert';

import 'package:source_kit/source_kit.dart';

import '../html_text.dart';

String _rot13(String str) => str.replaceAllMapped(RegExp(r'[a-zA-Z]'), (m) {
  final c = m[0]!.codeUnitAt(0);
  return String.fromCharCode((c <= 90 ? 90 : 122) >= (c + 13) ? c + 13 : c + 13 - 26);
});

List<String> _extractByClass(String html, String className) {
  final results = <String>[];
  final openRe = RegExp('<([a-zA-Z0-9]+)\\b[^>]*\\bclass\\s*=\\s*(?:"[^"]*\\b$className\\b[^"]*"|\'[^\']*\\b$className\\b[^\']*\')[^>]*>', caseSensitive: false);
  for (final m in openRe.allMatches(html)) {
    final tag = m[1]!;
    final tagRe = RegExp('<(/?)(${RegExp.escape(tag)})\\b[^>]*>', caseSensitive: false);
    var depth = 0, endIdx = -1;
    for (final tm in tagRe.allMatches(html, m.start)) {
      if (tm[1] == '/') { depth--; if (depth == 0) { endIdx = tm.start + tm[0]!.length; break; } } else { depth++; }
    }
    if (endIdx != -1) results.add(html.substring(m.start, endIdx));
  }
  return results;
}

Future<List<FoundStream>> fourKHDHub(FilmQuery q) async {
  const baseUrl = 'https://4khdhub.click';
  const ua = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/91.0.4472.124 Safari/537.36';
  try {
    final meta = await getTmdbMetadata(q.id, q.isTv);
    if (meta.title.isEmpty) return const [];
    final searchHtml = await fetchText('$baseUrl/?s=${Uri.encodeComponent('${meta.title} ${meta.year ?? ''}'.trim())}', headers: {'User-Agent': ua}, timeout: const Duration(seconds: 10));
    String? pageUrl;
    final targetType = q.isTv ? 'Series' : 'Movies';
    for (final cardHtml in _extractByClass(searchHtml, 'movie-card')) {
      if (!_extractByClass(cardHtml, 'movie-card-format').any((f) => stripTags(f).contains(targetType))) continue;
      final metaText = _extractByClass(cardHtml, 'movie-card-meta').map(stripTags).join(' ');
      final cardYear = int.tryParse(metaText);
      if (meta.year != null && (cardYear == null || (cardYear - meta.year!).abs() > 1)) continue;
      final titleText = stripTags(_extractByClass(cardHtml, 'movie-card-title').firstOrNull ?? '').replaceAll(RegExp(r'\[.*?\]'), '').trim();
      if (titleText.toLowerCase() != meta.title.toLowerCase() && !titleText.toLowerCase().contains(meta.title.toLowerCase())) continue;
      final hrefM = RegExp(r'''\bhref\s*=\s*(?:"([^"]*)"|'([^']*)')''', caseSensitive: false).firstMatch(cardHtml);
      var href = hrefM?[1] ?? hrefM?[2] ?? '';
      if (href.isEmpty) continue;
      if (!href.startsWith('http')) href = '$baseUrl${href.startsWith('/') ? '' : '/'}$href';
      pageUrl = href;
      break;
    }
    if (pageUrl == null) return const [];
    final html = await fetchText(pageUrl, headers: {'User-Agent': ua}, timeout: const Duration(seconds: 10));
    final itemsToProcess = <String>[];
    if (q.hasEpisode) {
      final seasonStr = 'S${q.season.toString().padLeft(2, '0')}';
      final episodeStr = 'Episode-${q.episode.toString().padLeft(2, '0')}';
      for (final epItem in _extractByClass(html, 'episode-item')) {
        if (!_extractByClass(epItem, 'episode-title').any((t) => stripTags(t).contains(seasonStr))) continue;
        for (final dlItem in _extractByClass(epItem, 'episode-download-item')) {
          if (stripTags(dlItem).contains(episodeStr)) itemsToProcess.add(dlItem);
        }
      }
    } else {
      itemsToProcess.addAll(_extractByClass(html, 'download-item'));
    }
    if (itemsToProcess.isEmpty) return const [];
    final out = <FoundStream>[];
    final seenF = <String>{};
    for (final itemHtml in itemsToProcess) {
      final anchors = extractAnchors(itemHtml);
      final hubLink = anchors.where((a) => a.text.contains('HubCloud') || a.href.contains('hubcloud')).firstOrNull;
      var hubUrl = hubLink?.href;
      if (hubUrl == null) continue;
      try {
        final redirectHtml = await fetchText(hubUrl, headers: {'User-Agent': ua}, timeout: const Duration(seconds: 8));
        final dataMatch = RegExp(r"'o','(.*?)'").firstMatch(redirectHtml);
        if (dataMatch != null) {
          try {
            final step1 = utf8.decode(base64.decode(dataMatch[1]!));
            final step2 = utf8.decode(base64.decode(step1));
            final step3 = _rot13(step2);
            final step4 = utf8.decode(base64.decode(step3));
            final redirectData = json.decode(step4);
            if (redirectData is Map && redirectData['o'] is String) {
              hubUrl = utf8.decode(base64.decode(redirectData['o'] as String));
            }
          } catch (_) {}
        }
      } catch (_) {}
      if (hubUrl == null) continue;
      try {
        final hcHtml = await fetchText(hubUrl, headers: {'User-Agent': ua, 'Referer': hubUrl}, timeout: const Duration(seconds: 8));
        final urlMatch = RegExp(r"var url ?= ?'(.*?)'").firstMatch(hcHtml);
        if (urlMatch == null) continue;
        final linksHtml = await fetchText(urlMatch[1]!, headers: {'User-Agent': ua, 'Referer': hubUrl}, timeout: const Duration(seconds: 8));
        final heightMatch = RegExp(r'\d{3,}p').firstMatch(itemHtml);
        final height = heightMatch != null ? int.tryParse(heightMatch[0]!.replaceAll('p', '')) ?? 0 : 0;
        for (final a in extractAnchors(linksHtml)) {
          if (!a.href.startsWith('http')) continue;
          if (a.text.contains('10Gbps') || a.text.contains('Download File') || a.href.contains('r2.dev') || a.text.contains('ZipDisk') || a.href.contains('workers.dev')) {
            if (seenF.add(a.href)) {
              out.add(FoundStream(url: a.href, server: '4KHDHub${height > 0 ? ' ${height}p' : ''}', quality: height > 0 ? '${height}p' : 'Auto', type: 'mp4', headers: {'User-Agent': ua}));
            }
          }
        }
      } catch (_) {}
    }
    return out;
  } catch (_) {
    return const [];
  }
}
