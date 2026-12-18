// Profiles (2026-12-04, the user: "netflix style who's watching? and you can make up to 5
// profiles ... each profile has its own continue watching, settings, trakt sync, simkl ect ect,
// its own data"; and then: "can we make it not restart and smooth").
//
// A profile's data is what belongs to a person: the settings, Continue watching and Up next,
// My List, the music library, Live TV favourites, the VyseTV account it is signed in with, its
// Trakt, Simkl and AniList sign-ins and what they know, and the tracker updates still waiting to
// go out. Only one profile's data is in
// place at a time; the others' wait in files of their own (profiles/<id>.json).
//
// Changing profile happens while VyseTV runs ([swapTo], then the app reloads each of those parts:
// screens/profiles/profile_switch.dart). Everything else is the device's and shared by every
// profile: Downloads, this device's own settings (device.*), debrid, Usenet, FebBox, media
// servers, IPTV playlists, caches and the update checks.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app_settings.dart';
import '../trackers/token_store.dart';
import '../trackers/tracker.dart';

class Profile {
  const Profile({required this.id, required this.name, this.color = 0, this.face});
  final String id;
  final String name;

  /// Which of [Profiles.colors] its picture is (in the doodle look, which of the doodle
  /// gradients: [doodleColor]).
  final int color;

  /// Which doodle face is its picture (widgets/doodle_face.dart), when one was chosen; else one
  /// of its own from its id ([doodleFace]).
  final int? face;

  /// Its doodle face and round, out of six of each.
  int get doodleFace => face ?? (id.codeUnits.fold<int>(7, (h, c) => (h * 31 + c) & 0xffffff) % 6);
  int get doodleColor => color % 6;

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'color': color, 'face': ?face};
  static Profile? fromJson(Object? j) {
    if (j is! Map || j['id'] is! String) return null;
    return Profile(id: j['id'] as String, name: '${j['name'] ?? 'Profile'}', color: (j['color'] as num?)?.toInt() ?? 0, face: (j['face'] as num?)?.toInt());
  }

  Profile copyWith({String? name, int? color, int? face}) => Profile(id: id, name: name ?? this.name, color: color ?? this.color, face: face ?? this.face);
}

abstract final class Profiles {
  static const most = 5;

  /// The colours a profile's picture can be.
  static const colors = [0xFF4F7CFF, 0xFFE5484D, 0xFF2EB67D, 0xFFF5A524, 0xFFA855F7, 0xFF14B8C4, 0xFFEC4899, 0xFF8B9BB4];

  // (kept apart from every profile's data: never swapped)
  static const _listKey = 'vyse.profiles.list';
  static const _activeKey = 'vyse.profiles.active';
  static const _nextKey = 'vyse.profiles.next'; // (1.0.8 switched on the next start)
  static const _askKey = 'vyse.profiles.ask';
  static const _pickedKey = 'vyse.profiles.picked';
  static const _skipOfferedKey = 'vyse.profiles.skipOffered';

  /// The profile for visitors (Guest on Who's watching?): not one of [list]. Its data starts
  /// fresh each time it is put in place, but for its Continue watching ([guestKeeps]).
  static const guestId = 'guest';
  static const guest = Profile(id: guestId, name: 'Guest', color: 0, face: 0);

  /// Whether a visitor is watching (Guest): nothing is kept for them but Continue watching, so
  /// the pages offer no Watch later, Mark watched or Favorites (Didi 2026-12-17).
  static bool get isGuest => active.value == guestId;

  /// Whether the one-profile question ("Skip this screen next time?") was asked already: it is
  /// asked once.
  static final skipOffered = ValueNotifier<bool>(false);

  /// Every profile, in order. Empty until a second one is made: until then there is only "you".
  static final list = ValueNotifier<List<Profile>>(const []);

  /// The profile whose data is in place.
  static final active = ValueNotifier<String?>(null);

  /// Ask "Who's watching?" each time VyseTV opens (with two profiles or more).
  static final ask = ValueNotifier<bool>(true);

  static Profile? get current => active.value == guestId ? guest : list.value.where((p) => p.id == active.value).firstOrNull;

  /// Whether "Who's watching?" opens as the app starts.
  static bool get askNow => list.value.length > 1 && ask.value;

  /// Whether saved key [k] is a profile's own (swapped with it) rather than the device's.
  @visibleForTesting
  static bool mine(String k) {
    if (k.startsWith('vyse.profiles.') || k.startsWith('device.')) return false;
    return AppSettings.keys.contains(k) ||
        k == 'watch.progress' ||
        k == 'watch.upNext' ||
        k == 'mylist.items' ||
        k == 'favorites.items' ||
        k.startsWith('music.') ||
        k.startsWith('live_tv_favorite_') ||
        k == 'iptv.vod.places' ||
        k == 'vyse.auth' ||
        k.startsWith('sync.known.') ||
        k.startsWith('trackers.');
  }

  /// First thing as VyseTV starts: reads the profiles (and finishes a switch 1.0.8 left for
  /// its next start).
  static Future<void> prepare() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _read(prefs);
      final next = prefs.getString(_nextKey);
      await prefs.remove(_pickedKey);
      if (next == null) return;
      await prefs.remove(_nextKey);
      final from = active.value;
      if (from == null || next == from || !list.value.any((p) => p.id == next)) return;
      await _swap(prefs, from: from, to: next);
      active.value = next;
      await prefs.setString(_activeKey, next);
    } catch (e) {
      debugPrint('Profiles: $e');
    }
  }

  static void _read(SharedPreferences prefs) {
    try {
      final raw = prefs.getString(_listKey);
      final l = raw == null ? const [] : (json.decode(raw) as List);
      list.value = [for (final j in l) ?Profile.fromJson(j)];
    } catch (_) {
      list.value = const [];
    }
    final a = prefs.getString(_activeKey);
    active.value = a == guestId || list.value.any((p) => p.id == a) ? a : list.value.firstOrNull?.id;
    ask.value = prefs.getBool(_askKey) ?? true;
    skipOffered.value = prefs.getBool(_skipOfferedKey) ?? false;
  }

  static Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_listKey, json.encode([for (final p in list.value) p.toJson()]));
    if (active.value != null) await prefs.setString(_activeKey, active.value!);
    await prefs.setBool(_askKey, ask.value);
    await prefs.setBool(_skipOfferedKey, skipOffered.value);
  }

  /// The one-profile question was asked; [skip]: and the answer was to skip Who's watching?.
  static Future<void> answerSkip({required bool skip}) async {
    skipOffered.value = true;
    if (skip) ask.value = false;
    await _save();
  }

  static Future<void> setAsk(bool on) async {
    ask.value = on;
    await _save();
  }

  static int _made = 0;
  static String _newId() {
    String id;
    do {
      id = 'p${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${(_made++).toRadixString(36)}';
    } while (list.value.any((p) => p.id == id));
    return id;
  }

  /// A new profile named [name]. With [copySettings], it starts with the settings and addons of
  /// the profile in use (none of its history, lists or sign-ins). The first one made also makes
  /// a profile of what is here now, named [youName].
  static Future<Profile?> add(String name, {int color = 1, int? face, bool copySettings = true, Set<String> settingKeys = const {}, String youName = 'You'}) async {
    if (list.value.length >= most) return null;
    final prefs = await SharedPreferences.getInstance();
    var l = [...list.value];
    if (l.isEmpty) l = _withYou(youName);
    final p = Profile(id: _newId(), name: name.trim().isEmpty ? 'Profile ${l.length + 1}' : name.trim(), color: color, face: face);
    // its data to start with
    final prefsOut = <String, Object?>{};
    if (copySettings) {
      for (final k in prefs.getKeys()) {
        if (!mine(k) || !settingKeys.contains(k)) continue;
        prefsOut[k] = _value(prefs.get(k));
      }
    }
    await _write(p.id, {'prefs': prefsOut, 'tokens': const {}, 'outbox': null});
    list.value = [...l, p];
    await _save();
    return p;
  }

  /// Before a second profile is made there is only "you", which is no profile yet: it becomes
  /// one, named [youName], in place now. It keeps [you]'s face and colour.
  static List<Profile> _withYou(String youName) {
    final me = Profile(id: _newId(), name: youName, color: you.color, face: you.face);
    active.value = me.id;
    return [me];
  }

  /// "You", before any profile is made: the face it shows (Laugh, on the first round).
  static const you = Profile(id: '', name: 'You', color: 0, face: 1);

  static Future<void> rename(String id, {String? name, int? color, int? face}) async {
    list.value = [for (final p in list.value) p.id == id ? p.copyWith(name: name, color: color, face: face) : p];
    await _save();
  }

  /// Removes profile [id] and everything it kept. Not the one in use: switch away from it
  /// first ([swapTo]).
  static Future<bool> remove(String id) async {
    if (id == active.value) return false;
    list.value = [for (final p in list.value) if (p.id != id) p];
    try {
      final f = await _file(id);
      if (await f.exists()) await f.delete();
    } catch (_) {}
    // one left: no more asking, it's simply VyseTV again
    if (list.value.length == 1) list.value = const [];
    await _save();
    return true;
  }

  /// Sets the data of the profile in use aside and puts [id]'s in its place, while the app
  /// runs. The caller has every part of the app read its data again
  /// (screens/profiles/profile_switch.dart).
  ///
  /// [guestId] is put in place fresh each time, keeping only its Continue watching ([guestKeeps]). Before any
  /// profile is made, what is here now becomes "you" ([youName]) first.
  static Future<void> swapTo(String id, {String youName = 'You'}) async {
    if (id == guestId && list.value.isEmpty) {
      list.value = _withYou(youName);
      await _save();
    }
    final from = active.value;
    if (from == null || id == from || (id != guestId && !list.value.any((p) => p.id == id))) return;
    final prefs = await SharedPreferences.getInstance();
    if (id == guestId) await _freshGuest();
    await _swap(prefs, from: from, to: id);
    active.value = id;
    await _save();
  }

  /// Tests: where the profiles' files go.
  @visibleForTesting
  static Directory? debugDir;

  // ── a profile's data ──

  static Future<Directory> _support() async => debugDir ?? await getApplicationSupportDirectory();

  static Future<File> _file(String id) async {
    final dir = Directory('${(await _support()).path}${Platform.pathSeparator}profiles');
    await dir.create(recursive: true);
    return File('${dir.path}${Platform.pathSeparator}$id.json');
  }

  /// What Guest keeps from one visit to the next: only Continue watching (Didi 2026-12-17: a
  /// visitor's film survives a crash, a trip out of the app or a hangout over several days).
  static const guestKeeps = {'watch.progress', 'watch.upNext'};

  /// Guest's data made fresh, but for [guestKeeps].
  static Future<void> _freshGuest() async {
    final kept = <String, Object?>{};
    try {
      final f = await _file(guestId);
      if (await f.exists()) {
        final old = json.decode(await f.readAsString());
        final prefs = old is Map ? old['prefs'] : null;
        if (prefs is Map) {
          for (final k in guestKeeps) {
            if (prefs[k] != null) kept[k] = prefs[k];
          }
        }
      }
    } catch (_) {}
    await _write(guestId, {'prefs': kept, 'tokens': const {}, 'outbox': null});
  }

  /// Puts [prefs] (saved names and values) into profile [id]'s own settings, keeping the rest
  /// of its data: Account's Copy my settings. Not for the profile in use, whose are live.
  static Future<void> copyInto(String id, Map<String, Object?> prefs) async {
    if (id == active.value || id == guestId) return;
    Map<String, Object?> data = {'prefs': const {}, 'tokens': const {}, 'outbox': null};
    try {
      final f = await _file(id);
      if (await f.exists()) {
        final old = json.decode(await f.readAsString());
        if (old is Map) data = old.cast<String, Object?>();
      }
    } catch (_) {}
    final theirs = data['prefs'];
    data = {...data, 'prefs': {if (theirs is Map) ...theirs.cast<String, Object?>(), for (final e in prefs.entries) e.key: _value(e.value)}};
    await _write(id, data);
  }

  static Future<void> _write(String id, Map<String, Object?> data) async {
    final f = await _file(id);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(json.encode(data), flush: true);
    if (await f.exists()) await f.delete();
    await tmp.rename(f.path);
  }

  static Object? _value(Object? v) => v is List ? [for (final x in v) '$x'] : v;

  static Future<File> _outbox() async => File('${(await _support()).path}${Platform.pathSeparator}tracker_outbox.json');

  static Future<void> _put(SharedPreferences prefs, String k, Object? v) async {
    if (v is bool) {
      await prefs.setBool(k, v);
    } else if (v is int) {
      await prefs.setInt(k, v);
    } else if (v is double) {
      await prefs.setDouble(k, v);
    } else if (v is String) {
      await prefs.setString(k, v);
    } else if (v is List) {
      await prefs.setStringList(k, [for (final x in v) '$x']);
    }
  }

  /// Sets [from]'s data aside and puts [to]'s in its place.
  static Future<void> _swap(SharedPreferences prefs, {required String from, required String to}) async {
    // what's here now, kept as [from]'s
    final keep = <String, Object?>{};
    for (final k in prefs.getKeys()) {
      if (mine(k)) keep[k] = _value(prefs.get(k));
    }
    final tokens = <String, Object?>{};
    for (final id in TrackerId.values) {
      final t = await TokenStore.read(id);
      if (t != null) tokens[id.name] = t.toJson();
    }
    final outbox = await _outbox();
    final pending = await outbox.exists() ? await outbox.readAsString() : null;
    await _write(from, {'prefs': keep, 'tokens': tokens, 'outbox': pending});

    // [to]'s, in place
    final f = await _file(to);
    final Map<String, dynamic> theirs = await f.exists() ? (json.decode(await f.readAsString()) as Map<String, dynamic>) : const {};
    for (final k in keep.keys) {
      await prefs.remove(k);
    }
    final p = (theirs['prefs'] as Map?) ?? const {};
    for (final e in p.entries) {
      final k = '${e.key}';
      if (k.startsWith('vyse.profiles.') || k.startsWith('device.')) continue;
      // (what is the device's comes back only where it is missing: 1.0.8 swapped everything)
      if (mine(k) || !prefs.containsKey(k)) await _put(prefs, k, e.value);
    }
    final t = (theirs['tokens'] as Map?) ?? const {};
    for (final id in TrackerId.values) {
      final j = t[id.name];
      if (j is Map) {
        await TokenStore.write(id, TrackerToken.fromJson(Map<String, dynamic>.from(j)));
      } else {
        await TokenStore.delete(id);
      }
    }
    final o = theirs['outbox'];
    if (o is String) {
      await outbox.writeAsString(o, flush: true);
    } else if (await outbox.exists()) {
      await outbox.delete();
    }
  }
}
