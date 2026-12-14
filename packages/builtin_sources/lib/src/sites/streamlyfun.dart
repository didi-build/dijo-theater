/// The StreamlyFun (streamlyfun.js) scraper, ported from the Vyla SDK by upstream VyseTV (1.1.0, batch 2).
library;

import 'dart:async';

import 'package:source_kit/source_kit.dart';

Future<List<FoundStream>> streamlyFun(FilmQuery q) async {
  const base = 'https://www.streamlyfun.in';
  const ua = sdkUA;
  const headers = {'User-Agent': ua, 'Accept': '*/*', 'Referer': '$base/', 'Origin': base};
  const playback = {'User-Agent': ua, 'Referer': '$base/', 'Origin': base};
  try {
    final meta = await getTmdbMetadata(q.id, q.isTv);
    final title = meta.title.isNotEmpty ? meta.title : q.id;
    final year = meta.year?.toString() ?? '';
    final serversData = await fetchJson('$base/api/stream/servers', headers: headers, timeout: const Duration(seconds: 8));
    if (serversData?['success'] != true) return const [];
    final disabled = <String>{for (final id in (serversData['disabledIds'] as List?) ?? []) '$id'};
    final active = <String, Map<String, dynamic>>{
      for (final srv in (serversData['activeServers'] as List?) ?? []) '${srv['id']}': srv is Map<String, dynamic> ? srv : {},
    };
    var chain = serversData['generalChain'] as List?;
    final serverIds = (chain != null && chain.isNotEmpty ? chain.map((e) => '$e') : active.keys)
        .where((id) => !disabled.contains(id) && (active[id]?['isNativeHLS'] != false))
        .toList();
    if (serverIds.isEmpty) return const [];
    final baseParams = {'tmdbId': q.id, 'title': title, 'type': q.isTv ? 'tv' : 'movie', 'season': q.hasEpisode ? '${q.season}' : '1', 'episode': q.hasEpisode ? '${q.episode}' : '1', 'audio': 'sub', if (year.isNotEmpty) 'year': year};
    final results = await Future.wait([
      for (final serverId in serverIds)
        (() async {
          try {
            final params = {'server': serverId, ...baseParams};
            final qs = params.entries.map((e) => '${Uri.encodeComponent(e.key)}=${Uri.encodeComponent(e.value)}').join('&');
            return await fetchJson('$base/api/stream/resolve?$qs', headers: headers, timeout: const Duration(seconds: 12));
          } catch (_) { return null; }
        })(),
    ]);
    final out = <FoundStream>[];
    final seen = <String>{};
    for (var i = 0; i < results.length; i++) {
      final data = results[i];
      if (data == null || data['success'] != true || data['mode'] != 'hls') continue;
      final serverId = serverIds[i];
      final serverLabel = data['serverName']?.toString() ?? active[serverId]?['name']?.toString() ?? serverId;
      for (final qSrc in (data['qualitySources'] as List?) ?? []) {
        var u = qSrc?['streamUrl']?.toString();
        if (u == null || u.isEmpty) continue;
        if (!u.startsWith('http')) u = Uri.parse(base).resolve(u).toString();
        if (!seen.add(u)) continue;
        out.add(FoundStream(url: u, server: 'StreamlyFun - $serverLabel', quality: qSrc['label']?.toString() ?? (qSrc['height'] != null ? '${qSrc['height']}p' : 'Auto'), type: u.contains('.mpd') ? 'dash' : (u.contains('.mp4') ? 'mp4' : 'hls'), headers: playback));
      }
      var mainUrl = data['streamUrl']?.toString();
      if (mainUrl != null && mainUrl.isNotEmpty) {
        if (!mainUrl.startsWith('http')) mainUrl = Uri.parse(base).resolve(mainUrl).toString();
        if (seen.add(mainUrl)) {
          out.add(FoundStream(url: mainUrl, server: 'StreamlyFun - $serverLabel', quality: data['quality']?.toString() ?? 'Auto', type: mainUrl.contains('.mpd') ? 'dash' : (mainUrl.contains('.mp4') ? 'mp4' : 'hls'), headers: playback));
        }
      }
    }
    return out;
  } catch (_) {
    return const [];
  }
}
