/// The WatchOut (watchout.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';

import 'package:source_kit/source_kit.dart';

/// watchout.js
Future<List<FoundStream>> watchout(FilmQuery q) async {
  const api = 'https://raw.githubusercontent.com/Watchout2025/api/refs/heads/main/hls/';
  const headers = {'Origin': 'https://vidout.pages.dev', 'Referer': 'https://vidout.pages.dev'};
  bool isHls(String u) => u.contains('.m3u8') || u.contains('.txt') || u.contains('master') || !u.contains('.mp4');
  String? streamUrl;
  if (!q.hasEpisode) {
    final data = await fetchText('${api}movie/${q.id}').catchError((Object _) => '');
    if (!data.contains('://')) return const [];
    streamUrl = data.trim();
  } else {
    var data = await fetchJson('${api}tv/${q.id}/S${q.season}.json').catchError((Object _) => null);
    data ??= await fetchJson('${api}tv/${q.id}/s${q.season}.json').catchError((Object _) => null);
    final v = dig(data, ['${q.episode}']);
    streamUrl = truthy(v) ? '$v' : null;
  }
  if (streamUrl == null) return const [];
  return [FoundStream(url: streamUrl, server: 'Watchout - Direct', type: isHls(streamUrl) ? 'hls' : 'mp4', headers: headers)];
}
