/// The Vidly (vidly.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:source_kit/source_kit.dart';

import '../sdk.dart';

dynamic vidlyDecrypt(String sealed) {
  if (!sealed.startsWith('v1.')) return null;
  try {
    const secret = r'vY7#qL2!mZ9@wK4$';
    final bytes = base64.decode(base64.normalize(sealed.substring(3).replaceAll('-', '+').replaceAll('_', '/')));
    final salt = bytes.sublist(0, 12);
    final c = Uint8List.fromList(bytes.sublist(12));
    final keys = <int>[];
    for (var s = 0; s < 4; s++) {
      var n = toUint32(0x811c9dc5 ^ (0x9e3779b9 * s));
      for (final ch in secret.codeUnits) {
        n = toUint32((n ^ ch) * 0x1000193);
      }
      for (final b in salt) {
        n = toUint32((n ^ b) * 0x1000193);
      }
      keys.add(n);
    }
    var sKey = keys[0], nKey = keys[1], lKey = keys[2], aKey = keys[3];
    var r = 0;
    for (var i = 0; i < c.length; i++) {
      if ((3 & i) == 0) {
        lKey = toUint32(lKey);
        aKey = toUint32(aKey);
        sKey = toUint32(sKey);
        nKey = toUint32(nKey);
        var e = toInt32(sKey + nKey);
        sKey = toInt32(nKey ^ (nKey >> 9));
        nKey = toInt32(lKey + toInt32(lKey << 3));
        aKey = toInt32(aKey + 1);
        e = toInt32(e + aKey);
        lKey = toInt32(toInt32(toInt32(lKey << 21) | (lKey >> 11)) + e);
        r = toUint32(e);
      }
      c[i] ^= (r >> ((3 & i) * 8)) & 255;
    }
    return json.decode(utf8.decode(c, allowMalformed: true));
  } catch (_) {
    return null;
  }
}

Future<List<FoundStream>> vidly(FilmQuery q) async {
  const base = 'https://vidly.pro';
  const headers = {
    'User-Agent': sdkUA,
    'Referer': '$base/',
    'Origin': base,
    'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
    'Accept-Language': 'en-US,en;q=0.9',
  };
  const playback = {'User-Agent': sdkUA, 'Referer': '$base/', 'Origin': base};
  bool invalid(String? u) => u == null || u.isEmpty || RegExp(r'tiles|thumbs?|sprite', caseSensitive: false).hasMatch(u);
  final target = q.hasEpisode ? '$base/tv/${q.id}/${q.season}/${q.episode}?preview=1' : '$base/movie/${q.id}?preview=1';
  try {
    final html = await fetchText(target, headers: headers, timeout: const Duration(seconds: 10));
    final out = <FoundStream>[];
    final seen = <String>{};
    final sealed = RegExp(r'v1\.[a-zA-Z0-9_-]{100,}').firstMatch(html)?[0];
    if (sealed != null) {
      final data = vidlyDecrypt(sealed);
      if (dig(data, ['streams']) is List) {
        final label = '${firstTruthy([dig(data, ['provider', 'label'])]) ?? 'Vidly'}';
        for (final stream in data['streams'] as List) {
          final u = dig(stream, ['url']);
          if (u is! String || !u.startsWith('http') || invalid(u)) continue;
          if (u.contains('.m3u8')) {
            final vs = await hlsVariants(u, playback, const Duration(seconds: 6), bandwidth: true, skip: invalid);
            if (vs != null && vs.isNotEmpty) {
              for (final v in vs) {
                if (invalid(v.url) || !seen.add(v.url)) continue;
                out.add(FoundStream(url: v.url, server: 'Vidly - $label (${v.quality})', quality: v.quality, type: 'hls', headers: playback, audio: audioOf(stream['language'])));
              }
              continue;
            }
          }
          if (!seen.add(u)) continue;
          var quality = truthy(stream['quality']) ? '${stream['quality']}'.trim() : 'Auto';
          if (RegExp(r'^\d+$').hasMatch(quality)) quality = '${quality}p';
          final type = (firstTruthy([stream['type']]) as String?) ?? (u.contains('.m3u8') ? 'hls' : (u.contains('.mpd') ? 'dash' : 'mp4'));
          out.add(FoundStream(
            url: u,
            server: 'Vidly - $label${truthy(stream['language']) ? ' (${stream['language']})' : ''}',
            quality: quality,
            type: type,
            headers: playback,
            audio: audioOf(stream['language']),
          ));
        }
      }
    }
    if (out.isEmpty) {
      final m = RegExp(r'''https?://[^"'\\<>\s]+/media/([a-zA-Z0-9_-]+)/thumbs''', caseSensitive: false).firstMatch(html);
      if (m != null) {
        final master = '${m[0]!.split('/media/').first}/media/${m[1]}/index.m3u8';
        final vs = await hlsVariants(master, playback, const Duration(seconds: 6), bandwidth: true, skip: invalid);
        if (vs != null && vs.isNotEmpty) {
          for (final v in vs) {
            if (invalid(v.url) || !seen.add(v.url)) continue;
            out.add(FoundStream(url: v.url, server: 'Vidly - Direct (${v.quality})', quality: v.quality, type: 'hls', headers: playback));
          }
        } else if (!invalid(master) && seen.add(master)) {
          out.add(FoundStream(url: master, server: 'Vidly - Direct', type: 'hls', headers: playback));
        }
      }
    }
    out.sort((a, b) => qualityNumber(b.quality) - qualityNumber(a.quality));
    return out;
  } catch (_) {
    return const [];
  }
}
