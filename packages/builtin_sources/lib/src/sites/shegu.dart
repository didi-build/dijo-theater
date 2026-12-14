/// The Shegu scraper, ported from the providers engine (see providers_engine.dart).
library;

import 'dart:async';
import 'dart:convert';

import 'package:source_kit/source_kit.dart';

import '../providers_engine.dart';

/// Shegu (downloads.shegu.st), and MovieBox's web player when it has nothing.
Future<List<FoundStream>> shegu(FilmQuery q) async {
  final url = q.hasEpisode ? 'https://downloads.shegu.st/tv/${q.id}/${q.season}/${q.episode}' : 'https://downloads.shegu.st/movie/${q.id}';
  try {
    final data = await fetchJson(url, headers: const {'User-Agent': chrome137UserAgent, 'Accept': 'application/json'}, timeout: const Duration(seconds: 6));
    final links = dig(data, ['links']);
    if (links is List && links.isNotEmpty) {
      final files = [
        for (final l in links)
          if (dig(l, ['url']) is String && (l['url'] as String).startsWith('http'))
            DlFile(url: l['url'] as String, quality: '${dig(l, ['quality']) ?? '1080'}', size: str(dig(l, ['size'])), name: '${dig(l, ['filename']) ?? ''}'),
      ];
      final found = fileLinks(files, source: 'Shegu', minutes: await runtimeMinutes(q));
      if (found.isNotEmpty) return found;
    }
  } catch (_) {}
  return _sheguMovieBox(q);
}

String? _sheguToken, _sheguDomain;

DateTime _sheguUntil = DateTime(0);

Future<List<FoundStream>> _sheguMovieBox(FilmQuery q) async {
  const api = 'https://h5-api.aoneroom.com/wefeed-h5api-bff';
  const site = 'https://moviebox.ph';
  const ua = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/148.0.0.0 Safari/537.36';
  if (_sheguToken == null || DateTime.now().isAfter(_sheguUntil)) {
    final r = await fetchRaw('$api/media-player/get-domain', headers: const {'User-Agent': ua, 'Referer': '$site/', 'Origin': site}, timeout: const Duration(seconds: 4));
    if (r.statusCode != 200) return const [];
    final data = dig(json.decode(utf8.decode(r.bodyBytes)), ['data']);
    final user = r.headers['x-user'];
    final token = user == null ? null : dig(json.decode(user), ['token']);
    if (token is! String) return const [];
    _sheguToken = token;
    _sheguDomain = data is String && data.startsWith('http') ? data.replaceAll(RegExp(r'/+$'), '') : 'https://netfilm.world';
    _sheguUntil = DateTime.now().add(const Duration(hours: 1));
  }
  final token = _sheguToken!, domain = _sheguDomain!;
  final meta = await getTmdbMetadata(q.id, q.isTv);
  final title = meta.title;
  if (title.isEmpty) return const [];
  final tv = q.hasEpisode;
  final hdrs = {
    'User-Agent': ua,
    'Authorization': 'Bearer $token',
    'X-Client-Info': json.encode({'timezone': 'Asia/Dhaka'}),
    'X-Request-Lang': 'en',
  };
  final found = await fetchJson('$api/subject/search',
      method: 'POST',
      headers: {...hdrs, 'Content-Type': 'application/json', 'Referer': '$site/', 'Origin': site},
      body: json.encode({'keyword': title, 'page': 1, 'perPage': 6, 'subjectType': tv ? 2 : 1}),
      timeout: const Duration(seconds: 5));
  final items = (firstTruthy([dig(found, ['data', 'items']), dig(found, ['data', 'list'])]) as List?) ?? const [];
  if (items.isEmpty) return const [];
  String norm(String s) => s.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');
  final want = norm(title);
  // its "[Hindi]" / "(French dub)" copies
  String? dub(dynamic it) => RegExp(r'[[(]\s*([a-z]{3,})(?:\s+dub(?:bed)?)?\s*[\])]', caseSensitive: false).firstMatch('${dig(it, ['title']) ?? ''}')?[1];
  String bare(dynamic it) => norm('${dig(it, ['title']) ?? ''}'.replaceAll(RegExp(r'\s*[[(][^\])]*[\])]'), '').replaceAll(RegExp(r'\s+S\d+(-\d+)?\s*$', caseSensitive: false), ''));
  int? yearOf(dynamic it) => int.tryParse('${dig(it, ['year']) ?? ''}') ?? int.tryParse(RegExp(r'^\d{4}').stringMatch('${dig(it, ['releaseDate']) ?? ''}') ?? '');
  bool fits(dynamic it) {
    final have = bare(it);
    if (have.isEmpty || (!have.contains(want) && !want.contains(have))) return false;
    final y = yearOf(it);
    return tv || meta.year == null || y == null || (y - meta.year!).abs() <= 1;
  }

  // Not in the engine: it took the first result when none was the title (MovieBox's search
  // for "Interstellar" answered with an unrelated 2016 film); a result that isn't it is no answer.
  final pick = items.where((it) => fits(it) && bare(it) == want && dub(it) == null).firstOrNull ??
      items.where((it) => fits(it) && dub(it) == null).firstOrNull ??
      items.where(fits).firstOrNull;
  if (pick == null) return const [];
  final id = dig(pick, ['subjectId']), path = dig(pick, ['detailPath']);
  if (id == null || path is! String) return const [];
  final se = tv ? q.season! : 0, ep = tv ? q.episode! : 0;
  final play = await fetchJson('$domain/wefeed-h5api-bff/subject/play?subjectId=$id&se=$se&ep=$ep&detailPath=${Uri.encodeComponent(path)}',
      headers: {...hdrs, 'Referer': '$domain/spa/videoPlayPage/movies/$path?id=$id&type=/movie/detail&detailSe=$se&detailEp=$ep&lang=en'},
      timeout: const Duration(seconds: 6));
  final streams = (dig(play, ['data', 'streams']) as List?) ?? const [];
  final files = [
    for (final s in streams)
      if (dig(s, ['url']) is String && (s['url'] as String).startsWith('http')) DlFile(url: s['url'] as String, quality: '${dig(s, ['resolutions']) ?? '1080'}'),
  ];
  final language = dub(pick);
  return [
    for (final f in fileLinks(files, source: 'Shegu', minutes: meta.runtime, headers: {'Referer': '$domain/'}))
      language == null ? f : FoundStream(url: f.url, server: f.server, label: f.label, quality: f.quality, type: f.type, headers: f.headers, audio: sourceLanguageName(language), qualities: f.qualities),
  ];
}
