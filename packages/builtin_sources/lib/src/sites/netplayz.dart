/// The NetPlayz (netplayz.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:source_kit/source_kit.dart';

import '../sdk.dart';

/// netplayz.js (the Castle app's film API at api.hwnou.com)
Future<List<FoundStream>> netplayz(FilmQuery q) async {
  const apiBase = 'https://api.hwnou.com';
  final key = Uint8List.fromList(utf8.encode('fJATm*kgfJT!BgJB'));
  const okhttp = 'okhttp/3.2.0';
  const apkSignKey = 'ED0955EB04E67A1D9F3305B95454FED485261475';
  const streamHeaders = {'User-Agent': sdkUA, 'Referer': 'https://thugtv.online/', 'Origin': 'https://thugtv.online'};

  Future<dynamic> hwnou(String url, {String method = 'GET', String? body}) async {
    try {
      final res = await fetchRaw(url,
          method: method,
          body: body,
          headers: {'Accept': '*/*', 'Accept-Language': 'en-US,en;q=0.9', 'User-Agent': okhttp, if (body != null) 'Content-Type': 'application/json;charset=utf-8'});
      if (res.statusCode >= 300 || res.body.isEmpty) return null;
      final text = utf8.decode(aesCbcDecrypt(key, key, base64.decode(res.body.trim()))).trim();
      // long ids stay strings, as in the JS
      final quoted = text.replaceAllMapped(RegExp(r'(?<=[:\[,]\s*)(\d{16,})(?=\s*[,\]}])'), (m) => '"${m[1]}"');
      return json.decode(quoted);
    } catch (_) {
      return null;
    }
  }

  final tv = q.hasEpisode;
  final epNum = tv ? (q.episode ?? 1) : 1;
  final meta = await getTmdbMetadata(q.id, tv);
  final title = meta.title;
  if (title.isEmpty) return const [];
  try {
    final kw = Uri.encodeComponent(title.toLowerCase().replaceAll(' ', '+'));
    final search = await hwnou(
        '$apiBase/film-api/v2.1.2/movie/searchByKeyword?keyword=$kw&page=1&size=20&mode=1&secure=0&channel=IndiaA&appMarket=GuanWang&packageName=com.external.castle&clientType=1');
    final rows = (dig(search, ['data', 'rows']) as List?) ?? const [];
    final candidates = rows.where((r) => (dig(r, ['movieType']) == 2) == !tv).toList();
    if (candidates.isEmpty) return const [];
    final match = candidates.firstWhere((r) => '${dig(r, ['title']) ?? ''}'.toLowerCase() == title.toLowerCase(), orElse: () => candidates.first);
    final movieId = match['id'];
    if (movieId == null) return const [];
    final details = await hwnou('$apiBase/film-api/v2.1.2/movie?movieId=$movieId&packageName=com.external.castle&clientType=1');
    final episodes = (dig(details, ['data', 'episodes']) as List?) ?? const [];
    if (episodes.isEmpty) return const [];
    final ep = tv ? episodes.firstWhere((x) => num.tryParse('${dig(x, ['number'])}') == epNum, orElse: () => episodes.first) : episodes.first;
    final all = (dig(ep, ['videos']) as List?) ?? const [];
    final free = all.where((v) => v != null && v['premiumProPermission'] == false).toList()
      ..sort((a, b) => ((b['resolution'] as num?) ?? 0).compareTo((a['resolution'] as num?) ?? 0));
    final video = free.isNotEmpty ? free.first : (all.isNotEmpty ? all.first : null);
    if (video == null) return const [];
    final tracks = (dig(ep, ['tracks']) as List?) ?? const [];
    final pref = tracks.firstWhere((t) => dig(t, ['languageId']) == 1003, orElse: () => tracks.isNotEmpty ? tracks.first : null);
    final languageId = dig(pref, ['languageId']);
    final body = json.encode({
      'appMarket': 'GuanWang',
      'woolUser': 'false',
      'isp': 'Android',
      'useVipCdn': 'false',
      'movieId': movieId,
      'episodeId': ep['id'],
      'isNewUser': 'true',
      'resolution': video['resolution'],
      'mode': '1',
      'clientType': '1',
      'apkSignKey': apkSignKey,
      'androidVersion': '11',
      'networkType': 'NETWORK_WIFI',
      'packageName': 'com.external.castle',
      'languageId': languageId,
    });
    final stream = await hwnou('$apiBase/film-api/v2.0.7/movie/getVideo2?clientType=1&packageName=PKG&channel=CHANNEL&lang=en-US', method: 'POST', body: body);
    final videoUrl = dig(stream, ['data', 'videoUrl']);
    if (videoUrl is! String || videoUrl.isEmpty) return const [];
    final quality = '${firstTruthy([video['resolutionDescription']]) ?? (truthy(video['resolution']) ? '${video['resolution']}p' : 'Auto')}';
    final type = videoUrl.contains('.m3u8') ? 'hls' : (videoUrl.contains('.mpd') ? 'dash' : 'mp4');
    return [FoundStream(url: videoUrl, server: 'NetPlayz - $quality', quality: quality, type: type, headers: streamHeaders)];
  } catch (_) {
    return const [];
  }
}
