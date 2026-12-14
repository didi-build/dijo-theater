/// The XPass (xpass.js) scraper, ported from the Vyla SDK by upstream VyseTV (1.1.0, batch 2).
library;

// ignore_for_file: curly_braces_in_flow_control_structures (kept as upstream wrote it)

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:pointycastle/export.dart' as pc;
import 'package:source_kit/source_kit.dart';

const _xpassBuildId = 'spv3-build-1787821613-50e5fc97c9dce367';

Uint8List _xpassDeriveKey(String pathname, String token) {
  final input = 'spv3-data-response|$_xpassBuildId|$pathname|$token';
  return Uint8List.fromList(crypto.sha256.convert(utf8.encode(input)).bytes);
}

dynamic _xpassDecrypt(String dataUrl, String responseText) {
  try {
    final uri = Uri.parse(dataUrl.startsWith('http') ? dataUrl : 'https://data.invalid$dataUrl');
    final token = uri.queryParameters['token'];
    if (token == null || responseText.isEmpty) return null;
    var b64 = responseText.replaceAll('-', '+').replaceAll('_', '/');
    while (b64.length % 4 != 0) b64 += '=';
    final bytes = base64.decode(b64);
    if (bytes.length < 28) return null;
    final keyBytes = _xpassDeriveKey(uri.path, token);
    final iv = Uint8List.fromList(bytes.sublist(0, 12));
    final data = Uint8List.fromList(bytes.sublist(12));
    final cipher = pc.GCMBlockCipher(pc.AESEngine())
      ..init(false, pc.AEADParameters(pc.KeyParameter(keyBytes), 128, iv, Uint8List(0)));
    final plain = cipher.process(data);
    return json.decode(utf8.decode(plain));
  } catch (_) {
    return null;
  }
}

Future<List<FoundStream>> xpass(FilmQuery q) async {
  const base = 'https://play.xpass.top';
  const cookie = 'auth_token=de21073d24bca9b50f189b402ac870734cf945f2085cb7e1a4fc453fcfe4f57e';
  final refHeaders = {
    'accept': '*/*',
    'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/148.0.7378.102 Safari/537.36',
    'Origin': base, 'Referer': '$base/',
    'Cookie': cookie,
  };
  try {
    final embedUrl = q.hasEpisode
        ? '$base/e/tv/${q.id}/${q.season}/${q.episode}?autostart=true'
        : '$base/e/movie/${q.id}?autostart=true';
    final embedHtml = await fetchText(embedUrl, headers: refHeaders, timeout: const Duration(seconds: 10));
    final dataUrlMatch = RegExp(r'''var\s+dataUrl\s*=\s*["']([^"']+)["']''').firstMatch(embedHtml);
    if (dataUrlMatch == null) return const [];
    final dataUrl = dataUrlMatch[1]!;
    final encryptedText = await fetchText('$base$dataUrl', headers: refHeaders, timeout: const Duration(seconds: 10));
    final decrypted = _xpassDecrypt(dataUrl, encryptedText);
    final sources = decrypted is List ? decrypted : (decrypted is Map ? (decrypted['sources'] as List? ?? [decrypted]) : null);
    if (sources == null || sources.isEmpty) return const [];
    final out = <FoundStream>[];
    final seen = <String>{};
    for (final source in sources) {
      final mdataUrl = source?['url']?.toString();
      if (mdataUrl == null || mdataUrl.isEmpty) continue;
      try {
        final mdataText = await fetchText('$base$mdataUrl', headers: refHeaders, timeout: const Duration(seconds: 10));
        Map<String, dynamic>? mdata;
        try { mdata = json.decode(mdataText) as Map<String, dynamic>; } catch (_) { continue; }
        for (final s in (dig(mdata, ['playlist', 0, 'sources']) as List?) ?? []) {
          final file = s?['file']?.toString();
          if (file == null || file == '/video/error' || !seen.add(file)) continue;
          out.add(FoundStream(url: file, server: 'XPass - ${source['name'] ?? 'Server'}', quality: s['label']?.toString() ?? 'Auto', type: s['type']?.toString() ?? (file.contains('.m3u8') ? 'hls' : 'mp4'), headers: const {'Referer': '$base/', 'Origin': base}));
        }
      } catch (_) {}
    }
    return out;
  } catch (_) {
    return const [];
  }
}
