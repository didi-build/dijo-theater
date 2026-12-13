// One anime episode's servers (lib/data/anime/anime_session.dart): the order they're asked in,
// the race to the first answer, each server's state, and the merged subtitles. The servers are
// made up here; nothing goes to the network.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/anime/anilist.dart';
import 'package:vyse_tv/data/anime/anime_session.dart';
import 'package:vyse_tv/data/anime/anime_sources.dart';
import 'package:vyse_tv/data/sources/film_sources/film_sources.dart' show FilmState;
import 'package:vyse_tv/data/sources/sources.dart';
import 'package:vyse_tv/data/subtitles/subtitles.dart';

const show = Anime(id: 1, romaji: 'Test', format: 'TV', year: 2026);

StreamSource src(String server) => StreamSource(url: 'https://$server.test/ep.m3u8', server: server, quality: '1080p', referrer: '', userAgent: '');

SubtitleTrack subOf(String url) => subtitleTrack(url, 'Built in', 'en', url, release: url, format: 'vtt');

/// A server whose answer the test gives when it likes; [asked] counts the requests.
class FakeServer {
  FakeServer(this.name, {this.audio, this.subtitles = false});
  final String name;
  final String? audio;
  final bool subtitles;
  int asked = 0;
  final answer = Completer<AnimeStream?>();

  late final server = AnimeServer(name, (_, _) {
    asked++;
    return answer.future;
  }, note: '', audio: audio, subtitles: subtitles);

  void has({List<SubtitleTrack> subs = const []}) => answer.complete(AnimeStream(src(name), subtitles: subs));
  void hasNot() => answer.complete(null);
}

void main() {
  late List<AnimeStream> found;
  late int changes;

  AnimeSession session(List<FakeServer> servers) {
    found = [];
    changes = 0;
    return AnimeSession(show, 1, servers: [for (final s in servers) s.server], onChange: () => changes++, onFound: found.add);
  }

  group('the order servers are asked in', () {
    final sub1 = FakeServer('sub1'), dub = FakeServer('dub', audio: 'en'), sub2 = FakeServer('sub2');
    final all = [sub1.server, dub.server, sub2.server];
    List<String> names(String audio) => [for (final s in AnimeSession.order(all, audio)) s.name];

    test('no dub picked last: the original-audio servers only', () {
      expect(names(''), ['sub1', 'sub2']);
    });

    test('the dub picked last: the dub first, then the original', () {
      expect(names('en'), ['dub', 'sub1', 'sub2']);
    });

    test('a dub no server has: the original only', () {
      expect(names('de'), ['sub1', 'sub2']);
    });
  });

  test('a server is asked once: its state goes trying, then ready, and its stream is kept', () async {
    final a = FakeServer('a');
    final s = session([a]);
    expect(s.stateOf('a'), FilmState.untried);
    final first = s.resolve(a.server);
    expect(s.stateOf('a'), FilmState.trying);
    a.has();
    expect((await first)?.source.server, 'a');
    expect(s.stateOf('a'), FilmState.ready);
    expect(found.map((f) => f.source.server), ['a']);
    expect(changes, 2);
    await s.resolve(a.server);
    expect(a.asked, 1, reason: 'remembered, not asked again');
  });

  test("a server that doesn't have the episode is dead, and nothing is found", () async {
    final a = FakeServer('a');
    final s = session([a]);
    a.hasNot();
    expect(await s.resolve(a.server), isNull);
    expect(s.stateOf('a'), FilmState.dead);
    expect(found, isEmpty);
  });

  group('the race', () {
    test('the first to answer wins, even one asked later', () async {
      final slow = FakeServer('slow'), quick = FakeServer('quick');
      final s = session([slow, quick]);
      final hit = s.firstHit(audio: '', stop: () => false);
      // the second is asked once the first has had its 2.5 s head start
      await Future<void>.delayed(const Duration(milliseconds: 2600));
      expect(quick.asked, 1);
      quick.has();
      expect((await hit)?.source.server, 'quick');
    });

    test('none has it: null, once every server has answered', () async {
      final a = FakeServer('a'), b = FakeServer('b');
      final s = session([a, b]);
      final hit = s.firstHit(audio: '', stop: () => false);
      a.hasNot();
      await Future<void>.delayed(Duration.zero);
      b.hasNot();
      expect(await hit, isNull);
    });

    test('told to stop: no more servers are asked', () async {
      final a = FakeServer('a'), b = FakeServer('b');
      final s = session([a, b]);
      var stop = false;
      final hit = s.firstHit(audio: '', stop: () => stop);
      stop = true;
      a.hasNot();
      expect(await hit, isNull);
      expect(b.asked, 0);
    });
  });

  test('closed (another episode): a late answer is dropped', () async {
    final a = FakeServer('a');
    final s = session([a]);
    final r = s.resolve(a.server);
    s.close();
    a.has();
    expect(await r, isNull);
    expect(found, isEmpty);
  });

  test('the subtitle sweep asks, once, each subtitle server not yet asked', () async {
    final plain = FakeServer('plain'), subs = FakeServer('subs', subtitles: true);
    final s = session([plain, subs]);
    s.sweepSubtitles();
    s.sweepSubtitles();
    expect(subs.asked, 1);
    expect(plain.asked, 0);
  });

  test("merged subtitles: the playing server's first, then the others', then the extras; each file once", () async {
    final a = FakeServer('a'), b = FakeServer('b');
    final s = session([a, b]);
    a.has(subs: [subOf('a.vtt'), subOf('shared.vtt')]);
    b.has(subs: [subOf('b.vtt'), subOf('shared.vtt')]);
    await s.resolve(a.server);
    await s.resolve(b.server);
    final urls = [for (final t in s.subtitlesFor('b', also: [subOf('site.vtt'), subOf('a.vtt')])) t.url];
    expect(urls, ['b.vtt', 'shared.vtt', 'a.vtt', 'site.vtt']);
  });
}
