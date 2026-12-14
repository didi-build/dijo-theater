// CNO (cno.to), as upstream VyseTV 1.1.x asks it (Vyla SDK 1.39.0): CNO lists the servers it has
// for a title, and each that is a stream is asked; its web players (kind embed) and sealed ones are
// not. Server 21 wants a gate token, made by a script CNO serves (/api/s/21/pass.js), sent as `g=`.
// Here a made-up CNO answers.
import 'dart:convert';

import 'package:builtin_sources/testing.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:source_kit/source_kit.dart';

import 'harness.dart';

const _token = 'zzzzzz.abcdefghijkl.abcdefghijklmnop'; // (its first part says when it ends: far off)

String _master(String size) => '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=5000000,RESOLUTION=$size\n$size/index.m3u8\n';

void main() {
  setUpAll(() => Bed.boot(as: TargetPlatform.windows));
  late FakeRoute route;
  final asked = <Uri>[];
  setUp(() {
    asked.clear();
    route = Bed.http.route;
    Bed.http.route = (method, uri) {
      if (uri.host == 'cno.to' || uri.host.endsWith('.test')) asked.add(uri);
      final page = switch ((method, uri.host, uri.path)) {
        ('GET', 'cno.to', '/api/movie/27205') => FakeReply.json({
            'sources': [
              {'url': '/api/s/3/movie/27205', 'label': 'Alpha'},
              {'url': '/api/s/21/movie/27205', 'label': 'Gate'},
              {'url': 'https://web.test/embed/27205', 'label': 'Web', 'kind': 'embed'},
              {'url': '/api/s/9/movie/27205', 'label': 'Sealed', 'sealed': true},
              {'url': 'https://mirror.test/api/27205', 'label': 'Mirror'},
            ],
          }),
        ('GET', 'cno.to', '/api/tv/1396/episode/1/2') => FakeReply.json({
            'sources': [
              {'url': '/api/s/3/tv/1396/1/2', 'label': 'Alpha'},
            ],
          }),
        ('GET', 'cno.to', '/api/s/3/movie/27205') => FakeReply(200, utf8.encode(_master('1280x720')), type: 'application/vnd.apple.mpegurl'),
        ('GET', 'cno.to', '/api/s/3/tv/1396/1/2') => FakeReply(200, utf8.encode(_master('1920x1080')), type: 'application/vnd.apple.mpegurl'),
        // (only with the gate token)
        ('GET', 'cno.to', '/api/s/21/movie/27205') => uri.queryParameters['g'] == _token
            ? FakeReply(200, utf8.encode(_master('3840x2160')), type: 'application/vnd.apple.mpegurl')
            : FakeReply.json({'error': 'gate'}, status: 403),
        // the script calls the callback it is asked to with the token, as CNO's does
        ('GET', 'cno.to', '/api/s/21/pass.js') =>
          FakeReply(200, utf8.encode('(function(){ window["${uri.queryParameters['c']}"]("$_token"); })();'), type: 'application/javascript'),
        ('GET', 'mirror.test', '/api/27205') => FakeReply.json({'url': 'https://cdn.test/film.mp4', 'quality': '1080p'}),
        _ => null,
      };
      return page ?? (uri.host.endsWith('.test') || uri.host == 'cno.to' ? null : route(method, uri));
    };
  });
  tearDown(() => Bed.http.route = route);

  test('a film: the listed stream servers are asked, not its web players nor a sealed one, best first', () async {
    final found = await cno(const FilmQuery(tmdbId: 27205, isTv: false));
    expect([for (final f in found) f.server], ['Cno - Gate (3840x2160)', 'Cno - Mirror (1080p)', 'Cno - Alpha (1280x720)']);
    final paths = [for (final u in asked) '${u.host}${u.path}'];
    expect(paths, isNot(contains('web.test/embed/27205')));
    expect(paths, isNot(contains('cno.to/api/s/9/movie/27205')));
  });

  test("server 21 is asked with the gate token from CNO's script", () async {
    final found = await cno(const FilmQuery(tmdbId: 27205, isTv: false));
    final gate = asked.where((u) => u.path == '/api/s/21/movie/27205').toList();
    expect(gate, isNotEmpty);
    expect(gate.last.queryParameters['g'], _token);
    expect(found.first.url, 'https://cno.to/api/s/21/movie/3840x2160/index.m3u8', reason: 'its stream, found from the gated answer');
  });

  test("each answer plays with its own server's Referer and Origin", () async {
    final found = await cno(const FilmQuery(tmdbId: 27205, isTv: false));
    final mirror = found.firstWhere((f) => f.server.contains('Mirror'));
    expect(mirror.url, 'https://cdn.test/film.mp4');
    expect(mirror.type, 'mp4');
    expect(mirror.headers, {'Referer': 'https://mirror.test/', 'Origin': 'https://mirror.test'});
    final alpha = found.firstWhere((f) => f.server.contains('Alpha'));
    expect(alpha.headers, {'Referer': 'https://cno.to/', 'Origin': 'https://cno.to'});
  });

  test('an episode: its own listing', () async {
    final found = await cno(const FilmQuery(tmdbId: 1396, isTv: true, season: 1, episode: 2));
    expect([for (final f in found) f.server], ['Cno - Alpha (1920x1080)']);
  });

  test('no listing: nothing, and no server is asked', () async {
    final found = await cno(const FilmQuery(tmdbId: 1, isTv: false));
    expect(found, isEmpty);
    expect(asked.where((u) => u.path.startsWith('/api/s/')), isEmpty);
  });
}
