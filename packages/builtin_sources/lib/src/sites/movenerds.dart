/// The MoveNerds scraper, ported from the providers engine (see providers_engine.dart).
library;

import 'dart:async';
import 'dart:convert';

import 'package:source_kit/source_kit.dart';

import '../providers_engine.dart';

/// MoveNerds (movenerds.space): its API's sources, English ones first.
Future<List<FoundStream>> movenerds(FilmQuery q) async {
  const api = 'https://api.movenerds.space/api';
  const site = 'https://movenerds.space';
  final meta = await getTmdbMetadata(q.id, q.isTv);
  if (meta.title.isEmpty) return const [];
  final params = {
    'tmdbId': q.id,
    'type': q.isTv ? 'tv' : 'movie',
    'title': meta.title,
    'language': 'en',
    if (meta.year != null) 'year': '${meta.year}',
    if (q.hasEpisode) 'season': '${q.season}',
    if (q.hasEpisode) 'episode': '${q.episode}',
  };
  final data = await fetchJson('$api/stream?${Uri(queryParameters: params).query}',
      headers: const {'User-Agent': chrome137UserAgent, 'Accept': 'application/json', 'Referer': '$site/', 'Origin': site}, timeout: const Duration(seconds: 12));
  final sources = (dig(data, ['primarySources']) as List?) ?? const [];
  final english = <FoundStream>[], others = <FoundStream>[];
  for (final s in sources) {
    var url = dig(s, ['url']);
    if (url is! String || !RegExp(r'^https?://').hasMatch(url)) continue;
    if (RegExp('kkphim', caseSensitive: false).hasMatch('${dig(s, ['id'])} ${dig(s, ['providerName'])}')) continue;
    var headers = <String, String>{
      'User-Agent': '${dig(s, ['headers', 'User-Agent']) ?? chrome137UserAgent}',
      'Referer': '${dig(s, ['headers', 'Referer']) ?? '$site/'}',
      'Origin': '${dig(s, ['headers', 'Origin']) ?? site}',
    };
    // a proxy's address with the real one in ?url= (and its headers in ?headers=): the real one
    final u = Uri.tryParse(url);
    final inner = u?.queryParameters['url'];
    if (inner != null && RegExp(r'^https?://').hasMatch(inner)) {
      url = inner;
      try {
        final extra = json.decode(u!.queryParameters['headers'] ?? '');
        if (extra is Map) headers = {...headers, for (final e in extra.entries) '${e.key}': '${e.value}'};
      } catch (_) {}
    }
    final lang = sourceLanguageName(str(dig(s, ['language'])));
    final f = FoundStream(url: url, server: 'MoveNerds', label: str(dig(s, ['providerName'])), type: 'hls', headers: headers, audio: lang == 'English' ? null : lang);
    (lang == null || lang == 'English' ? english : others).add(f);
  }
  return [...english, ...others];
}
