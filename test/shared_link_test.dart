// The stream a watch party's host shares with the room (lib/data/party/shared_link.dart): what
// the host writes, and what a guest's device reads back from it.
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/party/shared_link.dart';
import 'package:vyse_tv/data/sources/sources.dart';

StreamSource src(String url, {Map<String, String> headers = const {}, List<({String label, String url})> qualities = const [], bool hls = true}) =>
    StreamSource(url: url, server: 'Debrid', quality: '1080p', referrer: 'https://site.test/', userAgent: 'UA/1', headers: headers, hls: hls, audio: 'English', qualities: qualities);

void main() {
  test('a guest reads back what the host wrote', () {
    final sent = src(
      'https://cdn.test/film.m3u8',
      headers: {'Origin': 'https://site.test'},
      qualities: [(label: '720p', url: 'https://cdn.test/720.m3u8')],
    );
    final got = SharedLink.decode(SharedLink.encode(sent))!;
    expect(got.url, sent.url);
    expect(got.server, 'Debrid');
    expect(got.quality, '1080p');
    expect(got.referrer, sent.referrer);
    expect(got.userAgent, sent.userAgent);
    expect(got.headers, sent.headers);
    expect(got.hls, isTrue);
    expect(got.audio, 'English');
    expect(got.qualities, sent.qualities);
  });

  test('a file that is not a playlist stays one', () {
    expect(SharedLink.decode(SharedLink.encode(src('https://cdn.test/film.mkv', hls: false)))!.hls, isFalse);
  });

  group("guests find their own when the host's link is only the host's", () {
    for (final url in ['http://127.0.0.1:8090/stream', 'http://localhost/x.m3u8', 'http://[::1]:9000/a', 'file:///films/a.mkv', 'magnet:?xt=urn:btih:abc']) {
      test(url, () => expect(SharedLink.encode(src(url)), SharedLink.own));
    }
  });

  test('too big for the room: the other qualities go first, then the link itself', () {
    final many = [for (var i = 0; i < 4; i++) (label: '$i', url: 'https://cdn.test/${'q' * 800}$i.m3u8')];
    final trimmed = SharedLink.encode(src('https://cdn.test/film.m3u8', qualities: many));
    expect(trimmed['url'], 'https://cdn.test/film.m3u8');
    expect(trimmed.containsKey('qualities'), isFalse);
    expect(SharedLink.encode(src('https://cdn.test/${'x' * 3000}.m3u8')), SharedLink.own);
  });

  test('only four other qualities are shared', () {
    final six = [for (var i = 0; i < 6; i++) (label: '$i', url: 'https://cdn.test/$i.m3u8')];
    expect(SharedLink.decode(SharedLink.encode(src('https://cdn.test/a.m3u8', qualities: six)))!.qualities, hasLength(4));
  });

  test('nothing to play: no link, the host\'s own, or no url in it', () {
    expect(SharedLink.decode(null), isNull);
    expect(SharedLink.decode(SharedLink.own), isNull);
    expect(SharedLink.decode({'url': ''}), isNull);
  });

  test('an older or odd link still reads: defaults for what is missing', () {
    final got = SharedLink.decode({'url': 'https://cdn.test/a.m3u8', 'headers': {'X-Num': 1}, 'qualities': ['junk', {'label': 'hd'}]})!;
    expect(got.server, 'Host');
    expect(got.quality, '');
    expect(got.hls, isTrue);
    expect(got.headers, {'X-Num': '1'});
    expect(got.qualities, isEmpty);
  });
}
