/// One anime episode's servers, for the player: which to ask and in what order, each server's
/// state, the streams that answered (with their subtitles and skip times), and the merged
/// subtitle list. The anime counterpart of FilmSession (film_sources.dart).
///
/// It asks and remembers; the player plays what it finds.
library;

import 'dart:async';

import '../sources/film_sources/film_sources.dart' show FilmState;
import '../subtitles/subtitles.dart' show SubtitleTrack;
import 'anilist.dart' show Anime;
import 'anime_sources.dart';

class AnimeSession {
  AnimeSession(this.anime, this.episode, {required this.onChange, required this.onFound, List<AnimeServer>? servers})
    : servers = servers ?? animeServersFor(anime);

  final Anime anime;
  final int episode;

  /// The servers on offer for [anime] (the adult ones only for an adult title).
  final List<AnimeServer> servers;

  /// A server's state changed.
  final void Function() onChange;

  /// A server answered with [stream] (after [onChange]).
  final void Function(AnimeStream stream) onFound;

  final _streams = <String, AnimeStream>{}; // server name → its stream
  final _state = <String, FilmState>{}; // missing: not asked yet
  bool _swept = false; // the subtitle servers were all asked
  bool _closed = false;

  /// How far [server] got: untried, trying, ready (it has the episode) or dead (it doesn't).
  FilmState stateOf(String server) => _state[server] ?? FilmState.untried;

  /// [server]'s stream, once it answered.
  AnimeStream? streamOn(String server) => _streams[server];

  /// Another episode, or the page has gone: what comes in later is dropped.
  void close() => _closed = true;

  /// The order servers are tried in: the dub ([audio]) first when that's what was last picked,
  /// falling back to the original when there's none; otherwise the original only.
  static List<AnimeServer> order(List<AnimeServer> all, String audio) {
    final dub = audio.isNotEmpty && all.any((s) => s.audio == audio);
    return [...all.where((s) => dub ? s.audio == audio : s.audio == null), if (dub) ...all.where((s) => s.audio == null)];
  }

  /// [server]'s stream for the episode: asked once, then remembered. Null when it doesn't have
  /// it (or the session was closed meanwhile).
  Future<AnimeStream?> resolve(AnimeServer server) async {
    final have = _streams[server.name];
    if (have != null || _closed) return have;
    _state[server.name] = FilmState.trying;
    onChange();
    final found = await server.fetch(anime, episode);
    if (_closed) return null;
    _state[server.name] = found == null ? FilmState.dead : FilmState.ready;
    if (found != null) _streams[server.name] = found;
    onChange();
    if (found != null) onFound(found);
    return found;
  }

  /// The first stream to answer, the servers asked in [order] for [audio], each with a 2.5 s
  /// head start over the next. Null when none has the episode, or [stop] says to stop asking.
  Future<AnimeStream?> firstHit({required String audio, required bool Function() stop}) async {
    final first = Completer<AnimeStream?>();
    final asked = <Future<void>>[];
    for (final server in order(servers, audio)) {
      if (first.isCompleted || _closed || stop()) break;
      final f = resolve(server).then((s) {
        if (s != null && !first.isCompleted) first.complete(s);
      });
      asked.add(f);
      await Future.any([f, Future<void>.delayed(const Duration(milliseconds: 2500))]);
    }
    if (!first.isCompleted) {
      unawaited(Future.wait(asked).then((_) {
        if (!first.isCompleted) first.complete(null);
      }));
    }
    return first.future;
  }

  /// Asks, once, every subtitle-carrying server not yet asked, so their files join the menu
  /// whichever server plays (each that answers comes to [onFound]).
  void sweepSubtitles() {
    if (_swept) return;
    _swept = true;
    for (final s in servers) {
      if (s.subtitles && !_streams.containsKey(s.name) && _state[s.name] == null) unawaited(resolve(s));
    }
  }

  /// The subtitles of every server that answered, [playing]'s first, then [also]'s; the same
  /// file once.
  List<SubtitleTrack> subtitlesFor(String playing, {List<SubtitleTrack> also = const []}) {
    final seen = <String>{};
    return [
      for (final name in [playing, ..._streams.keys.where((k) => k != playing)])
        for (final t in _streams[name]?.subtitles ?? const <SubtitleTrack>[])
          if (seen.add(t.url)) t,
      for (final t in also)
        if (seen.add(t.url)) t,
    ];
  }
}
