/// The Rivo scraper, ported from the providers engine (see providers_engine.dart).
library;

import 'dart:async';

import 'package:source_kit/source_kit.dart';

import '../providers_engine.dart';
import '../sdk.dart';

/// Every answer of [jobs], waiting [grace] after the first one that gave something for the rest
/// (the engine's settle-with-grace).
Future<List<T>> _settle<T>(List<Future<T?> Function()> jobs, Duration grace) {
  final out = <T>[];
  final done = Completer<List<T>>();
  if (jobs.isEmpty) return Future.value(out);
  var left = jobs.length;
  Timer? timer;
  for (final job in jobs) {
    job().then((v) {
      if (v != null) {
        out.add(v);
        timer ??= Timer(grace, () {
          if (!done.isCompleted) done.complete(List.of(out));
        });
      }
    }, onError: (_) {}).whenComplete(() {
      if (--left == 0 && !done.isCompleted) {
        timer?.cancel();
        done.complete(List.of(out));
      }
    });
  }
  return done.future;
}

/// Rivo (rivo.st): four servers asked at once, every HLS stream they give, and their subtitles.
Future<List<FoundStream>> rivo(FilmQuery q) async {
  const api = 'https://f.rivo.st/api/source';
  const headers = {'Referer': 'https://f.rivo.st/', 'Origin': 'https://f.rivo.st'};
  final base = q.hasEpisode ? '$api/tv/${q.id}?s=${q.season}&e=${q.episode}&' : '$api/movie/${q.id}?';
  final answers = await _settle<dynamic>([
    for (final server in const [1, 2, 3, 4])
      () async {
        final j = await fetchJson('${base}server=$server', headers: {...headers, 'User-Agent': sdkUA}, timeout: const Duration(seconds: 10));
        final s = dig(j, ['sources']);
        return s is List && s.isNotEmpty ? j : null;
      },
  ], const Duration(milliseconds: 1500));
  final subs = <SubtitleTrack>[];
  final seenSubs = <String>{};
  for (final a in answers) {
    for (final s in (dig(a, ['subtitles']) as List?) ?? const []) {
      final url = dig(s, ['url']);
      if (url is! String || !seenSubs.add(url)) continue;
      final lang = '${dig(s, ['label']) ?? dig(s, ['lang']) ?? ''}';
      subs.add(streamSubtitle(subs.length + 1, 'Rivo', lang, url, format: RegExp(r'\.vtt(\?|$)|format=vtt', caseSensitive: false).hasMatch(url) ? 'vtt' : 'srt'));
    }
  }
  final out = <FoundStream>[];
  final seen = <String>{};
  for (final a in answers) {
    for (final s in (dig(a, ['sources']) as List?) ?? const []) {
      final url = dig(s, ['url']);
      if (url is! String || dig(s, ['kind']) != 'hls' || !seen.add(url)) continue;
      // "1080p (Hindi)": its sound; "(English sub)": subtitles burnt in, the sound is the original
      final label = '${dig(s, ['quality']) ?? ''}';
      final tag = RegExp(r'\(([^)]+)\)\s*$').firstMatch(label)?[1]?.trim();
      final audio = tag == null || RegExp(r'\ssub$', caseSensitive: false).hasMatch(tag) ? null : sourceLanguageName(tag);
      out.add(FoundStream(url: url, server: 'Rivo', label: label.isEmpty ? null : label, type: 'hls', headers: headers, audio: audio, subtitles: subs));
    }
  }
  return out;
}
