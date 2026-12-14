// The HLS relay (lib/data/playback/stream_proxy.dart) when a host has a bad moment, ported from
// upstream VyseTV 1.1.0:
//  - a playlist whose first ask fails (a server error, a dropped connection) is asked once more;
//    one that is plainly not there (404) is not;
//  - a piece whose first ask gets a server error is asked once more, unless the player seeked
//    away meanwhile: then it is let go and not asked again;
//  - a host that sends a piece's headers and then nothing never holds the player: after
//    [StreamProxy.stallAfter] the piece is asked for again.
// A made-up video host on this machine stands in for the real ones.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/playback/stream_proxy.dart';
import 'package:vyse_tv/mpv/support/relay_log.dart';

const _playlist = '#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXTINF:4.0,\npiece\n#EXT-X-ENDLIST\n';

void main() {
  late HttpServer host;
  late String base;
  final piece = List<int>.generate(50000, (i) => (i * 7 + 3) & 0xff);
  final asked = <String>[]; // every ask: path, and the Range when there is one
  final held = <Socket>[];
  // how many first asks of each path fail before it answers properly
  var failFirst = <String, int>{};
  var failWith = HttpStatus.internalServerError;
  var failAfter = Duration.zero; // how long a failing ask takes to answer
  var silentFirst = false; // the piece's first ask: headers, then nothing at all

  setUp(() async {
    asked.clear();
    failFirst = {};
    failWith = HttpStatus.internalServerError;
    failAfter = Duration.zero;
    silentFirst = false;
    host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${host.port}';
    host.listen((req) async {
      final res = req.response;
      final path = req.uri.path;
      final range = req.headers.value(HttpHeaders.rangeHeader);
      asked.add(range == null ? path : '$path $range');
      final left = failFirst[path] ?? 0;
      if (left > 0) {
        failFirst[path] = left - 1;
        if (failAfter > Duration.zero) await Future<void>.delayed(failAfter);
        res.statusCode = failWith;
        return res.close();
      }
      switch (path) {
        case '/media.m3u8':
          res.write(_playlist);
        case '/piece':
          final m = RegExp(r'^bytes=(\d+)-(\d*)$').firstMatch(range ?? '');
          if (m != null) {
            final from = int.parse(m[1]!), to = m[2]!.isEmpty ? piece.length - 1 : int.parse(m[2]!);
            res
              ..statusCode = HttpStatus.partialContent
              ..contentLength = to - from + 1
              ..headers.set(HttpHeaders.contentRangeHeader, 'bytes $from-$to/${piece.length}')
              ..add(piece.sublist(from, to + 1));
            break;
          }
          if (silentFirst) {
            silentFirst = false;
            res
              ..statusCode = HttpStatus.ok
              ..contentLength = piece.length;
            final socket = await res.detachSocket(writeHeaders: true);
            await socket.flush();
            held.add(socket); // and sends nothing
            return;
          }
          res
            ..contentLength = piece.length
            ..add(piece);
        default:
          res.statusCode = HttpStatus.notFound;
      }
      await res.close();
    });
  });

  tearDown(() async {
    for (final s in held) {
      s.destroy();
    }
    held.clear();
    StreamProxy.stallAfter = const Duration(seconds: 8);
    await host.close(force: true);
    await StreamProxy.instance.close();
  });

  /// The relay's address for [url] as a piece.
  Future<String> seg(String url) async {
    final wrapped = await StreamProxy.instance.wrap('$base/media.m3u8');
    return wrapped.replaceFirst(RegExp(r'/hls/[^.]+\.m3u8'), '/seg/${base64Url.encode(utf8.encode(url)).replaceAll('=', '')}');
  }

  Future<({int status, List<int> body})> get(String url) async {
    final client = HttpClient();
    try {
      final res = await (await client.getUrl(Uri.parse(url))).close();
      final body = await res.fold<List<int>>([], (all, c) => all..addAll(c));
      return (status: res.statusCode, body: body);
    } finally {
      client.close(force: true);
    }
  }

  group('a playlist', () {
    test('a server error on the first ask: asked once more, and the player gets the playlist', () async {
      failFirst = {'/media.m3u8': 1};
      final got = await get(await StreamProxy.instance.wrap('$base/media.m3u8'));
      expect(got.status, 200);
      expect(utf8.decode(got.body), contains('#EXTINF:4.0'));
      expect(asked.where((a) => a == '/media.m3u8').length, 2);
    });

    test('a server error twice: the player is told it failed', () async {
      failFirst = {'/media.m3u8': 2};
      final got = await get(await StreamProxy.instance.wrap('$base/media.m3u8'));
      expect(got.status, greaterThanOrEqualTo(400));
      expect(asked.where((a) => a == '/media.m3u8').length, 2, reason: 'once more, not again and again');
    });

    test('not there (404): not asked again', () async {
      failFirst = {'/media.m3u8': 1};
      failWith = HttpStatus.notFound;
      final got = await get(await StreamProxy.instance.wrap('$base/media.m3u8'));
      expect(got.status, greaterThanOrEqualTo(400));
      expect(asked.where((a) => a == '/media.m3u8').length, 1);
    });
  });

  group('a piece', () {
    test('a server error on the first ask: asked once more, and the player gets the piece', () async {
      failFirst = {'/piece': 1};
      final got = await get(await seg('$base/piece'));
      expect(got.status, 200);
      expect(got.body, piece);
      expect(asked.where((a) => a.startsWith('/piece')).length, 2);
    });

    test('the player seeked away while the first ask failed: let go, not asked again', () async {
      failFirst = {'/piece': 1};
      failAfter = const Duration(milliseconds: 400);
      RelayLog.instance.start();
      final url = await seg('$base/piece');
      final answer = get(url);
      // (the relay has asked the host, which is slow to fail)
      await Future<void>.delayed(const Duration(milliseconds: 150));
      StreamProxy.instance.seeked();
      final got = await answer;
      expect(got.body, isEmpty);
      expect(asked.where((a) => a.startsWith('/piece')).length, 1, reason: 'the player had moved on from it');
      expect(RelayLog.instance.dropped, 1);
    });

    test('headers, then nothing: after the stall wait it is asked again, and the player gets the piece', () async {
      silentFirst = true;
      StreamProxy.stallAfter = const Duration(milliseconds: 400);
      final got = await get(await seg('$base/piece')).timeout(const Duration(seconds: 10));
      expect(got.status, 200);
      expect(got.body, piece);
      expect(asked.first, '/piece');
      expect(asked.length, greaterThan(1), reason: 'the silent ask was not the last');
    });
  });
}
