/// The FSOnline (fsonline.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';

import 'package:source_kit/source_kit.dart';

/// fsonline.js
Future<List<FoundStream>> fsonline(FilmQuery q) async {
  const origin = 'https://www3.fsonline.app';
  const ajax = '$origin/wp-admin/admin-ajax.php';
  const headers = {'User-Agent': sdkUA, 'Origin': origin, 'Referer': '$origin/'};
  final tv = q.hasEpisode;
  try {
    final meta = await getTmdbMetadata(q.id, tv);
    if (meta.titles.isEmpty) return const [];
    final query = meta.titles.first + (meta.year != null ? ' ${meta.year}' : '');
    final searchHtml = await fetchText('$origin/?s=${Uri.encodeComponent(query)}', headers: headers);
    final folder = tv ? 'seriale' : 'film';
    final link = RegExp('href=["\'](https?://www3\\.fsonline\\.app/$folder/([^"\'/]+)/)["\']', caseSensitive: false).firstMatch(searchHtml);
    if (link == null) return const [];
    final target = tv ? '$origin/episoade/${link[2]!.replaceAll(RegExp(r'-\d{4}$'), '')}-sezonul-${q.season}-episodul-${q.episode}/' : link[1]!;
    final pageHtml = await fetchText(target, headers: headers);
    final movieId = (RegExp(r'''movie-id=['"]([^'"]+)['"]''').firstMatch(pageHtml) ?? RegExp(r'movie-id=([^ >]+)').firstMatch(pageHtml))?[1];
    if (movieId == null) return const [];
    final ajaxHtml = await fetchText(ajax,
        method: 'POST',
        headers: {
          ...headers,
          'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
          'X-Requested-With': 'XMLHttpRequest',
          'Referer': target,
        },
        body: 'action=lazy_player&movieID=$movieId');
    final out = <FoundStream>[];
    var idx = 0;
    while ((idx = ajaxHtml.indexOf('data-vs="', idx)) != -1) {
      final embedStart = idx + 9;
      final embedEnd = ajaxHtml.indexOf('"', embedStart);
      final embedUrl = ajaxHtml.substring(embedStart, embedEnd);
      final spanStart = ajaxHtml.indexOf('<span>', embedEnd);
      final spanEnd = ajaxHtml.indexOf('</span>', spanStart);
      if (spanStart < 0 || spanEnd < 0) break;
      final label = ajaxHtml.substring(spanStart + 6, spanEnd).trim().toLowerCase();
      if (label.contains('filesun')) {
        try {
          final rHtml = await fetchText(embedUrl, headers: const {'Referer': origin, 'User-Agent': sdkUA});
          final m = RegExp(r'''file:\s*["'](https?://[^"']+\.m3u8[^"']*)["']''').firstMatch(rHtml) ??
              RegExp(r'''["']?file["']?:\s*["'](https?://[^"']+)["']''').firstMatch(rHtml);
          if (m != null) {
            out.add(FoundStream(
              url: m[1]!.replaceAll(r'\/', '/'),
              server: 'FSOnline - FileSuN',
              type: 'hls',
              headers: {'Referer': embedUrl, 'Origin': 'https://player.fsonline.app', 'User-Agent': sdkUA},
            ));
          }
        } catch (_) {}
      }
      idx = spanEnd;
    }
    return out;
  } catch (_) {
    return const [];
  }
}
