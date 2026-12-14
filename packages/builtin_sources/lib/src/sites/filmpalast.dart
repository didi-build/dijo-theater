/// The FilmPalast scraper, ported from the providers engine (see providers_engine.dart).
library;

import 'dart:async';
import 'dart:convert';

import 'package:source_kit/source_kit.dart';

import '../providers_engine.dart';

/// FilmPalast (filmpalast.to, German): its page for the title, played from VidSonic, VOE or
/// FireStream.
Future<List<FoundStream>> filmpalast(FilmQuery q) async {
  const base = 'https://filmpalast.to';
  const ua = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';
  const headers = {'User-Agent': ua, 'Referer': '$base/'};
  final meta = await getTmdbMetadata(q.id, q.isTv);
  final title = meta.title;
  if (title.isEmpty) return const [];
  String norm(String s) => s.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');
  final want = norm(title);
  final epTail = RegExp(r'-s(\d+)e(\d+)$', caseSensitive: false);
  String two(int? n) => '${n ?? 1}'.padLeft(2, '0');
  final suffix = '-s${two(q.season)}e${two(q.episode)}';
  String? slug;
  try {
    final r = await fetchJson('$base/autocomplete.php',
        method: 'POST',
        headers: {...headers, 'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8', 'X-Requested-With': 'XMLHttpRequest'},
        body: 'term=${Uri.encodeComponent(title)}',
        timeout: const Duration(seconds: 8));
    final list = (dig(r, [q.isTv ? 'series' : 'movies']) as List?) ?? const [];
    // (the engine fell back to its first suggestion, whatever it was: not here)
    final hit = list.where((i) => norm('${dig(i, ['title']) ?? ''}') == want).firstOrNull ?? list.where((i) => norm('${dig(i, ['title']) ?? ''}').contains(want)).firstOrNull;
    final url = dig(hit, ['url']);
    if (url is String && url.isNotEmpty) {
      final s = url.replaceFirst(RegExp(r'^/stream/'), '');
      slug = q.isTv ? '${s.replaceFirst(epTail, '')}$suffix' : s;
    }
  } catch (_) {}
  if (slug == null) {
    try {
      final html = await fetchText('$base/search/title/${Uri.encodeComponent(title)}', headers: headers, timeout: const Duration(seconds: 8));
      final slugs = {for (final m in RegExp(r'href="(?:https?:)?//filmpalast\.to/stream/([^"/?#]+)"', caseSensitive: false).allMatches(html)) m[1]!};
      if (q.isTv) {
        final shows = {for (final s in slugs.where(epTail.hasMatch)) s.replaceFirst(epTail, '')};
        final show = shows.where((s) => norm(s) == want).firstOrNull;
        if (show != null) slug = '$show$suffix';
      } else {
        slug = slugs.where((s) => !epTail.hasMatch(s) && norm(s) == want).firstOrNull;
      }
    } catch (_) {}
  }
  if (slug == null) return const [];
  final page = await fetchText('$base/stream/$slug', headers: headers, timeout: const Duration(seconds: 10));
  Iterable<String> both(RegExp plain, RegExp attr) => {...plain.allMatches(page).map((m) => m[0]!), ...attr.allMatches(page).map((m) => m[1]!)};
  final fire = both(RegExp(r'https?://firestream\.(?:to|site)/e/[a-zA-Z0-9_-]+'), RegExp(r'data-player-url="([^"]*firestream[^"]*)"', caseSensitive: false)).take(2);
  final voes = both(RegExp(r'https?://(?:voe\.sx|v0e\.pw|teresapoliticallearn\.com)/[a-zA-Z0-9_/-]+'), RegExp(r'data-player-url="([^"]*voe[^"]*)"', caseSensitive: false)).take(3);
  final sonic = {for (final m in RegExp(r'https?://vidsonic\.net/e/[a-z0-9]+', caseSensitive: false).allMatches(page)) m[0]!}.take(2);

  FoundStream found(String url, Map<String, String> h) => FoundStream(url: url, server: 'FilmPalast', type: 'hls', headers: h, audio: 'German');
  for (final s in sonic) {
    try {
      final html = await fetchText(s, headers: headers, timeout: const Duration(seconds: 8));
      // its address as hex pairs, split by |, written backwards
      final hex = RegExp(r"const _0x1 = '([0-9a-f|]+)'").firstMatch(html)?[1]?.split('|').join();
      if (hex == null) continue;
      final text = String.fromCharCodes([for (var i = 0; i + 1 < hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)]).split('').reversed.join();
      if (text.startsWith('http')) return [found(text, const {})];
    } catch (_) {}
  }
  for (final v in voes) {
    try {
      final url = await voeLink(v, headers);
      if (url != null) return [found(url, const {'Referer': 'https://voe.sx/', 'User-Agent': ua})];
    } catch (_) {}
  }
  for (final f in fire) {
    try {
      final id = f.split('/e/')[1].split(RegExp('[?#]')).first;
      final html = await fetchText('https://firestream.to/e/$id?parent_ref=', headers: {'User-Agent': ua, 'Referer': '$base/'}, timeout: const Duration(seconds: 8));
      final blob = RegExp(r'id="token-blob"[^>]*>(.*?)</', dotAll: true).firstMatch(html)?[1]?.trim() ?? '';
      if (blob.isEmpty) continue;
      final r = await fetchJson('https://firestream.to/api/videos/${Uri.encodeComponent(id)}/resolve',
          method: 'POST', headers: {'User-Agent': ua, 'Content-Type': 'application/json', 'Referer': 'https://firestream.to/e/$id?parent_ref='}, body: json.encode({'blob': blob}), timeout: const Duration(seconds: 8));
      final url = dig(r, ['signedVideoUrl']);
      if (url is String && url.startsWith('http')) return [found(url, const {})];
    } catch (_) {}
  }
  return const [];
}
