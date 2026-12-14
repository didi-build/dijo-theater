/// The CNO (cno.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math';

import 'package:flutter_js/flutter_js.dart';
import 'package:source_kit/source_kit.dart';

import '../sdk.dart';

/// What a CNO server answers with: a list of the same film in several sizes (4K, 1080p, 720p,
/// 480p), best first. The stream that plays is the first, as cno.js has it; the others used to
/// be thrown away here, which left a 4K link with no smaller size to switch to, and nothing
/// lighter than 4K for the subtitle sync to listen to. [qualities] is every size listed (empty
/// when there is only one).
({String? url, String quality, List<({String label, String url})> qualities}) cnoStream(String raw, String base) {
  final lines = raw.split('\n');
  String abs(String u) => u.startsWith('/') ? '$base$u' : u;
  String? streamUrl;
  var quality = 'Auto';
  final sizes = <({String label, String url})>[];
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i].trim();
    if (!line.startsWith('#EXT-X-STREAM-INF:')) continue;
    final m = RegExp(r'RESOLUTION=(\d+)x(\d+)').firstMatch(line);
    if (m != null && streamUrl == null) quality = '${m[1]}x${m[2]}';
    final next = i + 1 < lines.length ? lines[i + 1].trim() : '';
    if (next.isEmpty || next.startsWith('#')) continue;
    streamUrl ??= abs(next);
    if (m == null) continue;
    final label = qualityLabel(int.parse(m[1]!), int.parse(m[2]!));
    if (sizes.every((s) => s.label != label)) sizes.add((label: label, url: abs(next)));
  }
  streamUrl ??= lines.map((l) => l.trim()).where((l) => l.isNotEmpty && !l.startsWith('#')).map(abs).firstOrNull;
  // (only a list that has the playing stream in it and something else to offer)
  final listed = sizes.length > 1 && sizes.any((s) => s.url == streamUrl);
  return (url: streamUrl, quality: quality, qualities: listed ? sizes : const []);
}

// --- CNO gate token (SDK 1.39.0 `getGateToken` / `extractGateToken`) ---
// Server 21 needs `&g=<token>` where the token comes from `/api/s/21/pass.js`.
// The SDK runs the script in a sandboxed vm with fake browser globals; the script
// calls a JSONP callback with the token. If execution fails, the token is regex-extracted.
final _cnoGateRe = RegExp(r'^[0-9a-z]{6,8}\.[\w-]{12}\.[\w-]{16}$');
final _cnoGateInline = RegExp(r'[0-9a-z]{6,8}\.[\w-]{12}\.[\w-]{16}');
String _cnoGateToken = '';
int _cnoGateExpires = 0;
Completer<String>? _cnoGateInFlight;

int _parseCnoGateExpiry(String token) {
  final first = token.split('.').first;
  return first.isEmpty ? 0 : (int.tryParse(first, radix: 36) ?? 0);
}

String _extractCnoGateToken(String script, String cb) {
  // Run the script in QuickJS with a minimal browser sandbox, the same way the SDK does.
  // The script calls `window[cb](token)`.
  JavascriptRuntime? rt;
  try {
    rt = (Platform.isAndroid || Platform.isLinux || Platform.isWindows)
        ? QuickJsRuntime2(timeout: 2000)
        : getJavascriptRuntime(xhr: false);
    // Build a sandbox: navigator, location, document stubs.
    rt.evaluate('''
var __token = "";
var navigator = {
  userAgent: "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/137.0.0.0 Safari/537.36",
  language: "en-US",
  languages: ["en-US", "en"],
  platform: "Win32"
};
var location = {
  protocol: "https:",
  host: "cno.to",
  hostname: "cno.to",
  origin: "https://cno.to",
  href: "https://cno.to/"
};
var document = {
  nodeType: 9,
  nodeName: "#document",
  documentElement: { nodeType: 1, nodeName: "HTML", tagName: "HTML" },
  head: { nodeType: 1, nodeName: "HEAD", tagName: "HEAD" },
  body: { nodeType: 1, nodeName: "BODY", tagName: "BODY" },
  createElement: function(tag) {
    var upper = String(tag || "").toUpperCase();
    return {
      nodeType: 1, tagName: upper, nodeName: upper,
      childNodes: [], children: [], style: {},
      canPlayType: function() { return ""; },
      setAttribute: function() {},
      getAttribute: function() { return null; }
    };
  },
  createTextNode: function() { return { nodeType: 3, nodeName: "#text" }; }
};
globalThis["$cb"] = function(val) { if (typeof val === "string") __token = val; };
var window = globalThis;
var self = globalThis;
var top = globalThis;
var parent = globalThis;
var setTimeout = function() { return 0; };
var clearTimeout = function() {};
''');
    rt.evaluate(script);
    final result = rt.evaluate('__token');
    final token = result.isError ? '' : result.stringResult;
    if (_cnoGateRe.hasMatch(token)) return token;
  } catch (_) {}
  finally { rt?.dispose(); }
  // Fallback: regex the token out of the script text.
  final m = _cnoGateInline.firstMatch(script);
  return (m != null && _cnoGateRe.hasMatch(m[0]!)) ? m[0]! : '';
}

Future<String> _getCnoGateToken() async {
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  if (_cnoGateToken.isNotEmpty && _cnoGateExpires - now > 3600) return _cnoGateToken;
  if (_cnoGateInFlight != null) return _cnoGateInFlight!.future;
  _cnoGateInFlight = Completer<String>();
  try {
    const base = 'https://cno.to';
    final headers = <String, String>{
      'Accept': 'application/json, text/plain, */*',
      'Referer': '$base/',
      'Origin': base,
      'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/137.0.0.0 Safari/537.36',
    };
    for (final path in ['/api/s/21/pass.js', '/api/s/21/pass.txt']) {
      final cb = '__p${Random().nextInt(0x7fffffff).toRadixString(36)}';
      final ts = DateTime.now().millisecondsSinceEpoch.toRadixString(36);
      final url = '$base$path?c=$cb&_=$ts';
      try {
        final res = await fetchRaw(url, headers: headers, timeout: const Duration(seconds: 8));
        if (res.statusCode >= 300 || res.body.isEmpty) continue;
        final token = _extractCnoGateToken(res.body, cb);
        if (_cnoGateRe.hasMatch(token)) {
          _cnoGateToken = token;
          _cnoGateExpires = _parseCnoGateExpiry(token);
          _cnoGateInFlight!.complete(token);
          return token;
        }
      } catch (_) {}
    }
    _cnoGateInFlight!.complete('');
    return '';
  } catch (_) {
    _cnoGateInFlight!.complete('');
    return '';
  } finally {
    _cnoGateInFlight = null;
  }
}

/// cno.js (SDK 1.39.0): CNO lists the servers it has for the title (`/api/movie/<id>`,
/// `/api/tv/<id>/episode/<s>/<e>`), and each one that is a stream is asked: not its web players
/// (kind embed, other sites' pages) and not a sealed one. The answers come back best first.
/// Server 21 needs a gate token from `/api/s/21/pass.js`, fetched and cached by `_getCnoGateToken`.
Future<List<FoundStream>> cno(FilmQuery q) async {
  const base = 'https://cno.to';
  Map<String, String> headersFor(String origin) => {
    'Accept': 'application/json, text/plain, */*',
    'Referer': '$origin/',
    'Origin': origin,
    'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/137.0.0.0 Safari/537.36',
  };
  final metaUrl = q.hasEpisode ? '$base/api/tv/${q.id}/episode/${q.season}/${q.episode}' : '$base/api/movie/${q.id}';
  final dynamic meta;
  try {
    meta = await fetchJson(metaUrl, headers: headersFor(base), timeout: const Duration(seconds: 10));
  } catch (_) {
    return const [];
  }
  final listed = dig(meta, ['sources']);
  if (listed is! List) return const [];
  final candidates = [
    for (final s in listed)
      if (s is Map && truthy(s['url']) && s['kind'] != 'embed' && s['sealed'] != true) s,
  ];

  final needsGate = candidates.any((s) => '${s['url']}'.contains('/api/s/21/'));
  final gateToken = needsGate ? await _getCnoGateToken() : '';

  Future<FoundStream?> one(Map item, int i) async {
    try {
      var target = Uri.parse(base).resolve('${item['url']}');
      if (target.path.contains('/api/s/21/') && gateToken.isNotEmpty) {
        target = target.replace(queryParameters: {...target.queryParameters, 'g': gateToken});
      }
      final origin = target.origin;
      final label = '${firstTruthy([item['label']]) ?? 'Server ${i + 1}'}';
      final play = {'Referer': '$origin/', 'Origin': origin};
      final res = await fetchRaw('$target', headers: headersFor(origin), timeout: const Duration(seconds: 8));
      final raw = res.body;
      if (res.statusCode >= 300 || raw.isEmpty || raw.contains('"error":')) return null;
      if (raw.contains('#EXTM3U')) {
        final (:url, :quality, :qualities) = cnoStream(raw, origin);
        // the sound in playlists of its own: the master whole, or a quality plays silent
        if (hlsAudioIsSeparate(raw)) {
          return FoundStream(url: '$target', server: 'Cno - $label ($quality)', quality: quality, type: 'hls', headers: play);
        }
        if (url != null) {
          String abs(String u) => '${target.resolve(u)}';
          return FoundStream(
            url: abs(url),
            server: 'Cno - $label ($quality)',
            quality: quality,
            type: 'hls',
            headers: play,
            qualities: [for (final s in qualities) (label: s.label, url: abs(s.url))],
          );
        }
      }
      final js = json.decode(raw);
      final u = js is Map ? firstTruthy([js['url'], js['file'], js['stream']]) : null;
      if (u is String && u.startsWith('http')) {
        final qy = '${firstTruthy([js['quality']]) ?? 'Auto'}';
        return FoundStream(url: u, server: 'Cno - $label ($qy)', quality: qy, type: u.contains('.m3u8') ? 'hls' : 'mp4', headers: play);
      }
    } catch (_) {}
    return null;
  }

  final found = (await Future.wait([for (var i = 0; i < candidates.length; i++) one(candidates[i], i)])).nonNulls.toList();
  found.sort((a, b) => _cnoWeight(b.quality).compareTo(_cnoWeight(a.quality)));
  return found;
}

/// cno.js getQualityWeight: how high a quality is, from '3840x2160', '1080p' or '4K'.
int _cnoWeight(String quality) {
  final s = quality.toLowerCase();
  if (s.contains('2160') || s.contains('4k')) return 2160;
  if (s.contains('1440') || s.contains('2k')) return 1440;
  if (s.contains('1080')) return 1080;
  if (s.contains('720')) return 720;
  if (s.contains('480')) return 480;
  if (s.contains('360')) return 360;
  final m = RegExp(r'(\d+)x(\d+)').firstMatch(s);
  if (m != null) return max(int.parse(m[2]!), (int.parse(m[1]!) * 9 / 16).round());
  final p = RegExp(r'(\d+)p').firstMatch(s);
  return p != null ? int.parse(p[1]!) : 1;
}
