/// The InsertUnit scraper, ported from the providers engine (see providers_engine.dart).
library;

import 'dart:async';
import 'dart:convert';

import 'package:source_kit/source_kit.dart';

import '../providers_engine.dart';
import '../sdk.dart';

/// InsertUnit (insertunit.ws, Russian): its player for the title's IMDb id, with the episode
/// picked from its season list, and its subtitles.
Future<List<FoundStream>> insertunit(FilmQuery q) async {
  const base = 'https://api.insertunit.ws';
  const headers = {'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:134.0) Gecko/20100101 Firefox/134.0', 'Referer': '$base/', 'Origin': base};
  final imdb = (await getTmdbMetadata(q.id, q.isTv)).imdbId;
  if (imdb == null || imdb.isEmpty) return const [];
  final r = await fetchRaw('$base/embed/imdb/$imdb', headers: {'User-Agent': headers['User-Agent']!, 'Referer': '$base/'}, timeout: const Duration(seconds: 10));
  if (r.statusCode >= 400) return const [];
  final page = utf8.decode(r.bodyBytes, allowMalformed: true);

  // the JSON array or object right after [key] (balanced brackets, strings skipped)
  dynamic jsonAfter(RegExp key, int from) {
    final m = key.firstMatch(page.substring(from));
    if (m == null) return null;
    var i = from + m.end;
    while (i < page.length && page[i].trim().isEmpty) {
      i++;
    }
    if (i >= page.length || (page[i] != '[' && page[i] != '{')) return null;
    final start = i;
    var depth = 0;
    var inString = false;
    for (; i < page.length; i++) {
      final c = page[i];
      if (inString) {
        if (c == r'\') {
          i++;
        } else if (c == '"') {
          inString = false;
        }
      } else if (c == '"') {
        inString = true;
      } else if (c == '[' || c == '{') {
        depth++;
      } else if (c == ']' || c == '}') {
        if (--depth == 0) {
          try {
            return json.decode(page.substring(start, i + 1));
          } catch (_) {
            return null;
          }
        }
      }
    }
    return null;
  }

  String? field(String name, int from) => RegExp('\\b$name:\\s*"([^"]+)"').firstMatch(page.substring(from))?[1];

  List<SubtitleTrack> subsOf(dynamic cc) {
    final out = <SubtitleTrack>[];
    for (final c in cc is List ? cc : const []) {
      final url = dig(c, ['url']);
      final lang = sourceLanguageName(str(dig(c, ['name'])));
      if (url is! String || lang == null) continue;
      out.add(streamSubtitle(out.length + 1, 'InsertUnit', lang, url, format: url.toLowerCase().contains('.srt') ? 'srt' : 'vtt'));
    }
    return out;
  }

  List<FoundStream> streams(String? hls, String? dash, dynamic cc) => [
        if (hls != null) FoundStream(url: hls, server: 'InsertUnit', type: 'hls', headers: headers, audio: 'Russian', subtitles: subsOf(cc))
        else if (dash != null) FoundStream(url: dash, server: 'InsertUnit', type: 'dash', headers: headers, audio: 'Russian', subtitles: subsOf(cc)),
      ];

  final player = page.indexOf(RegExp(r'makePlayer\(\{'));
  if (!q.hasEpisode) {
    if (player < 0) return const [];
    final at = page.indexOf('source:', player);
    if (at < 0) return const [];
    return streams(field('hls', at), field('dash', at), jsonAfter(RegExp(r'\bcc:'), at));
  }
  final seasons = jsonAfter(RegExp(r'\bseasons:'), player < 0 ? 0 : player);
  if (seasons is! List) return const [];
  final season = seasons.where((s) => dig(s, ['blocked']) != true && dig(s, ['season']) == q.season).firstOrNull;
  final episodes = (dig(season, ['episodes']) as List?) ?? const [];
  bool covers(dynamic e) {
    final parts = '${dig(e, ['episode']) ?? ''}'.split('-').map((p) => int.tryParse(p.trim())).toList();
    if (parts.length == 1) return parts.first == q.episode;
    return parts.length == 2 && parts[0] != null && parts[1] != null && parts[0]! <= q.episode! && q.episode! <= parts[1]!;
  }

  final ep = episodes.where((e) => '${dig(e, ['episode']) ?? ''}'.trim() == '${q.episode}').firstOrNull ?? episodes.where(covers).firstOrNull;
  if (ep == null) return const [];
  return streams(str(dig(ep, ['hls'])), str(dig(ep, ['dash'])), dig(ep, ['cc']));
}
