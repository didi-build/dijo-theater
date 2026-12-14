// How Search puts its results together (lib/data/catalog/search_results.dart).
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/catalog/search_results.dart';
import 'package:vyse_tv/data/catalog/tmdb.dart';

Media _m(int id, String title, {bool tv = false, String? year, String? addon, String? backdrop = '/b.jpg', int votes = 0}) =>
    Media(id: id, title: title, isTv: tv, year: year, addonId: addon, backdropPath: backdrop, voteCount: votes);

List<String> _titles(List<Media> l) => [for (final m in l) m.title];

String _label(String kind) => kind == 'anime' ? 'Anime' : 'Channels';

void main() {
  group('inTurns', () {
    test('takes one of each in turn, and the rest of the longer after', () {
      expect(inTurns([1, 2, 3], [10]), [1, 10, 2, 3]);
      expect(inTurns(<int>[], [10, 20]), [10, 20]);
      expect(inTurns([1], <int>[]), [1]);
    });
  });

  group('mergeSearchResults', () {
    final dune = _m(1, 'Dune', year: '2021');
    final office = _m(2, 'The Office', tv: true, year: '2005');

    test("addon films and shows join TMDB's rows, in turn with them", () {
      final r = mergeSearchResults(
        [dune, _m(3, 'Dune: Part Two', year: '2024')],
        [office],
        [('movie', _m(0, 'Dune Drifter', year: '2020', addon: 'tt1')), ('series', _m(0, 'Dune Prophecy', tv: true, addon: 'tt2'))],
        labelOf: _label,
      );
      expect(_titles(r.movies), ['Dune', 'Dune Drifter', 'Dune: Part Two']);
      expect(_titles(r.shows), ['The Office', 'Dune Prophecy']);
      expect(r.others, isEmpty);
    });

    test('a title TMDB found comes once: by key, or by title, year and kind', () {
      final r = mergeSearchResults(
        [dune],
        [],
        [
          ('movie', _m(0, 'DUNE!', year: '2021', addon: 'tt9')), // same title once punctuation and case go
          ('movie', _m(0, 'Dune', year: '1984', addon: 'tt8')), // another year: another film
          ('series', _m(0, 'Dune', year: '2021', tv: true, addon: 'tt7')), // a show, not the film
        ],
        labelOf: _label,
      );
      expect([for (final m in r.movies) m.year], ['2021', '1984']);
      expect(_titles(r.shows), ['Dune']);
    });

    test('two addons finding the same title keep the first', () {
      final r = mergeSearchResults([], [], [('movie', _m(0, 'Heat', year: '1995', addon: 'a')), ('movie', _m(0, 'Heat', year: '1995', addon: 'b'))], labelOf: _label);
      expect([for (final m in r.movies) m.addonId], ['a']);
    });

    test('other kinds get rows of their own, named, in the order first found', () {
      final r = mergeSearchResults(
        [],
        [],
        [('channel', _m(0, 'News 24', addon: 'c1')), ('anime', _m(0, 'Frieren', addon: 'a1')), ('channel', _m(0, 'Sport 1', addon: 'c2'))],
        labelOf: _label,
      );
      expect([for (final (label, _) in r.others) label], ['Channels', 'Anime']);
      expect(_titles(r.others[0].$2), ['News 24', 'Sport 1']);
      expect(_titles(r.others[1].$2), ['Frieren']);
    });
  });

  group('topSearchResult', () {
    test('an exact title beats a closer start, which beats a mere mention, whatever the votes', () {
      final exact = _m(1, 'Heat', votes: 10);
      final starts = _m(2, 'Heathers', votes: 50000);
      final mentions = _m(3, 'In the Heat of the Night', votes: 90000);
      expect(topSearchResult('heat', [mentions, starts, exact], []), exact);
      expect(topSearchResult('heat', [mentions, starts], []), starts);
    });

    test('among equal matches, the most voted wins', () {
      final a = _m(1, 'Heat', votes: 100), b = _m(2, 'Heat', tv: true, votes: 5000);
      expect(topSearchResult('Heat', [a], [b]), b);
    });

    test('only titles with a backdrop, from the first six of each row', () {
      final noArt = _m(1, 'Heat', backdrop: null, votes: 99999);
      final seventh = _m(7, 'Heat', votes: 99999);
      final films = [noArt, for (var i = 2; i <= 6; i++) _m(i, 'Other $i'), seventh];
      expect(topSearchResult('heat', films, [])?.title, startsWith('Other'));
      expect(topSearchResult('heat', [noArt], []), isNull);
    });
  });
}
