/// The Willow (willow.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';
import 'dart:convert';

import 'package:source_kit/source_kit.dart';

/// willow.js
Future<List<FoundStream>> willow(FilmQuery q) async {
  const base = 'https://willowmovies.com';
  const ua = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/137.0.0.0 Safari/537.36';
  const headers = {'User-Agent': ua, 'Referer': '$base/', 'Origin': base, 'Accept': 'application/json, text/plain, */*', 'Accept-Language': 'en-US,en;q=0.9'};
  const playback = {'User-Agent': ua, 'Referer': '$base/', 'Origin': base};
  String kind(dynamic t, String u) =>
      (firstTruthy([t]) as String?) ?? (u.contains('.m3u8') ? 'hls' : (u.contains('.mpd') ? 'dash' : (u.contains('.mkv') ? 'mkv' : 'mp4')));
  List<FoundStream> extract(dynamic data, [String? fallback]) {
    final list = <FoundStream>[];
    if (data is! Map) return list;
    final name = '${firstTruthy([dig(data, ['source', 'name']), dig(data, ['source', 'id']), fallback]) ?? 'Default'}';
    if (data['qualities'] is List) {
      for (final item in data['qualities'] as List) {
        final u = dig(item, ['url']);
        if (u is! String || u.isEmpty) continue;
        var quality = truthy(item['quality']) ? '${item['quality']}'.trim() : 'Auto';
        if (quality == '0p') {
          quality = 'Auto';
        } else if (RegExp(r'^\d+$').hasMatch(quality)) {
          quality = '${quality}p';
        }
        list.add(FoundStream(url: u, server: 'Willow - $name', quality: quality, type: kind(item['type'], u), headers: playback));
      }
    }
    final src = data['src'];
    if (src is String && src.isNotEmpty) list.add(FoundStream(url: src, server: 'Willow - $name', type: kind(data['type'], src), headers: playback));
    return list;
  }

  final query = q.hasEpisode ? 'id=${q.id}&type=tv&s=${q.season}&e=${q.episode}' : 'id=${q.id}&type=movie';
  try {
    final res = await fetchRaw('$base/api/stream?$query', headers: headers, timeout: const Duration(seconds: 10));
    if (res.statusCode >= 300) return const [];
    final initial = (() {
      try {
        return json.decode(res.body);
      } catch (_) {
        return null;
      }
    })();
    if (initial == null) return const [];
    final out = <FoundStream>[];
    final seen = <String>{};
    for (final s in extract(initial)) {
      if (seen.add(s.url)) out.add(s);
    }
    final current = dig(initial, ['source', 'id']);
    final extra = (dig(initial, ['sources']) is List ? initial['sources'] as List : const []).where((s) => truthy(dig(s, ['id'])) && s['id'] != current).toList();
    if (extra.isNotEmpty) {
      final results = await Future.wait(extra.map((src) async {
        try {
          final r = await fetchRaw('$base/api/stream?$query&source=${Uri.encodeComponent('${src['id']}')}', headers: headers, timeout: const Duration(seconds: 8));
          if (r.statusCode >= 300) return const <FoundStream>[];
          return extract(json.decode(r.body), '${firstTruthy([src['name'], src['id']])}');
        } catch (_) {
          return const <FoundStream>[];
        }
      }));
      for (final list in results) {
        for (final s in list) {
          if (seen.add(s.url)) out.add(s);
        }
      }
    }
    return out;
  } catch (_) {
    return const [];
  }
}
