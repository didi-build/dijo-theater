// What a portal's browser lists (lib/data/live_tv/portal_listing.dart).
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/live_tv/portal_listing.dart';
import 'package:vyse_tv/models/iptv/iptv_models.dart';

IptvStream _s(String id, String name, String cat) => IptvStream(streamId: id, name: name, icon: '', categoryId: cat, containerExt: 'ts', kind: 'live');

List<String> _names(Iterable<IptvStream> l) => [for (final s in l) s.name];

final _news = _s('1', 'BBC News', 'news');
final _cnn = _s('2', 'CNN', 'news');
final _sport = _s('3', 'Sky Sports', 'sport');
final _all = [_news, _cnn, _sport];

void main() {
  test('every way of saying "all categories"', () {
    for (final id in [null, '', 'all', '*']) {
      expect(isAllCategory(id), isTrue, reason: '$id');
    }
    expect(isAllCategory('news'), isFalse);
  });

  test('counts in words, one and many, per section', () {
    expect(countedStreams(IptvSection.live, 1), '1 channel');
    expect(countedStreams(IptvSection.vod, 2), '2 movies');
    expect(countedStreams(IptvSection.series, 1), '1 series');
    expect(countedStreams(IptvSection.live, 12400), '12,400 channels');
    expect(sectionNoun(IptvSection.vod), 'movies');
  });

  group('filterStreams', () {
    test('the open category, or all of them', () {
      expect(_names(filterStreams(_all, categoryId: 'news')), ['BBC News', 'CNN']);
      expect(_names(filterStreams(_all, categoryId: 'all')), ['BBC News', 'CNN', 'Sky Sports']);
    });

    test('the favorites instead of a category', () {
      expect(_names(filterStreams(_all, categoryId: 'news', favorite: (s) => s == _sport)), ['Sky Sports']);
    });

    test('the search, any case, spaces trimmed', () {
      expect(_names(filterStreams(_all, query: '  sky ')), ['Sky Sports']);
      expect(_names(filterStreams(_all, categoryId: 'news', query: 'n')), ['BBC News', 'CNN']);
    });

    test('only the working ones, when asked', () {
      expect(_names(filterStreams(_all, working: (s) => s.streamId != '2')), ['BBC News', 'Sky Sports']);
    });
  });

  test('sortStreams: as the portal gives them, A to Z, Z to A, any case', () {
    final l = [_sport, _s('4', 'abc', 'x'), _news];
    expect(_names(sortStreams(l, ChannelSort.portal)), ['Sky Sports', 'abc', 'BBC News']);
    expect(_names(sortStreams(l, ChannelSort.az)), ['abc', 'BBC News', 'Sky Sports']);
    expect(_names(sortStreams(l, ChannelSort.za)), ['Sky Sports', 'BBC News', 'abc']);
  });

  test('countStreams: per category, and the favorites when asked', () {
    final c = countStreams(_all, favorite: (s) => s.categoryId == 'news');
    expect(c.byCategory, {'news': 2, 'sport': 1});
    expect(c.favorites, 2);
    expect(countStreams(_all).favorites, 0);
  });

  group('portalCategories', () {
    const cats = [IptvCategory(id: 'sport', name: 'Sport'), IptvCategory(id: 'news', name: 'news'), IptvCategory(id: 'kids', name: 'Kids')];
    const counts = {'news': 2, 'sport': 1};

    List<String> names(List<({String id, String name, int count})> l) => [for (final c in l) c.name];

    test('Favorites and All first, then the portal order, leaving out the empty ones', () {
      final l = portalCategories(cats, counts, allLabel: 'All channels', allCount: 3, favorites: 1);
      expect(names(l), ['Favorites', 'All channels', 'Sport', 'news']);
      expect([for (final c in l) c.count], [1, 3, 1, 2]);
      expect(l.first.id, favoritesCategoryId);
      expect(l[1].id, '');
    });

    test('no Favorites entry when none is given (films and series)', () {
      expect(names(portalCategories(cats, counts, allLabel: 'All movies', allCount: 3)), ['All movies', 'Sport', 'news']);
    });

    test('before the counts are known every category shows', () {
      expect(names(portalCategories(cats, const {}, allLabel: 'All', allCount: 0)), ['All', 'Sport', 'news', 'Kids']);
    });

    test('A to Z, any case, and the search narrows every entry', () {
      expect(names(portalCategories(cats, counts, allLabel: 'All channels', allCount: 3, az: true)), ['All channels', 'news', 'Sport']);
      expect(names(portalCategories(cats, counts, allLabel: 'All channels', allCount: 3, favorites: 0, query: ' NEW ')), ['news']);
    });

    test("realCategoryCount leaves out Favorites and All", () {
      final l = portalCategories(cats, counts, allLabel: 'All channels', allCount: 3, favorites: 1);
      expect(realCategoryCount(l.map((c) => c.id)), 2);
    });
  });
}
