import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:pointycastle/export.dart' as pc;
import 'package:source_kit/source_kit.dart';

/// Shared pieces of the film/TV scrapers ported from the Vyla SDK (`src/utils/helpers.js`).
/// Each scraper keeps its JS logic; these are the helpers they lean on. The generic HTTP and
/// JSON ones (fetchRaw, fetchJson, dig…) are in source_kit.

/// The app's HTTP client, its subtitle maker and its quality names ([SourceHost]), under the
/// names the scrapers were written against.
http.Client get netClient => sourceHost.client;

SubtitleTrack streamSubtitle(int n, String provider, String rawLang, String url, {String format = 'vtt', Map<String, String> headers = const {}}) =>
    sourceHost.streamSubtitle(n, provider, rawLang, url, format: format, headers: headers);

String qualityLabel(int width, int height) => sourceHost.qualityLabel(width, height);

const uaList = [
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36',
  'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15',
  'Mozilla/5.0 (X11; Linux x86_64; rv:125.0) Gecko/20100101 Firefox/125.0',
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:124.0) Gecko/20100101 Firefox/124.0',
];
final _rng = Random();
String getUA() => uaList[_rng.nextInt(uaList.length)];

/// Whether an HLS master playlist keeps its sound in playlists of their own (one per language).
/// A quality's playlist from such a master is a silent picture.
bool hlsAudioIsSeparate(String master) => RegExp(r'#EXT-X-MEDIA:[^\n]*TYPE=AUDIO[^\n]*URI=').hasMatch(master);

/// The variants of an HLS master playlist [text] fetched from [master] (anizone.js / vidly.js
/// resolveHlsVariants). Null when it isn't a master.
///
/// Not in the JS: when the sound is in playlists of its own, the master is handed back whole,
/// as one stream, under its best quality. The JS returns each quality's playlist, which plays
/// with no sound at all; whole, the player still picks the quality from it and every language
/// in it shows up as an audio track.
List<({String url, String quality})>? hlsVariantsOf(String text, String master, {bool bandwidth = false, bool Function(String)? skip}) {
  if (!text.contains('#EXTM3U') || !text.contains('#EXT-X-STREAM-INF')) return null;
  final cut = master.split('?').first.lastIndexOf('/');
  final baseUrl = master.substring(0, cut + 1);
  final lines = text.split('\n').map((l) => l.trim()).toList();
  final out = <({String url, String quality})>[];
  var best = 0;
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (!line.startsWith('#EXT-X-STREAM-INF:')) continue;
    var quality = 'Auto';
    final m = RegExp(r'RESOLUTION=\d+x(\d+)', caseSensitive: false).firstMatch(line);
    if (m != null) {
      quality = '${m[1]}p';
      final h = int.parse(m[1]!);
      if (h > best) best = h;
    } else if (bandwidth) {
      final b = RegExp(r'BANDWIDTH=(\d+)', caseSensitive: false).firstMatch(line);
      if (b != null) {
        final bw = int.parse(b[1]!);
        quality = bw > 3000000 ? '1080p' : (bw > 1800000 ? '960p' : (bw > 1200000 ? '720p' : (bw > 800000 ? '640p' : '480p')));
      }
    }
    final next = i + 1 < lines.length ? lines[i + 1] : '';
    if (next.isNotEmpty && !next.startsWith('#')) {
      if (skip != null && skip(next)) continue;
      out.add((url: next.startsWith('http') ? next : '$baseUrl$next', quality: quality));
    }
  }
  if (out.isEmpty) return null;
  if (hlsAudioIsSeparate(text)) return [(url: master, quality: best > 0 ? '${best}p' : 'Auto')];
  return out;
}
/// helpers.js resolveImdbId.
Future<String> resolveImdbId(String id, bool isTv) async {
  if (id.startsWith('tt')) return id;
  final meta = await getTmdbMetadata(id, isTv);
  return meta.imdbId ?? 'tt$id';
}

/// helpers.js slugify.
String slugify(String? text) {
  if (text == null || text.isEmpty) return '';
  return _stripAccents(text.toLowerCase()).replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-|-$'), '');
}

/// helpers.js cleanTitle.
String cleanTitle(String? text) {
  if (text == null || text.isEmpty) return '';
  return text.toLowerCase().replaceAll(RegExp(r'\(\d{4}\)'), '').replaceAll(RegExp(r'[^a-z0-9]'), '').trim();
}

const _accents = {
  'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a', 'ç': 'c', 'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', //
  'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i', 'ñ': 'n', 'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o', 'ù': 'u',
  'ú': 'u', 'û': 'u', 'ü': 'u', 'ý': 'y', 'ÿ': 'y',
};
String _stripAccents(String s) => s.split('').map((c) => _accents[c] ?? c).join();

/// The SDK's `isTv = Boolean(s && e)` paths: `tv/{id}/{s}/{e}` or `movie/{id}`.
String sePath(FilmQuery q, String tvPrefix, String moviePrefix) =>
    q.hasEpisode ? '$tvPrefix/${q.id}/${q.season}/${q.episode}' : '$moviePrefix/${q.id}';

/// helpers.js scrapeVidcoreFamily (VidCore, VidFast, VidUp): stages through enc-dec.app.
Future<List<FoundStream>> scrapeVidcoreFamily(FilmQuery q, {required String baseUrl, required String apiName, required String serverLabel}) async {
  final targetUrl = q.hasEpisode ? '$baseUrl/tv/${q.id}/${q.season}/${q.episode}/' : '$baseUrl/movie/${q.id}';
  final ua = getUA();
  final baseHeaders = {'User-Agent': ua, 'Referer': '$baseUrl/', 'X-Requested-With': 'XMLHttpRequest'};
  try {
    final pageRes = await fetchRaw(targetUrl, headers: {'User-Agent': ua}, timeout: const Duration(seconds: 10));
    if (pageRes.statusCode >= 300) return const [];
    final match = RegExp(r'\\"(?:en|token)\\":\\"(.*?)\\"').firstMatch(pageRes.body);
    if (match == null || (match[1] ?? '').isEmpty) return const [];
    final enToken = match[1]!;

    final s1 = await fetchJson('https://enc-dec.app/api/enc-$apiName?text=${Uri.encodeComponent(enToken)}&stage=1', timeout: const Duration(seconds: 8));
    if (dig(s1, ['status']) != 200 || !truthy(dig(s1, ['result', 'stage1']))) return const [];
    final token1 = '${dig(s1, ['result', 'token'])}';
    final stage1Url = '${dig(s1, ['result', 'stage1'])}';

    final post1 = await fetchRaw(stage1Url, method: 'POST', headers: {...baseHeaders, 'X-CSRF-Token': token1}, timeout: const Duration(seconds: 10));
    if (post1.statusCode >= 300) return const [];

    final s2 = await fetchJson('https://enc-dec.app/api/enc-$apiName?text=${Uri.encodeComponent(post1.body)}&stage=2', timeout: const Duration(seconds: 8));
    if (dig(s2, ['status']) != 200 || !truthy(dig(s2, ['result', 'servers']))) return const [];
    final serversUrl = '${dig(s2, ['result', 'servers'])}';
    final streamBaseUrl = '${dig(s2, ['result', 'stream'])}';
    final currentHeaders = {...baseHeaders, 'X-CSRF-Token': '${dig(s2, ['result', 'token'])}'};

    final serversRes = await fetchRaw(serversUrl, method: 'POST', headers: currentHeaders, timeout: const Duration(seconds: 10));
    if (serversRes.statusCode >= 300) return const [];
    final dec = await fetchJson('https://enc-dec.app/api/dec-$apiName',
        method: 'POST', headers: {'Content-Type': 'application/json'}, body: json.encode({'text': serversRes.body}), timeout: const Duration(seconds: 8));
    if (dig(dec, ['status']) != 200 || dig(dec, ['result']) is! List) return const [];

    final all = <FoundStream>[];
    for (final server in dig(dec, ['result']) as List) {
      if (!truthy(dig(server, ['data']))) continue;
      try {
        final enc = await fetchRaw('$streamBaseUrl/${server['data']}', method: 'POST', headers: currentHeaders, timeout: const Duration(seconds: 8));
        if (enc.statusCode >= 300) continue;
        final d = await fetchJson('https://enc-dec.app/api/dec-$apiName',
            method: 'POST', headers: {'Content-Type': 'application/json'}, body: json.encode({'text': enc.body}), timeout: const Duration(seconds: 8));
        if (dig(d, ['status']) != 200 || !truthy(dig(d, ['result']))) continue;
        final r = d['result'];
        final url = r is String ? r : firstTruthy([dig(r, ['url']), dig(r, ['file'])]);
        if (url is String && url.startsWith('http')) {
          final name = firstTruthy([server['name'], server['title']]);
          all.add(FoundStream(
            url: url,
            server: '$serverLabel - ${name ?? 'Server'}',
            label: '${name ?? serverLabel}',
            type: url.contains('.m3u8') ? 'hls' : 'mp4',
            headers: {'User-Agent': ua, 'Referer': '$baseUrl/'},
          ));
        }
      } catch (_) {}
    }
    return all;
  } catch (_) {
    return const [];
  }
}

// ── shared by more than one site (sites/) ──

int toInt32(int x) => ((x & 0xFFFFFFFF) ^ 0x80000000) - 0x80000000;

int toUint32(int x) => x & 0xFFFFFFFF;

int qualityNumber(String q) => int.tryParse(RegExp(r'\d+').stringMatch(q) ?? '') ?? 0;

/// The variants of an HLS master playlist (anizone.js / vidly.js resolveHlsVariants).
Future<List<({String url, String quality})>?> hlsVariants(String master, Map<String, String> headers, Duration timeout, {bool bandwidth = false, bool Function(String)? skip}) async {
  try {
    return hlsVariantsOf(await fetchText(master, headers: headers, timeout: timeout), master, bandwidth: bandwidth, skip: skip);
  } catch (_) {
    return null;
  }
}

/// AES-CBC with PKCS7 padding.
Uint8List aesCbcDecrypt(Uint8List key, Uint8List iv, Uint8List data) {
  final c = pc.PaddedBlockCipherImpl(pc.PKCS7Padding(), pc.CBCBlockCipher(pc.AESEngine()))
    ..init(false, pc.PaddedBlockCipherParameters<pc.ParametersWithIV<pc.KeyParameter>, Null>(pc.ParametersWithIV(pc.KeyParameter(key), iv), null));
  return c.process(data);
}

int qualityWeight(String q) {
  final s = q.toLowerCase();
  if (s.contains('4k') || s.contains('2160')) return 2160;
  final m = RegExp(r'\d+').firstMatch(s);
  return m == null ? 0 : int.parse(m[0]!);
}

dynamic tryJson(String body) {
  try {
    return json.decode(body);
  } catch (_) {
    return null;
  }
}
