/// The AniZone (anizone.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';
import 'dart:convert';

import 'package:source_kit/source_kit.dart';

import '../sdk.dart';

/// anizone.js (anime only)
Future<List<FoundStream>> anizone(FilmQuery q) async {
  const base = 'https://anizone.to';
  const headers = {'User-Agent': sdkUA, 'Referer': '$base/', 'Origin': base};
  const playback = {'Referer': '$base/', 'Origin': base};
  dynamic decodeArg(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    const marker = '\x01U\x01';
    var v = raw.replaceAllMapped(RegExp(r'\\\\u([0-9a-fA-F]{4})'), (m) => '$marker${m[1]}');
    v = v.replaceAllMapped(RegExp(r'\\u([0-9a-fA-F]{4})'), (m) => String.fromCharCode(int.parse(m[1]!, radix: 16)));
    v = v.replaceAllMapped(RegExp('\x01U\x01([0-9a-fA-F]{4})'), (m) => '\\u${m[1]}');
    try {
      return json.decode(v);
    } catch (_) {
      return null;
    }
  }

  String clean(String? t) => (t ?? '')
      .toLowerCase()
      .replaceAll(RegExp(r'\s*[-–—:]\s*\d+(?:st|nd|rd|th)?\s*(?:&|\+)?\s*\d*(?:st|nd|rd|th)?\s*(?:stage|cour|part|season).*$', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s*[-–—:]\s*part\s+[ivx\d]+.*$', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s*[-–—:]\s*season\s+\d+.*$', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s*\(\d{4}\)$'), '')
      .replaceAll(RegExp(r'[^a-z0-9]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  final tv = q.hasEpisode;
  final meta = await getTmdbMetadata(q.id, tv);
  if (!meta.isAnime) return const [];
  final target = tv ? (q.episode ?? 1) : 1;
  final titles = meta.titles.isNotEmpty ? meta.titles : [meta.title.isNotEmpty ? meta.title : q.id];
  try {
    final found = <dynamic>[];
    final slugs = <String>{};
    for (final title in titles.take(4)) {
      final html = await fetchText('$base/anime?search=${Uri.encodeComponent(title)}', headers: headers, timeout: const Duration(seconds: 8));
      final items = decodeArg(RegExp(r"items\s*:\s*JSON\.parse\('((?:[^'\\]|\\.)*)'\)", caseSensitive: false).firstMatch(html)?[1]);
      if (items is List) {
        for (final item in items) {
          final slug = dig(item, ['slug']);
          if (slug != null && slugs.add('$slug')) found.add(item);
        }
      }
      if (found.length >= 3) break;
    }
    if (found.isEmpty) return const [];
    final targets = titles.map(clean).where((t) => t.isNotEmpty).toList();
    dynamic matched;
    for (final item in found) {
      final list = item['title_list'];
      final itemTitles = [item['main_title'], if (list is Map) ...list.values].map((t) => clean(t == null ? null : '$t')).where((t) => t.isNotEmpty).toList();
      if (targets.any((ct) => itemTitles.contains(ct))) {
        matched = item;
        break;
      }
    }
    matched ??= found.first;
    final watchHtml = await fetchText('$base/anime/${matched['slug']}/$target', headers: headers, timeout: const Duration(seconds: 8));
    final player = decodeArg(RegExp(r"vidstackPlayer\s*\(\s*JSON\.parse\('((?:[^'\\]|\\.)*)'\)\s*\)", caseSensitive: false).firstMatch(watchHtml)?[1]);
    final src = dig(player, ['src']);
    final master = src == null ? null : '$src'.replaceAll(RegExp(r'\\+/'), '/');
    if (master == null || !master.startsWith('http')) return const [];
    final out = <FoundStream>[];
    final seen = <String>{};
    if (master.contains('.m3u8')) {
      for (final v in await hlsVariants(master, playback, const Duration(seconds: 4)) ?? const <({String url, String quality})>[]) {
        if (seen.add(v.url)) out.add(FoundStream(url: v.url, server: 'AniZone (${v.quality})', quality: v.quality, type: 'hls', headers: playback));
      }
    }
    if (seen.add(master)) out.add(FoundStream(url: master, server: 'AniZone', type: master.contains('.m3u8') ? 'hls' : 'mp4', headers: playback));
    out.sort((a, b) => qualityNumber(b.quality) - qualityNumber(a.quality));
    return out;
  } catch (_) {
    return const [];
  }
}
