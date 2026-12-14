/// The VidRock scraper, ported from the providers engine (see providers_engine.dart).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/export.dart' as pc;
import 'package:source_kit/source_kit.dart';

import '../providers_engine.dart';

/// VidRock (vidrock.net): each server's link sealed with AES-GCM under a fixed key.
Future<List<FoundStream>> vidrock(FilmQuery q) async {
  const base = 'https://vidrock.net';
  const key = '7f3e9c2a8b5d1f4e6a9c3b7d2e5f8a1c4b6d9e2f5a8c1b4d7e9f2a5c8b1d4e7f';
  final path = q.hasEpisode ? 'tv/${q.id}/${q.season}/${q.episode}' : 'movie/${q.id}';
  final data = await fetchJson('$base/api/$path',
      headers: const {'User-Agent': chrome137UserAgent, 'Accept': 'application/json,*/*', 'Referer': '$base/', 'Origin': base}, timeout: const Duration(seconds: 8));
  if (data is! Map || data.isEmpty) return const [];
  String? open(String sealed) {
    if (sealed.startsWith('http')) return sealed;
    try {
      final raw = base64.decode(base64.normalize(sealed.replaceAll('-', '+').replaceAll('_', '/')));
      if (raw.length < 28) return null;
      final k = Uint8List.fromList([for (var i = 0; i < key.length; i += 2) int.parse(key.substring(i, i + 2), radix: 16)]);
      final gcm = pc.GCMBlockCipher(pc.AESEngine())..init(false, pc.AEADParameters(pc.KeyParameter(k), 128, Uint8List.fromList(raw.sublist(0, 12)), Uint8List(0)));
      return utf8.decode(gcm.process(Uint8List.fromList(raw.sublist(12))));
    } catch (_) {
      return null;
    }
  }

  const headers = {'Referer': '$base/', 'Origin': base};
  final hls = <FoundStream>[], files = <FoundStream>[];
  for (final e in data.entries) {
    final v = e.value;
    final sealed = dig(v, ['url']);
    if (sealed is! String || sealed.trim().isEmpty) continue;
    final url = open(sealed.trim());
    if (url == null || !url.startsWith('http')) continue;
    final isHls = '${dig(v, ['type']) ?? ''}'.toLowerCase() == 'hls' || url.contains('.m3u8') || RegExp(r'/(master|index|playlist)\b', caseSensitive: false).hasMatch(url);
    final f = FoundStream(url: url, server: 'VidRock ${e.key}', label: '${e.key}', type: isHls ? 'hls' : 'mp4', headers: headers, audio: sourceLanguageName(str(dig(v, ['language']))));
    (isHls ? hls : files).add(f);
  }
  return [...hls, ...files];
}
