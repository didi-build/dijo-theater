/// The MeowTV (meowtv.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';
import 'dart:convert';

import 'package:source_kit/source_kit.dart';

/// meowtv.js (a stream ticket, then each server's answer decrypted by enc-dec.app)
Future<List<FoundStream>> meowtv(FilmQuery q) async {
  const base = 'https://api.meowtv.ru';
  const decApi = 'https://enc-dec.app/api';
  const ua = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/137.0.0.0 Safari/537.36';
  const headers = {'User-Agent': ua, 'Origin': 'https://meowtv.ru', 'Referer': 'https://meowtv.ru/', 'Accept': 'application/json, text/plain, */*', 'Accept-Language': 'en-US,en;q=0.9'};
  const servers = [('acme', 'Acme', false), ('dcloud', 'Dcloud', false), ('tik', 'TCloud', false), ('ipcloud', 'IPcloud', false), ('turkce', 'Türkçe', true), ('hindi', 'Hindi', false), ('english', 'English', false)];
  final tv = q.hasEpisode;
  final ticketRes = await fetchRaw('$base/streams/ticket', method: 'POST', headers: headers).then<dynamic>((r) => r.statusCode < 300 ? json.decode(r.body) : null, onError: (Object _) => null);
  final ticket = dig(ticketRes, ['ticket']);
  if (!truthy(ticket)) return const [];
  final rh = {...headers, 'X-Stream-Ticket': '$ticket'};

  List<({String url, String quality, String type})> extract(dynamic r) {
    final out = <({String url, String quality, String type})>[];
    String t(dynamic given, String u) => (firstTruthy([given]) as String?) ?? (u.contains('.m3u8') ? 'hls' : 'mp4');
    if (r is String && RegExp(r'^https?://').hasMatch(r)) {
      out.add((url: r, quality: 'Auto', type: t(null, r)));
    } else if (dig(r, ['url']) is String) {
      out.add((url: r['url'] as String, quality: '${firstTruthy([r['quality']]) ?? 'Auto'}', type: t(r['type'], r['url'] as String)));
    } else if (dig(r, ['sources']) is List) {
      for (final s in r['sources'] as List) {
        final u = dig(s, ['url']);
        if (u is String && u.isNotEmpty) out.add((url: u, quality: '${firstTruthy([s['quality']]) ?? 'Auto'}', type: t(s['type'], u)));
      }
    } else if (truthy(dig(r, ['stream']))) {
      final st = r['stream'];
      final u = st is String ? st : dig(st, ['url']);
      if (u is String && u.isNotEmpty) out.add((url: u, quality: '${firstTruthy([dig(st, ['quality'])]) ?? 'Auto'}', type: t(null, u)));
    }
    return out;
  }

  final responses = await Future.wait([
    for (final (id, label, movieOnly) in servers)
      if (!tv || !movieOnly)
        () async {
          try {
            final url = tv ? '$base/streams/tv/${q.id}/${q.season}/${q.episode}?s=$id' : '$base/streams/movie/${q.id}?s=$id';
            final res = await fetchRaw(url, headers: rh);
            if (res.statusCode >= 300) return null;
            final data = json.decode(res.body);
            final dec = await fetchRaw('$decApi/dec-meowtv', method: 'POST', headers: const {'Content-Type': 'application/json', 'User-Agent': ua}, body: json.encode({'data': data}));
            if (dec.statusCode >= 300) return null;
            final dj = json.decode(dec.body);
            return dig(dj, ['status']) == 200 ? (label, dj['result']) : null;
          } catch (_) {
            return null;
          }
        }(),
  ]);
  final out = <FoundStream>[];
  final seen = <String>{};
  for (final r in responses) {
    if (r == null || !truthy(r.$2)) continue;
    for (final item in extract(r.$2)) {
      if (!seen.add(item.url)) continue;
      out.add(FoundStream(
        url: item.url,
        server: 'MeowTV - ${r.$1}',
        quality: item.quality,
        type: item.type,
        headers: const {'Referer': 'https://meowtv.ru/', 'Origin': 'https://meowtv.ru', 'User-Agent': ua},
      ));
    }
  }
  return out;
}
