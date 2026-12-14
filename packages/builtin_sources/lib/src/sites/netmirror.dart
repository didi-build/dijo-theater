/// The NetMirror scraper, ported from the providers engine (see providers_engine.dart).
library;

import 'dart:async';

import 'package:source_kit/source_kit.dart';

import '../providers_engine.dart';
import '../sdk.dart';

/// NetMirror (net79.cc / net27.cc): MP4 files in each size, from whichever mirror answers first.
Future<List<FoundStream>> netmirror(FilmQuery q) async {
  const ua = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/147.0.0.0 Safari/537.36';
  final ask = q.hasEpisode ? 'type=tv&se=${q.season}&ep=${q.episode}' : 'type=movie';
  final got = await firstOf<(dynamic, String)>([
    for (final host in const ['https://net79.cc', 'https://net27.cc'])
      () async {
        final j = await fetchJson('$host/api/embed-tmdb/${q.id}?$ask', headers: {'User-Agent': ua, 'Referer': '$host/', 'Accept': 'application/json'}, timeout: const Duration(seconds: 10));
        return dig(j, ['ok']) == true ? (j, host) : null;
      },
  ], const Duration(seconds: 12));
  if (got == null) return const [];
  final (data, host) = got;
  if (q.hasEpisode) {
    final s = dig(data, ['currentSeason']), e = dig(data, ['currentEpisode']);
    if (s != null && int.tryParse('$s') != q.season) return const [];
    if (e != null && int.tryParse('$e') != q.episode) return const [];
  }
  final bySize = <String, String>{};
  for (final s in (dig(data, ['streams']) as List?) ?? const []) {
    final url = dig(s, ['url']);
    if (url is! String || !url.contains('.mp4')) continue;
    final h = int.tryParse('${dig(s, ['resolution']) ?? ''}') ?? 0;
    final label = h >= 2160 ? '2160p' : h >= 1080 ? '1080p' : h >= 720 ? '720p' : h >= 480 ? '480p' : h >= 360 ? '360p' : 'Auto';
    bySize.putIfAbsent(label, () => url);
  }
  final mp4 = dig(data, ['mp4']);
  if (bySize.isEmpty && mp4 is String && mp4.contains('.mp4')) bySize['Auto'] = mp4;
  if (bySize.isEmpty) return const [];
  const headers = {'Referer': 'https://videodownloader.site/', 'User-Agent': ua};
  final subs = <SubtitleTrack>[];
  final seen = <String>{};
  for (final c in (dig(data, ['captions']) as List?) ?? const []) {
    final u = dig(c, ['url']);
    if (u is! String || u.isEmpty) continue;
    final url = u.startsWith('/') ? '$host$u' : u;
    if (!seen.add(url)) continue;
    subs.add(streamSubtitle(subs.length + 1, 'NetMirror', '${dig(c, ['name']) ?? dig(c, ['lang']) ?? ''}', url,
        format: url.toLowerCase().contains('.vtt') ? 'vtt' : 'srt', headers: const {'Referer': 'https://videodownloader.site/'}));
  }
  final sizes = [for (final q in fileOrder) if (bySize[q] != null) (label: q, url: bySize[q]!)];
  final start = sizes.where((s) => s.label == '1080p').firstOrNull ?? sizes.first;
  return [
    FoundStream(url: start.url, server: 'NetMirror', quality: start.label, type: 'mp4', headers: headers, subtitles: subs, qualities: sizes.length > 1 ? sizes : const []),
  ];
}
