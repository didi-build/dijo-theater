/// The CinemaArmy (cinemaarmy.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart' as crypto;
import 'package:source_kit/source_kit.dart';

/// cinemaarmy.js over plain HTTP. The JS goes through node-tls-client to pass as Chrome's TLS
/// handshake; that isn't carried over (Dart can't, and it's there to slip past bot checks).
Future<List<FoundStream>> cinemaarmy(FilmQuery q) async {
  const base = 'https://cinema.army';
  const apiBase = '$base/api';
  const hmacKey = 'a2cfc9eaa2a3690b5d4f6b5f958dbdeae52a097283d375bd253ee7c7062524f5';
  const xorKey = 'f16a6b92fcd6eed3e9476297f893f2505c32f79bc6efef9b6c95496aa5914548';
  const ua = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';
  const servers = [('cookiebakers', 'CookieBakers'), ('tcloud', 'TCloud'), ('ipcloud', 'IPCloud'), ('dcloud', 'DCloud'), ('tidb', 'TIDB')];
  final tv = q.hasEpisode;
  final minute = DateTime.now().millisecondsSinceEpoch ~/ 1000 ~/ 60;
  final token = crypto.Hmac(crypto.sha256, utf8.encode(hmacKey)).convert(utf8.encode('${q.id}:$minute')).toString();
  final headers = {
    'User-Agent': ua,
    'Accept': 'application/json',
    'Accept-Language': 'en-US,en;q=0.9',
    'Cache-Control': 'no-cache',
    'Pragma': 'no-cache',
    'Referer': tv ? '$base/watch?id=${q.id}&type=tv&season=${q.season}&episode=${q.episode}' : '$base/watch?id=${q.id}&type=movie',
    'Origin': base,
    'Sec-Ch-Ua': '"Chromium";v="131", "Not_A Brand";v="24"',
    'Sec-Ch-Ua-Mobile': '?0',
    'Sec-Ch-Ua-Platform': '"Windows"',
    'Sec-Fetch-Dest': 'empty',
    'Sec-Fetch-Mode': 'cors',
    'Sec-Fetch-Site': 'same-origin',
    'Priority': 'u=1, i',
    'X-Stream-Token': token,
  };
  String decryptUrl(String enc) {
    if (enc.startsWith('http://') || enc.startsWith('https://')) return enc;
    try {
      final d = base64.decode(enc); // Buffer#toString('binary'): one char per byte
      return String.fromCharCodes([for (var i = 0; i < d.length; i++) d[i] ^ xorKey.codeUnitAt(i % xorKey.length)]);
    } catch (_) {
      return enc;
    }
  }

  final results = await Future.wait([
    for (final (key, label) in servers)
      () async {
        try {
          final path = tv ? '/$key/tv/${q.id}/${q.season}/${q.episode}' : '/$key/movie/${q.id}';
          final res = await fetchRaw('$apiBase$path', method: 'POST', headers: headers, body: '');
          if (res.statusCode != 200) return null;
          final enc = dig(json.decode(res.body), ['stream', 'url']);
          if (!truthy(enc)) return null;
          final u = decryptUrl('$enc');
          if (!RegExp(r'^https?://').hasMatch(u)) return null;
          return FoundStream(
            url: u,
            headers: const {'User-Agent': ua, 'Referer': '$base/', 'Origin': base},
            server: 'CinemaArmy ($label)',
            quality: '1080p',
            type: u.contains('.m3u8') ? 'hls' : 'mp4',
          );
        } catch (_) {
          return null;
        }
      }(),
  ]);
  return results.nonNulls.toList();
}
