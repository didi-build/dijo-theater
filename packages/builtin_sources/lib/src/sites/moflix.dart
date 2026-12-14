/// The MoFlix scraper, ported from the providers engine (see providers_engine.dart).
library;

import 'dart:async';
import 'dart:convert';

import 'package:source_kit/source_kit.dart';

import '../providers_engine.dart';

/// MoFlix (moflix-stream.xyz, German): the title's free mirrors, opened through Vidara, its own
/// player, or VOE.
Future<List<FoundStream>> moflix(FilmQuery q) async {
  const base = 'https://moflix-stream.xyz';
  const ua = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';
  const headers = {'User-Agent': ua, 'Referer': '$base/'};
  dynamic boot(String html) {
    final at = html.indexOf('window.bootstrapData');
    if (at < 0) return null;
    final brace = html.indexOf('{', at);
    if (brace < 0) return null;
    final end = html.indexOf('</script>', at);
    final body = (end >= 0 ? html.substring(brace, end) : html.substring(brace)).trim().replaceAll(RegExp(r';\s*$'), '');
    try {
      return json.decode(body);
    } catch (_) {
      return null;
    }
  }

  final meta = await getTmdbMetadata(q.id, q.isTv);
  final title = meta.title;
  if (title.isEmpty) return const [];
  final search = boot(await fetchText('$base/search/${Uri.encodeComponent(title)}', headers: headers, timeout: const Duration(seconds: 10)));
  final results = [for (final r in (dig(search, ['loaders', 'searchPage', 'results']) as List?) ?? const []) if (dig(r, ['model_type']) != 'person') r];
  if (results.isEmpty) return const [];
  final tv = q.isTv;
  String norm(dynamic s) => '${s ?? ''}'.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');
  final want = norm(title);
  bool series(dynamic r) => truthy(dig(r, ['is_series'])) == tv;
  final pick = results.where((r) => '${dig(r, ['tmdb_id']) ?? ''}' == q.id && series(r)).firstOrNull ??
      results.where((r) => series(r) && norm(dig(r, ['name'])) == want && (dig(r, ['year']) == null || dig(r, ['year']) == meta.year)).firstOrNull ??
      results.where((r) => series(r) && norm(dig(r, ['name'])).contains(want)).firstOrNull;
  // (the engine went on to take any result of the right kind: no, a different title is no answer)
  if (pick == null) return const [];
  var page = '$base/titles/${pick['id']}/${Uri.encodeComponent('${pick['name']}')}';
  if (q.hasEpisode) page += '/season/${q.season}/episode/${q.episode}';
  final data = boot(await fetchText(page, headers: headers, timeout: const Duration(seconds: 10)));
  final videos = ((q.hasEpisode ? (dig(data, ['loaders', 'episodePage', 'episode', 'videos']) ?? dig(data, ['loaders', 'titlePage', 'title', 'videos'])) : dig(data, ['loaders', 'titlePage', 'title', 'videos'])) as List?) ??
      const [];
  final free = [for (final v in videos) if (dig(v, ['src']) is String && !'${dig(v, ['name']) ?? ''}'.toLowerCase().contains('premium')) v].take(8).toList();
  if (free.isEmpty) return const [];

  Future<String?> vidara(String src) async {
    final m = RegExp(r'^https?://(?:www\.)?vidara\.[a-z]+/e/([A-Za-z0-9]+)').firstMatch(src);
    if (m == null) return null;
    final origin = Uri.parse(src).origin;
    final r = await fetchJson('$origin/api/stream',
        method: 'POST',
        headers: {...headers, 'Referer': src, 'Origin': origin, 'Content-Type': 'application/json'},
        body: json.encode({'filecode': m[1], 'device': 'web', 'codecs': <String>[]}),
        timeout: const Duration(seconds: 8));
    final u = dig(r, ['streaming_url']);
    return u is String && RegExp(r'^https?://').hasMatch(u) ? u : null;
  }

  Future<String?> own(String src) async {
    if (!RegExp(r'moflix-stream\.click/embed/').hasMatch(src)) return null;
    final js = unpackJs(await fetchText(src, headers: headers, timeout: const Duration(seconds: 8)));
    return js == null ? null : RegExp(r'''https?://[^"'\s]+\.m3u8[^"'\s]*''').firstMatch(js)?[0];
  }

  Future<String?> voe(String src) async => RegExp(r'voe\.(sx|pw)|teresapoliticallearn', caseSensitive: false).hasMatch(src) ? voeLink(src, headers) : null;

  Future<(dynamic, String)?> firstWith(Future<String?> Function(String) open) async {
    for (final v in free) {
      try {
        final p = await open(v['src'] as String);
        if (p != null) return (v, p);
      } catch (_) {}
    }
    return null;
  }

  var hits = [...await Future.wait([firstWith(vidara), firstWith(own)])].whereType<(dynamic, String)>().toList();
  if (hits.isEmpty) hits = [?await firstWith(voe)];
  return [
    for (final (video, playlist) in hits)
      () {
        final origin = Uri.parse(video['src'] as String).origin;
        return FoundStream(
            url: playlist, server: 'MoFlix', label: str(dig(video, ['name'])), type: 'hls', headers: {'Referer': '$origin/', 'Origin': origin, 'User-Agent': ua}, audio: sourceLanguageName(str(dig(video, ['language']))) ?? 'German');
      }(),
  ];
}
