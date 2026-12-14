/// The Cyneva (cyneva.js) scraper, ported from the Vyla SDK by upstream VyseTV (1.1.0, batch 2).
library;

import 'dart:async';
import 'dart:convert';

import 'package:source_kit/source_kit.dart';

Future<List<FoundStream>> cyneva(FilmQuery q) async {
  const apiBase = 'https://api.cyneva.space';
  const origin = 'https://cyneva.space';
  const ua = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/137.0.0.0 Safari/537.36';
  final sseUrl = q.hasEpisode
      ? '$apiBase/api/v1/streams/tv/${q.id}/sse?season=${q.season}&episode=${q.episode}&lang=en&mode=balanced&hevc=1'
      : '$apiBase/api/v1/streams/movie/${q.id}/sse?lang=en&mode=balanced&hevc=1';
  try {
    final res = await fetchRaw(sseUrl, headers: {'User-Agent': ua, 'Accept': 'text/event-stream', 'Origin': origin, 'Referer': '$origin/'}, timeout: const Duration(seconds: 20));
    if (res.statusCode >= 300) return const [];
    final body = res.body;
    List<dynamic> latestSources = [];
    var currentEvent = '';
    for (final line in body.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) { currentEvent = ''; continue; }
      if (trimmed.startsWith('event:')) { currentEvent = trimmed.substring(6).trim(); continue; }
      if (trimmed.startsWith('data:')) {
        final jsonStr = trimmed.substring(5).trim();
        if (jsonStr.isEmpty) continue;
        try {
          final data = json.decode(jsonStr);
          if (data is Map && data['sources'] is List && (data['sources'] as List).isNotEmpty) {
            latestSources = data['sources'] as List;
          }
        } catch (_) {}
        if (currentEvent == 'complete') break;
      }
    }
    if (latestSources.isEmpty) return const [];
    final out = <FoundStream>[];
    final seen = <String>{};
    for (final src in latestSources) {
      var rawUrl = src?['url'] as String?;
      if (rawUrl == null) continue;
      Map<String, String> headers = {'User-Agent': ua, 'Referer': '$origin/', 'Origin': origin};
      // unwrap JWT tokens in relative URLs
      if (!rawUrl.startsWith('http')) {
        try {
          final full = Uri.parse(apiBase).resolve(rawUrl);
          final token = full.queryParameters['token'];
          if (token != null && token.contains('.')) {
            final parts = token.split('.');
            if (parts.length > 1) {
              final payload = json.decode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
              if (payload is Map && payload['u'] is String && (payload['u'] as String).startsWith('http')) {
                rawUrl = payload['u'] as String;
                if (payload['h'] is Map) {
                  headers = {'User-Agent': ua, ...Map.from(payload['h']).map((k, v) => MapEntry('$k', '$v'))};
                }
              }
            }
          }
          if (!rawUrl.startsWith('http')) rawUrl = full.toString();
        } catch (_) { continue; }
      }
      if (!seen.add(rawUrl)) continue;
      final quality = src['quality']?.toString() ?? (src['resolution'] != null ? '${src['resolution']}p' : 'Auto');
      final kind = src['kind']?.toString();
      final t = kind == 'mp4' ? 'mp4' : (kind == 'dash' || rawUrl.contains('.mpd') ? 'dash' : (rawUrl.contains('.mp4') ? 'mp4' : 'hls'));
      out.add(FoundStream(url: rawUrl, server: 'Cyneva - ${src['serverName'] ?? src['providerLabel'] ?? src['providerId'] ?? 'Direct'}', quality: quality, type: t, headers: headers));
    }
    return out;
  } catch (_) {
    return const [];
  }
}
