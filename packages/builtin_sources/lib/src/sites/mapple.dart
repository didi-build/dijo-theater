/// The Mapple (mapple.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:crypto/crypto.dart' as crypto;
import 'package:http/http.dart' as http;
import 'package:source_kit/source_kit.dart';

import '../sdk.dart';

/// mapple.js — proof-of-work with a hand-rolled SHA-256 and cookie-jar session.
const _mappleBase = 'https://mapple.fun';

const _mappleMobileUA = 'Mozilla/5.0 (Linux; Android 10) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/137.0.0.0 Safari/537.36';

const _mappleDsktpUA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/137.0.0.0 Safari/537.36';

const _mappleServers = [
  {'name': 'Zeus', 'source': 'mapple'},
  {'name': 'Poseidon', 'source': 's25'},
  {'name': 'Aphrodite', 'source': 's6'},
  {'name': 'Hephaestus', 'source': 's15'},
  {'name': 'Prometheus', 'source': 's10'},
  {'name': 'Atlas', 'source': 's1'},
];

const _mapplePlayback = {
  'User-Agent': _mappleDsktpUA,
  'Origin': _mappleBase,
  'Referer': '$_mappleBase/',
};

/// The JS hand-rolls SHA-256 for speed; it hashes `<challenge><nonce>` for nonces 0 to 19,999,999
/// and wants [difficulty] leading zero bits. Runs in its own isolate: up to seconds of hashing.
String? _mpSolvePoW(String challenge, int difficulty) {
  for (var nonce = 0; nonce < 20000000; nonce++) {
    final h = crypto.sha256.convert(utf8.encode('$challenge$nonce')).bytes;
    var bits = difficulty, i = 0;
    while (bits >= 8 && h[i] == 0) {
      bits -= 8;
      i++;
    }
    if (bits <= 0 || (bits < 8 && h[i] >> (8 - bits) == 0)) return '$nonce';
  }
  return null;
}

Future<String?> _mpOffPoW(String challenge, int difficulty) => Isolate.run(() => _mpSolvePoW(challenge, difficulty));

class _MpCookieJar {
  final _cookies = <String, String>{};
  void update(http.Response r) {
    final raw = r.headers['set-cookie'];
    if (raw == null) return;
    for (final cookie in raw.split(RegExp(r',(?=[^ ])'))) {
      final pair = cookie.split(';')[0].split('=');
      if (pair.length >= 2) _cookies[pair[0].trim()] = pair.sublist(1).join('=').trim();
    }
  }
  String serialize() => _cookies.entries.map((e) => '${e.key}=${e.value}').join('; ');
}

Future<http.Response> _mpFetch(String url, {String method = 'GET', Map<String, String> headers = const {}, String? body}) async {
  final rq = http.Request(method, Uri.parse(url))
    ..followRedirects = true
    ..headers.addAll(headers);
  if (body != null) rq.body = body;
  final res = await netClient.send(rq).timeout(const Duration(seconds: 25));
  return http.Response.fromStream(res).timeout(const Duration(seconds: 25));
}

Future<Map<String, dynamic>?> _mpCreateSession(int tmdbId, String mediaType, String tvSlug, String referer) async {
  try {
    final jar = _MpCookieJar();
    final homeRes = await _mpFetch('$_mappleBase/', headers: {'User-Agent': _mappleMobileUA, 'Accept': 'text/html'});
    jar.update(homeRes);

    final tokenRes = await _mpFetch('$_mappleBase/api/ui/session',
        method: 'POST',
        headers: {
          'User-Agent': _mappleMobileUA, 'Accept': '*/*',
          'Origin': _mappleBase, 'Referer': referer,
          'Content-Type': 'application/json',
          'Cookie': jar.serialize(),
        },
        body: '');
    jar.update(tokenRes);

    final tokenData = (() { try { return json.decode(tokenRes.body) as Map<String, dynamic>; } catch (_) { return null; } })();
    final requestToken = tokenData?['token'] as String?;
    if (requestToken == null) return null;

    final payload = {'mediaId': tmdbId, 'mediaType': mediaType, 'tv_slug': tvSlug, 'requestToken': requestToken};

    Future<Map<String, dynamic>?> initPlayback(Map<String, dynamic> body) async {
      final res = await _mpFetch('$_mappleBase/api/playback-init',
          method: 'POST',
          headers: {
            'User-Agent': _mappleMobileUA, 'Accept': '*/*',
            'Origin': _mappleBase, 'Referer': referer,
            'Content-Type': 'application/json',
            'Cookie': jar.serialize(),
          },
          body: json.encode(body));
      jar.update(res);
      try { return json.decode(res.body) as Map<String, dynamic>; } catch (_) { return null; }
    }

    var result = await initPlayback(payload);
    if (result?['success'] == true && result?['token'] != null) {
      return {'requestToken': requestToken, 'playbackToken': result!['token'], 'jar': jar, 'referer': referer};
    }

    if (result?['requiresPow'] == true && result?['pow'] != null) {
      final powData = result!['pow'] as Map<String, dynamic>;
      final challenge = '${powData['challenge']}';
      final difficulty = (powData['difficulty'] as num?)?.toInt() ?? 18;
      final nonce = await _mpOffPoW(challenge, difficulty);
      if (nonce == null) return null;

      result = await initPlayback({
        ...payload,
        'pow': {'challengeId': powData['challengeId'], 'nonce': nonce},
      });

      if (result?['token'] != null) {
        return {'requestToken': requestToken, 'playbackToken': result!['token'], 'jar': jar, 'referer': referer};
      }
    }
    return null;
  } catch (_) {
    return null;
  }
}

String _mpResolvePlaylistUrl(String entry, String playlistUrl) {
  if (RegExp(r'^https?://', caseSensitive: false).hasMatch(entry)) return entry;
  final cleanUrl = playlistUrl.split('#')[0].split('?')[0];
  if (entry.startsWith('/')) {
    final origin = RegExp(r'^(https?://[^/]+)', caseSensitive: false).firstMatch(cleanUrl);
    return '${origin?[1] ?? ''}$entry';
  }
  return '${cleanUrl.substring(0, cleanUrl.lastIndexOf('/') + 1)}$entry';
}

Future<List<Map<String, String>>?> _mpParseMasterPlaylist(String playlistUrl, Map<String, String> headers) async {
  try {
    final res = await fetchRaw(playlistUrl, headers: headers, timeout: const Duration(seconds: 5));
    if (res.statusCode >= 300) return null;
    final text = res.body;
    if (!text.contains('#EXT-X-STREAM-INF')) return null;
    final lines = text.split('\n');
    final variants = <Map<String, String>>[];
    var currentQuality = '1080p';
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.startsWith('#EXT-X-STREAM-INF')) {
        final resMatch = RegExp(r'RESOLUTION=\d+x(\d+)', caseSensitive: false).firstMatch(line);
        if (resMatch != null) currentQuality = '${resMatch[1]}p';
      } else if (line.isNotEmpty && !line.startsWith('#')) {
        variants.add({'url': _mpResolvePlaylistUrl(line, playlistUrl), 'quality': currentQuality});
        currentQuality = '1080p';
      }
    }
    return variants.isNotEmpty ? variants : null;
  } catch (_) {
    return null;
  }
}

Future<List<FoundStream>> _mpFetchServer(
    Map<String, String> server, int tmdbId, String mediaType, String tvSlug, Map<String, dynamic> session) async {
  final sourceKey = server['source']!;
  final jar = session['jar'] as _MpCookieJar;
  final referer = session['referer'] as String;
  final requestToken = session['requestToken'] as String;
  final playbackToken = session['playbackToken'] as String;
  try {
    final encryptRes = await _mpFetch('$_mappleBase/api/encrypt',
        method: 'POST',
        headers: {
          'User-Agent': _mappleMobileUA, 'Accept': '*/*',
          'Origin': _mappleBase, 'Referer': referer,
          'Content-Type': 'application/json',
          'Cookie': jar.serialize(),
        },
        body: json.encode({
          'data': {'mediaId': tmdbId, 'mediaType': mediaType, 'tv_slug': tvSlug, 'source': sourceKey},
          'endpoint': 'stream-encrypted',
          'requestToken': requestToken,
        }));
    jar.update(encryptRes);
    final encrypted = (() { try { return json.decode(encryptRes.body) as Map<String, dynamic>; } catch (_) { return null; } })();
    if (encrypted?['url'] == null) return const [];

    final streamEndpoint = '$_mappleBase${encrypted!['url']}&requestToken=${Uri.encodeComponent(requestToken)}&token=${Uri.encodeComponent(playbackToken)}';
    final streamRes = await _mpFetch(streamEndpoint,
        headers: {
          'User-Agent': _mappleMobileUA, 'Accept': '*/*',
          'Origin': _mappleBase, 'Referer': referer,
          'Cookie': jar.serialize(),
        });
    jar.update(streamRes);
    final streamData = (() { try { return json.decode(streamRes.body) as Map<String, dynamic>; } catch (_) { return null; } })();
    final streamUrl = dig(streamData, ['data', 'stream_url']) as String?;
    if (streamUrl == null || streamUrl.contains('playback-unavailable')) return const [];

    final variants = await _mpParseMasterPlaylist(streamUrl, _mapplePlayback);
    if (variants != null && variants.isNotEmpty) {
      return [for (final v in variants) FoundStream(
        url: v['url']!,
        quality: v['quality']!,
        server: 'Mapple - ${server['name']}',
        type: 'hls',
        headers: _mapplePlayback,
      )];
    }
    return [FoundStream(url: streamUrl, quality: 'Auto', server: 'Mapple - ${server['name']}', type: streamUrl.contains('.m3u8') ? 'hls' : 'mp4', headers: _mapplePlayback)];
  } catch (_) {
    return const [];
  }
}

Future<List<FoundStream>> mapple(FilmQuery q) async {
  final isTv = q.hasEpisode;
  final type = isTv ? 'tv' : 'movie';
  final tvSlug = isTv ? '${q.season}-${q.episode}' : '';
  final referer = isTv
      ? '$_mappleBase/tv/${q.id}/${q.season}/${q.episode}'
      : '$_mappleBase/movie/${q.id}';

  final session = await _mpCreateSession(q.tmdbId, type, tvSlug, referer);
  if (session == null) return const [];

  final results = await Future.wait([
    for (final server in _mappleServers)
      _mpFetchServer(server, q.tmdbId, type, tvSlug, session).catchError((_) => const <FoundStream>[]),
  ]);

  final seen = <String>{};
  return [for (final list in results) for (final s in list) if (seen.add(s.url)) s];
}
