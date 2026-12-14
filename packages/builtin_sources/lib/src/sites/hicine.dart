/// The Hicine (hicine.js) scraper, ported from the Vyla SDK by upstream VyseTV (1.1.0, batch 2).
library;

// ignore_for_file: curly_braces_in_flow_control_structures (kept as upstream wrote it)

import 'dart:async';

import 'package:source_kit/source_kit.dart';

import '../sdk.dart';

const _hicineApi = 'https://api.hicine.sbs';
const _hicineFallbackWorker = 'https://quiet-lab-41f9.yolku.workers.dev';

Future<List<FoundStream>> hicine(FilmQuery q) async {
  const playbackHeaders = {'User-Agent': sdkUA};
  try {
    final meta = await getTmdbMetadata(q.id, q.isTv);
    final searchTitle = meta.title;
    if (searchTitle.isEmpty) return const [];
    List<dynamic> items = [];
    for (final query in [searchTitle, cleanTitle(searchTitle)]) {
      try {
        final data = await fetchJson('$_hicineApi/api/search/${Uri.encodeComponent(query)}', headers: {'User-Agent': sdkUA, 'Accept': 'application/json'}, timeout: const Duration(seconds: 4));
        final arr = data is Map && data['data'] is List ? data['data'] as List : (data is List ? data : []);
        items.addAll(arr);
      } catch (_) {}
      if (items.length >= 3) break;
    }
    final seen = <String>{};
    items = items.where((it) => it is Map && it['record_id'] != null && seen.add('${it['record_id']}')).toList();
    if (items.isEmpty) return const [];
    final normTarget = cleanTitle(searchTitle);
    final ranked = <Map<String, dynamic>>[];
    for (final rec in items) {
      if (rec is! Map<String, dynamic>) continue;
      final recType = '${rec['contentType'] ?? ''}'.toLowerCase();
      final recCats = '${rec['categories'] ?? ''}'.toLowerCase();
      final recIsTv = recType == 'series' || recCats.contains('series');
      if (q.isTv != recIsTv) continue;
      final rawTitle = '${rec['title'] ?? rec['name'] ?? ''}';
      final cleanRec = cleanTitle(rawTitle.replaceAll(RegExp(r'\((19|20)\d{2}\).*'), ''));
      var score = 0;
      if (cleanRec == normTarget) score = 100;
      else if (cleanRec.startsWith(normTarget) || normTarget.startsWith(cleanRec)) score = 65;
      else if (cleanRec.contains(normTarget) || normTarget.contains(cleanRec)) score = 45;
      else continue;
      final titleYear = RegExp(r'\b(19\d{2}|20\d{2})\b').firstMatch(rawTitle);
      if (titleYear != null && meta.year != null) {
        final y = int.parse(titleYear[1]!);
        if ((y - meta.year!).abs() <= 1) score += 50; else score -= 100;
      }
      if (score > 0) ranked.add({'score': score, 'rec': rec});
    }
    ranked.sort((a, b) => (b['score'] as int).compareTo(a['score'] as int));
    final seasonNum = q.season ?? 1;
    final epNum = q.episode ?? 1;
    List<Map<String, dynamic>> targets = [];
    for (final entry in ranked) {
      var record = entry['rec'] as Map<String, dynamic>;
      final needFetch = q.isTv ? record['season_$seasonNum'] == null : record['links'] == null;
      if (needFetch) {
        final cats = '${record['categories'] ?? ''}'.toLowerCase();
        final collection = cats.contains('bollywood') ? (q.isTv ? 'bollywood_series' : 'bollywood_movies') : (q.isTv ? 'hollywood_series' : 'hollywood_movies');
        try {
          final detail = await fetchJson('$_hicineApi/api/$collection/${record['record_id']}', headers: {'User-Agent': sdkUA, 'Accept': 'application/json'}, timeout: const Duration(seconds: 4));
          if (detail is Map<String, dynamic> && detail['error'] == null) record = {...record, ...detail};
        } catch (_) {}
      }
      if (q.isTv) {
        final seasonText = record['season_$seasonNum']?.toString();
        if (seasonText == null) continue;
        for (final line in seasonText.split('\n')) {
          final epMatch = RegExp(r'episode\s*(\d+)\s*[:.\-]?\s*(.*)', caseSensitive: false).firstMatch(line);
          if (epMatch == null || int.parse(epMatch[1]!) != epNum) continue;
          for (final m in RegExp(r'https?://[^\s,]+').allMatches(epMatch[2]!)) {
            targets.add({'workerUrl': m[0]!, 'quality': RegExp(r'\b(2160p|1080p|720p|480p)\b', caseSensitive: false).firstMatch(line)?[1] ?? '1080p'});
          }
        }
      } else {
        for (final line in (record['links']?.toString() ?? '').split('\n')) {
          final urlMatch = RegExp(r'https?://[^\s,]+').firstMatch(line);
          if (urlMatch == null) continue;
          targets.add({'workerUrl': urlMatch[0]!, 'quality': RegExp(r'\b(2160p|1080p|720p|480p)\b', caseSensitive: false).firstMatch(line)?[1] ?? '1080p'});
        }
      }
      if (targets.isNotEmpty) break;
    }
    if (targets.isEmpty) return const [];
    final qRank = {'2160p': 4, '1440p': 3, '1080p': 2, '720p': 1, '480p': 0};
    targets.sort((a, b) => (qRank[b['quality']] ?? 0).compareTo(qRank[a['quality']] ?? 0));
    final topTargets = targets.take(3).toList();
    final out = <FoundStream>[];
    final seenUrls = <String>{};
    for (final target in topTargets) {
      final workerUrl = target['workerUrl'] as String;
      final quality = target['quality'] as String;
      final qi = workerUrl.indexOf('?');
      if (qi < 0) continue;
      var workerBase = workerUrl.substring(0, qi).replaceAll(RegExp(r'/+$'), '');
      final vcloud = Uri.parse(workerUrl).queryParameters['vcloud'];
      if (vcloud == null) continue;
      try {
        final hostname = Uri.parse(workerBase).host.toLowerCase();
        if (hostname.endsWith('.rukoy.workers.dev')) workerBase = _hicineFallbackWorker;
      } catch (_) {}
      Map<String, dynamic>? data;
      try {
        data = await fetchJson('$workerBase/api/links?vcloud=${Uri.encodeComponent(vcloud)}', headers: {'User-Agent': sdkUA, 'Accept': 'application/json'}, timeout: const Duration(seconds: 15));
      } catch (_) {}
      if (data?['tokens'] == null && workerBase != _hicineFallbackWorker) {
        try { data = await fetchJson('$_hicineFallbackWorker/api/links?vcloud=${Uri.encodeComponent(vcloud)}', headers: {'User-Agent': sdkUA}, timeout: const Duration(seconds: 15)); } catch (_) {}
      }
      final tokens = data?['tokens'] as Map?;
      if (tokens == null || tokens.isEmpty) {
        if (seenUrls.add(workerUrl)) out.add(FoundStream(url: workerUrl, server: 'Hicine - Worker', quality: quality, type: 'mp4', headers: playbackHeaders));
        continue;
      }
      for (final k in ['fsl2', 'fsl', 'server1']) {
        final tk = tokens[k];
        if (tk is! Map || tk['ts'] == null || tk['sig'] == null) continue;
        final goUrl = '$workerBase/go?type=${Uri.encodeComponent(k)}&vcloud=${Uri.encodeComponent(vcloud)}&ts=${Uri.encodeComponent('${tk['ts']}')}&sig=${Uri.encodeComponent('${tk['sig']}')}';
        if (seenUrls.add(goUrl)) out.add(FoundStream(url: goUrl, server: 'Hicine - vCloud', quality: quality, type: 'mp4', headers: playbackHeaders));
      }
    }
    return out;
  } catch (_) {
    return const [];
  }
}
