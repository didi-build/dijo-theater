/// The Vidy (vidy.js) scraper, ported from the Vyla SDK by upstream VyseTV (1.1.0, batch 2).
library;

// ignore_for_file: curly_braces_in_flow_control_structures (kept as upstream wrote it)

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:source_kit/source_kit.dart';

int _vidyU32(int x) => x & 0xFFFFFFFF;
int _vidyImul(int a, int b) {
  final ah = (a >>> 16) & 0xffff, al = a & 0xffff;
  final bh = (b >>> 16) & 0xffff, bl = b & 0xffff;
  return _vidyU32(((ah * bl + al * bh) << 16) + al * bl);
}
int _vidyPFn(int e) {
  e = _vidyU32(e ^ (e >>> 16));
  e = _vidyImul(e, 2246822507);
  e = _vidyU32(e ^ (e >>> 13));
  e = _vidyImul(e, 3266489909);
  return _vidyU32(e ^ (e >>> 16));
}
int _vidyGFn(int e, int t) {
  e = _vidyU32(e); t = t & 31;
  if (t == 0) return e;
  return _vidyU32((e << t) | ((e & 0xFFFFFFFF) >>> (32 - t)));
}

String _decryptVidy(String ciphertext, String seedStr, int mediaId) {
  var padded = ciphertext.replaceAll('-', '+').replaceAll('_', '/');
  while (padded.length % 4 != 0) padded += '=';
  final raw = base64.decode(padded);
  final length = raw.length;
  var tFnv = 2166136261;
  for (var i = 0; i < seedStr.length; i++) {
    tFnv = _vidyImul(_vidyU32(tFnv ^ seedStr.codeUnitAt(i)), 16777619);
  }
  final fnvRes = _vidyPFn(tFnv);
  final inner = _vidyPFn(_vidyU32(mediaId ^ 2654435769));
  var n = _vidyPFn(_vidyU32(fnvRes ^ inner));
  final sMap = <int, int>{};
  for (var e = 0; e < 8; e++) {
    final t = n % 61;
    n = _vidyGFn(_vidyU32(n + 2654435769), 7 + (7 & e));
    sMap[t] = _vidyU32(n ^ _vidyPFn(n));
    n = _vidyPFn(_vidyU32(n + t));
  }
  var acc = _vidyPFn(_vidyU32(2779096485 ^ n));
  final keystream = Uint8List(length);
  var sCnt = 0, idx = 0;
  while (idx < length) {
    final sVal = acc;
    final o = sVal % 61;
    final hasO = sMap.containsKey(o);
    final iVal = hasO ? -1 : 0;
    final d = hasO ? sMap[o]! : 0;
    final nTerm = _vidyU32(d ^ _vidyImul(2654435769, sCnt + 1));
    sCnt += 1;
    var lVal = _vidyU32((sVal ^ nTerm) | (sVal & nTerm & iVal));
    lVal = _vidyU32(_vidyGFn(_vidyU32(lVal + sVal), 31 & o) ^ _vidyGFn(sVal, _vidyU32(31 & _vidyImul(o, 7))));
    final newS = _vidyPFn(_vidyU32(lVal + 2654435769));
    sMap[o] = newS;
    acc = newS;
    keystream[idx++] = newS & 0xFF;
    if (idx < length) keystream[idx++] = (newS >>> 8) & 0xFF;
    if (idx < length) keystream[idx++] = (newS >>> 16) & 0xFF;
    if (idx < length) keystream[idx++] = (newS >>> 24) & 0xFF;
  }
  for (var i = 0; i < length; i++) raw[i] ^= keystream[i];
  const magic = [109, 118, 109, 49];
  for (var i = 0; i < magic.length; i++) {
    if (raw[i] != magic[i]) throw Exception('Vidy decrypt: magic mismatch');
  }
  return utf8.decode(raw.sublist(magic.length));
}

Future<List<FoundStream>> vidy(FilmQuery q) async {
  const apiUrl = 'https://api.wecollege.net';
  const servers = ['miami', 'atlanta', 'seattle', 'denver', 'dallas', 'tampa'];
  final headers = {'User-Agent': sdkUA, 'Referer': 'https://www.vidy.st/', 'Origin': 'https://www.vidy.st'};
  final mediaId = q.tmdbId;
  try {
    final seedData = await fetchJson('$apiUrl/seed?mediaId=${q.id}', headers: headers, timeout: const Duration(seconds: 6));
    final seed = seedData?['seed'] as String?;
    if (seed == null || seed.isEmpty) return const [];
    for (final server in servers) {
      try {
        final params = {'mediaType': q.isTv ? 'tv' : 'movie', 'tmdbId': q.id, 'enc': '2', 'seed': seed, if (q.hasEpisode) ...{'seasonId': '${q.season}', 'episodeId': '${q.episode}'}};
        final qs = params.entries.map((e) => '${e.key}=${Uri.encodeComponent(e.value)}').join('&');
        final text = await fetchText('$apiUrl/$server/sources?$qs', headers: headers, timeout: const Duration(seconds: 6));
        if (text.isEmpty) continue;
        Map<String, dynamic> data;
        try { data = json.decode(_decryptVidy(text, seed, mediaId)) as Map<String, dynamic>; } catch (_) { continue; }
        final sources = data['sources'] as List? ?? [];
        final playlist = data['playlist'] as String? ?? '';
        if (sources.isEmpty && playlist.isEmpty) continue;
        var streamUrl = playlist;
        var quality = '1080p';
        for (final src in sources) {
          if (src is Map && src['quality'] == '1080p' && src['url'] is String) { streamUrl = src['url'] as String; break; }
        }
        if (streamUrl.isEmpty && sources.isNotEmpty) {
          streamUrl = (sources[0] as Map?)?['url']?.toString() ?? '';
          quality = (sources[0] as Map?)?['quality']?.toString() ?? 'Auto';
        }
        if (streamUrl.isEmpty) continue;
        return [FoundStream(url: streamUrl, server: 'Vidy - ${server.toUpperCase()}', quality: quality, type: streamUrl.contains('.m3u8') ? 'hls' : 'mp4', headers: headers)];
      } catch (_) { continue; }
    }
    return const [];
  } catch (_) {
    return const [];
  }
}
