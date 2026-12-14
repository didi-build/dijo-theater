/// The CNO (cno.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';
import 'dart:convert';

import 'package:source_kit/source_kit.dart';

import '../sdk.dart';

/// What a CNO server answers with: a list of the same film in several sizes (4K, 1080p, 720p,
/// 480p), best first. The stream that plays is the first, as cno.js has it; the others used to
/// be thrown away here, which left a 4K link with no smaller size to switch to, and nothing
/// lighter than 4K for the subtitle sync to listen to. [qualities] is every size listed (empty
/// when there is only one).
({String? url, String quality, List<({String label, String url})> qualities}) cnoStream(String raw, String base) {
  final lines = raw.split('\n');
  String abs(String u) => u.startsWith('/') ? '$base$u' : u;
  String? streamUrl;
  var quality = 'Auto';
  final sizes = <({String label, String url})>[];
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i].trim();
    if (!line.startsWith('#EXT-X-STREAM-INF:')) continue;
    final m = RegExp(r'RESOLUTION=(\d+)x(\d+)').firstMatch(line);
    if (m != null && streamUrl == null) quality = '${m[1]}x${m[2]}';
    final next = i + 1 < lines.length ? lines[i + 1].trim() : '';
    if (next.isEmpty || next.startsWith('#')) continue;
    streamUrl ??= abs(next);
    if (m == null) continue;
    final label = qualityLabel(int.parse(m[1]!), int.parse(m[2]!));
    if (sizes.every((s) => s.label != label)) sizes.add((label: label, url: abs(next)));
  }
  streamUrl ??= lines.map((l) => l.trim()).where((l) => l.isNotEmpty && !l.startsWith('#')).map(abs).firstOrNull;
  // (only a list that has the playing stream in it and something else to offer)
  final listed = sizes.length > 1 && sizes.any((s) => s.url == streamUrl);
  return (url: streamUrl, quality: quality, qualities: listed ? sizes : const []);
}

/// cno.js: asks its 50 numbered servers at once
Future<List<FoundStream>> cno(FilmQuery q) async {
  const base = 'https://cno.to';
  const headers = {
    'Accept': 'application/json, text/plain, */*',
    'Referer': '$base/',
    'Origin': base,
    'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/137.0.0.0 Safari/537.36',
  };
  const play = {'Referer': '$base/', 'Origin': base};
  Future<FoundStream?> one(int n) async {
    final url = q.hasEpisode ? '$base/api/s/$n/tv/${q.id}/${q.season}/${q.episode}' : '$base/api/s/$n/movie/${q.id}?v=3';
    try {
      final raw = await fetchText(url, headers: headers);
      if (raw.isEmpty || raw.contains('"error":')) return null;
      if (raw.contains('#EXTM3U')) {
        final (:url, :quality, :qualities) = cnoStream(raw, base);
        if (url != null) return FoundStream(url: url, server: 'Cno - Server $n ($quality)', quality: quality, type: 'hls', headers: play, qualities: qualities);
      }
      try {
        final js = json.decode(raw);
        final u = js is Map ? firstTruthy([js['url'], js['file'], js['stream']]) : null;
        if (u is String && u.startsWith('http')) {
          final qy = '${firstTruthy([js['quality']]) ?? 'Auto'}';
          return FoundStream(url: u, server: 'Cno - Server $n ($qy)', quality: qy, type: u.contains('.m3u8') ? 'hls' : 'mp4', headers: play);
        }
      } catch (_) {}
    } catch (_) {}
    return null;
  }

  final results = await Future.wait([for (var n = 1; n <= 50; n++) one(n)]);
  return results.nonNulls.toList();
}
