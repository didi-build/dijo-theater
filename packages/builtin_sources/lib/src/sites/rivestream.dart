/// The RiveStream (rivestream.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';
import 'dart:convert';

import 'package:source_kit/source_kit.dart';

import '../sdk.dart';

const _cArray = [
  '4Z7lUo', 'gwIVSMD', 'PLmz2elE2v', 'Z4OFV0', 'SZ6RZq6Zc', 'zhJEFYxrz8', 'FOm7b0', 'axHS3q4KDq', 'o9zuXQ', '4Aebt', //
  'wgjjWwKKx', 'rY4VIxqSN', 'kfjbnSo', '2DyrFA1M', 'YUixDM9B', 'JQvgEj0', 'mcuFx6JIek', 'eoTKe26gL', 'qaI9EVO1rB', '0xl33btZL',
  '1fszuAU', 'a7jnHzst6P', 'wQuJkX', 'cBNhTJlEOf', 'KNcFWhDvgT', 'XipDGjST', 'PCZJlbHoyt', '2AYnMZkqd', 'HIpJh', 'KH0C3iztrG',
  'W81hjts92', 'rJhAT', 'NON7LKoMQ', 'NMdY3nsKzI', 't4En5v', 'Qq5cOQ9H', 'Y9nwrp', 'VX5FYVfsf', 'cE5SJG', 'x1vj1',
  'HegbLe', 'zJ3nmt4OA', 'gt7rxW57dq', 'clIE9b', 'jyJ9g', 'B5jXjMCSx', 'cOzZBZTV', 'FTXGy', 'Dfh1q1', 'ny9jqZ2POI',
  'X2NnMn', 'MBtoyD', 'qz4Ilys7wB', '68lbOMye', '3YUJnmxp', '1fv5Imona', 'PlfvvXD7mA', 'ZarKfHCaPR', 'owORnX', 'dQP1YU',
  'dVdkx', 'qgiK0E', 'cx9wQ', '5F9bGa', '7UjkKrp', 'Yvhrj', 'wYXez5Dg3', 'pG4GMU', 'MwMAu', 'rFRD5wlM',
];

int _shl(int a, int b) => toInt32(toInt32(a) << (b & 31));

int _ushr(int a, int b) => toUint32(a) >> (b & 31);

/// Number.prototype.toString(16) of an int32, then padStart(8, '0') (a negative keeps its '-').
String _hex8(int v) => (v < 0 ? '-${(-v).toRadixString(16)}' : v.toRadixString(16)).padLeft(8, '0');

String _riveInner(String s) {
  var t = 0;
  for (var n = 0; n < s.length; n++) {
    final r = s.codeUnitAt(n);
    t = toUint32(r + _shl(t, 6) + _shl(t, 16) - t);
    final i = toUint32(_shl(t, n % 5) | _ushr(t, 32 - (n % 5)));
    t = toInt32(t ^ toUint32(i ^ (_shl(r, n % 7) | _ushr(r, 8 - (n % 7)))));
    t = toUint32(t + toInt32(_ushr(t, 11) ^ _shl(t, 3)));
  }
  t = toInt32(t ^ _ushr(t, 15));
  t = toUint32((65535 & t) * 49842 + _shl((_ushr(t, 16) * 49842) & 65535, 16));
  t = toInt32(t ^ _ushr(t, 13));
  t = toUint32((65535 & t) * 40503 + _shl((_ushr(t, 16) * 40503) & 65535, 16));
  t = toInt32(t ^ _ushr(t, 16));
  return _hex8(t);
}

String _riveOuter(String s) {
  var n = toInt32(3735928559 ^ s.length);
  for (var e = 0; e < s.length; e++) {
    final r = s.codeUnitAt(e);
    final rXor = (toInt32(131 * e + 89) ^ _shl(r, e % 5)) & 255;
    final r2 = r ^ rXor;
    n = toInt32(toUint32(_shl(n, 7) | _ushr(n, 25)) ^ r2);
    final idx = (65535 & n) * 60205;
    final o2 = _shl(_ushr(n, 16) * 60205, 16);
    n = toUint32(idx + o2);
    n = toInt32(n ^ _ushr(n, 11));
  }
  n = toInt32(n ^ _ushr(n, 15));
  n = toUint32((65535 & n) * 49842 + _shl(_ushr(n, 16) * 49842, 16));
  n = toInt32(n ^ _ushr(n, 13));
  n = toUint32((65535 & n) * 40503 + _shl(_ushr(n, 16) * 40503, 16));
  n = toInt32(n ^ _ushr(n, 16));
  n = toUint32((65535 & n) * 10196 + _shl(_ushr(n, 16) * 10196, 16));
  return _hex8(toInt32(n ^ _ushr(n, 15)));
}

/// rivestream.js generateRiveSecretKey
String riveSecretKey(String? e) {
  if (e == null) return 'rive';
  try {
    final r = e;
    final String t;
    final int n;
    final num_ = num.tryParse(r);
    if (num_ == null) {
      final sum = r.codeUnits.fold<int>(0, (a, c) => a + c);
      t = _cArray[sum % _cArray.length];
      n = (sum % r.length) ~/ 2;
    } else {
      final i = num_.toInt();
      t = _cArray[i % _cArray.length];
      n = (i % r.length) ~/ 2;
    }
    return base64.encode(utf8.encode(_riveOuter(_riveInner(r.substring(0, n) + t + r.substring(n)))));
  } catch (_) {
    return 'topSecret';
  }
}

Future<List<FoundStream>> rivestream(FilmQuery q) async {
  const defaults = ['apex', 'pulse', 'solstice', 'quasar', 'horizon', 'primevids', 'flowcast', 'asiacloud', 'citadel', 'hindicast', 'guru'];
  final movie = !q.hasEpisode;
  final key = riveSecretKey(q.id);
  final referer = movie
      ? 'https://www.rivestream.app/watch?type=movie&id=${q.id}'
      : 'https://www.rivestream.app/watch?type=tv&id=${q.id}&season=${q.season}&episode=${q.episode}';
  List<dynamic> services;
  try {
    final res = await fetchJson('https://www.rivestream.app/api/backendfetch?requestID=VideoProviderServices&secretKey=${Uri.encodeComponent(riveSecretKey(null))}',
        headers: const {'User-Agent': sdkUA, 'Referer': 'https://www.rivestream.app/', 'Accept': 'application/json, text/plain, */*'}, timeout: const Duration(seconds: 6));
    final d = dig(res, ['data']);
    services = d is List && d.isNotEmpty ? d : defaults;
  } catch (_) {
    services = defaults;
  }
  Future<List<FoundStream>> one(String service) async {
    try {
      final cb = service == 'primevids' || service == 'citadel' ? '&cb=${DateTime.now().millisecondsSinceEpoch ~/ 3000000}' : '';
      final params = movie
          ? 'requestID=movieVideoProvider&id=${q.id}&service=$service$cb&secretKey=${Uri.encodeComponent(key)}'
          : 'requestID=tvVideoProvider&id=${q.id}&season=${q.season}&episode=${q.episode}&service=$service$cb&secretKey=${Uri.encodeComponent(key)}';
      final res = await fetchJson('https://www.rivestream.app/api/backendfetch?$params',
          headers: {'User-Agent': sdkUA, 'Referer': referer, 'Accept': 'application/json, text/plain, */*'}, timeout: const Duration(seconds: 10));
      final sources = dig(res, ['data', 'sources']);
      if (sources is! List) return const [];
      return [
        for (final item in sources)
          if (truthy(dig(item, ['url'])))
            FoundStream(
              url: '${item['url']}',
              server: 'Rive (${firstTruthy([item['source']]) ?? service})',
              quality: '${firstTruthy([item['quality']]) ?? 'Auto'}',
              type: () {
                final f = '${item['format'] ?? ''}'.toLowerCase(), u = '${item['url']}'.toLowerCase();
                return f == 'hls' || f == 'm3u8' || u.contains('.m3u8') || u.contains('.txt') ? 'hls' : 'mp4';
              }(),
              headers: {'User-Agent': sdkUA, 'Referer': referer},
            ),
      ];
    } catch (_) {
      return const [];
    }
  }

  final all = await Future.wait(services.map((s) => one('$s')));
  return [for (final l in all) ...l];
}
