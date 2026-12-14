// The Sources page's list logic (lib/data/sources/source_list.dart): its filters, its sorts, and
// the order that holds still while addons are still answering.
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/sources/addons.dart';
import 'package:vyse_tv/data/sources/source_list.dart';

const _a = Addon(manifestUrl: 'https://a.test/manifest.json', id: 'a', name: 'A');
const _b = Addon(manifestUrl: 'https://b.test/manifest.json', id: 'b', name: 'B');

AddonStream _s(String name, {String text = '', int? size, String? hash, String? external, Addon addon = _a}) => AddonStream(
  addon: addon,
  url: hash == null ? 'https://cdn.test/$name.mkv' : '',
  text: '$name\n$text',
  name: name,
  sizeBytes: size,
  infoHash: hash,
  external: external,
);

List<String> _names(Iterable<AddonStream> l) => [for (final s in l) s.name];

void main() {
  group('SourceFilters', () {
    final uhd = _s('uhd', text: '4K BluRay', size: 40000000000);
    final fhd = _s('fhd', text: '1080p WEB-DL multi', size: 5000000000);
    final torrent = _s('torrent', text: '720p HDTV', size: 1000000000, hash: 'abc');

    test('lets everything through when nothing is picked', () {
      const f = SourceFilters();
      expect(f.filtered, isFalse);
      expect([uhd, fhd, torrent].where(f.passes), hasLength(3));
    });

    test('each filter keeps only what matches it', () {
      expect(_names([uhd, fhd, torrent].where(const SourceFilters(quality: '1080p').passes)), ['fhd']);
      expect(_names([uhd, fhd, torrent].where(const SourceFilters(source: 'BluRay').passes)), ['uhd']);
      expect(_names([uhd, fhd, torrent].where(const SourceFilters(size: SourceSize.huge).passes)), ['uhd']);
      expect(_names([uhd, fhd, torrent].where(const SourceFilters(kind: SourceKind.p2p).passes)), ['torrent']);
      expect(_names([uhd, fhd, torrent].where(const SourceFilters(language: 'Multi').passes)), ['fhd']);
    });

    test('filters together must all match', () {
      const f = SourceFilters(quality: '1080p', kind: SourceKind.p2p);
      expect([uhd, fhd, torrent].where(f.passes), isEmpty);
    });

    test('the sort is not a filter, and values compare by what they hold', () {
      expect(const SourceFilters(sort: SourceSort.largest).filtered, isFalse);
      expect(const SourceFilters(size: SourceSize.small).filtered, isTrue);
      expect(const SourceFilters(quality: '4K'), const SourceFilters(quality: '4K'));
      expect(const SourceFilters(quality: '4K').hashCode, const SourceFilters(quality: '4K').hashCode);
      expect(const SourceFilters(quality: '4K'), isNot(const SourceFilters(quality: 'SD')));
    });
  });

  group('SourceSize and SourceKind', () {
    test('a size band holds its lower bound but not its upper one, and nothing without a size', () {
      expect(SourceSize.medium.has(_s('x', size: 2000000000)), isTrue);
      expect(SourceSize.medium.has(_s('x', size: 10000000000)), isFalse);
      expect(SourceSize.large.has(_s('x', size: 10000000000)), isTrue);
      expect(SourceSize.small.has(_s('x')), isFalse);
    });

    test('peer to peer is a torrent, instant is anything else', () {
      expect(SourceKind.p2p.has(_s('t', hash: 'abc')), isTrue);
      expect(SourceKind.instant.has(_s('t', hash: 'abc')), isFalse);
      expect(SourceKind.instant.has(_s('h')), isTrue);
    });
  });

  group('sortSources', () {
    final small = _s('small', text: '👤 5', size: 1000000000);
    final big = _s('big', text: '👤 50', size: 9000000000);
    final unknown = _s('unknown');

    test('addon order keeps the order given', () {
      expect(_names(sortSources([big, small, unknown], SourceSort.addon)), ['big', 'small', 'unknown']);
    });

    test('by seeders, size up or size down, with unknowns last', () {
      expect(_names(sortSources([small, unknown, big], SourceSort.seeders)), ['big', 'small', 'unknown']);
      expect(_names(sortSources([small, unknown, big], SourceSort.largest)), ['big', 'small', 'unknown']);
      expect(_names(sortSources([unknown, big, small], SourceSort.smallest)), ['small', 'big', 'unknown']);
    });

    test('by quality, best first', () {
      final sd = _s('sd', text: '480p');
      final uhd = _s('uhd', text: '2160p');
      expect(_names(sortSources([sd, uhd], SourceSort.quality)), ['uhd', 'sd']);
    });

    test('links that open elsewhere go after everything that plays, whatever the sort', () {
      final page = _s('page', text: '👤 999', size: 90000000000, external: 'https://example.test/watch');
      expect(_names(sortSources([page, small], SourceSort.largest)), ['small', 'page']);
      expect(_names(sortSources([page, small], SourceSort.addon)), ['small', 'page']);
    });
  });

  group('StableOrder', () {
    List<String> apply(StableOrder<String> o, Object view, List<String> items) => o.apply(view, items);

    test('an item keeps its place as more come in; newcomers go below, in their given order', () {
      final o = StableOrder<String>((s) => s);
      expect(apply(o, 'v', ['b', 'd']), ['b', 'd']);
      // (a better one arrives: sorted first, but the list does not jump under the user)
      expect(apply(o, 'v', ['a', 'b', 'c', 'd']), ['b', 'd', 'a', 'c']);
    });

    test('another view puts the whole list in its order afresh', () {
      final o = StableOrder<String>((s) => s);
      apply(o, 'v', ['b']);
      apply(o, 'v', ['a', 'b']);
      expect(apply(o, 'w', ['a', 'b']), ['a', 'b']);
    });

    test('reset does the same on the next apply', () {
      final o = StableOrder<String>((s) => s);
      apply(o, 'v', ['b']);
      expect(apply(o, 'v', ['a', 'b']), ['b', 'a']);
      o.reset();
      expect(apply(o, 'v', ['a', 'b']), ['a', 'b']);
    });

    test('an item that is gone leaves the list', () {
      final o = StableOrder<String>((s) => s);
      apply(o, 'v', ['a', 'b', 'c']);
      expect(apply(o, 'v', ['c', 'a']), ['a', 'c']);
    });

    test('items alike in every way are told apart by their turn', () {
      final o = StableOrder<String>((s) => s);
      expect(apply(o, 'v', ['x', 'x']), ['x', 'x']);
      expect(apply(o, 'v', ['x', 'x', 'x']), ['x', 'x', 'x']);
    });

    test('sources are told apart by addon and link', () {
      final one = _s('same');
      final other = _s('same', addon: _b);
      expect(sourceListKey(one), isNot(sourceListKey(other)));
      final o = StableOrder<AddonStream>(sourceListKey);
      expect(o.apply('v', [one, other]), [one, other]);
    });
  });
}
