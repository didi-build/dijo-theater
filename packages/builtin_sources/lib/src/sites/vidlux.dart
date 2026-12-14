/// The VidLux (vidlux.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:pointycastle/export.dart' as pc;
import 'package:source_kit/source_kit.dart';

/// vidlux.js (AES-256-GCM payloads, keyed by the SHA-256 of its fixed passphrase)
Future<List<FoundStream>> vidlux(FilmQuery q) async {
  const base = 'https://vidlux.xyz';
  const key = 'vidlux-stream-encryption-2026-secure-key';
  const playback = {'User-Agent': sdkUA, 'Referer': '$base/', 'Origin': base};
  const servers = [
    ('robot', 'Robot'), ('titan', 'Titan'), ('spider', 'Spider'), ('dragon', 'Dragon'), ('quasar', 'Quasar'), ('vidfast', 'Flux'), //
    ('rocket', 'Aether'), ('star', 'Star'), ('bolt', 'Bolt'), ('quilox', 'Quilox'), ('vidrock', 'Nova'), ('dubai', 'Dubai'),
    ('magic', 'Magic'), ('vixsrc', 'Aura'), ('astra', 'Astra'),
  ];
  dynamic decrypt(String b64) {
    try {
      final k = Uint8List.fromList(crypto.sha256.convert(utf8.encode(key)).bytes);
      final raw = base64.decode(b64);
      final iv = Uint8List.fromList(raw.sublist(0, 12));
      final data = Uint8List.fromList(raw.sublist(12)); // ciphertext followed by the 16-byte tag
      final gcm = pc.GCMBlockCipher(pc.AESEngine())..init(false, pc.AEADParameters(pc.KeyParameter(k), 128, iv, Uint8List(0)));
      return json.decode(utf8.decode(gcm.process(data)));
    } catch (_) {
      return null;
    }
  }

  final tv = q.hasEpisode;
  final embedUrl = tv ? '$base/embed/tv/${q.id}/${q.season}/${q.episode}' : '$base/embed/movie/${q.id}';
  String? token;
  try {
    final html = await fetchText(embedUrl, headers: const {'User-Agent': sdkUA, 'Referer': '$base/'}, timeout: const Duration(seconds: 8));
    token = (RegExp(r'(\d{13}\.[a-f0-9]{8}\.[a-f0-9]{64})', caseSensitive: false).firstMatch(html) ??
        RegExp(r'''requestToken["\\'\s:]+([a-zA-Z0-9._-]+)''', caseSensitive: false).firstMatch(html))?[1];
  } catch (_) {}
  if (token == null) return const [];
  final query = Uri(queryParameters: {'id': q.id, 'type': tv ? 'tv' : 'movie', '_t': token, if (tv) ...{'season': '${q.season}', 'episode': '${q.episode}'}}).query;
  final out = <FoundStream>[];
  final seen = <String>{};
  for (final (id, name) in servers) {
    try {
      final res = await fetchRaw('$base/api/extract/$id?$query',
          headers: {'Accept': '*/*', 'Accept-Language': 'en-US,en;q=0.9', 'User-Agent': sdkUA, 'Referer': embedUrl, 'Origin': base}, timeout: const Duration(seconds: 10));
      if (res.statusCode >= 300) continue;
      dynamic data;
      try {
        data = json.decode(res.body);
      } catch (_) {
        continue;
      }
      if (truthy(dig(data, ['encrypted'])) && truthy(dig(data, ['data']))) data = decrypt('${data['data']}');
      if (data == null) continue;
      final streams = dig(data, ['streams']) is List ? data['streams'] as List : (dig(data, ['sources']) is List ? data['sources'] as List : const []);
      for (final item in streams) {
        var u = firstTruthy([dig(item, ['file']), dig(item, ['url'])]);
        if (u is! String) continue;
        if (u.startsWith('/')) u = '$base$u';
        if (!u.startsWith('http') || !seen.add(u)) continue;
        var quality = '${firstTruthy([item['quality']]) ?? 'Auto'}';
        if (RegExp(r'^\d+$').hasMatch(quality.trim())) quality = '${quality}p';
        final type = (firstTruthy([item['type']]) as String?) ?? (u.contains('.mpd') ? 'dash' : (u.contains('.m3u8') ? 'hls' : 'mp4'));
        out.add(FoundStream(url: u, server: 'VidLux - $name', quality: quality, type: type, headers: playback));
      }
      if (out.isNotEmpty) break;
    } catch (_) {}
  }
  return out;
}
