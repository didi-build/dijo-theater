/// The Fireflix scraper, ported from the providers engine (see providers_engine.dart).
library;

import 'dart:async';

import 'package:source_kit/source_kit.dart';

import '../providers_engine.dart';
import '../sdk.dart';

/// Fireflix (fireflixplayer.pages.dev): its player's sources asked in turn, the first that
/// answers kept.
Future<List<FoundStream>> fireflix(FilmQuery q) async {
  const base = 'https://fireflixplayer.pages.dev';
  for (final id in const ['sf-castle', 'sf-playbox', 'sf-meowtv', 'sf-stycanine', 'sf-hexa', 'sf-yamie', 'sf-vegamovies']) {
    final params = {'sourceId': id, 'tmdbId': q.id, 'type': q.isTv ? 'tv' : 'movie', if (q.hasEpisode) 'season': '${q.season}', if (q.hasEpisode) 'episode': '${q.episode}'};
    try {
      final r = await fetchJson('$base/api/stream?${Uri(queryParameters: params).query}', headers: const {'User-Agent': chrome137UserAgent, 'Referer': '$base/'}, timeout: const Duration(seconds: 8));
      final url = dig(r, ['url']);
      if (dig(r, ['success']) != true || url is! String || url.isEmpty) continue;
      final full = url.startsWith('/') ? '$base$url' : url;
      // its own proxy (or one on a .hf.space) in front of the real address: the real one
      var real = full;
      for (var i = 0; i < 3; i++) {
        final u = Uri.tryParse(real);
        final inner = u?.queryParameters['url'] ?? u?.queryParameters['u'];
        final proxy = u != null && ((u.origin == base && u.path == '/api/proxy') || (u.host.endsWith('.hf.space') && u.path.startsWith('/proxy')));
        if (!proxy || inner == null || !RegExp(r'^https?://').hasMatch(inner)) break;
        real = inner;
      }
      final subs = <SubtitleTrack>[];
      for (final s in (dig(r, ['subtitles']) as List?) ?? const []) {
        final su = dig(s, ['url']);
        if (su is! String || su.isEmpty) continue;
        subs.add(streamSubtitle(subs.length + 1, 'Fireflix', '${dig(s, ['lang']) ?? ''}', su, format: su.endsWith('.vtt') ? 'vtt' : 'srt'));
      }
      return [FoundStream(url: real, server: 'Fireflix', label: id.substring(3), type: 'hls', headers: real == full ? const {} : const {'User-Agent': chrome137UserAgent}, subtitles: subs)];
    } catch (_) {}
  }
  return const [];
}
