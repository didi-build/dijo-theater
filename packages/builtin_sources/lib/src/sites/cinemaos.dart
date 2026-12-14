/// The CinemaOS (cinemaos.js) scraper, ported from the Vyla SDK by upstream VyseTV (1.1.0, batch 2).
library;

// ignore_for_file: curly_braces_in_flow_control_structures (kept as upstream wrote it)

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:pointycastle/export.dart' as pc;
import 'package:source_kit/source_kit.dart';

const _cinemaOSPrimaryKey = 'a7f3b9c2e8d4f1a6b5c9e2d7f4a8b3c6e1d9f7a4b2c8e5d3f9a6b4c1e7d2f8a5';
const _cinemaOSSecondaryKey = 'd3f8a5b2c9e6d1f7a4b8c5e2d9f3a6b1c7e4d8f2a9b5c3e7d4f1a8b6c2e9d5f3';
const _cinemaOSEncryptKey = 'a1b2c3d4e4f6477658455678901477567890abcdef1234567890abcdef123456';

String _cinemaOSHashContent(String dataStr) {
  final step1 = crypto.Hmac(crypto.sha256, utf8.encode(_cinemaOSPrimaryKey)).convert(utf8.encode(dataStr)).toString();
  return crypto.Hmac(crypto.sha256, utf8.encode(_cinemaOSSecondaryKey)).convert(utf8.encode(step1)).toString();
}

Map<String, dynamic>? _cinemaOSDecrypt(String encrypted) {
  try {
    final raw = base64.decode(encrypted);
    if (raw.length < 29) return null;
    final salt = Uint8List.fromList(raw.sublist(1, 17));
    final iv = Uint8List.fromList(raw.sublist(17, 29));
    final ciphertext = Uint8List.fromList(raw.sublist(29));
    final keyDerivator = pc.PBKDF2KeyDerivator(pc.HMac(pc.SHA256Digest(), 64))
      ..init(pc.Pbkdf2Parameters(salt, 100000, 32));
    final keyBytes = keyDerivator.process(Uint8List.fromList(utf8.encode(_cinemaOSEncryptKey)));
    final cipher = pc.GCMBlockCipher(pc.AESEngine())
      ..init(false, pc.AEADParameters(pc.KeyParameter(keyBytes), 128, iv, Uint8List(0)));
    final plaintext = cipher.process(ciphertext);
    return json.decode(utf8.decode(plaintext)) as Map<String, dynamic>;
  } catch (_) {
    return null;
  }
}

Future<List<FoundStream>> cinemaOS(FilmQuery q) async {
  const base = 'https://cinemaos.live';
  const headers = {'User-Agent': sdkUA, 'Referer': '$base/', 'Origin': base};
  final tmdbPath = q.hasEpisode ? 'tv/${q.id}-${q.season}-${q.episode}' : 'movie/${q.id}';
  try {
    final pageHtml = await fetchText('$base/$tmdbPath', headers: headers, timeout: const Duration(seconds: 8));
    final tokenMatch = RegExp(r'"scrapeToken"\s*:\s*"([^"]+)"').firstMatch(pageHtml);
    if (tokenMatch == null) return const [];
    final scrapeToken = tokenMatch[1]!;
    const scraperIds = ['s3', 'mb2', 'z2', 'ntm', 'q4', 'va', 'vn'];
    final contentHashHex = _cinemaOSHashContent(tmdbPath);
    final out = <FoundStream>[];
    final seen = <String>{};
    final results = await Future.wait([
      for (final scraperId in scraperIds)
        (() async {
          try {
            final body = json.encode({'scraper': scraperId, 'token': scrapeToken, 'contentHash': contentHashHex});
            final data = await fetchJson('$base/api/relay/scrape', method: 'POST', headers: {...headers, 'Content-Type': 'application/json'}, body: body, timeout: const Duration(seconds: 10));
            if (data?['encrypted'] is! String) return const <FoundStream>[];
            final decrypted = _cinemaOSDecrypt(data['encrypted'] as String);
            if (decrypted == null) return const <FoundStream>[];
            final list = <FoundStream>[];
            for (final src in (decrypted['sources'] as List?) ?? []) {
              final u = src?['url']?.toString();
              if (u == null || !u.startsWith('http') || !seen.add(u)) continue;
              list.add(FoundStream(url: u, server: 'CinemaOS - $scraperId', quality: src['quality']?.toString() ?? 'Auto', type: u.contains('.m3u8') ? 'hls' : (u.contains('.mpd') ? 'dash' : 'mp4'), headers: headers));
            }
            return list;
          } catch (_) { return const <FoundStream>[]; }
        })(),
    ]);
    for (final list in results) out.addAll(list);
    return out;
  } catch (_) {
    return const [];
  }
}
