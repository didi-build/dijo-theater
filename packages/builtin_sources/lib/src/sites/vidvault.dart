/// The VidVault (vidvault.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';
import 'dart:convert';

import 'package:source_kit/source_kit.dart';

/// vidvault.js (download pages; starts a conversion job when a quality isn't ready)
Future<List<FoundStream>> vidvault(FilmQuery q) async {
  const base = 'https://vidvault.to';
  const ua = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';
  const headers = {
    'User-Agent': ua,
    'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,*/*;q=0.8',
    'Accept-Language': 'en-US,en;q=0.9',
    'Referer': '$base/',
  };
  const playback = {'User-Agent': ua, 'Referer': '$base/'};
  final tv = q.hasEpisode;
  final type = tv ? 'tv' : 'movie';
  String path(String kind, String quality) => tv ? '$base/$kind/$type/${q.id}/${q.season}/${q.episode}/$quality' : '$base/$kind/$type/${q.id}/$quality';
  int qn(String s) => int.tryParse(RegExp(r'^\d+').stringMatch(s) ?? '') ?? 0;

  Future<String?> download(String quality) async {
    try {
      final r = await fetchRaw(path('download-link', quality), headers: {...headers, 'Accept': 'application/json'}, timeout: const Duration(seconds: 4));
      if (r.statusCode >= 300) return null;
      final u = dig(json.decode(r.body), ['url']);
      if (!truthy(u)) return null;
      var clean = '$u'.split('?').first.split('#').first;
      if (!clean.endsWith('.mkv') && !clean.endsWith('.mp4')) clean += '.mkv';
      return clean;
    } catch (_) {
      return null;
    }
  }

  Future<bool> poll(String jobId) async {
    final sw = Stopwatch()..start();
    while (sw.elapsedMilliseconds < 12000) {
      try {
        final r = await fetchRaw('$base/job/$jobId?t=${DateTime.now().millisecondsSinceEpoch}', headers: headers, timeout: const Duration(seconds: 3));
        if (r.statusCode < 300) {
          final st = dig(json.decode(r.body), ['status']);
          if (st == 'done') return true;
          if (st == 'error') return false;
        }
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 600));
    }
    return false;
  }

  try {
    final res = await fetchRaw(tv ? '$base/tv/${q.id}/${q.season}/${q.episode}' : '$base/movie/${q.id}', headers: headers, timeout: const Duration(seconds: 25));
    if (res.statusCode >= 300) return const [];
    final html = res.body;
    final out = <FoundStream>[];
    final seen = <String>{};
    for (final m in RegExp(r'''<div[^>]*class=["'][^"']*quality-item[^"']*["'][^>]*>([\s\S]*?)</div>''', caseSensitive: false).allMatches(html)) {
      final block = m[1]!;
      final um = RegExp(r'''window\.location\.href\s*=\s*['"]([^'"]+)['"]''', caseSensitive: false).firstMatch(block);
      if (um == null) continue;
      final u = um[1]!.trim();
      if (!seen.add(u)) continue;
      final quality = RegExp(r'Download\s*([0-9a-zA-Z]+)', caseSensitive: false).firstMatch(block)?[1]!.trim() ?? 'Auto';
      final size = RegExp(r'<small>\(([^)]+)\)</small>', caseSensitive: false).firstMatch(block)?[1]!.trim() ?? '';
      out.add(FoundStream(url: u, server: 'VidVault - ${quality.toUpperCase()}${size.isEmpty ? '' : ' ($size)'}', quality: quality, type: 'mkv', headers: playback));
    }
    if (out.isNotEmpty) return out..sort((a, b) => qn(b.quality) - qn(a.quality));

    final found = RegExp(r'''id=["']item-([0-9a-zA-Z]+)["']''', caseSensitive: false).allMatches(html).map((m) => m[1]!).toList();
    final qualities = found.isNotEmpty ? found : const ['1080p', '720p', '360p'];
    await Future.wait(qualities.map((quality) async {
      var u = await download(quality);
      if (u == null) {
        try {
          final r = await fetchRaw(path('start-conversion', quality), method: 'POST', headers: headers, timeout: const Duration(seconds: 6));
          if (r.statusCode < 300) {
            final job = dig(json.decode(r.body), ['jobId']);
            if (job == 'existing') {
              u = await download(quality);
            } else if (truthy(job) && await poll('$job')) {
              u = await download(quality);
            }
          }
        } catch (_) {}
      }
      if (u != null && seen.add(u)) out.add(FoundStream(url: u, server: 'VidVault - ${quality.toUpperCase()}', quality: quality, type: 'mkv', headers: playback));
    }));
    return out..sort((a, b) => qn(b.quality) - qn(a.quality));
  } catch (_) {
    return const [];
  }
}
