/// The Hexa (hexa.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:source_kit/source_kit.dart';

/// hexa.js — delegates challenge solving and decryption to enc-dec.app.
const _hexaBase = 'https://theemoviedb.hexa.su';

const _hexaCapUrl = 'https://cap.hexa.su/15d2cf0395';

const _hexaDecApi = 'https://enc-dec.app/api';

const _hexaUA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/137.0.0.0 Safari/537.36';

const _hexaChallengeHeaders = {
  'Content-Type': 'application/json',
  'Accept': 'application/json',
  'Accept-Language': 'en-US,en;q=0.9,ru;q=0.8,fr;q=0.7,bg;q=0.6,pl;q=0.5,id;q=0.4,zh-CN;q=0.3,zh;q=0.2,ja;q=0.1,es;q=0.1',
  'Origin': 'https://hexa.su',
  'Referer': 'https://hexa.su/',
  'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/145.0.0.0 Safari/537.36 OPR/129.0.0.0 (Edition std-2)',
};

const _hexaPlaybackHeaders = {
  'User-Agent': _hexaUA,
  'Referer': 'https://hexa.su/',
  'Origin': 'https://hexa.su',
};

String? _cachedCapToken;

int _tokenUseCount = 0;

Future<String?> _fetchCapToken() async {
  if (_cachedCapToken != null && _tokenUseCount < 18) {
    _tokenUseCount++;
    return _cachedCapToken;
  }
  try {
    final chalRes = await fetchJson('$_hexaCapUrl/challenge',
        method: 'POST', headers: _hexaChallengeHeaders, body: '{}', timeout: const Duration(seconds: 8));

    final encRes = await fetchJson('$_hexaDecApi/enc-hexa',
        method: 'POST',
        headers: {'Content-Type': 'application/json', 'User-Agent': _hexaUA},
        body: json.encode({'challenge_data': chalRes}),
        timeout: const Duration(seconds: 8));
    if (dig(encRes, ['status']) != 200 || !truthy(dig(encRes, ['result']))) return null;

    final redeemRes = await fetchJson('$_hexaCapUrl/redeem',
        method: 'POST',
        headers: _hexaChallengeHeaders,
        body: json.encode(encRes['result']),
        timeout: const Duration(seconds: 8));

    final token = dig(redeemRes, ['token']);
    if (token is String && token.isNotEmpty) {
      _cachedCapToken = token;
      _tokenUseCount = 1;
      return token;
    }
  } catch (_) {
    _cachedCapToken = null;
  }
  return null;
}

List<FoundStream> _extractHexaStreams(dynamic result) {
  if (result == null) return const [];
  dynamic data = result;
  if (data is String) {
    if (data.startsWith('{') || data.startsWith('[')) {
      try { data = json.decode(data); } catch (_) {}
    }
  }
  if (data is String && RegExp(r'^https?://').hasMatch(data)) {
    return [FoundStream(
      url: data,
      server: 'Hexa - Direct',
      quality: 'Auto',
      type: data.contains('.m3u8') ? 'hls' : (data.contains('.mpd') ? 'dash' : 'mp4'),
      headers: _hexaPlaybackHeaders,
    )];
  }
  final rawSources = data is List
      ? data
      : data is Map
          ? (data['sources'] is List ? data['sources'] : (data['streams'] is List ? data['streams'] : const []))
          : const [];

  final list = <FoundStream>[];
  for (final item in rawSources) {
    final streamUrl = (item is Map ? (item['url'] ?? item['file'] ?? item['src']) : (item is String ? item : null))?.toString();
    if (streamUrl == null || !streamUrl.startsWith('http')) continue;
    var quality = (item is Map ? (item['quality'] ?? item['label']) : null)?.toString() ?? 'Auto';
    if (RegExp(r'^\d+$').hasMatch(quality)) quality = '${quality}p';
    final t = (item is Map ? item['type'] : null)?.toString();
    list.add(FoundStream(
      url: streamUrl,
      server: 'Hexa - ${item is Map ? (item['server'] ?? item['name'] ?? 'Direct') : 'Direct'}',
      quality: quality,
      type: t ?? (streamUrl.contains('.m3u8') ? 'hls' : (streamUrl.contains('.mpd') ? 'dash' : 'mp4')),
      headers: _hexaPlaybackHeaders,
    ));
  }
  if (data is Map && data['url'] is String && (data['url'] as String).startsWith('http')) {
    final u = data['url'] as String;
    list.add(FoundStream(
      url: u,
      server: 'Hexa - ${data['server'] ?? 'Direct'}',
      quality: (data['quality'] ?? 'Auto').toString(),
      type: (data['type'] ?? (u.contains('.m3u8') ? 'hls' : (u.contains('.mpd') ? 'dash' : 'mp4'))).toString(),
      headers: _hexaPlaybackHeaders,
    ));
  }
  return list;
}

Future<List<FoundStream>> hexa(FilmQuery q) async {
  final path = q.hasEpisode
      ? '/api/tmdb/tv/${q.id}/season/${q.season}/episode/${q.episode}/images'
      : '/api/tmdb/movie/${q.id}/images';
  final capToken = await _fetchCapToken();
  if (capToken == null) return const [];
  final rng = Random.secure();
  final keyBytes = List.generate(32, (_) => rng.nextInt(256));
  final key = keyBytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  final headers = {
    'User-Agent': _hexaUA,
    'Referer': 'https://hexa.su/',
    'Origin': 'https://hexa.su',
    'Accept': 'text/plain',
    'X-Fingerprint-Lite': 'e9136c41504646444',
    'X-Cap-Token': capToken,
    'X-Api-Key': key,
  };
  try {
    final res = await fetchRaw('$_hexaBase$path', headers: headers, timeout: const Duration(seconds: 12));
    if (res.statusCode >= 300) {
      _cachedCapToken = null;
      return const [];
    }
    final encryptedText = res.body.trim();
    if (encryptedText.isEmpty) return const [];
    final decRes = await fetchJson('$_hexaDecApi/dec-hexa',
        method: 'POST',
        headers: {'Content-Type': 'application/json', 'User-Agent': _hexaUA},
        body: json.encode({'text': encryptedText, 'key': key}),
        timeout: const Duration(seconds: 10));
    if (dig(decRes, ['status']) != 200 || !truthy(dig(decRes, ['result']))) return const [];
    final streams = _extractHexaStreams(decRes['result']);
    final seen = <String>{};
    return [for (final s in streams) if (seen.add(s.url)) s];
  } catch (_) {
    return const [];
  }
}
