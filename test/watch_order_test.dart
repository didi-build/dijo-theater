// The watch order of a show with films and specials (design/watch-order-locked-spec.md): blocks
// of episodes that end where a film or special fits, by date.
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/catalog/tmdb.dart';
import 'package:vyse_tv/screens/details/watch_order.dart';
import 'package:vyse_tv/screens/player/player_episodes.dart';

EpisodeInfo _ep(int s, int n, DateTime aired, [String name = '']) => EpisodeInfo(s, n, name.isEmpty ? 'E$n' : name, '', null, 24, aired);

void main() {
  // Season 1: 12 weekly episodes from Jan 2020; Season 2: 12 from Jan 2022
  final s1 = [for (var i = 1; i <= 12; i++) _ep(1, i, DateTime(2020, 1, 1).add(Duration(days: 7 * (i - 1))))];
  final s2 = [for (var i = 1; i <= 12; i++) _ep(2, i, DateTime(2022, 1, 1).add(Duration(days: 7 * (i - 1))))];
  final seasons = {1: s1, 2: s2};
  final film = ShowExtra.film(const Media(id: 900, title: 'Ash Road', isTv: false), date: DateTime(2021, 6, 1));
  final ova = ShowExtra.special(_ep(0, 1, DateTime(2021, 9, 1), 'Before the Forge (OVA)'));
  final mid = ShowExtra.special(_ep(0, 2, DateTime(2022, 1, 20), 'Ash on the Wind'));
  final last = ShowExtra.film(const Media(id: 901, title: 'Final Light', isTv: false), date: DateTime(2023, 1, 1));

  String line(OrderItem i) => switch (i) {
        OrderBlock b => b.title,
        OrderExtra x => '${x.extra.title} [${x.extra.kind.label}]',
      };

  test('films and specials sit after the last episode out before them; blocks break around them', () {
    final order = watchOrder(seasons, [last, mid, ova, film]);
    expect(order.map(line).toList(), [
      'Season 1',
      'Ash Road [Film]',
      'Before the Forge (OVA) [OVA]',
      'Season 2 · E1–E3',
      'Ash on the Wind [Special]',
      'Season 2 · E4–E12',
      'Final Light [Film]',
    ]);
  });

  test('no extras: one block a season', () {
    expect(watchOrder(seasons, const []).map(line).toList(), ['Season 1', 'Season 2']);
  });

  test('badges from a special\'s name: a recap is marked', () {
    expect(ShowExtra.specialKind('Episode 6.5: Recap'), ExtraKind.recap);
    expect(ShowExtra.specialKind('Lost Girls OVA'), ExtraKind.ova);
    expect(ShowExtra.specialKind('Chibi Shorts 3'), ExtraKind.short);
    expect(ShowExtra.specialKind('The Christmas Special'), ExtraKind.special);
  });

  test('the next thing to watch: after the furthest watched, a film included', () {
    final units = unitsOf(watchOrder(seasons, [film]));
    expect(units.length, 25);
    // nothing watched: the first episode
    expect(nextInOrder(units, null).unit?.episode?.number, 1);
    expect(units[12].film?.title, 'Ash Road');
  });
}
