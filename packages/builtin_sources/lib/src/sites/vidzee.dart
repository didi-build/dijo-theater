/// The VidZee (vidzee.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';

import 'package:source_kit/source_kit.dart';

/// vidzee.js, without its encrypted fallback: that answer is decrypted by a WebAssembly module
/// the JS ships, and Dart has no WebAssembly runtime. The direct answer is ported as is.
Future<List<FoundStream>> vidzee(FilmQuery q) async {
  const base = 'https://core.vidzee.wtf';
  const player = 'https://player.vidzee.wtf';
  const services = ['dcloud', 'ipcloud', 'tik', 'v6:Hindi', '3AHindi'];
  const headers = {'User-Agent': sdkUA, 'Accept': 'application/json, text/plain, */*', 'Referer': '$player/', 'Origin': player};
  final movie = !q.hasEpisode;
  final results = await Future.wait(services.map((service) async {
    final url = movie ? '$base/streams/movie/${q.id}?s=$service' : '$base/streams/tv/${q.id}/${q.season}/${q.episode}?s=$service';
    final res = await fetchJson(url, headers: headers, timeout: const Duration(seconds: 6)).catchError((Object _) => null);
    final u = dig(res, ['url']);
    if (u is! String || u.isEmpty) return null;
    final h = res['headers'];
    return FoundStream(
      url: u,
      server: 'VidZee ($service)',
      quality: '${firstTruthy([res['language']]) ?? 'Auto'}',
      type: u.contains('.m3u8') ? 'hls' : 'mp4',
      headers: {'User-Agent': sdkUA, 'Referer': '$player/', 'Origin': player, if (h is Map) for (final e in h.entries) '${e.key}': '${e.value}'},
      audio: audioOf(res['language']) ?? (service.contains('Hindi') ? 'Hindi' : null),
    );
  }));
  return results.nonNulls.toList();
}
