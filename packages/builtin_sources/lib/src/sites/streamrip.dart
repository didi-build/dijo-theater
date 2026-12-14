/// The StreamRip scraper, ported from the providers engine (see providers_engine.dart).
library;

import 'dart:async';

import 'package:source_kit/source_kit.dart';

import '../providers_engine.dart';

/// StreamRip (streamrip.fun): the same film in many big files (often 4K remuxes, several audio
/// languages in one MKV), on Google's servers behind each link.
Future<List<FoundStream>> streamrip(FilmQuery q) async {
  const base = 'https://streamrip.fun';
  final html = await fetchText('$base${q.hasEpisode ? '/tv/${q.id}/${q.season}/${q.episode}' : '/movie/${q.id}'}',
      headers: const {'User-Agent': sdkUA}, timeout: const Duration(seconds: 12));
  final files = <DlFile>[];
  for (final m in RegExp(r'<a[^>]+href="(/get\?t=[\w-]+)"[^>]*>([\s\S]*?)</a>').allMatches(html)) {
    final inner = m[2]!;
    // its cards: the size class, the server's name, the languages, the size
    final spans = [for (final s in RegExp(r'<span[^>]*>([^<]+)</span>').allMatches(inner)) s[1]!.trim()];
    String cls(String c) => RegExp('$c[^"]*">([^<]+)<').firstMatch(inner)?[1]?.trim() ?? '';
    final langs = cls('line-clamp-2').split('+').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
    final size = RegExp(r'\d+(?:\.\d+)?\s*[GM]B', caseSensitive: false).firstMatch(inner.replaceAll(RegExp('<[^>]+>'), ' '))?[0];
    final quality = cls('font-extrabold');
    final group = spans.length > 1 ? spans[1] : '';
    files.add(DlFile(url: '$base${m[1]}', quality: quality, size: size, group: group, languages: langs));
  }
  // Not in the engine: where each link leads. Most of its servers hand out Google download links
  // (video-downloads.googleusercontent.com), which answer every request with the whole file from
  // its start: no seeking, no carrying on after a stall (checked 2 Dec 2026 on a 12 GB file).
  // Those sizes are left out; Beacon's files (on Cloudflare's R2) seek.
  final links = fileLinks(files, source: 'StreamRip', minutes: await runtimeMinutes(q));
  final urls = {for (final f in links) ...[f.url, for (final s in f.qualities) s.url]};
  final hosts = {
    for (final (u, h) in await Future.wait([
      for (final u in urls)
        fetchRaw(u, headers: const {'User-Agent': sdkUA}, followRedirects: false, timeout: const Duration(seconds: 8))
            .then((r) => (u, Uri.tryParse(r.headers['location'] ?? '')?.host ?? ''), onError: (_) => (u, '')),
    ]))
      u: h,
  };
  bool seeks(String u) => hosts[u] != null && hosts[u]!.isNotEmpty && !hosts[u]!.endsWith('googleusercontent.com');
  final out = <FoundStream>[];
  for (final f in links) {
    final sizes = [for (final s in (f.qualities.isEmpty ? [(label: f.quality, url: f.url)] : f.qualities)) if (seeks(s.url)) s];
    if (sizes.isEmpty) continue;
    final start = sizes.where((s) => s.label == '1080p').firstOrNull ?? sizes.first;
    out.add(FoundStream(
        url: start.url, server: f.server, label: f.server, quality: start.label, type: 'mp4', headers: f.headers, audio: f.audio, qualities: sizes.length > 1 ? sizes : const []));
  }
  return out;
}
