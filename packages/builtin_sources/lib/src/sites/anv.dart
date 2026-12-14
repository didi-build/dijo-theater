/// The ANV (anv.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';
import 'dart:convert';

import 'package:source_kit/source_kit.dart';

String? _shiroCookie;

DateTime _shiroUntil = DateTime.fromMillisecondsSinceEpoch(0);

Future<String> _anvCookie() async {
  const base = 'https://anv.to';
  if (_shiroCookie != null && DateTime.now().isBefore(_shiroUntil)) return _shiroCookie!;
  try {
    var target = '$base/anime/aoki-denshou-welsh-shedar-626fd-episode-5';
    try {
      final xml = await fetchText('$base/recents.xml', timeout: const Duration(milliseconds: 3500));
      final m = RegExp(r'<link>(https://anv\.to/anime/[^<]+)</link>').firstMatch(xml);
      if (m != null) target = m[1]!;
    } catch (_) {}
    final res = await fetchRaw(target,
        headers: const {'User-Agent': sdkUA, 'Referer': '$base/', 'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8'},
        timeout: const Duration(seconds: 4));
    final m = RegExp(r'shiro_watch=([^;,]+)').firstMatch(res.headers['set-cookie'] ?? '');
    if (m != null) {
      _shiroCookie = 'shiro_watch=${m[1]!.trim()}';
      _shiroUntil = DateTime.now().add(const Duration(hours: 20));
    }
    return _shiroCookie ?? '';
  } catch (_) {
    return '';
  }
}

/// anv.js (anime only: AniList ids by title, then its episode API)
Future<List<FoundStream>> anv(FilmQuery q) async {
  const base = 'https://anv.to';
  final tv = q.hasEpisode;
  final meta = await getTmdbMetadata(q.id, tv);
  if (!meta.isAnime) return const [];
  final title = meta.title.isNotEmpty ? meta.title : (meta.titles.isNotEmpty ? meta.titles.first : null);
  if (title == null) return const [];
  dynamic anilistId, malId;
  try {
    final r = await fetchRaw('https://graphql.anilist.co',
        method: 'POST',
        headers: const {'Content-Type': 'application/json', 'Accept': 'application/json'},
        body: json.encode({'query': r'query($search: String) { Media(search: $search, type: ANIME) { id idMal } }', 'variables': {'search': title}}),
        timeout: const Duration(seconds: 5));
    if (r.statusCode < 300) {
      final d = json.decode(r.body);
      anilistId = dig(d, ['data', 'Media', 'id']);
      malId = dig(d, ['data', 'Media', 'idMal']);
    }
  } catch (_) {}
  if (anilistId == null) return const [];
  final episode = tv ? (q.episode ?? 1) : 1;
  final cookie = await _anvCookie();
  try {
    final res = await fetchRaw('$base/api/episode',
        method: 'POST',
        headers: {'Content-Type': 'application/json', 'Origin': base, 'Referer': '$base/', 'User-Agent': sdkUA, if (cookie.isNotEmpty) 'Cookie': cookie, 'Accept': '*/*'},
        body: json.encode({'anilistId': anilistId, 'malId': malId, 'episode': episode}),
        timeout: const Duration(seconds: 5));
    if (res.statusCode >= 300) return const [];
    final data = json.decode(res.body);
    final variants = dig(data, ['variants']);
    if (dig(data, ['status']) != 'ready' || variants is! List || variants.isEmpty) return const [];
    final playback = {'Origin': base, 'Referer': '$base/', if (cookie.isNotEmpty) 'Cookie': cookie, 'User-Agent': sdkUA};
    final out = <FoundStream>[];
    final seen = <String>{};
    for (final v in variants) {
      final vType = '${firstTruthy([dig(v, ['id'])]) ?? 'sub'}'.toLowerCase();
      final vLabel = '${firstTruthy([dig(v, ['label'])]) ?? (vType == 'dub' ? 'Dub' : 'Sub')}';
      for (final src in (dig(v, ['sources']) as List?) ?? const []) {
        final u = dig(src, ['url']);
        if (u is! String || u.isEmpty) continue;
        final full = u.startsWith('http') ? u : '$base$u';
        if (!seen.add(full)) continue;
        out.add(FoundStream(
          url: full,
          server: 'ANV - ${'${firstTruthy([src['label']]) ?? 'Default'}'.trim()} ($vLabel)',
          type: full.contains('.m3u8') ? 'hls' : 'mp4',
          headers: playback,
        ));
      }
    }
    return out;
  } catch (_) {
    return const [];
  }
}
