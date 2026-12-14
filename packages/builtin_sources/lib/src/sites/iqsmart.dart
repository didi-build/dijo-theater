/// The IQSmart scraper, ported from the providers engine (see providers_engine.dart).
library;

import 'dart:async';
import 'dart:convert';

import 'package:source_kit/source_kit.dart';

import '../providers_engine.dart';
import '../sdk.dart';

/// IQSmart (iqsmartgames.com): its catalogue's copies of the title, each opened through its
/// helper and played from the MinoChinos player.
Future<List<FoundStream>> iqsmart(FilmQuery q) async {
  const streams = 'https://streams.iqsmartgames.com';
  const pro = 'https://pro.iqsmartgames.com';
  const key = 'e11a7debaaa4f5d25b671706ffe4d2acb56efbd4';
  final path = q.hasEpisode ? 'myseriesapi?tmdbid=${q.id}&season=${q.season}&epname=${q.episode}' : 'mymovieapi?tmdbid=${q.id}';
  final cat = await fetchJson('$streams/$path&key=$key', headers: const {'User-Agent': sdkUA, 'Referer': '$streams/'}, timeout: const Duration(seconds: 8));
  if (dig(cat, ['success']) is! bool) return const [];
  final slugs = [for (final d in (dig(cat, ['data']) as List?) ?? const []) if (truthy(dig(d, ['fileslug']))) '${d['fileslug']}'].take(3).toList();
  if (slugs.isEmpty) return const [];
  final hit = await firstOf<FoundStream>([
    for (final slug in slugs)
      () async {
        final r = await fetchJson('$pro/embedhelper2.php',
            method: 'POST',
            headers: const {'User-Agent': sdkUA, 'Referer': '$pro/', 'Content-Type': 'application/x-www-form-urlencoded'},
            body: Uri(queryParameters: {'sid': slug, 'UserFavSite': '', 'currentDomain': json.encode(['streams.iqsmartgames.com'])}).query,
            timeout: const Duration(seconds: 8));
        final sealed = dig(r, ['mresult']);
        if (sealed is! String) return null;
        final id = dig(json.decode(utf8.decode(base64.decode(base64.normalize(sealed)))), ['flls']);
        if (id == null) return null;
        return _minochinos('https://minochinos.com/embed/$id', '$pro/', 'IQSmart');
      },
  ], const Duration(milliseconds: 6500));
  return [?hit];
}

/// A MinoChinos player page: packed JS with its links (hls3, hls4, hls2) and captions.
Future<FoundStream?> _minochinos(String url, String referer, String server) async {
  final origin = Uri.parse(url).origin;
  final page = await fetchText(url, headers: {'User-Agent': sdkUA, 'Referer': referer}, timeout: const Duration(seconds: 8));
  final js = unpackJs(page);
  if (js == null) return null;
  final links = RegExp(r'var links=(\{.*?\});').firstMatch(js)?[1];
  if (links == null) return null;
  final map = json.decode(links);
  final pick = firstTruthy([dig(map, ['hls3']), dig(map, ['hls4']), dig(map, ['hls2'])]);
  if (pick is! String) return null;
  final playlist = pick.startsWith('/') ? '$origin$pick' : pick;
  final headers = {'Origin': origin, 'Referer': '$origin/'};
  final subs = <SubtitleTrack>[];
  for (final m in RegExp(r'\{file:"([^"]+\.(?:vtt|srt))"[^}]*label:"([^"]+)"[^}]*kind:"captions"').allMatches(js)) {
    subs.add(streamSubtitle(subs.length + 1, server, m[2]!, m[1]!, format: m[1]!.endsWith('.srt') ? 'srt' : 'vtt'));
  }
  return FoundStream(url: playlist, server: server, type: 'hls', headers: headers, subtitles: subs);
}
