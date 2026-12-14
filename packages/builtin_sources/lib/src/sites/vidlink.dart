/// The VidLink (vidlink.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:source_kit/source_kit.dart';

/// vidlink.js — token from enc-dec.app, streams from vidlink.pro
Future<List<FoundStream>> vidlink(FilmQuery q) async {
  const base = 'https://vidlink.pro';
  const headers = {'User-Agent': sdkUA, 'Origin': base, 'Referer': '$base/'};
  try {
    final encData = await fetchJson('https://enc-dec.app/api/enc-vidlink?text=${q.id}', timeout: const Duration(seconds: 6));
    if (encData is! Map || encData['status'] != 200 || encData['result'] is! String) return const [];
    final token = encData['result'] as String;
    final basePath = q.hasEpisode ? '$base/api/b/tv/$token/${q.season}/${q.episode}' : '$base/api/b/movie/$token';

    final out = <FoundStream>[];
    final seen = <String>{};

    // One request, where the SDK sends two at once: both answer the same (checked on ten titles,
    // 14 Nov 2026), and the site shuts an address out for a while after about ten requests in a
    // few seconds (Cloudflare's 1015). The second is only asked when the first has nothing.
    for (final url in [basePath, '$basePath?multiLang=0']) {
      if (out.isNotEmpty) break;
      final http.Response res;
      try {
        res = await fetchRaw(url, headers: headers, timeout: const Duration(seconds: 10));
      } catch (_) {
        continue;
      }
      if (res.statusCode == 429) break; // shut out: asking again only makes it last longer
      if (res.statusCode < 200 || res.statusCode >= 300) continue;
      final data = (() { try { return json.decode(utf8.decode(res.bodyBytes, allowMalformed: true)); } catch (_) { return null; } })();
      final stream = dig(data, ['stream']);
      if (stream is! Map) continue;

      final playlist = stream['playlist'];
      if (playlist is String && playlist.isNotEmpty && seen.add(playlist)) {
        final isDash = stream['type'] == 'dash' || stream['deliveryType'] == 'dash' || playlist.contains('.mpd');
        final res0 = dig(stream, ['playbackMetadata', 'resolutions', 0]);
        final quality = res0 is int ? '${res0}p' : 'Auto';
        final hdrs = <String, String>{...headers};
        if (stream['playlistHeaders'] is Map) {
          for (final e in (stream['playlistHeaders'] as Map).entries) { hdrs['${e.key}'] = '${e.value}'; }
        }
        out.add(FoundStream(url: playlist, server: 'VidLink ${isDash ? 'DASH' : 'HLS'}', quality: quality, type: isDash ? 'dash' : 'hls', headers: hdrs));
      }

      final qualities = stream['qualities'];
      if (qualities is Map) {
        final file = vidlinkFiles(qualities);
        if (file != null && seen.add(file.url)) out.add(file);
      }
    }
    return out;
  } catch (_) {
    return const [];
  }
}

/// VidLink's video files for one title (its API's `stream.qualities`: a file per size, keyed
/// '360', '480', '1080', '2160'…) as one link: the file it starts on, with every size in its
/// Quality menu, best first (4K first when there is one), the way CNO's sizes are (cnoStream).
///
/// Each size used to be a link of its own, in the order 1080, 720, 480, 360 and then the rest,
/// so 4K came last ("Link 4"), was never tried, and the Quality menu was empty (testers,
/// 2026-11-29: "VidLink lists 1080p, 480p, 360p, then 4K"). It starts on 1080p when there is
/// one, as before (a 4K file is H.264 at level 5.1, which not every TV decodes), else on the
/// best below it, else the smallest. Null when there is no file.
FoundStream? vidlinkFiles(Map<dynamic, dynamic> qualities) {
  int size(String key) => key.toLowerCase() == '4k' ? 2160 : (int.tryParse(RegExp(r'\d+').firstMatch(key)?[0] ?? '') ?? 0);
  final files = <({int size, String url, Map<String, String> headers, String type})>[];
  final seenUrls = <String>{}, seenSizes = <int>{};
  for (final e in qualities.entries) {
    final key = '${e.key}';
    final qData = e.value;
    if (qData is! Map) continue;
    final url = qData['url'];
    final n = size(key);
    if (url is! String || url.isEmpty || n <= 0 || !seenUrls.add(url) || !seenSizes.add(n)) continue;
    // the CDN rejects browser User-Agents (428) and Referer (429); use a plain UA only
    final hdrs = <String, String>{'User-Agent': 'libmpv'};
    if (qData['headers'] is Map) {
      for (final h in (qData['headers'] as Map).entries) {
        hdrs['${h.key}'] = '${h.value}';
      }
    }
    files.add((size: n, url: url, headers: hdrs, type: (qData['type'] as String?) ?? 'mp4'));
  }
  if (files.isEmpty) return null;
  files.sort((a, b) => b.size - a.size);
  String label(int n) => n >= 2160 ? '4K' : '${n}p';
  final start = files.where((f) => f.size == 1080).firstOrNull ?? files.where((f) => f.size < 1080).firstOrNull ?? files.last;
  return FoundStream(
    url: start.url,
    server: 'VidLink ${label(files.first.size)}',
    quality: label(start.size),
    type: start.type,
    headers: start.headers,
    qualities: files.length > 1 ? [for (final f in files) (label: label(f.size), url: f.url)] : const [],
  );
}
