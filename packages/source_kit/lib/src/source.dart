import 'package:flutter/foundation.dart';

import 'models.dart';

/// Looks a title up on one source: every stream it found, or none.
typedef Scraper = Future<List<FoundStream>> Function(FilmQuery q);

/// One film and TV source, as the app lists it in Settings → Sources and asks it when a title
/// plays. A source finds its streams one of two ways:
///
/// * [scraper]: asked once per title, it hands back the streams it found. The app checks each
///   one really plays before using it.
/// * [servers] with [lookup]: a fixed list of servers, known before anything is asked, each
///   asked for its stream only when it is tried.
class FilmSource {
  const FilmSource({
    required this.id,
    required this.name,
    required this.note,
    this.scraper,
    this.servers = const [],
    this.lookup,
    this.filmsOnly = false,
    this.showsOnly = false,
    this.ready,
    this.account,
  }) : assert((scraper == null) != (lookup == null), 'a source has a scraper or servers, not both');

  /// Stable key, kept in the saved order and shared with a watch party's other devices.
  final String id;
  final String name;

  /// One line about it for Settings.
  final String note;

  /// How it finds streams for a title, when it has no [servers].
  final Scraper? scraper;

  /// Its servers, in the order they're tried, when it has no [scraper].
  final List<SourceServer> servers;

  /// One title's lookups on its [servers].
  final ServerLookup Function(FilmQuery q)? lookup;

  /// Only asked for films: it has nothing for episodes.
  final bool filmsOnly;

  /// Only asked for episodes, the same way round.
  final bool showsOnly;

  /// Whether it can be asked at all. Null: always. A source with an [account]: once its sign-in
  /// is on this device; until then it counts as off, whatever its switch says.
  final bool Function()? ready;

  /// The sign-in it needs, when it needs one. Settings shows a row for it.
  final SourceAccount? account;

  bool get hasServers => lookup != null;
}

/// One of a server source's servers, before anything is asked of it.
abstract interface class SourceServer {
  /// The server's own name, as the Sources list shows it.
  String get name;

  /// What a watch party's devices call this server between them. Stable.
  String get key;

  /// The language its sound is dubbed into, when it is.
  String? get audio;
}

/// One title's lookups on a server source.
abstract interface class ServerLookup {
  /// Starts whatever every server needs (the title's details), so the first one answers sooner.
  void warmUp();

  /// The stream from [server], or null when it has nothing.
  Future<StreamSource?> fetch(SourceServer server);
}

/// A source's sign-in on this device: a token pasted in Settings, kept in the system keychain.
abstract interface class SourceAccount {
  /// What Settings calls the token ('FebBox UI token').
  String get tokenName;

  /// One line under the source's name in Settings: what the account gives you.
  String get about;

  /// Where to find the token, shown above the box it is pasted into.
  String get howToGet;

  /// A token is saved on this device.
  ValueListenable<bool> get signedIn;

  /// Whose it is and what's left of it ('name · VIP · 82 GB of 100 GB left'), once the source
  /// has said so this session. Null before that, and with no token.
  ValueListenable<String?> get user;

  /// Reads the saved token as the app starts.
  Future<void> initialize();

  /// Checks [raw] with the source and keeps it when it is taken. Returns who it belongs to; null
  /// when the source doesn't take it (nothing changes then). Throws when the source can't be
  /// reached.
  Future<String?> signIn(String raw);

  /// Asks the source whose the saved token is. Null when it no longer takes it; throws when it
  /// can't be reached.
  Future<String?> check();

  /// Forgets the token.
  Future<void> signOut();
}
