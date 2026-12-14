/// The CineSrc (cinesrc.js) scraper, ported from the Vyla SDK.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:source_kit/source_kit.dart';

/// cinesrc.js — two-stage proof-of-work challenge with enc-dec.app.
const _cinesrcApi = 'https://enc-dec.app/api';

const _cinesrcUA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.37 (KHTML, like Gecko) Chrome/137.0.0.0 Safari/537.37';

int _csU32(int x) => x & 0xFFFFFFFF;

int _csRotl(int x, int n) {
  final s = n & 31;
  return _csU32((x << s) | ((x & 0xFFFFFFFF) >>> (32 - s)));
}

int _csImul(int a, int b) {
  final ah = (a >>> 16) & 0xffff;
  final al = a & 0xffff;
  final bh = (b >>> 16) & 0xffff;
  final bl = b & 0xffff;
  return _csU32(((ah * bl + al * bh) << 16) + al * bl);
}

const _csK = [
  0x46C6C721, 0x4230C311, 0x18223A1D, 0x56389BA7,
  0xD4A87103, 0x07CB9E2F, 0x73085F9D, 0xD2396A1F,
  0x23AE5ADD, 0x4646C48F, 0x0F4E0903, 0x808F5F31,
  0x953D4E07, 0x7E238FFF, 0x634595DF, 0xCB5E4301,
];

const _csSchedules = [
  [0, 7, 6, 3, 2, 1, 5, 4, 0, 2, 4, 6, 5, 1, 7, 3],
  [5, 2, 1, 3, 0, 4, 6, 7, 4, 1, 0, 7, 3, 6, 5, 2],
  [4, 0, 2, 1, 5, 7, 6, 3, 2, 6, 0, 7, 4, 3, 5, 1],
  [5, 4, 7, 0, 2, 3, 1, 6, 5, 1, 4, 0, 7, 2, 3, 6],
  [4, 7, 0, 2, 1, 6, 5, 3, 6, 1, 3, 2, 0, 7, 4, 5],
  [0, 7, 2, 6, 3, 4, 5, 1, 6, 5, 0, 2, 7, 1, 4, 3],
  [0, 4, 5, 3, 1, 7, 2, 6, 3, 7, 5, 6, 1, 0, 2, 4],
  [7, 6, 0, 4, 2, 5, 1, 3, 7, 5, 3, 4, 2, 6, 0, 1],
];

const _csPerms = [
  [3, 5, 1, 0, 2, 4],
  [2, 0, 4, 5, 3, 1],
  [1, 4, 5, 3, 0, 2],
  [2, 0, 1, 5, 4, 3],
  [4, 2, 1, 0, 3, 5],
  [5, 0, 2, 1, 3, 4],
  [4, 5, 1, 0, 3, 2],
  [4, 0, 3, 5, 1, 2],
];

Uint8List _csB64dec(String s) {
  var fixed = s.replaceAll('-', '+').replaceAll('_', '/');
  while (fixed.length % 4 != 0) { fixed += '='; }
  return base64.decode(fixed);
}

/// Runs in its own isolate: this is seconds of hashing.
String _solveStage1(Map<String, dynamic> challenge1, String seed) {
  final c = _csB64dec(challenge1['w'] as String);
  final view = ByteData.sublistView(c);
  final mode = c[21];
  final diffVal = c[22];
  final varIdx = c[23];
  final rnd = c[24];
  final mB = c[25];
  final sI = c[26];
  final pI = c[27];

  final w0 = view.getUint32(0, Endian.little);
  final w1 = view.getUint32(4, Endian.little);
  final w2 = view.getUint32(8, Endian.little);
  final w3 = view.getUint32(12, Endian.little);
  final w = [w0, w1, w2, w3];

  final size = 1 << mB;
  final s = Uint32List(size);
  var x = _csU32(w[varIdx & 3] ^ _csK[sI] ^ _csImul(_csK[8 + sI], varIdx + 1));
  var y = _csU32(w[(varIdx + 1) & 3] ^ _csK[15 - sI]);

  for (var i = 0; i < size; i++) {
    x = _csU32(w[(i + sI) & 3] + x + _csImul(_csK[(i + varIdx) & 15], i + 1));
    x = _csU32(x ^ (x << 13));
    x = _csU32(x ^ (x >>> 17));
    x = _csU32(x ^ (x << 5));
    y = _csRotl(_csU32(_csImul(_csK[(i + 9) & 15], i + 3) ^ y ^ x), i + varIdx + sI);
    s[i] = _csU32(_csImul(_csK[(i + 5) & 15], i ^ varIdx) ^ _csRotl(w[(i + varIdx) & 3], i + sI) ^ x ^ y);
  }

  final seedBytes = Uint8List(seed.length ~/ 2);
  for (var i = 0; i < seedBytes.length; i++) {
    seedBytes[i] = int.parse(seed.substring(i * 2, i * 2 + 2), radix: 16);
  }

  final msg = Uint8List(88);
  msg.setRange(24, 24 + 16, c.sublist(0, 16));
  final cfg = mB ^ 0x6B29;
  msg[48] = 4;
  msg[49] = mode;
  msg[50] = varIdx;
  msg[51] = sI;
  msg[52] = pI;
  msg[53] = rnd;
  msg[54] = cfg & 0xff;
  msg[55] = cfg >> 8;
  msg.setRange(56, 56 + seedBytes.length, seedBytes);

  final mask = size - 1;
  final sch = _csSchedules[sI];
  final perm = _csPerms[pI];

  for (var n = 0; ; n++) {
    final lo = n & 0xFFFFFFFF;
    final hi = n >> 32;

    var ma = _csU32(w[0] ^ _csK[varIdx] ^ lo);
    var mb = _csU32(_csRotl(lo, varIdx + 7) ^ w[2]);
    var mc = _csU32(w[1] ^ _csK[8 + sI] ^ hi);
    var md = _csU32(_csRotl(lo ^ hi, sI + 11) ^ w[3]);
    var me = _csU32(_csK[sI + varIdx] ^ lo ^ hi);
    var mf = _csU32(_csK[15 - varIdx] ^ w[sI & 3]);

    for (var r = 0; r < rnd; r++) {
      final i1 = _csU32(_csRotl(mb, r + 1) ^ _csImul(_csK[r & 15], mf) ^ me ^ ma) & mask;
      final v1 = s[i1];
      final i2 = _csU32(_csRotl(me, varIdx + r + 3) ^ _csImul(_csK[(r + 7) & 15], md) ^ mc ^ v1) & mask;
      final op = sch[r];

      if (op == 0) {
        ma = _csRotl(_csU32(ma + md + v1), 5);
        mc = _csU32(_csImul(mc ^ mf ^ ma, 1187432225) + mb);
      } else if (op == 1) {
        mb = _csRotl(mc ^ me ^ mb ^ v1, 11);
        md = _csU32(_csImul(mb ^ ma, 1110491921) + md);
      } else if (op == 2) {
        mc = _csRotl(_csU32(mc + mb + v1), 17);
        ma = _csU32(_csImul(md ^ mf ^ mc, 404896285) ^ ma);
      } else if (op == 3) {
        md = _csRotl(ma ^ md ^ v1, 23);
        mb = _csU32(_csImul(mc ^ me ^ md, 1446550439) + mb);
      } else if (op == 4) {
        ma = _csU32(_csImul(ma ^ me ^ v1, 0xD4A87103) + _csRotl(mb, 7));
        md = _csU32(_csRotl(_csU32(mc + mf + ma), 13) ^ md);
      } else if (op == 5) {
        mc = _csU32(_csImul(_csU32(mc + mf + v1), 130784815) ^ _csRotl(md, 9));
        mb = _csU32(_csRotl(ma ^ me ^ mc, 19) + mb);
      } else if (op == 6) {
        mb = _csU32(_csImul(mb ^ mf ^ v1, 1929928605) + _csRotl(ma, 3));
        mc = _csU32(_csRotl(_csU32(md + me + mb), 15) ^ mc);
      } else {
        md = _csU32(_csImul(_csU32(md + me + v1), 0xD2396A1F) ^ _csRotl(mc, 21));
        ma = _csU32(_csRotl(mb ^ mf ^ md, 27) + ma);
      }

      final v2 = s[i2];
      if (((mf ^ r ^ v1) & 1) == 0) {
        mf = _csRotl(_csU32(v2 + mf + ma), r + 5);
        me = _csU32(_csImul(_csK[8 + op], v2 ^ me ^ mf) + md);
      } else {
        me = _csRotl(v2 ^ me ^ mb, r + 9);
        mf = _csU32(_csImul(_csK[(op + 11) & 15], _csU32(v2 + mf + me)) ^ mc);
      }
    }

    final mArr = [ma, mc, mb, md, mf, me];
    final v = [for (final idx in perm) mArr[idx]];

    final msgView = ByteData.sublistView(msg);
    msgView.setUint32(0, v[0], Endian.little);
    msgView.setUint32(4, v[1], Endian.little);
    msgView.setUint32(8, v[2], Endian.little);
    msgView.setUint32(12, v[3], Endian.little);
    msgView.setUint32(16, v[4], Endian.little);
    msgView.setUint32(20, v[5], Endian.little);
    msgView.setUint32(40, lo, Endian.little);
    msgView.setUint32(44, hi, Endian.little);

    final hashBytes = crypto.sha256.convert(msg).bytes;
    final b = diffVal ~/ 8;
    final rBits = diffVal % 8;
    var ok = true;
    for (var i = 0; i < b; i++) {
      if (hashBytes[i] != 0) { ok = false; break; }
    }
    if (ok && (rBits == 0 || (hashBytes[b] >> (8 - rBits)) == 0)) {
      return 'm4.${n.toRadixString(16)}';
    }
  }
}

/// Off the UI isolate; each closure holds only its own arguments.
Future<String> _offStage1(Map<String, dynamic> c, String seed) => Isolate.run(() => _solveStage1(c, seed));

Future<String> _offStage2(Map<String, dynamic> d) => Isolate.run(() => _solveStage2(d));

/// Runs in its own isolate, like stage 1.
String _solveStage2(Map<String, dynamic> data) {
  final pack = (data['pack'] as List).cast<String>();
  final target = pack[0].split('').reversed.join();
  final salt = pack[3].split('').reversed.join();
  final r = pack[4].split('').reversed.join();

  String b64decStr(String s) {
    var fixed = s.replaceAll('-', '+').replaceAll('_', '/');
    while (fixed.length % 4 != 0) { fixed += '='; }
    return utf8.decode(base64.decode(fixed));
  }

  final body = b64decStr(r.split('.')[1]);
  final payload = b64decStr(body.split('.')[1]);
  final difficulty = ((json.decode(payload) as Map<String, dynamic>)['d'] as num).toInt();
  final width = (difficulty + 3) ~/ 4;
  final limit = 1 << difficulty;

  for (var counter = 0; counter < limit; counter++) {
    final key = counter.toRadixString(16).padLeft(width, '0');
    final digest = crypto.sha256.convert(utf8.encode('$salt$key')).toString();
    if (digest == target) return key;
  }
  throw Exception('no solution found');
}

Future<List<FoundStream>> cinesrc(FilmQuery q) async {
  const api = _cinesrcApi;
  final isTv = q.hasEpisode;
  final type = isTv ? 'tv' : 'movie';
  final url = isTv
      ? 'https://cinesrc.st/embed/tv/${q.id}?s=${q.season}&e=${q.episode}'
      : 'https://cinesrc.st/embed/movie/${q.id}';

  final headers = {
    'Origin': 'https://cinesrc.st',
    'Referer': 'https://cinesrc.st/',
    'Content-Type': 'text/plain;charset=UTF-8',
    'User-Agent': _cinesrcUA,
  };

  final fields = [type, q.id, if (isTv) '${q.season}' else null, if (isTv) '${q.episode}' else null];
  final encoded = base64Url.encode(utf8.encode(json.encode(fields))).replaceAll('=', '');

  try {
    final bootstrap = await fetchJson('https://cinesrc.st/api/c/bootstrap',
        method: 'POST', headers: {...headers, 'x-cs-q': encoded}, body: '{}');

    final cookies = {
      'x-cs-b': '20261014-a',
      'x-cs-q': encoded,
      'x-cs-r': '${bootstrap['r']}',
      'x-cs-p': '${bootstrap['p']}',
    };

    final challenge1 = await fetchJson('https://cinesrc.st/api/c/issue',
        headers: {...headers, ...cookies}) as Map<String, dynamic>;

    final seedRes = await fetchJson('$api/enc-cinesrc',
        method: 'POST',
        headers: {'Content-Type': 'application/json'},
        body: json.encode({
          'data': {'url': url, 'user_agent': headers['User-Agent'], 'challenge_data': challenge1},
          'type': 'seed',
        }));
    final seedData = seedRes['result'] as Map<String, dynamic>;
    final solution1 = await _offStage1(challenge1, seedData['seed'] as String);

    final challenge2 = await fetchJson('https://cinesrc.st/api/c/stage2/issue',
        headers: {...headers, ...cookies}) as Map<String, dynamic>;
    final solution2 = await _offStage2(challenge2);

    final encryptRes = await fetchJson('$api/enc-cinesrc',
        method: 'POST',
        headers: {'Content-Type': 'application/json'},
        body: json.encode({
          'data': {
            'url': url,
            'user_agent': headers['User-Agent'],
            'challenge_data': {
              'stage1': {'challenge': challenge1, 'solution': solution1},
              'stage2': {'challenge': challenge2, 'solution': solution2},
            },
            'state': seedData['state'],
          },
          'type': 'encrypt',
        }));

    final encData = encryptRes['result'] as Map<String, dynamic>;
    final token = '${encData['token']}::c3::${cookies['x-cs-r']}';
    final nextActions = encData['headers'] as Map<String, dynamic>;

    final providersText = await fetchText(url,
        method: 'POST',
        headers: {...headers, ...cookies, 'Next-Action': '${nextActions['getProviderList']}'},
        body: json.encode([]));

    List<dynamic>? providers;
    for (final rawLine in providersText.split('\n')) {
      final ci = rawLine.indexOf(':');
      if (ci != -1) {
        final candidate = rawLine.substring(ci + 1).trim();
        if (candidate.startsWith('[') && candidate.endsWith(']')) {
          try { providers = json.decode(candidate) as List; break; } catch (_) {}
        }
      }
    }
    if (providers == null || providers.isEmpty) return const [];

    for (final providerObj in providers) {
      final provider = providerObj['id'];
      final streamPayload = [
        q.id,
        isTv ? 'show' : type,
        isTv ? '${q.season}' : r'$undefined',
        isTv ? '${q.episode}' : r'$undefined',
        token,
        provider,
      ];

      String streamRes;
      try {
        streamRes = await fetchText(url,
            method: 'POST',
            headers: {...headers, ...cookies, 'Next-Action': '${nextActions['getStream']}'},
            body: json.encode(streamPayload));
      } catch (_) { continue; }

      if (streamRes.contains('"status":500') || streamRes.contains('invalid_challenge') || streamRes.length < 10) continue;

      dynamic decryptRes;
      try {
        decryptRes = await fetchJson('$api/dec-cinesrc',
            method: 'POST',
            headers: {'Content-Type': 'application/json'},
            body: json.encode({'text': streamRes, 'state': encData['state']}));
      } catch (_) { continue; }

      if (dig(decryptRes, ['status']) != 200 || !truthy(dig(decryptRes, ['result']))) continue;

      var resultData = decryptRes['result'];
      if (resultData is String) {
        try { resultData = json.decode(resultData); } catch (_) {}
      }

      String? streamUrl;
      if (resultData is Map) {
        if (resultData['url'] is List) {
          streamUrl = dig(resultData, ['url', 0, 'url']) as String?;
        } else if (resultData['url'] is String) {
          streamUrl = resultData['url'] as String;
        } else if (resultData['file'] is String) {
          streamUrl = resultData['file'] as String;
        } else if (resultData['sources'] is List) {
          streamUrl = dig(resultData, ['sources', 0, 'url']) as String?;
        }
      }

      if (streamUrl != null) {
        if (streamUrl.startsWith('/')) streamUrl = 'https://cinesrc.st$streamUrl';
        final rHeaders = (resultData is Map && resultData['headers'] is Map)
            ? (resultData['headers'] as Map).map((k, v) => MapEntry('$k', '$v'))
            : const {'Referer': 'https://cinesrc.st/', 'Origin': 'https://cinesrc.st'};
        return [FoundStream(
          url: streamUrl,
          server: 'CineSrc - ${providerObj['name'] ?? provider}',
          quality: 'Auto',
          type: streamUrl.contains('.m3u8') ? 'hls' : 'mp4',
          headers: rHeaders,
        )];
      }
    }
    return const [];
  } catch (_) {
    return const [];
  }
}
