/// The ReeFlix (reeflix.js) scraper, ported from the Vyla SDK by upstream VyseTV (1.1.0, batch 2).
library;

// ignore_for_file: curly_braces_in_flow_control_structures (kept as upstream wrote it)

import 'dart:async';
import 'dart:convert';

import 'package:source_kit/source_kit.dart';

String? _reelixToken;
int _reelixTokenExpiry = 0;

Future<List<FoundStream>> reeflix(FilmQuery q) async {
  const base = 'https://reeflix.st';
  const headers = {'Origin': base, 'Referer': '$base/', 'User-Agent': sdkUA};
  try {
    // get auth token
    if (_reelixToken == null || DateTime.now().millisecondsSinceEpoch > _reelixTokenExpiry) {
      final tokenData = await fetchJson('$base/svc/stream/token', headers: headers, timeout: const Duration(seconds: 5));
      final key = tokenData?['key'] as String?;
      if (key != null && key.isNotEmpty) {
        _reelixToken = key;
        final ttl = tokenData['expiresInMs'] is num && (tokenData['expiresInMs'] as num) > 60000 ? (tokenData['expiresInMs'] as num).toInt() - 60000 : 18000000;
        _reelixTokenExpiry = DateTime.now().millisecondsSinceEpoch + ttl;
      }
    }
    if (_reelixToken == null) return const [];
    final meta = await getTmdbMetadata(q.id, q.isTv);
    final title = meta.title;
    final year = '${meta.year ?? ''}';
    String endpoint;
    if (q.hasEpisode) {
      final seriesTitle = title.isNotEmpty ? '$title - S${q.season}E${q.episode}' : 'S${q.season}E${q.episode}';
      endpoint = '$base/stream/tv/${q.id}?key=$_reelixToken&title=${Uri.encodeComponent(seriesTitle)}&year=${Uri.encodeComponent(year)}&season=${q.season}&episode=${q.episode}';
    } else {
      endpoint = '$base/stream/movie/${q.id}?key=$_reelixToken&title=${Uri.encodeComponent(title)}&year=${Uri.encodeComponent(year)}';
    }
    final text = await fetchText(endpoint, headers: headers, timeout: const Duration(seconds: 10));
    // parse SSE-style response
    final out = <FoundStream>[];
    final seen = <String>{};
    for (final block in text.split(RegExp(r'\n\s*\n'))) {
      if (block.trim().isEmpty) continue;
      var eventName = 'message';
      var dataStr = '';
      for (final line in block.split('\n')) {
        if (line.startsWith('event:')) eventName = line.substring(6).trim();
        else if (line.startsWith('data:')) dataStr += (dataStr.isEmpty ? '' : '\n') + line.substring(5).trim();
      }
      if (eventName != 'sources' || dataStr.isEmpty) continue;
      try {
        final blk = json.decode(dataStr) as Map<String, dynamic>;
        for (final item in (blk['sources'] as List?) ?? []) {
          var u = item?['url']?.toString().trim();
          if (u == null || u.isEmpty) continue;
          if (u.startsWith('/')) u = '$base$u';
          if (!seen.add(u)) continue;
          var quality = item['quality']?.toString() ?? 'Auto';
          if (quality.toLowerCase() == 'original') quality = '1080p';
          out.add(FoundStream(url: u, server: 'ReeFlix - ${item['name'] ?? blk['provider'] ?? 'Direct'}', quality: quality, type: item['type'] == 'hls' || u.contains('.m3u8') ? 'hls' : 'mp4', headers: headers));
        }
      } catch (_) {}
    }
    return out;
  } catch (_) {
    return const [];
  }
}
