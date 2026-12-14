// A watch party guest playing the host's addon stream (WatchParty.sourceJson → sourcePick): the
// guest's own copy of the addon is found by id, or, when the same addon has another id on the
// guest's device, by its manifest URL (ported from upstream VyseTV 1.1.0).
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/catalog/tmdb.dart';
import 'package:vyse_tv/data/party/watch_party.dart';
import 'package:vyse_tv/data/sources/addons.dart';

const _manifest = 'https://addon.test/manifest.json';
const _film = Media(id: 1, title: 'Film', isTv: false);
const _target = AddonTarget(type: 'movie', imdb: 'tt0000001');

Addon _guestCopy() {
  const host = Addon(manifestUrl: _manifest, id: 'host.id', name: 'Host name');
  final pick = AddonPick(AddonStream(addon: host, url: 'https://cdn.test/a.mkv', text: 'a', name: 'a'), _target);
  final state = WatchState(media: _film, by: 'host', source: WatchParty.sourceJson(pick));
  return WatchParty.sourcePick(state)!.stream.addon;
}

void main() {
  tearDown(() => Addons.list.value = const []);

  test('the host shares the addon manifest URL', () {
    const host = Addon(manifestUrl: _manifest, id: 'host.id', name: 'Host name');
    final json = WatchParty.sourceJson(AddonPick(AddonStream(addon: host, url: 'https://cdn.test/a.mkv', text: 'a', name: 'a'), _target));
    expect((json['addon'] as Map)['manifestUrl'], _manifest);
  });

  test('found by id', () {
    const mine = Addon(manifestUrl: 'https://elsewhere.test/manifest.json', id: 'host.id', name: 'Mine');
    Addons.list.value = const [mine];
    expect(_guestCopy().name, 'Mine');
  });

  test('found by manifest URL when the id differs', () {
    const mine = Addon(manifestUrl: _manifest, id: 'guest.id', name: 'Mine');
    Addons.list.value = const [mine];
    expect(_guestCopy().name, 'Mine');
  });

  test('not installed: a stand-in that keeps the manifest URL', () {
    final a = _guestCopy();
    expect(a.id, 'host.id');
    expect(a.manifestUrl, _manifest);
  });
}
