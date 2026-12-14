/// The VixSrc (vixsrc.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';
import 'dart:convert';

import 'package:source_kit/source_kit.dart';

/// vixsrc.js (no SDK proxy in front, as with its default absoluteBase '/')
Future<List<FoundStream>> vixsrc(FilmQuery q) async {
  const base = 'https://vixsrc.to';
  const headers = {
    'User-Agent': sdkUA,
    'Accept': 'application/json, text/javascript, */*; q=0.01',
    'Accept-Language': 'en-US,en;q=0.9',
    'Referer': '$base/',
    'Origin': base,
  };
  String? extract(RegExp re, String text) {
    final m = re.firstMatch(text);
    if (m == null) return null;
    return m[1]!.replaceAll(RegExp(r'\\u0026', caseSensitive: false), '&').replaceAll(r'\/', '/').replaceAll(r'\', '');
  }

  try {
    final apiUrl = q.hasEpisode ? '$base/api/tv/${q.id}/${q.season}/${q.episode}' : '$base/api/movie/${q.id}';
    final apiText = await fetchText(apiUrl, headers: headers).catchError((Object _) => '');
    final apiData = json.decode(apiText.isEmpty ? '{}' : apiText);
    final src = dig(apiData, ['src']);
    if (src is! String || src.isEmpty) return const [];
    final embedUrl = src.startsWith('http') ? src : '$base$src';
    final html = await fetchText(embedUrl, headers: headers).catchError((Object _) => '');
    if (html.isEmpty) return const [];
    final token = extract(RegExp(r'''token["']\s*:\s*["']([^"']+)'''), html);
    final expires = extract(RegExp(r'''expires["']\s*:\s*["']([^"']+)'''), html);
    var playlist = extract(RegExp(r'''url["']\s*:\s*["']([^"']+)'''), html);
    if (token == null || expires == null || playlist == null) return const [];
    if (playlist.startsWith('/')) playlist = '$base$playlist';
    final lang = extract(RegExp(r'''lang(?:uage)?["']\s*:\s*["']([a-z]{2,5})''', caseSensitive: false), html) ?? 'en';
    final sep = playlist.contains('?') ? '&' : '?';
    final master = '$playlist${sep}token=$token&expires=$expires&h=1&lang=$lang';
    final text = await fetchText(master, headers: {...headers, 'Referer': embedUrl}).catchError((Object _) => '');
    if (!text.contains('#EXTM3U')) return const [];
    final tracks = <({String name, String lang})>[];
    final seen = <String>{};
    for (final line in text.split('\n')) {
      if (line.startsWith('#EXT-X-MEDIA') && line.contains('TYPE=AUDIO')) {
        final name = RegExp(r'''NAME=["']([^"']+)["']''').firstMatch(line)?[1] ?? 'Default';
        final rendition = RegExp(r'rendition=([a-zA-Z0-9_-]+)').firstMatch(line)?[1] ?? RegExp(r'''LANGUAGE=["']([^"']+)["']''').firstMatch(line)?[1] ?? name;
        if (seen.add(rendition.toLowerCase())) tracks.add((name: name, lang: rendition));
      }
    }
    final play = {...headers, 'Referer': '$base/'};
    if (tracks.isEmpty) return [FoundStream(url: master, server: 'VixSrc', type: 'hls', headers: play)];
    return [
      for (final t in tracks)
        FoundStream(url: '$playlist${sep}token=$token&expires=$expires&h=1&lang=${t.lang}', server: 'VixSrc (${t.name})', type: 'hls', headers: play, audio: audioOf(t.name)),
    ];
  } catch (_) {
    return const [];
  }
}
