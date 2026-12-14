/// The Cinezo (cinezo.js) scraper, ported from the Vyla SDK by upstream VyseTV (1.1.0, batch 2).
library;

// ignore_for_file: curly_braces_in_flow_control_structures (kept as upstream wrote it)

import 'dart:async';

import 'package:source_kit/source_kit.dart';

Future<List<FoundStream>> cinezo(FilmQuery q) async {
  const playerHeaders = {'Referer': 'https://player.cinezo.live/', 'Origin': 'https://player.cinezo.live'};
  final out = <FoundStream>[];
  final seen = <String>{};

  // PunkFlix backend
  try {
    final pfUrl = q.hasEpisode
        ? 'https://punkflix.net/tv/${q.id}/${q.season}/${q.episode}.json'
        : 'https://punkflix.net/movie/${q.id}.json';
    final pfData = await fetchJson(pfUrl, headers: playerHeaders, timeout: const Duration(seconds: 8));
    final src = dig(pfData, ['source']) as String?;
    if (src != null && src.isNotEmpty && seen.add(src)) {
      out.add(FoundStream(url: src, server: 'Cinezo - PunkFlix', quality: 'Auto', type: src.contains('.m3u8') ? 'hls' : 'mp4', headers: playerHeaders));
    }
  } catch (_) {}

  // FlikHub backend: 6 servers
  const flikServers = ['sadie', 'berlin', 'jennifer', 'anne', 'zendaya', 'scarlet'];
  final flikResults = await Future.wait([
    for (final srv in flikServers)
      (() async {
        try {
          final url = q.hasEpisode
              ? 'https://proxy1.flikhub.net/tv?id=${q.id}&season=${q.season}&episode=${q.episode}&s=${q.season}&e=${q.episode}&mode=json&sources=$srv&hevc=1'
              : 'https://proxy1.flikhub.net/movie?id=${q.id}&mode=json&sources=$srv&hevc=1';
          final data = await fetchJson(url, headers: playerHeaders, timeout: const Duration(seconds: 8));
          if (data == null) return const <FoundStream>[];
          final sources = data['source'] is List ? data['source'] as List : (data['source'] is Map ? [data['source']] : [data]);
          final list = <FoundStream>[];
          for (final src in sources) {
            final u = src is Map ? (src['url'] ?? src['file'] ?? src['src'])?.toString() : src?.toString();
            if (u == null || !u.startsWith('http') || !seen.add(u)) continue;
            final qRaw = src is Map ? (src['quality'] ?? src['label'])?.toString() : null;
            var quality = qRaw ?? 'Auto';
            if (RegExp(r'^\d+$').hasMatch(quality)) quality = '${quality}p';
            list.add(FoundStream(url: u, server: 'Cinezo - ${srv[0].toUpperCase()}${srv.substring(1)}', quality: quality, type: u.contains('.m3u8') ? 'hls' : (u.contains('.mpd') ? 'dash' : 'mp4'), headers: playerHeaders));
          }
          return list;
        } catch (_) { return const <FoundStream>[]; }
      })(),
  ]);
  for (final list in flikResults) out.addAll(list);
  return out;
}
