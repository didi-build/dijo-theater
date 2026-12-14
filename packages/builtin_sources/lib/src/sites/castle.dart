/// The Castle (castle.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:source_kit/source_kit.dart';

import '../sdk.dart';

/// castle.js (the Castle app's API at api.hlowb.com; answers are AES-128-CBC with a key it hands out)
Future<List<FoundStream>> castle(FilmQuery q) async {
  const castleBase = 'https://api.hlowb.com';
  const pkg = 'com.external.castle';
  const channel = 'IndiaA';
  const client = '1';
  const lang = 'en-US';
  const suffix = 'T!BgJB';
  const apkSignKey = 'ED0955EB04E67A1D9F3305B95454FED485261475';
  const working = {'User-Agent': 'okhttp/4.9.3', 'Accept': 'application/json', 'Accept-Language': 'en-US,en;q=0.9', 'Connection': 'Keep-Alive', 'Referer': castleBase};
  const playback = {
    'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/137.0.0.0 Safari/537.36',
    'Accept': 'video/webm,video/ogg,video/*;q=0.9,application/ogg;q=0.7,audio/*;q=0.6,*/*;q=0.5',
    'Accept-Language': 'en-US,en;q=0.9',
    'Accept-Encoding': 'identity',
    'Connection': 'keep-alive',
    'Sec-Fetch-Dest': 'video',
    'Sec-Fetch-Mode': 'no-cors',
    'Sec-Fetch-Site': 'cross-site',
    'DNT': '1',
  };
  const qualityMap = {1: '480p', 2: '720p', 3: '1080p'};

  Future<String> request(String url, {String method = 'GET', Map<String, String> headers = const {}, String? body}) async {
    final r = await fetchRaw(url, method: method, headers: {...working, ...headers}, body: body);
    if (r.statusCode < 200 || r.statusCode >= 300) throw HttpError(r.statusCode, url);
    return r.body;
  }

  Uint8List deriveKey(String b64) {
    final material = [...base64.decode(b64), ...ascii.encode(suffix)];
    if (material.length < 16) material.addAll(List.filled(16 - material.length, 0));
    return Uint8List.fromList(material.take(16).toList());
  }

  dynamic decrypted(String text, String securityKey) {
    var cipher = text.trim();
    if (cipher.isEmpty) throw const FormatException('Empty response');
    try {
      final j = json.decode(cipher);
      if (j is Map && j['data'] is String) cipher = (j['data'] as String).trim();
    } catch (_) {}
    final key = deriveKey(securityKey);
    final plain = utf8.decode(aesCbcDecrypt(key, key, base64.decode(cipher)));
    return json.decode(plain.replaceAllMapped(RegExp(r':(\s*)(-?\d{16,})(\s*[,}\]])'), (m) => ':${m[1]}"${m[2]}"${m[3]}'));
  }

  Map dataBlock(dynamic o) => o is Map && o['data'] is Map ? o['data'] as Map : (o is Map ? o : const {});

  int qualityValue(String? quality) {
    if (quality == null || quality.isEmpty) return 0;
    var s = quality.toLowerCase().replaceFirst(RegExp(r'^(sd|hd|fhd|uhd|4k)\s*'), '').replaceFirst(RegExp(r'p$'), '').trim();
    if (s == '4k' || s == '2160') return 2160;
    final n = int.tryParse(RegExp(r'^-?\d+').stringMatch(s) ?? '') ?? 0;
    return n > 0 ? n : 0;
  }

  final tv = q.season != null && q.season != 0 && q.episode != null && q.episode != 0;
  final season = q.season ?? 0, episode = q.episode ?? 0;
  try {
    final tmdb = await tmdbJson('/${tv ? 'tv' : 'movie'}/${q.tmdbId}', query: {'append_to_response': 'external_ids'});
    final title = '${(tv ? tmdb['name'] : tmdb['title']) ?? ''}';
    final date = '${(tv ? tmdb['first_air_date'] : tmdb['release_date']) ?? ''}';
    final year = date.isNotEmpty ? int.tryParse(date.split('-').first) : null;

    final keyRes = json.decode(await request('$castleBase/v0.1/system/getSecurityKey/1?channel=$channel&clientType=$client&lang=$lang'));
    if (keyRes['code'] != 200 || !truthy(keyRes['data'])) return const [];
    final securityKey = '${keyRes['data']}';

    final term = year != null ? '$title $year' : title;
    final sp = {'channel': channel, 'clientType': client, 'keyword': term, 'lang': lang, 'mode': '1', 'packageName': pkg, 'page': '1', 'size': '30'};
    final search = decrypted(await request('$castleBase/film-api/v1.1.0/movie/searchByKeyword?${Uri(queryParameters: sp).query}'), securityKey);
    final rows = (dataBlock(search)['rows'] as List?) ?? const [];
    if (rows.isEmpty) return const [];
    final want = title.toLowerCase();
    String? movieId;
    for (final item in rows) {
      final it = '${firstTruthy([item['title'], item['name']]) ?? ''}'.toLowerCase();
      if (it.isNotEmpty && (it.contains(want) || want.contains(it))) {
        final id = firstTruthy([item['id'], item['redirectId'], item['redirectIdStr']]);
        if (id != null) {
          movieId = '$id';
          break;
        }
      }
    }
    movieId ??= '${firstTruthy([rows.first['id'], rows.first['redirectId'], rows.first['redirectIdStr']]) ?? ''}';
    if (movieId.isEmpty) return const [];

    Future<dynamic> details(String id) async =>
        decrypted(await request('$castleBase/film-api/v1.1/movie?channel=$channel&clientType=$client&lang=$lang&movieId=$id&packageName=$pkg'), securityKey);
    var det = await details(movieId);
    if (tv) {
      final seasons = (dataBlock(det)['seasons'] as List?) ?? const [];
      final s = seasons.firstWhere((x) => dig(x, ['number']) == season, orElse: () => null);
      if (s != null && truthy(s['movieId']) && '${s['movieId']}' != movieId) {
        movieId = '${s['movieId']}';
        det = await details(movieId);
      }
    }
    final episodes = (dataBlock(det)['episodes'] as List?) ?? const [];
    String? episodeId;
    if (tv) {
      final ep = episodes.firstWhere((x) => dig(x, ['number']) == episode, orElse: () => null);
      if (ep != null && truthy(ep['id'])) episodeId = '${ep['id']}';
    } else if (episodes.isNotEmpty) {
      episodeId = '${episodes.first['id']}';
    }
    if (episodeId == null) return const [];
    final epObj = episodes.firstWhere((x) => '${dig(x, ['id'])}' == episodeId, orElse: () => null);
    final tracks = (dig(epObj, ['tracks']) as List?) ?? const [];
    const resolution = 2;

    List<({String name, String url, String quality, String? audio})> process(dynamic videoData, String langInfo, [String? audio]) {
      final data = dataBlock(videoData);
      final videoUrl = data['videoUrl'];
      if (!truthy(videoUrl)) return const [];
      final quality = qualityMap[resolution] ?? '${resolution}p';
      if (data['videos'] is List) {
        return [
          for (final v in data['videos'] as List)
            () {
              final qq = '${firstTruthy([v['resolutionDescription'], v['resolution']]) ?? quality}'.replaceFirst(RegExp(r'^(SD|HD|FHD)\s+', caseSensitive: false), '');
              return (name: 'Castle $langInfo - $qq', url: '${firstTruthy([v['url']]) ?? videoUrl}', quality: qq, audio: audio);
            }(),
        ];
      }
      return [(name: 'Castle $langInfo - $quality', url: '$videoUrl', quality: quality, audio: audio)];
    }

    var all = <({String name, String url, String quality, String? audio})>[];
    for (var i = 0; i < tracks.length; i++) {
      final t = tracks[i];
      final langName = '${firstTruthy([t['languageName'], t['abbreviate']]) ?? 'Lang${i + 1}'}';
      if (truthy(t['existIndividualVideo']) && truthy(t['languageId'])) {
        try {
          final p = {
            'apkSignKey': apkSignKey, 'channel': channel, 'clientType': client, 'episodeId': episodeId, 'lang': lang, //
            'languageId': '${t['languageId']}', 'mode': '1', 'movieId': movieId, 'packageName': pkg, 'resolution': '$resolution',
          };
          all.addAll(process(decrypted(await request('$castleBase/film-api/v1.9.1/movie/getVideo?${Uri(queryParameters: p).query}'), securityKey), '[$langName]', truthy(t['languageName']) ? audioOf('${t['languageName']}') : null));
        } catch (_) {}
      }
    }
    if (all.isEmpty) {
      final body = json.encode({
        'mode': '1', 'appMarket': 'GuanWang', 'clientType': '1', 'woolUser': 'false', 'apkSignKey': apkSignKey, 'androidVersion': '13', //
        'movieId': movieId, 'episodeId': episodeId, 'isNewUser': 'true', 'resolution': '$resolution', 'packageName': pkg,
      });
      final r = await request('$castleBase/film-api/v2.0.1/movie/getVideo2?clientType=$client&packageName=$pkg&channel=$channel&lang=$lang',
          method: 'POST', headers: const {'Content-Type': 'application/json'}, body: body);
      all = process(decrypted(r, securityKey), '[Shared]');
    }
    all.sort((a, b) => qualityValue(b.quality) - qualityValue(a.quality));
    final out = <FoundStream>[];
    final seen = <String>{};
    for (final s in all) {
      if (s.url.isEmpty || !seen.add(s.url)) continue;
      out.add(FoundStream(
        url: s.url,
        server: s.name,
        quality: s.quality,
        type: s.url.contains('.m3u8') ? 'hls' : (s.url.contains('.mpd') ? 'dash' : 'mp4'),
        headers: playback,
        audio: s.audio,
      ));
    }
    return out;
  } catch (_) {
    return const [];
  }
}
