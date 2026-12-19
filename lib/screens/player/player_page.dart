import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:window_manager/window_manager.dart';

import '../../core/layout.dart';
import '../../core/logs/sub_log.dart';
import '../../core/nav.dart' show rootNavigatorKey;
import '../../core/nav_sections.dart';
import '../../core/platform/platform_detector.dart' show PlatformDetector;
import '../../core/theme.dart';
import '../../data/account/account.dart' show Account;
import '../../data/anime/anilist.dart' show Anime, AniList;
import '../../data/anime/anime_session.dart';
import '../../data/anime/anime_sources.dart';
import '../../data/anime/anime_tmdb.dart';
import '../../data/app_settings.dart';
import '../../data/catalog/content_warning.dart';
import '../../data/catalog/meta_addons.dart';
import '../../data/catalog/tmdb.dart' hide Video;
import '../../data/discord/discord_status.dart';
import '../../data/downloads/downloads.dart';
import '../../data/live_tv/iptv_playback.dart' show IptvPlayback;
import '../../data/party/party.dart' show PartyPresence;
import '../../data/party/party_catch_up.dart';
import '../../data/party/rooms.dart' show Rooms;
import '../../data/party/shared_link.dart';
import '../../data/party/watch_party.dart';
import '../../data/playback/audio_focus.dart';
import '../../data/playback/decode_check.dart';
import '../../data/playback/intro_db.dart';
import '../../data/playback/outside_play.dart';
import '../../data/playback/playback_failure.dart';
import '../../data/playback/playback_report.dart';
import '../../data/playback/player_engine.dart';
import '../../data/playback/resume_plan.dart';
import '../../data/playback/stream_proxy.dart';
import '../../data/playback/watch_progress.dart';
import '../../data/sources/addon_fallback.dart';
import '../../data/sources/addon_open.dart';
import '../../data/sources/addons.dart';
import '../../data/sources/badges.dart';
import '../../data/sources/debrid/debrid.dart';
import '../../data/sources/film_sources/film_sources.dart';
import '../../data/sources/film_sources/source_settings.dart';
import '../../data/sources/last_source.dart';
import '../../data/sources/sources.dart';
import '../../data/sources/torrents.dart';
import '../../data/subtitles/subtitle_match.dart';
import '../../data/subtitles/subtitle_style.dart';
import '../../data/subtitles/subtitles.dart' as sub;
import '../../data/trackers/media_ref.dart';
import '../../data/trackers/tracker_hub.dart';
import '../../data/usenet/usenet_engine.dart';
import '../../data/usenet/usenet_play.dart';
import '../../dpad/dpad_picture.dart';
import '../../dpad/dpad_root.dart' show backBindings;
import '../../dpad/dpad_traversal.dart';
import '../../dpad/focusable_wrapper.dart';
import '../../dpad/input_mode_tracker.dart';
import '../../media_servers/media_servers.dart' show serverError;
import '../../mpv/mpv.dart' as pz;
import '../../mpv/support/relay_log.dart';
import '../../widgets/common.dart';
import '../../widgets/dialogs/debrid_consent.dart';
import '../../widgets/dialogs/p2p_consent.dart';
import '../party/party_strip.dart';
import '../party/rooms_view.dart' show openRoom;
import '../shell/shell.dart' show WindowBar;
import 'caption_overlay.dart';
import 'content_warning_overlay.dart';
import 'picture_shape.dart';
import 'playback_report_card.dart';
import 'player_chrome.dart';
import '../details/watch_order.dart';
import 'player_episodes.dart';
import 'player_info.dart';
import 'player_menus.dart';
import 'player_overlays.dart';
import 'seek_burst.dart';
import 'sources_page.dart';
import 'subtitle_auto_sync.dart';
import 'player_tuning.dart';
import 'tap_skips.dart';
import 'subtitle_sync_panel.dart';
import 'usenet_playback.dart';
import 'volume_slider.dart';

part 'player_page/playback.dart';
part 'player_page/picture_sound.dart';
part 'player_page/links_downloads.dart';
part 'player_page/loading.dart';
part 'player_page/anime.dart';
part 'player_page/subtitles.dart';
part 'player_page/auto_sync.dart';
part 'player_page/trouble_report.dart';
part 'player_page/party.dart';
part 'player_page/episodes_progress.dart';
part 'player_page/controls.dart';
part 'player_page/panes.dart';
part 'player_page/mini_player.dart';

/// The episode being played, when the title is a show.
class PlayerEpisode {
  const PlayerEpisode({required this.season, required this.number, this.name, this.runtime});
  final int season;
  final int number;
  final String? name;
  final int? runtime;

  // anime episodes are numbered straight through (season 0 here): no season in the code
  String get code => '${season == 0 ? '' : 'S${season.toString().padLeft(2, '0')}'}E${number.toString().padLeft(2, '0')}';
}

/// In a room you own, whatever you play is shared with the room the moment you press Play: it
/// plays inside the room, like a screen share, and everyone there follows you. Only the title and
/// timeline are shared; each device finds and plays its own copy of the video.
///
/// [again]: picked up from Continue watching. With Streaming mode off, the source it was last
/// played from plays again when its addon still has it (LastSource).
///
/// [fromStart]: from the beginning, whatever was watched of it before (a film page's Start over).
Future<void> openPlayer(BuildContext context, Media media, {PlayerEpisode? episode, int? runtime, bool party = false, bool again = false, bool fromStart = false}) async {
  if (media.anime) {
    // from My List, Continue watching or History: the anime player, with AniList's details
    final Anime a;
    try {
      a = await AniList.details(media.id);
    } catch (_) {
      if (context.mounted) {
        showToast(context, const Text("Couldn't reach AniList", style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.error_outline_rounded);
      }
      return;
    }
    if (!context.mounted) return;
    return openAnimePlayer(context, a, episode: episode?.number ?? 1, again: again);
  }
  // A collection from a metadata addon (TMDB Collections and the like): its first film not
  // watched to the end plays, as the film it is.
  if (media.isAddon && episode == null) {
    final part = await MetaAddons.partToPlay(media, (p) => WatchProgress.find(p)?.finished ?? false);
    if (!context.mounted) return;
    if (part != null) media = part;
  }
  // A title from a metadata addon, with Streaming mode on: VyseTV's sources play it as its TMDB
  // match. One that can't be matched plays from your addons' sources, and says so.
  if (media.isAddon && !media.tmdbKnown && AppSettings.streamingMode.value) {
    Media? twin;
    var unreachable = false;
    try {
      twin = await MetaAddons.twin(media);
    } catch (_) {
      unreachable = true;
    }
    if (!context.mounted) return;
    if (twin == null || !twin.tmdbKnown) {
      final why = unreachable ? "Couldn't reach TMDB to find ${media.title}" : "${media.title} isn't on TMDB";
      return openSources(context, media, episode: episode, runtime: runtime, notice: '$why, so it plays from your addons');
    }
    media = twin;
  }
  // your room (streaming mode off: once you've picked a source for it)
  if (Rooms.mine.value?.iOwn == true && AppSettings.streamingMode.value) {
    final at = WatchProgress.resumeSeconds(media, season: episode?.season, episode: episode?.number);
    unawaited(WatchParty.host(media, season: episode?.season, episode: episode?.number, episodeName: episode?.name, position: at).catchError((Object _) {}));
    return openRoom(Navigator.of(context), theater: true);
  }
  // Streaming mode off: you pick a source from your addons first, always. "Autoplay the best
  // source" only chooses for the next episode (see _loadPicked).
  if (!AppSettings.streamingMode.value && !party) return openSources(context, media, episode: episode, runtime: runtime, again: again ? LastSource.of(media) : null, fromStart: fromStart);
  await Navigator.of(context, rootNavigator: true).push(PageRouteBuilder(
    transitionDuration: const Duration(milliseconds: 360),
    reverseTransitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (_, _, _) => PlayerPage(media: media, episode: episode, runtime: runtime, party: party, fromStart: fromStart),
    transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
  ));
}

/// Plays episode [episode] of an anime from the anime servers. It's saved to Continue watching
/// and History (and synced) like any title, and in a room you own it plays for the room.
Future<void> openAnimePlayer(BuildContext context, Anime a, {int episode = 1, int? episodes, Map<int, String> names = const {}, bool again = false}) {
  final ep = a.isMovie ? null : PlayerEpisode(season: 0, number: episode, name: names[episode]);
  if (Rooms.mine.value?.iOwn == true && AppSettings.streamingMode.value) {
    final at = WatchProgress.resumeSeconds(a.media, season: ep?.season, episode: ep?.number);
    unawaited(WatchParty.host(a.media, season: ep?.season, episode: ep?.number, episodeName: ep?.name, position: at).catchError((Object _) {}));
    return openRoom(Navigator.of(context), theater: true);
  }
  if (!AppSettings.streamingMode.value) {
    return openSources(
      context,
      a.media,
      episode: ep,
      runtime: a.duration,
      anime: AnimeTarget(a, episodes: episodes ?? a.aired ?? a.episodes, names: names),
      again: again ? LastSource.of(a.media) : null,
    );
  }
  return Navigator.of(context, rootNavigator: true).push(PageRouteBuilder(
    transitionDuration: const Duration(milliseconds: 360),
    reverseTransitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (_, _, _) => PlayerPage(
      media: a.media,
      episode: ep,
      runtime: a.duration,
      anime: AnimeTarget(a, episodes: episodes ?? a.aired ?? a.episodes, names: names),
    ),
    transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
  ));
}

/// "Autoplay the best source" is on and there are addons to ask: the Next episode button plays
/// the best match by your autoplay order. It never starts anything by itself, and opening a
/// title always shows its sources. Not in a room you own: there you pick what the room watches.
bool get _playsBest => AppSettings.autoplayBest.value && Addons.streamAddons.isNotEmpty && Rooms.mine.value?.iOwn != true;

/// A party player for [media] (an episode for shows): anime ones get their AniList details first.
Future<Widget> partyPlayer(Media media, PlayerEpisode? episode, {Key? key, bool embedded = false, bool expanded = false, VoidCallback? onExpand}) async {
  final a = media.anime ? await AniList.details(media.id) : null;
  return PlayerPage(
    key: key,
    media: a?.media ?? media,
    episode: episode,
    party: true,
    embedded: embedded,
    expanded: expanded,
    onExpand: onExpand,
    anime: a == null ? null : AnimeTarget(a, episodes: a.aired ?? a.episodes),
  );
}

typedef _Tab = MenuTab;

typedef _Srv = SourceState;

const _speeds = [.5, .75, 1.0, 1.25, 1.5, 2.0];

const _moreSpeeds = [.25, 1.75, 2.5, 3.0, 4.0, 8.0]; // the player goes 0.25x to 8x

String _speedLabel(double s) => s == 1 ? 'Normal' : '${s == s.roundToDouble() ? s.toInt() : s}×';

/// Full-screen player. Fetches sources, plays via the player in lib/mpv (mpv; on an Android TV,
/// Media3 unless Settings says mpv: PlayerEngine). Shows controls, subtitle sync, episodes.
/// controls and the settings panel. Esc leaves, S opens settings, C subtitles, F full screen.
class PlayerPage extends StatefulWidget {
  /// Tests: a phone's or a tablet's touch screen (double tap to skip, hold for 2x, swipes),
  /// whatever the computer running them is.
  @visibleForTesting
  static bool? debugTouch;

  const PlayerPage({
    super.key,
    required this.media,
    this.episode,
    this.runtime,
    this.party = false,
    this.embedded = false,
    this.expanded = false,
    this.onExpand,
    this.anime,
    this.pick,
    this.server,
    this.mini = false,
    this.onMinimize,
    this.onRestore,
    this.onClose,
    this.fromStart = false,
  }) : _session = null;

  /// The page a minimized player comes back to: the same player, carried over.
  PlayerPage._resume(MiniSession session)
    : media = session.page.media,
      episode = session.page.episode,
      runtime = session.page.runtime,
      party = session.page.party,
      embedded = false,
      expanded = false,
      onExpand = null,
      anime = session.page.anime,
      pick = session.page.pick,
      server = session.page.server,
      mini = false,
      onMinimize = null,
      onRestore = null,
      onClose = null,
      fromStart = false, // (already playing: it carries on)
      _session = session;

  /// From the beginning, whatever was watched of it before ([openPlayer]'s fromStart).
  final bool fromStart;

  final Media media;
  final MiniSession? _session;

  /// Embedded: shown in the small window over the app ([onRestore] and [onClose] are its
  /// buttons). A player on its own page minimizes by itself ([MiniPlayer]).
  final bool mini;

  /// Embedded: the minimize button (the room moves the player to the small window).
  final VoidCallback? onMinimize;
  final VoidCallback? onRestore;
  final VoidCallback? onClose;

  /// Played from your own Plex, Jellyfin or Emby server: its stream, subtitles and episodes,
  /// with your progress going back to the server instead of VyseTV's history.
  final OutsidePlayback? server;

  /// A stream picked from your addons on the sources screen: it plays as it is (no server
  /// search), and the next episode comes from the same addon, the same release when it can.
  final AddonPick? pick;

  /// An anime from AniList: played from the anime servers.
  final AnimeTarget? anime;
  final PlayerEpisode? episode;

  /// Part of the room's watch party: the host's player reports, everyone else's follows.
  final bool party;

  /// Shown inside the room (like a screen share) instead of as its own page.
  final bool embedded;

  /// Embedded and filling the window right now.
  final bool expanded;

  /// Embedded: full screen on / off (the room does it).
  final VoidCallback? onExpand;

  /// Minutes, for films (episodes carry their own).
  final int? runtime;

  @override
  State<PlayerPage> createState() => _PlayerHostState();
}

/// A player on its own page that can be minimized. The page shows it, or the small window over
/// the app does: the same player either way (its key moves it across without a restart).
class MiniSession {
  MiniSession._(this.page);
  final PlayerPage page; // what it plays
  final _key = GlobalKey();

  String get title => page.media.title;

  Widget view({required bool mini, VoidCallback? onMinimize}) =>
      _PlayerView(page, key: _key, mini: mini, onMinimize: onMinimize, onRestore: MiniPlayer.restore, onClose: MiniPlayer.close);
}

/// The player, minimized: a small window that stays over every page while you do something
/// else (the floating layer draws it). One video at a time: a film or show you opened
/// ([session]), or your room's watch party ([room], which the room page hands over).
class MiniPlayer {
  static final session = ValueNotifier<MiniSession?>(null);
  static final room = ValueNotifier<bool>(false);

  static void minimize(MiniSession s) {
    room.value = false;
    session.value = s;
  }

  /// Back to its own page, where it left off.
  static void restore() {
    final s = session.value, nav = rootNavigatorKey.currentState;
    if (s == null || nav == null) return;
    session.value = null;
    // no fade: a fading page hides the video until it's done (see VyseVideo)
    nav.push(PageRouteBuilder<void>(
      transitionDuration: Duration.zero,
      reverseTransitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (_, _, _) => PlayerPage._resume(s),
      transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
    ));
  }

  static void close() {
    session.value = null;
    room.value = false;
  }
}

/// Where a [PlayerPage] sits: it draws the player itself, except while that player is in the
/// small window.
class _PlayerHostState extends State<PlayerPage> {
  late final MiniSession _session = widget._session ?? MiniSession._(widget);
  bool _left = false; // minimized from here: this page is on its way out

  @override
  void initState() {
    super.initState();
    if (widget.embedded) return;
    // one video at a time: one in the small window makes way for this one
    final other = MiniPlayer.session.value;
    if ((other != null && !identical(other, _session)) || MiniPlayer.room.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (other != null && identical(MiniPlayer.session.value, other)) MiniPlayer.session.value = null;
        MiniPlayer.room.value = false;
      });
    }
  }

  void _minimize() {
    final nav = Navigator.of(context), route = ModalRoute.of(context);
    _left = true;
    MiniPlayer.minimize(_session);
    if (route == null || route.isCurrent) {
      nav.pop();
    } else {
      nav.removeRoute(route);
    }
    // the sources list it was picked from goes too: minimizing takes you back to the app
    nav.popUntil((r) => r.settings.name != SourcesPage.route);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget;
    // in the room: the room moves it between its tile, full screen and the small window
    if (p.embedded) return _PlayerView(p, mini: p.mini, onMinimize: p.onMinimize, onRestore: p.onRestore, onClose: p.onClose);
    return ValueListenableBuilder<MiniSession?>(
      valueListenable: MiniPlayer.session,
      builder: (context, mini, _) => _left || identical(mini, _session) ? const SizedBox.shrink() : _session.view(mini: false, onMinimize: playersCanMinimize ? _minimize : null),
    );
  }
}

/// The player itself: see [PlayerPage] for what each of these is.
class _PlayerView extends StatefulWidget {
  _PlayerView(PlayerPage p, {super.key, required this.mini, this.onMinimize, this.onRestore, this.onClose})
    : media = p.media,
      episode = p.episode,
      runtime = p.runtime,
      party = p.party,
      embedded = p.embedded,
      expanded = p.expanded,
      onExpand = p.onExpand,
      anime = p.anime,
      pick = p.pick,
      server = p.server,
      fromStart = p.fromStart;

  final Media media;
  final PlayerEpisode? episode;
  final int? runtime;
  final bool party;
  final bool embedded;
  final bool expanded;
  final VoidCallback? onExpand;
  final AnimeTarget? anime;
  final AddonPick? pick;
  final OutsidePlayback? server;
  final bool fromStart;
  final bool mini;
  final VoidCallback? onMinimize;
  final VoidCallback? onRestore;
  final VoidCallback? onClose;

  @override
  State<_PlayerView> createState() => _PlayerPageState();
}

// Shared by the state and its parts (as statics, the parts' extensions could not reach them unqualified).

final _deviceTouch = !kIsWeb && (Platform.isAndroid || Platform.isIOS) && !PlatformDetector.isTV(); // (a TV has no touchscreen)

bool get _touch => PlayerPage.debugTouch ?? _deviceTouch;

/// A subtitle track inside the video file, as the list names it: `mpv-sid:3` (mpv's number
/// for it), `exo-sid:3_0` (Media3's) or `lgs-sid:tv:0` (an LG TV's). All three are as long:
/// what follows the first eight characters is the engine's own id.
bool _isBuiltIn(String url) => url.startsWith('mpv-sid:') || url.startsWith('exo-sid:') || url.startsWith('lgs-sid:');

/// It came with the video: a track inside its file, or a subtitle file in its torrent. Made for
/// this very video, so it is in time as it is and the automatic sync never touches it.
bool _cameWithVideo(sub.SubtitleTrack? t) => t != null && (t.provider == 'Built in' || _isBuiltIn(t.url));

/// The quality Settings > Playback > Preferred quality asks for among [variants]: Best there is
/// (the tallest, or the highest bitrate when no sizes are given), or a height (that, or the
/// tallest below it; none below: the smallest). Null: Automatic, or nothing to choose from.
int? _preferredPick(List<StreamVariant> variants) {
  final want = AppSettings.preferredQuality.value;
  if (want == 'auto' || variants.length < 2) return null;
  final sized = [for (var i = 0; i < variants.length; i++) if (variants[i].lines > 0) i];
  if (want == 'best') {
    if (sized.isEmpty) {
      var top = 0;
      for (var i = 1; i < variants.length; i++) {
        if (variants[i].bandwidth > variants[top].bandwidth) top = i;
      }
      return top;
    }
    return sized.reduce((a, b) => variants[b].lines > variants[a].lines || (variants[b].lines == variants[a].lines && variants[b].bandwidth > variants[a].bandwidth) ? b : a);
  }
  final h = int.tryParse(want);
  if (h == null || sized.isEmpty) return null;
  int? best, smallest;
  for (final i in sized) {
    final l = variants[i].lines;
    // (a 1920x800 film is "1080p": its width says so, see StreamVariant.lines)
    if (l <= h && (best == null || l > variants[best].lines)) best = i;
    if (smallest == null || l < variants[smallest].lines) smallest = i;
  }
  return best ?? smallest;
}

/// Where mpv starts on a master that has no 1080p (it is never given the whole master): the
/// best at or below 1080p, else the smallest; a master that gives no sizes, its highest
/// bitrate (what mpv took from the whole master).
int _mpvStart(List<StreamVariant> variants) {
  int? best, smallest;
  for (var i = 0; i < variants.length; i++) {
    final l = variants[i].lines;
    if (l <= 0) continue;
    if (l <= 1080 && (best == null || l > variants[best].lines)) best = i;
    if (smallest == null || l < variants[smallest].lines) smallest = i;
  }
  if (best != null) return best;
  if (smallest != null) return smallest;
  var top = 0;
  for (var i = 1; i < variants.length; i++) {
    if (variants[i].bandwidth > variants[top].bandwidth) top = i;
  }
  return top;
}

List<Listenable> get _subtitleSettings => SubtitleStyle.settings;

final List<Listenable> _soundSettings = [
  AppSettings.audioDelayMs,
  AppSettings.audioPassthrough,
  AppSettings.audioChannels,
  AppSettings.volumeLevelling,
  AppSettings.hdrOutput,
];

final List<Listenable> _pictureSettings = [AppSettings.upscaler, AppSettings.ambientLight];

String _secs(Duration d) => '${(d.inMilliseconds / 1000).toStringAsFixed(2)}s';

String _plain(String s) => s.replaceAll(RegExp(r'<[^>]*>|\{[^}]*\}'), '').replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();

String _clockOf(Duration t) {
  final h = t.inHours, m = t.inMinutes % 60, s = t.inSeconds % 60;
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}' : '$m:${s.toString().padLeft(2, '0')}';
}

/// The player. This class holds its state, its lifecycle (initState, dispose) and build; what it
/// does is in its parts, one extension each, under player_page/:
///
/// - playback.dart: opening, seeking, reopening, quality and which source plays
/// - loading.dart: where the video comes from (a server, a torrent, an addon pick, Usenet)
/// - anime.dart, subtitles.dart, auto_sync.dart
/// - picture_sound.dart: brightness, audio tracks, sound, shape, sleep, picture-in-picture
/// - links_downloads.dart, party.dart, episodes_progress.dart
/// - trouble_report.dart: a video that won't play, and the report card
/// - controls.dart: keys, focus, panels, the lock, touches; panes.dart: the menus' contents
///
/// A method that is passed to addListener stays here: an extension's tear-off is a new closure
/// each time, which removeListener would not find.
class _PlayerPageState extends State<_PlayerView> with WidgetsBindingObserver {
  /// [setState] for the parts (player_page/): their extensions may not call it themselves, it
  /// being protected.
  void _set(VoidCallback fn) => setState(fn);

  /// Android stopped the app (Home, another app, the TV going to sleep) with the video playing:
  /// it pauses, whichever engine plays it. (Media3 played on, sound and all, behind the home
  /// screen.) Not in picture-in-picture, where the app is only paused, and not in a watch
  /// party, where a pause would be everyone's.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.paused || defaultTargetPlatform != TargetPlatform.android) return;
    if (pz.Pip.active.value || widget.party || widget.embedded || !_playing) return;
    unawaited(_player.pause());
  }

  late final Future<String?> _logo = widget.server != null
      ? Future.value(widget.server!.logo)
      : widget.anime != null
      ? Future.value()
      : widget.media.isAddon
      ? HomeFeed.instance.logo(widget.media)
      : Tmdb.logo(widget.media).catchError((Object _) => null);
  late PlayerEpisode? _ep = widget.episode;
  late final EpisodeStore? _store = widget.server != null
      ? widget.server!.episodes
      : widget.episode == null || !widget.media.isTv
      ? null
      : (widget.anime != null ? AnimeEpisodeStore(widget.anime!.anime) : EpisodeStore(widget.media));
  bool _episodes = false;
  EpisodeInfo? _upNext;
  EpisodeInfo? _nextInfo; // looked up when an episode starts
  // next in watch order, when it plays in another player (a film; from a film, an episode)
  ({Media media, EpisodeInfo? episode})? _crossNext;
  String? _nextLabel; // the card's heading for it ("UP NEXT · FILM"); null: the episode's
  int _nextId = 0; // which lookup is current
  bool _upNextDismissed = false; // put away over the credits
  bool _endDismissed = false; // put away once the episode ended
  bool _atEnd = false; // the episode has played to its end (the engine said so)
  bool _upNextAtEnd = false; // the card on show is the one for the end, not the credits'

  // ── player (lib/mpv); the video is a native surface behind Flutter ──
  // On an Android TV the engine is Media3 unless Settings says mpv (PlayerEngine). A watch
  // party stays on mpv: its video sits in a tile, which only the mpv side can place.
  late final _player = pz.Player(useExoPlayer: PlayerEngine.forFullScreen && !widget.party && !widget.embedded && !widget.mini);

  /// This player is a Media3 one. Subtitles, seeking and the picture go through what both of its
  /// cores understand (Media3, and the mpv it hands a video to when it can't play it), never
  /// through mpv's own commands; and what only mpv can do stays out of the menus.
  late final bool _media3 = _player.playerType == 'exoplayer';

  /// This player is a TV's own (an LG TV's, webOS, or a Samsung TV's, Tizen): the TV fetches,
  /// decodes and shows the video itself, and hands subtitle lines over for the app to draw.
  late final bool _tvPlayer = _player.playerType == 'webos' || _player.playerType == 'tizen';

  /// Not mpv itself: Media3, or an LG TV's player. A subtitle file is handed over through the
  /// player's own interface and its tracks are read from what it lists, never through mpv's
  /// properties and commands; HLS is seeked by the engine; and the menus leave out what only
  /// mpv does (its shaders, its second subtitle).
  late final bool _notMpv = _media3 || _tvPlayer;
  // One video widget for the page's whole life: picture-in-picture moves it rather than
  // building a new one, so the native surface never loses its place.
  final _videoKey = GlobalKey();
  final _subs = <StreamSubscription<Object?>>[];
  final _position = ValueNotifier(Duration.zero);
  final _duration = ValueNotifier(Duration.zero);
  bool _buffering = true;
  bool _started = false; // first frame shown; the backdrop stays away after that

  // The content warning (Settings > Appearance > Player): the title's rating and what's in it,
  // top left for 7 seconds once a film or an episode starts.
  ContentWarning? _warning;
  bool _warningUp = false;
  String? _warnedFor; // the episode it was shown for ('' a film)
  Timer? _warningTimer;
  bool _playing = false;
  String? _error;

  // ── sources & subtitles ──
  List<StreamSource> _sources = [];
  bool _loadingSources = true; // still looking for the first server that plays
  List<Segment> _segments = const []; // intro / recap / credits / preview from TheIntroDB
  Segment? _segNow; // the skippable segment playing right now
  final _segDismissed = <Segment>{};
  DateTime _savedAt = DateTime.fromMillisecondsSinceEpoch(0);
  Duration? _resumeAt; // where this film or episode was left last time
  FilmSession? _session;
  FilmLink? _playingLink; // the film or episode link on screen
  FilmLink? _wanted; // the last one you picked, while it's being checked
  bool _hostOrder = false; // a party guest, asking the host's sources in the host's order
  final _serverState = <String, _Srv>{}; // per server name; missing = not asked yet
  bool _userPicked = false; // a server was chosen by hand, so the start-up fallback stops
  // playing a source picked from your addons (in a watch party: the one the host shared)
  late AddonPick? _pick = widget.pick ?? (widget.party ? WatchParty.sourcePick(WatchParty.state.value) : null);
  bool _sourcesOverlay = false; // the sources list over the video ("Choose another source")
  final _buffered = ValueNotifier(Duration.zero); // how far ahead the player has it
  List<PlayerChapter> _chapters = const []; // the file's chapters, for the rail
  // switching source mid-video: carry on from here (Start over: from the beginning)
  late Duration? _resumeOverride = widget.fromStart ? Duration.zero : null;
  List<sub.SubtitleTrack> _addonSubs = const []; // your subtitle addons' files for this video
  List<sub.SubtitleTrack> _siteSubs = const []; // anime: the subtitle sites', by the episode's place on TMDB
  int? _siteSubsFor; // the load they were asked for (once each)
  String? _torrent; // info hash of the torrent playing (through our engine)

  final _usenet = UsenetPlayback(); // a Usenet release playing through this device's engine (usenet_playback.dart)
  String? _torrentNote; // "12 peers · 4.1 MB/s", under the spinner while it loads
  String? _loadNote; // "Getting it from Real-Debrid…", "Waiting for the host's stream…"
  String? _sharedUrl; // a party guest playing the host's own link
  String? _sharedSkip; // the host's link that wouldn't play here: we found our own
  Timer? _torrentTimer;
  List<sub.SubtitleTrack> _subtitleTracks = [];
  List<sub.SubtitleTrack> _builtIn = const []; // inside the video file, and files in the torrent
  String? _embeddedSid; // a track inside the video file is showing (mpv's id for it)
  bool _subsChosen = false; // picked by hand: built-in tracks arriving later don't take over
  Timer? _scanTimer;
  sub.SubtitleTrack? _activeSubTrack;

  bool _chrome = true;
  bool _typing = false; // a text field has focus: keys are for it, not the player shortcuts
  // D-pad. The player has two states (see DpadPicture). Controls hidden: focus rests on the
  // picture and the keys do what they always did: Left and Right seek, and because they are
  // the picture's own keys they do not start D-pad mode. OK, Up or Down bring the controls up.
  // Controls shown: focus is on a control, arrows move between controls, the seek bar is one
  // of them, and Back hides the controls again; Back once more leaves.
  late final _picture = DpadPicture(
    debugLabel: 'player',
    ownsKey: (key) => key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.arrowRight,
    // which keys the picture takes depends on whether it holds focus
    onChanged: () {
      if (mounted) setState(() {});
    },
    // a key pressed on a control keeps the controls up
    onKeyOnControls: () {
      if (mounted && _chrome) _poke();
    },
  );

  // The menus that open over the picture, in place. Each keeps the arrows to itself while it
  // is open; closing it puts focus back on the control it was opened from.
  final _panelRegion = DpadRegionNode(debugLabel: 'player menu');
  final _syncRegion = DpadRegionNode(debugLabel: 'subtitle sync');
  final _episodesRegion = DpadRegionNode(debugLabel: 'episodes');
  final _sourcesRegion = DpadRegionNode(debugLabel: 'other sources');

  // In a Party room, before it fills the window, the player is a tile on the room's page. To
  // a D-pad the tile is one stop: OK makes it fill the window (where the two states apply),
  // Right steps onto its controls, and they stay up while focus is on the tile.
  final _tileNode = FocusNode(debugLabel: 'room player tile');

  // ── touch: lock and swipe gestures ──
  bool _locked = false; // UI hidden, touches ignored
  bool _lockHint = false; // unlock button, shown for a moment after a tap while locked
  Timer? _lockTimer;
  String? _hud; // 'volume' or 'brightness' while a swipe adjusts it
  double _hudValue = 0;
  Timer? _hudTimer;
  double? _brightness;
  bool _brightnessChanged = false;
  bool _dragBrightness = false;
  double _swipeLevel = 0; // where the swipe has the volume, before it rests on 100% (snapToFullVolume)
  bool _panel = false;
  bool _sync = false; // subtitle sync panel
  double _subOffset = 0; // seconds added to subtitle times
  bool _fullscreen = false;
  _Tab _tab = _Tab.sources;
  Timer? _hide;
  Timer? _noteTimer;
  String? _note; // brief line under the spinner after a switch

  int _source = 1;
  List<StreamVariant> _variants = const []; // renditions of the current server; empty = just one
  int? _variant; // index into [_variants]; null = Auto
  String _playUrl = ''; // upstream playlist being played: the source, or one of its variants
  int _videoW = 0, _videoH = 0;

  // ── Player extras: picture, sleep timer, display, other players (More tab) ──
  late final _effects = pz.PictureEffects(_player);
  late final _display = pz.DisplayMatch(_player);
  int _zoom = 100; // %, this session only

  // ── the picture's shape (picture_shape.dart) and, on a phone, which way the screen is turned ──

  /// Fit, Fill and Stretch come from Settings (this screen's); a forced shape lasts until the
  /// player closes.
  PictureShape _shape = PictureShape.remembered(AppSettings.pictureShape.value);

  /// What the engine was last given, so a size change or a new file writes only what changed.
  final _shapeSent = <String, String>{};
  Size? _shapeBox; // the picture's box when Stretch was last worked out

  /// The phone was turned from the player: it is let go of when the player closes, or shrinks.
  bool _turned = false;
  int? _sleepMinutes; // null: off; -1: at the end of this episode
  DateTime? _sleepAt;
  Timer? _sleepTimer;
  bool _pipOk = false;
  List<pz.ExternalPlayer> _externals = const [];
  bool _displayTried = false; // refresh-rate matching runs once per video
  bool _panelOverDock = false; // a short window: the panel needs the dock's room
  bool _subsLoading = true;
  List<pz.AudioTrack> _audioTracks = const [];
  pz.AudioTrack? _audioNow;
  List<SyncCue> _cues = const []; // lines of the subtitle in use, for the sync panel
  // ── automatic subtitle sync (subtitle_auto_sync.dart): it finds the timing, the page applies it ──
  late final _autoSync = SubtitleAutoSync(_AutoSyncPlayback(this), onFit: (_) => _applySyncMap(_position.value.inMilliseconds / 1000));
  bool _syncSaid = false; // the "synced" note was shown for this file
  DateTime _syncReported = DateTime(0); // when a party last heard of a change
  double? _autoOffset; // the delay it set last (the next file may be timed too); null once you set one
  pz.Media? _lastOpened; // what the player opened last (the sound is heard from it)
  String _subtitle = AppSettings.autoSubtitles.value ? AppSettings.subtitleLanguage.value : 'Off';
  double _speed = 1;
  double _volume = playersHaveVolume ? 80 : 100; // (on a TV the remote sets the volume)

  // ── watch party ──
  Timer? _partyTimer;
  int _partyTicks = 0;
  Timer? _partyDebounce;
  int? _partySubBusy; // the load whose host's subtitle is being put on here
  String? _partySubFor; // the host's subtitle (its link) this player has answered: on, or tried
  bool _partySubExact = false; // what's on is the host's own file (this device's link to it)
  String? _partySubSaid; // the host's subtitle we said wouldn't load here (said once)
  final _subFailed = <String>{}; // subtitle links that wouldn't load for this video
  final _catchUp = PartyCatchUp(); // a follower keeping up with the host (data/party/party_catch_up.dart)
  Timer? _stallTimer;
  Timer? _startTimer;
  (StreamSource, int)? _watched; // what the start-up watch is on: the source and its load
  bool _stalled = false; // buffering for over a second: the room waits for us
  bool _autoPaused = false; // the host paused because someone is loading
  List<String> _waitingFor = const [];
  bool _ownSubs = false; // a follower picked their own subtitles: the host's no longer apply
  DateTime? _commandAt; // a follower with control just played, paused or seeked

  @override
  void initState() {
    super.initState();
    sub.playingAudioLanguage = null; // (told again once this video's sound is known)
    WidgetsBinding.instance.addObserver(this);
    _picture.attach();
    AppSettings.videoBrightness.addListener(_pictureBrightnessChanged);
    if (!widget.mini) {
      ContentWarning.of(widget.media).then((w) {
        if (!mounted || w == null) return;
        _warning = w;
        if (_started) _showWarning();
      });
    }
    SubLog.line('==== player opened: ${widget.media.title}${widget.media.isTv ? ' (show)' : ''}');
    if (SubLog.enabled) unawaited(_player.setLogLevel('info').catchError((Object _) {}));
    _poke();
    _scheduleUpNext();
    if (widget.party) {
      WatchParty.playerOpen++;
      WatchParty.state.addListener(_partyChanged);
      // host: a heartbeat every 4 s; followers: drift checks every second
      _partyTimer = Timer.periodic(const Duration(seconds: 1), (_) => _partyTick());
      WidgetsBinding.instance.addPostFrameCallback((_) => _partyChanged());
      _subs.add(WatchParty.commands.listen(_onCommand));
    }
    _subs
      ..add(_player.streams.playing.listen((v) {
        if (_pipOk) unawaited(pz.Pip.setAutoReady(v && !widget.mini, width: _videoW > 0 ? _videoW : 16, height: _videoH > 0 ? _videoH : 9));
        if (mounted) setState(() => _playing = v);
        if (!v) _saveProgress();
        if (v) _track(playing: true);
        if (v) _discord();
        _partyReport();
      }))
      ..add(_player.streams.buffering.listen((v) {
        if (!mounted) return;
        setState(() => _buffering = v);
        // the film comes first: it has stopped to load while its sound was being listened to
        if (v && _autoSync.earAtWork && _started && !_reopening && DateTime.now().difference(_seekAt) > const Duration(seconds: 3)) _autoSync.earGivesWay();
        // the report card counts a stop to load again (a seek's own loading is not one)
        if (v && _card.frameShown && !_reopening && DateTime.now().difference(_seekAt) > const Duration(seconds: 3)) _card.edit((r) => r.withRebuffer());
        if (!widget.party) return;
        _stallTimer?.cancel();
        if (v) {
          _stallTimer = Timer(const Duration(seconds: 1), () => _setStalled(true));
        } else {
          _catchUp.loaded();
          _setStalled(false);
        }
      }))
      ..add(_player.streams.position.listen((p) {
        if (_reopening) return;
        p += _offsetDur;
        final target = _seekTarget;
        if (target != null) {
          // mpv reports the old spot for a moment after a seek; keep the bar on the target
          final landed = (p - target).abs() < const Duration(milliseconds: 1500);
          if (!landed && DateTime.now().difference(_seekAt) < const Duration(seconds: 15)) return;
          _seekTarget = null;
          _position.value = p; // land the bar right away
          _discord(); // (Discord's bar too)
        }
        final secs = p.inMilliseconds / 1000;
        _autoSync.position(secs);
        _applySyncMap(secs);
        if (_veil && !_buffering && mounted) setState(() => _veil = false);
        // mpv reports the position every frame; the bar only needs a few updates a second,
        // and each update rebuilds it
        if ((p - _position.value).abs() >= const Duration(milliseconds: 200)) _position.value = p;
        _checkUpNext(p);
        _checkSegment(p);
        if (DateTime.now().difference(_savedAt) > const Duration(seconds: 10)) _saveProgress();
        if (!_started && !_buffering && p > Duration.zero && mounted) {
          setState(() => _started = true);
          _discord();
          _showWarning();
          // (Streaming mode off: where it played from, for picking it up again)
          final pick = _pick;
          if (pick != null && !widget.party) LastSource.remember(widget.media, pick.stream, season: _ep?.season, episode: _ep?.number);
        }
      }))
      ..add(_player.streams.duration.listen((d) {
        if (!_reopening && d > Duration.zero) _duration.value = d + _offsetDur;
      }))
      ..add(_player.videoSize.listen(_onVideoSize))
      ..add(_player.streams.completed.listen((done) {
        if (done && _sleepMinutes == -1) _sleepNow();
        // (the position stops moving at the end: the card for the end is looked for here)
        _atEnd = done;
        if (done) _checkUpNext(_position.value);
      }))
      ..add(_player.streams.buffer.listen((b) => _buffered.value = b + _offsetDur))
      ..add(_player.streams.tracks.listen((t) {
        final audio = t.audio.where((a) => a.id != 'auto' && a.id != 'no').toList();
        if (mounted) setState(() => _audioTracks = audio);
        _audioByLanguage(audio);
        _scanTimer?.cancel();
        _scanTimer = Timer(const Duration(milliseconds: 300), _scanEmbedded);
        // after every load (a reopen for a seek, a quality or server switch), make sure the
        // subtitle you picked is the one showing
        // (on Media3 always: it turns a file's default track on by itself, also with subtitles off)
        if (_subPath != null || _embeddedSid != null || _media3) {
          _subCheckTimer?.cancel();
          _subCheckTimer = Timer(const Duration(milliseconds: 700), () => _checkSubs('tracks changed'));
        }
      }))
      ..add(_player.streams.track.listen((t) {
        if (!mounted) return;
        setState(() => _audioNow = t.audio);
        _followAudio();
      }))
      ..add(_player.streams.log.listen(_mpvLog))
      ..add(_player.streams.log.listen(_watchForDroppedPart))
      ..add(_player.streams.log.listen(_watchForBusyServer))
      // (the report card: the first frame, and why it did not play)
      ..add(_player.streams.playbackRestart.listen((_) {
        // (a seek has landed: the next of a run of skips may go, and the picture is back)
        _seekBurst.landed();
        _frozen.frame();
        _reportFirstFrame();
        if (_onUsenet) _usenet.firstFrame(_pick?.stream);
      }))
      ..add(_player.streams.fileLoaded.listen((_) => unawaited(_applyShape(fresh: true))))
      // (why it did not play: on the report card, and said on screen when it ended the video)
      ..add(_player.streams.fileLoadFailed.listen((_) => _gaveUp = true))
      ..add(_player.streams.error.listen(_onPlayerError))
      ..add(_player.secondaryLines.listen(_autoSyncHeard))
      ;
    if (_media3) {
      _subs
        // Media3 styles its subtitles once a video is open, and doesn't say when the picture's
        // size changes: both are done as each video starts showing
        ..add(_player.streams.fileLoaded.listen((_) => unawaited(_applySubtitleStyle())))
        ..add(_player.streams.playbackRestart.listen((_) => unawaited(_readVideoSize())))
        ..add(_player.streams.backendSwitched.listen((_) => _handedToMpv()));
      // Settings > Playback: a video Media3 can't play goes to mpv, or is said not to play
      unawaited(_player.setAllowMpvFallback(PlayerEngine.handOver));
    }
    // Buffer about three minutes ahead. 4K runs ~16 Mbps (~360 MB for 3 min), held in memory.
    //
    // Not the byte limits on Android. mpv fills whatever it is allowed, and its Android core
    // sets its own limits from the device's memory class as it starts (32 to 100 MB ahead,
    // narrowed again when Android says memory is short). These two used to replace that with
    // 528 MB on every phone and TV, also on the mpv a Media3 player hands a video to. A
    // 15 Mbps film never gets there in three minutes; a 4K HDR or Dolby Vision remux at
    // 60 to 80 Mbps fills it in under a minute, on TVs with 2 GB in all, where Android then
    // takes the app or its decoder. Upstream never sends them.
    {
      final mpv = _player;
      final ownBudget = defaultTargetPlatform == TargetPlatform.android;
      for (final (k, v) in [
        ('cache', 'yes'),
        ('cache-secs', '180'),
        ('demuxer-readahead-secs', '180'),
        if (!ownBudget) ('demuxer-max-bytes', '400MiB'),
        if (!ownBudget) ('demuxer-max-back-bytes', '128MiB'), // ~30 s+ behind even at 4K
        ('demuxer-seekable-cache', 'yes'),
        // (Android: a rebuffer waits for 5 s of the video before it goes on, as Media3 does,
        // LoadControlPolicy. mpv's own 1 s made a link that barely keeps up with a 4K stream
        // stop every few seconds. A live stream sets its own, file-local.)
        if (ownBudget) ('cache-pause-wait', '5'),
      ]) {
        unawaited(mpv.setProperty(k, v));
      }
    }
    // mpv draws the subtitles; VyseTV's subtitle settings become its style
    unawaited(_applySubtitleStyle());
    for (final setting in _subtitleSettings) {
      setting.addListener(_subtitleStyleChanged);
    }
    // sound and picture settings (Audio and More tabs)
    unawaited(_applySound());
    unawaited(_applyPicture());
    for (final setting in _soundSettings) {
      setting.addListener(_soundChanged);
    }
    for (final setting in _pictureSettings) {
      setting.addListener(_pictureChanged);
    }
    AppSettings.autoSyncSubtitles.addListener(_autoSyncSetting);
    pz.Pip.active.addListener(_pipChanged);
    pz.Pip.isSupported().then((ok) {
      if (mounted && ok && !widget.embedded) setState(() => _pipOk = true);
    });
    pz.ExternalPlayer.available().then((list) {
      if (mounted) setState(() => _externals = list);
    });
    FocusManager.instance.addListener(_onFocusChange);
    // start the player where the volume control says it is
    unawaited(_player.setVolume(_volume));
    if (_touch) {
      ScreenBrightness.instance.application.then<void>((b) => _brightness = b, onError: (Object _) {});
    }
    _openSideways();
    _loadAndPlay();
    // Opened from a plain Play button: fill in the episode's name and length.
    final ep = _ep;
    if (_store != null && ep != null && ep.name == null) {
      _store.season(ep.season).then((eps) {
        final hit = eps.where((x) => x.number == ep.number).firstOrNull;
        if (mounted && hit != null && _ep == ep) setState(() => _ep = hit.toPlayer());
      }, onError: (Object _) {});
    }
  }

  @override
  void didUpdateWidget(_PlayerView old) {
    super.didUpdateWidget(old);
    // the room just went full screen with it: Esc, space and the arrows work straight away
    if (widget.expanded && !old.expanded) _keys.requestFocus();
    // and back to the room's tile: with a D-pad, the ring is on the tile it came from
    if (!widget.expanded && old.expanded && widget.embedded && !widget.mini && DpadPicture.dpad && _keys.hasFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _tile) _tileNode.requestFocus();
      });
    }
    // a watch party's room: sideways while its player fills the window, as you hold it on its tile
    if (widget.embedded && !widget.mini && old.expanded != widget.expanded) {
      if (widget.expanded) {
        _openSideways();
      } else {
        _letGoOfTurn();
      }
    }
    if (old.mini != widget.mini) {
      unawaited(_applyShape());
      // (the app around the small window goes back to how the phone is held, and the player is
      // sideways again when it's back)
      if (widget.mini) {
        _letGoOfTurn();
      } else {
        _openSideways();
      }
      // Android would shrink the whole app around a player that's already a small window
      if (_pipOk) unawaited(pz.Pip.setAutoReady(_playing && !widget.mini, width: _videoW > 0 ? _videoW : 16, height: _videoH > 0 ? _videoH : 9));
      // back from the small window: the controls show, and the keys are the player's again
      if (!widget.mini) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _poke();
          if (!widget.embedded || widget.expanded) _keys.requestFocus();
        });
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AppSettings.videoBrightness.removeListener(_pictureBrightnessChanged);
    _warningTimer?.cancel();
    _subCheckTimer?.cancel();
    _syncTimer?.cancel();
    SubLog.line('==== player closed');
    _letGoOfTurn();
    // (kept after the page has gone: Settings shows the last playback's report card)
    _card.close();
    for (final setting in _subtitleSettings) {
      setting.removeListener(_subtitleStyleChanged);
    }
    for (final setting in _soundSettings) {
      setting.removeListener(_soundChanged);
    }
    for (final setting in _pictureSettings) {
      setting.removeListener(_pictureChanged);
    }
    AppSettings.autoSyncSubtitles.removeListener(_autoSyncSetting);
    pz.Pip.active.removeListener(_pipChanged);
    if (_pipOk) unawaited(pz.Pip.setAutoReady(false));
    // the desktop mini player is the app window itself: give it back its size
    if (pz.Pip.active.value) unawaited(pz.Pip.exit());
    _sleepTimer?.cancel();
    _tapSkipTimer?.cancel();
    _autoSync.dispose();
    unawaited(_display.restore());
    _scanTimer?.cancel();
    _saveProgress();
    if (widget.server case final s?) unawaited(s.close()); // tells the server, then its pages reload
    TrackerHub.playerClosed(this);
    _torrentTimer?.cancel();
    if (_torrent != null) unawaited(Torrents.release(_torrent!)); // stop downloading it
    _usenet.release(); // the engine lets the release go
    _anime?.close();
    _hide?.cancel();
    _noteTimer?.cancel();
    _reopenTimer?.cancel();
    _seekBurst.cancel();
    _frozen.stop();
    // (for every player, not only one in a room: it was left running for 25 seconds after
    // the page had gone)
    _startTimer?.cancel();
    FocusManager.instance.removeListener(_onFocusChange);
    _picture.dispose();
    _tileNode.dispose();
    _panelRegion.dispose();
    _syncRegion.dispose();
    _episodesRegion.dispose();
    _sourcesRegion.dispose();
    _lockTimer?.cancel();
    _hudTimer?.cancel();
    // give the screen its own brightness back
    if (_brightnessChanged) ScreenBrightness.instance.resetApplicationScreenBrightness().catchError((Object _) {});
    for (final s in _subs) {
      s.cancel();
    }
    if (_fullscreen && isDesktopNative) windowManager.setFullScreen(false);
    AudioFocus.release(this);
    if (widget.party) {
      WatchParty.playerOpen--;
      WatchParty.state.removeListener(_partyChanged);
      _partyTimer?.cancel();
      _partyDebounce?.cancel();
      _stallTimer?.cancel();
      // the host leaving pauses everyone where they are (unless the watch was just stopped)
      if (WatchParty.state.value != null) _partyReport(playing: false);
      if (_follower) WatchParty.wait(false); // nobody waits for a player that's closed
    }
    _player.dispose();
    PartyPresence.stopped();
    DiscordStatus.video.hide(this);
    _position.dispose();
    _duration.dispose();
    _buffered.dispose();
    super.dispose();
  }

  (String, String)? _rePick; // a built-in subtitle to find again after Media3 handed over to mpv

  int _loadId = 0;
  final _subCache = <String, String>{};

  // fMP4 servers can't be seeked by mpv; they reopen a playlist trimmed at the target instead,
  // and everything mpv reports is shifted by where that playlist starts.
  bool _fragmented = false;

  String? _timeline; // fMP4 played as a segment timeline (StreamProxy.timeline): seeks natively
  double _offset = 0;
  // Opens of the same video at another spot still on their way. Counted, not a flag: a run of
  // skips on an fMP4 stream could start a reopen while the one before was still opening, and the
  // first to finish cleared the flag for both (the bar and the black veil then went by a file
  // that was being replaced).
  int _reopens = 0;
  bool _veil = false; // black over the video while a reopen swaps streams, so it doesn't flicker
  Timer? _reopenTimer;

  Duration? _seekTarget; // where the bar stays until the player catches up
  DateTime _seekAt = DateTime.now();

  // A run of skips reaches the engine as one seek in flight, the newest target winning; and a
  // picture a seek left stuck is brought back (see seek_burst.dart).
  late final _seekBurst = SeekBurst(_engineSeek);
  late final _frozen = FrozenPictureWatch(stuckNow: _pictureStuck, reseek: _engineSeek, reopen: (at) => unawaited(_reopenHere(at)));

  int _seekSeq = 0;

  int _openSeq = 0; // the newest load; an older one that finishes late is ignored
  String? _subPath; // the subtitle in use, as a file mpv loads with every open

  // ── Brightness (Settings > Playback > Player, or [ ] \ in the player) ──

  void _pictureBrightnessChanged() {
    if (!mounted) return;
    if (_notMpv) {
      setState(() {}); // (the dimming over the picture)
    } else {
      unawaited(_mpvBrightness());
    }
  }

  /// The sound picked in the Audio menu while watching, by its name; it comes before Settings >
  /// Playback > Audio language for the rest of this sitting.
  String? _audioWanted;
  int _audioSetFor = -1; // the load whose sound was already put on the language wanted

  /// Subtitle files are timed from the start of the film; mpv's clock starts at [_offset].
  /// mpv draws subtitles itself: full ASS/SSA styling via libass, and on Android's hardware
  /// path its own subtitle plane (Media3 draws its own too). An LG TV's player draws none for a
  /// subtitle file: there the lines come out of the engine as text and the app draws them
  /// (caption_overlay.dart).
  late final bool _mpvSubtitles = !_tvPlayer;

  void _subtitleStyleChanged() => unawaited(_applySubtitleStyle());

  /// Where mpv puts the subtitles (`sub-pos`, % of the height). They stay where they are when the
  /// controls show (they used to lift above them; the user preferred them still).
  double _subPos = 100;

  // ── sound (Audio tab) ──

  void _soundChanged() {
    unawaited(_applySound());
    if (mounted) setState(() {});
  }

  // ── picture (More tab) ──

  void _pictureChanged() {
    unawaited(_applyPicture());
    if (mounted) setState(() {});
  }

  // ── display and other players ──

  void _pipChanged() {
    if (mounted) setState(() {});
    unawaited(_applyShape()); // (a small window shows the whole picture)
  }

  // ── "Autoplay the best source" (Settings → Playback, for streaming mode off) ──
  // It never plays anything by itself. You pick the first source; the Next episode button (the
  // Up next card too) then plays the best match for the next one, by your autoplay order.

  final _fallback = AddonFallback(); // the next best (or closest) behind what's playing (data/sources/addon_fallback.dart)

  /// Next was pressed for the episode about to load. [_loadAndPlay] takes it and clears it.
  bool _nextPressed = false;

  // ── anime ──

  AnimeSession? _anime; // anime: this episode's servers and what they answered (data/anime/anime_session.dart)

  int _subsPicked = -1; // the load whose subtitle was picked automatically

  /// The subtitle you had when you left this film or episode, to put back (WatchEntry.subtitle).
  Map<String, dynamic>? _restoreSub;

  int _subSeq = 0; // the newest pick; an older one that finishes late is dropped
  Timer? _subCheckTimer;
  Timer? _syncTimer;

  String? _subRetried; // the subtitle file Media3 was handed a second time (never a third)

  // ── automatic subtitle sync (the timing itself: subtitle_auto_sync.dart) ──

  /// "Sync automatically" turned off or on while you watch (in the subtitle menu, or Settings):
  /// off stops it and undoes a timing it set; on lines the file up now, even over a timing of
  /// your own (you asked it to).
  void _autoSyncSetting() {
    if (!mounted) return;
    if (AppSettings.autoSyncSubtitles.value) {
      if (!_autoSync.active && _subPath != null && !_cameWithVideo(_activeSubTrack) && !(_follower && !_ownSubs)) {
        _autoOffset = _subOffset;
        _autoSyncStart();
      }
    } else {
      final its = _autoOffset != null && (_subOffset - _autoOffset!).abs() < .01;
      _autoSyncStop();
      _autoOffset = null;
      if (its && _subOffset != 0) {
        _subOffset = 0;
        _applySubDelay();
        if (widget.party) _partyReport();
      }
    }
    setState(() {});
  }

  // ── Half a video: a picture with no sound, or sound over a black screen ──

  int _droppedAt = -1; // the open whose dropped half has been said
  final _droppedParts = <String>{};
  bool _passthroughGivenUp = false; // this device refused the sound untouched: decoded from here on

  bool _gaveUp = false; // the player ended the video with an error: its words come next
  ({String title, String why, String hint})? _failure; // why it did not play, on screen

  // ── Stream info and the report card (player_info.dart, data/playback/playback_report.dart) ──

  /// What is playing and how it went, for the Stream info menu; the newest is kept for Settings.
  final _card = PlaybackReportCard();

  bool _saidLesser = false; // this video's "plays as …" note has been shown

  void _onFocusChange() {
    final typing = FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EditableText>() != null;
    if (typing != _typing && mounted) setState(() => _typing = typing);
  }

  // ── watch party ──

  /// Something changed in the room's watch: a new title or episode, or the host's state.
  void _partyChanged() {
    if (!mounted || !widget.party) return;
    final s = WatchParty.state.value;
    if (s == null) {
      if (_follower) {
        _player.pause();
        showToast(context, const Text('The watch party ended', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.groups_rounded);
      }
      return;
    }
    if (s.isMusic || s.isLive) {
      // whatever plays next in the room ends this: the video stops, a full-screen one closes
      _player.pause();
      if (!widget.embedded) _leave();
      return;
    }
    if (!_follower || s.mine) return;
    if (s.media.key != widget.media.key) {
      if (widget.embedded) return; // the room swaps in a player for it
      if (widget.mini) return _leave(); // no page of its own to open the new one on
      // the host picked something else: open it in place of this one
      final ep = s.season != null && s.episode != null ? PlayerEpisode(season: s.season!, number: s.episode!, name: s.episodeName) : null;
      final nav = Navigator.of(context);
      partyPlayer(s.media, ep).then((page) {
        if (!mounted) return;
        nav.pushReplacement(PageRouteBuilder(
          transitionDuration: const Duration(milliseconds: 360),
          pageBuilder: (_, _, _) => page,
          transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
        ));
      }, onError: (Object _) {});
      return;
    }
    if (widget.media.isTv && s.season != null && s.episode != null && (s.season != _ep?.season || s.episode != _ep?.number)) {
      _saveProgress();
      _switch('Loading ${episodeLabel(s.season, s.episode!)}', () {
        _ep = PlayerEpisode(season: s.season!, number: s.episode!, name: s.episodeName);
        _upNext = null;
        _episodes = false;
      });
      _pick = WatchParty.sourcePick(s);
      _scheduleUpNext();
      _loadAndPlay();
      return;
    }
    // the host is streaming a link everyone can play (or another one now): play that too
    final hostUrl = s.link?['url'];
    if (hostUrl is String && hostUrl != _sharedUrl && hostUrl != _sharedSkip) {
      if (s.source != null) _pick = WatchParty.sourcePick(s) ?? _pick;
      _resumeOverride = Duration(milliseconds: (s.now * 1000).round());
      _switch("Playing the host's stream", () {});
      _loadAndPlay();
      return;
    }
    // the host shared a source (or another one): play that exact one, from where they are
    if (s.source != null || _pick != null) {
      final shared = WatchParty.sourcePick(s);
      if (s.source != null && shared == null) return; // theirs for this episode isn't ready yet
      if (shared?.stream.partyKey != _pick?.stream.partyKey) {
        _pick = shared;
        _resumeOverride = Duration(milliseconds: (s.now * 1000).round());
        _switch('Switching source', () {});
        _loadAndPlay();
        return;
      }
    }
    _partyFollow();
  }

  /// Double-click is worked out by hand: a GestureDetector onDoubleTap holds every click on the
  /// screen (buttons included) for ~300ms while it waits for a second one.
  DateTime? _lastTap;

  // ── a phone or a tablet: double-tap a side to skip, hold for 2x ──
  final _taps = TapSkips();
  Timer? _tapSkipTimer;
  bool _chromeBeforeTaps = false; // the controls showed before the first tap of the run
  bool _held = false; // held down: playing at 2x

  @override
  Widget build(BuildContext context) {
    if (widget.mini) return _miniView();
    final size = MediaQuery.sizeOf(context);
    // a phone turned sideways is wider than the phone breakpoint, but it's still a phone
    final phone = Layout.isPhone(context) || (_touch && size.shortestSide < 600);
    // embedded in the room there's no window chrome over it (full screen on desktop when expanded)
    final top = _fullscreen || (widget.embedded && (!widget.expanded || isDesktopNative)) ? 0.0 : Layout.windowChrome(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final side = phone ? 16.0 : 32.0;
    // the rail and the dock; and with what's playing above them
    final showInfo = !widget.embedded || widget.expanded;
    final dockH = (phone ? 112.0 : 118.0) + bottomInset;
    final barH = dockH + (showInfo ? (phone ? 96.0 : 124.0) : 0);
    // (a TV's menu takes the whole screen: the dock steps aside, as for the episodes)
    _panelOverDock = _panel && (size.height < 520 || tvMenus);
    if (_mpvSubtitles && size.height > 0) {
      final rest = SubtitleStyle.basePosition;
      // bottom subtitles clear the controls while they show; top ones stay put
      _syncSubPos(rest);
    }
    // the whole width of a phone held upright; a phone on its side keeps the picture in view
    // (on a TV both are the whole screen, like the menus: tv_menus.dart)
    final syncW = tvMenus || size.width < 640 ? size.width : (phone ? math.min(500.0, size.width * .62) : math.min(540.0, size.width * .5));
    final episodesW = tvMenus || size.width < 640 ? size.width : (phone ? math.min(460.0, size.width * .6) : math.min(560.0, math.max(400.0, size.width * .5)));

    // Stretch follows the picture's box (a phone turned, a window resized): looked at once laid out
    if (_shape == PictureShape.stretch) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final box = (_videoKey.currentContext?.findRenderObject() as RenderBox?)?.size;
        if (box != null && box != _shapeBox) unawaited(_applyShape());
      });
    }
    final dpadNow = InputModeTracker.isKeyboardMode(context);
    // a menu opened or closed since the last build: focus follows it (after this frame), and
    // back on the controls their idle clock starts over
    _picture.menuIs(_openMenu, returned: _poke);

    // picture-in-picture: the small window shows the video and nothing else
    if (pz.Pip.active.value) return _pipView();
    return CallbackShortcuts(
      // while typing (e.g. the sync panel's search), letters, space and arrows go to the text
      bindings: _typing
          ? {const SingleActivator(LogicalKeyboardKey.escape): _keys.requestFocus}
          : {
        // Back: Escape, a remote's Back, a controller's B. Held, it is still one Back. (With
        // a D-pad on a room's tile, Back is the room's: the tile does nothing with it.)
        if (!(_tile && dpadNow)) ...{
          const SingleActivator(LogicalKeyboardKey.escape, includeRepeats: false): _backKey,
          const SingleActivator(LogicalKeyboardKey.goBack, includeRepeats: false): _backKey,
          const SingleActivator(LogicalKeyboardKey.browserBack, includeRepeats: false): _backKey,
          const SingleActivator(LogicalKeyboardKey.gameButtonB, includeRepeats: false): _backKey,
        },
        // a remote's media keys, wherever focus is
        const SingleActivator(LogicalKeyboardKey.mediaPlayPause, includeRepeats: false): _togglePause,
        const SingleActivator(LogicalKeyboardKey.mediaPlay, includeRepeats: false): () {
          if (!_playing) _togglePause();
        },
        const SingleActivator(LogicalKeyboardKey.mediaPause, includeRepeats: false): () {
          if (_playing) _togglePause();
        },
        const SingleActivator(LogicalKeyboardKey.mediaFastForward): () => _seek(_position.value + Duration(seconds: AppSettings.seekSeconds.value)),
        const SingleActivator(LogicalKeyboardKey.mediaSkipForward): () => _seek(_position.value + Duration(seconds: AppSettings.seekSeconds.value)),
        const SingleActivator(LogicalKeyboardKey.mediaRewind): () => _seek(_position.value - Duration(seconds: AppSettings.seekSeconds.value)),
        const SingleActivator(LogicalKeyboardKey.mediaSkipBackward): () => _seek(_position.value - Duration(seconds: AppSettings.seekSeconds.value)),
        const SingleActivator(LogicalKeyboardKey.mediaTrackNext, includeRepeats: false): _playNext,
        const SingleActivator(LogicalKeyboardKey.mediaTrackPrevious, includeRepeats: false): _playPrevious,
        const SingleActivator(LogicalKeyboardKey.space): _togglePause,
        const SingleActivator(LogicalKeyboardKey.keyS): () => _openPanel(),
        const SingleActivator(LogicalKeyboardKey.keyC): () => _openPanel(_Tab.subtitles),
        const SingleActivator(LogicalKeyboardKey.keyF): _toggleFullscreen,
        const SingleActivator(LogicalKeyboardKey.keyE): _toggleEpisodes,
        const SingleActivator(LogicalKeyboardKey.keyN): _playNext,
        const SingleActivator(LogicalKeyboardKey.keyP): _playPrevious,
        if (_pipOk) const SingleActivator(LogicalKeyboardKey.keyI, includeRepeats: false): _enterPip,
        const SingleActivator(LogicalKeyboardKey.keyM): _minimize,
        const SingleActivator(LogicalKeyboardKey.bracketLeft): () => _stepBrightness(-10),
        const SingleActivator(LogicalKeyboardKey.bracketRight): () => _stepBrightness(10),
        const SingleActivator(LogicalKeyboardKey.backslash): () => _stepBrightness(0),
        // With focus on the picture (the controls hidden, or a mouse in charge) the arrows
        // are the player's: Left and Right seek, as always; Up, Down and OK bring the controls
        // up. With focus on a control they move between controls instead.
        if (_keys.hasPrimaryFocus) ...{
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _seek(_position.value - Duration(seconds: AppSettings.seekSeconds.value)),
          const SingleActivator(LogicalKeyboardKey.arrowRight): () => _seek(_position.value + Duration(seconds: AppSettings.seekSeconds.value)),
          const SingleActivator(LogicalKeyboardKey.arrowUp, includeRepeats: false): _enterControls,
          const SingleActivator(LogicalKeyboardKey.arrowDown, includeRepeats: false): _enterControls,
          const SingleActivator(LogicalKeyboardKey.enter, includeRepeats: false): _okOnPicture,
          const SingleActivator(LogicalKeyboardKey.numpadEnter, includeRepeats: false): _okOnPicture,
          const SingleActivator(LogicalKeyboardKey.select, includeRepeats: false): _okOnPicture,
          const SingleActivator(LogicalKeyboardKey.gameButtonA, includeRepeats: false): _okOnPicture,
        },
      },
      child: Focus(
        focusNode: _keys,
        autofocus: !widget.embedded, // in the room, the chat box keeps the keyboard until you click the video
        // (the room's tile as a focus stop; anywhere else this is nothing at all)
        child: FocusableWrapper(
         focusNode: _tileNode,
         canRequestFocus: _tile,
         // (focus moves to the picture first: the tile stops being a control as the window fills)
         onSelect: () {
           _keys.requestFocus();
           widget.onExpand?.call();
         },
         onFocusChange: (_) {
           if (mounted && _tile) _poke();
         },
         disableScale: true,
         borderRadius: 12,
         child: Material(
          // Transparent: the video is a native surface behind Flutter (see VyseVideo).
          color: Colors.transparent,
          child: MouseRegion(
            cursor: _chrome || _sync || _episodes ? MouseCursor.defer : SystemMouseCursors.none,
            onHover: (_) => _poke(),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragStart: _canSwipe ? (d) => _swipeStart(d, size.width) : null,
              onVerticalDragUpdate: _canSwipe ? (d) => _swipeUpdate(d, size.height) : null,
              onVerticalDragEnd: _canSwipe ? (_) => _swipeEnd() : null,
              onTapUp: (d) => _pictureTap(d.localPosition.dx, size.width),
              onLongPressStart: _touch && _canSwipe ? (_) => _holdStart() : null,
              onLongPressEnd: _touch ? (_) => _holdEnd() : null,
              onLongPressCancel: _touch ? _holdEnd : null,
              child: Stack(children: [
                // The player: mpv renders into a native surface behind Flutter; VyseVideo
                // clears the pixels here so it shows through whatever the page paints below.
                Positioned.fill(child: pz.VyseVideo(key: _videoKey, player: _player)),
                // (Media3 and a TV's player can't change the picture: dimmer is a shade over it)
                if (_notMpv && _pictureBrightness < 100)
                  Positioned.fill(child: IgnorePointer(child: ColoredBox(color: Colors.black.withValues(alpha: (100 - _pictureBrightness) / 100)))),
                if (_veil) const Positioned.fill(child: ColoredBox(color: Colors.black)),
                if (!_started)
                  Positioned.fill(child: RepaintBoundary(child: PlayerBackdrop(media: widget.media))),
                // on a phone the middle button turns into the spinner while the controls are up
                if (_loadingSources || (_buffering && (!phone || !_chromeUp)))
                  Center(child: RepaintBoundary(child: PlayerSpinner(note: _error ?? _note ?? _loadNote ?? (_torrent != null ? _torrentNote : _searchNote))))
                // the player gave the video up: why, where the spinner was
                else if (_failureNow case final f? when !(phone && _chromeUp))
                  Center(child: RepaintBoundary(child: PlaybackProblem(title: f.title, why: f.why, hint: f.hint))),
                // a phone or a tablet: what taps on a side skipped, and 2x while held
                if (_taps.side != 0)
                  Positioned(
                    top: 0,
                    bottom: 0,
                    left: _taps.side < 0 ? side + 24 : null,
                    right: _taps.side > 0 ? side + 24 : null,
                    child: Center(child: PlayerSkipBadge(forward: _taps.side > 0, seconds: _taps.count * AppSettings.seekSeconds.value)),
                  ),
                if (_held) Positioned(top: top + 18, left: 0, right: 0, child: const Center(child: PlayerFastBadge())),
                // the content warning, top left (under the title while the controls are up)
                if (_warning case final w?)
                  Positioned(
                    left: side + 12 + MediaQuery.paddingOf(context).left,
                    top: top + (_chromeUp ? (phone ? 70 : 104) : (phone ? 20 : 40)),
                    child: AnimatedOpacity(
                      opacity: _warningUp && !_panel && !_episodes && !_sync ? 1 : 0,
                      duration: const Duration(milliseconds: 450),
                      child: ContentWarningOverlay(warning: w, scale: tvMenus ? 1.3 : (phone ? .9 : 1)),
                    ),
                  ),
                // Shade behind the controls, so they read over any picture.
                _fade(
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: SizedBox(
                      height: barH + 120,
                      width: double.infinity,
                      child: const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.bottomCenter,
                            end: Alignment.topCenter,
                            colors: [Color(0xE6000000), Color(0xA6000000), Color(0x00000000)],
                            stops: [0, .5, 1],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                _fade(
                  const Align(
                    alignment: Alignment.topCenter,
                    child: SizedBox(
                      height: 130,
                      width: double.infinity,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x8C000000), Color(0x00000000)]),
                        ),
                      ),
                    ),
                  ),
                ),
                // mpv and Media3 draw their own subtitles (see _mpvSubtitles). An LG TV's player
                // hands a subtitle file's lines over as text: drawn here, where Settings puts
                // them, and they stay there when the controls show.
                if (!_mpvSubtitles)
                  Positioned.fill(
                    child: CaptionOverlay(
                      lines: _player.subText,
                      initial: _player.currentSubText,
                      pictureAspect: _shapeNow == PictureShape.fit && _zoom <= 100 && _videoW > 0 && _videoH > 0 ? _videoW / _videoH : null,
                      // (a Samsung TV's player hands a Blu-ray's picture subtitles over too)
                      pictures: _tvPlayer ? _player.subPicture : null,
                      initialPicture: _player.currentSubPicture,
                      videoHeight: _videoH,
                    ),
                  ),
                // Top: back, and the room's and the lock's buttons.
                _fade(
                  Align(
                    alignment: Alignment.topCenter,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(side - 10, top + (phone ? 10 : 18), side - 10, 0),
                      child: DpadRail(onEdge: _picture.toWindowBar, child: Row(children: [
                        if (!widget.embedded || widget.expanded) ...[
                          PlayerIconButton(icon: Icons.arrow_back_rounded, tooltip: widget.embedded ? 'Back to the room (Esc)' : 'Back (Esc)', onTap: _back),
                          const SizedBox(width: 8),
                        ],
                        if (widget.onMinimize != null)
                          PlayerIconButton(icon: Icons.keyboard_arrow_down_rounded, tooltip: 'Minimize: keep watching in a small window (M)', size: 28, onTap: _minimize),
                        const Spacer(),
                        if (widget.party) const PlayerVoiceButtons(),
                        if (_touch) PlayerIconButton(icon: Icons.lock_open_rounded, tooltip: 'Lock', onTap: () => _setLocked(true)),
                      ])),
                    ),
                  ),
                ),
                if (phone && !_loadingSources)
                  _fade(
                    Center(
                      child: PlayerPhoneTransport(
                        paused: !_playing,
                        buffering: _buffering,
                        note: _error ?? _note,
                        onPause: _togglePause,
                        onSeek: _seek,
                        position: _position,
                      ),
                    ),
                  ),
                // Bottom: what's playing, the rail, the dock.
                _fade(
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(side, 0, side, (phone ? 8 : 12) + bottomInset),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (showInfo) ...[
                            ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: phone ? double.infinity : size.width * .55),
                              child: NowPlaying(
                                title: widget.media.title,
                                logo: _logo,
                                episode: _ep == null ? null : '${episodeLabel(_ep!.season, _ep!.number)}${_ep!.name == null ? '' : '  ·  ${_ep!.name}'}',
                                source: _value(_Tab.sources),
                                addon: _pick?.stream.addon,
                                badges: _nowBadges,
                                phone: phone,
                                onSource: () => _openPanel(_Tab.sources),
                              ),
                            ),
                            SizedBox(height: phone ? 10 : 16),
                          ],
                          RailCaption(position: _position, duration: _duration, chapters: _chapters, rate: _speed),
                          PlayerRail(
                            position: _position,
                            duration: _duration,
                            buffered: _buffered,
                            chapters: _chapters,
                            marks: _segments,
                            onSeek: _seek,
                            seekSeconds: AppSettings.seekSeconds.value,
                          ),
                          if (phone)
                            PhoneTools(
                              subtitlesOn: _subtitle != 'Off',
                              onSubtitles: () => _openPanel(_Tab.subtitles),
                              onAudio: () => _openPanel(_Tab.audio),
                              onSettings: _openPanel,
                              onEpisodes: _store == null ? null : _toggleEpisodes,
                              onNext: _store == null && widget.anime == null ? null : _playNext,
                              onPrevious: _store == null ? null : _playPrevious,
                              shapeLabel: _shape == PictureShape.fit ? null : _shape.label,
                              onShape: () {
                                _setShape(_shape.next, note: true);
                                _poke(); // (the controls stay up to read what it changed to)
                              },
                              landscape: size.width > size.height,
                              onRotate: _turnable ? _turn : null,
                            )
                          else if (tvMenus)
                            TvDock(
                              paused: !_playing,
                              subtitlesOn: _subtitle != 'Off',
                              onPause: _togglePause,
                              onSubtitles: () => _openPanel(_Tab.subtitles),
                              onAudio: () => _openPanel(_Tab.audio),
                              onSources: () => _openPanel(_Tab.sources),
                              onSettings: _openPanel,
                              onInfo: () => _openPanel(_Tab.info),
                              onEpisodes: _store == null ? null : _toggleEpisodes,
                              onNext: _store == null && widget.anime == null ? null : _playNext,
                              onPrevious: _store == null ? null : _playPrevious,
                            )
                          else
                            PlayerDock(
                              paused: !_playing,
                              seekSeconds: AppSettings.seekSeconds.value,
                              volume: _volume,
                              maxVolume: volumeTopOf(_player), // (130: the boost, where mpv plays)
                              showVolume: playersHaveVolume, // (a TV: the remote sets it)
                              subtitlesOn: _subtitle != 'Off',
                              fullscreen: _fullscreen,
                              onPause: _togglePause,
                              onBack: () => _seek(_position.value - Duration(seconds: AppSettings.seekSeconds.value)),
                              onForward: () => _seek(_position.value + Duration(seconds: AppSettings.seekSeconds.value)),
                              onVolume: (v) {
                                setState(() => _volume = v);
                                _player.setVolume(v);
                              },
                              onSubtitles: () => _openPanel(_Tab.subtitles),
                              onAudio: () => _openPanel(_Tab.audio),
                              onSpeed: () => _openPanel(_Tab.speed),
                              onSources: () => _openPanel(_Tab.sources),
                              onSettings: _openPanel,
                              onEpisodes: _store == null ? null : _toggleEpisodes,
                              onNext: _store == null && widget.anime == null ? null : _playNext,
                              onPrevious: _store == null ? null : _playPrevious,
                              onPip: _pipOk && !widget.embedded ? _enterPip : null,
                              onFullscreen: isDesktopNative ? _toggleFullscreen : null,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                // Settings panel.
                Positioned.fill(
                  child: ExcludeFocus(
                    excluding: !_panel,
                    child: DpadRegion(
                      node: _panelRegion,
                      child: PlayerPanel(
                        open: _panel,
                        tab: _tab,
                        side: side,
                        top: top,
                        dockH: dockH,
                        onTab: (t) => setState(() => _tab = t),
                        body: _body,
                        // (a TV's screens: any menu's contents, and what each has in use)
                        bodyOf: _pane,
                        value: _value,
                      ),
                    ),
                  ),
                ),
                // Subtitle sync, from the right edge like the home rail.
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 340),
                  curve: Curves.easeOutCubic,
                  top: 0,
                  bottom: 0,
                  width: syncW,
                  right: _sync || tvMenus ? 0 : -syncW,
                  child: IgnorePointer(
                    ignoring: !_sync,
                    child: AnimatedOpacity(
                      opacity: _sync ? 1 : 0,
                      duration: const Duration(milliseconds: 220),
                      child: ExcludeFocus(
                        excluding: !_sync,
                        child: DpadRegion(
                        node: _syncRegion,
                        child: SubtitleSyncPanel(
                        cues: _cues,
                        position: _position,
                        duration: _duration,
                        playing: _playing,
                        onPlayPause: _togglePause,
                        onSeekBy: (s) => _seek(_position.value + Duration(milliseconds: (s * 1000).round())),
                        offset: _subOffset,
                        onOffset: (v) {
                          if (_follower) _ownSubs = true; // their own timing from now on
                          // yours from now on: the automatic sync stops for this file
                          _autoOffset = null;
                          _autoSyncStop();
                          setState(() => _subOffset = v);
                          _applySubDelay();
                          // the sync panel nudges in small steps: send where it settles
                          _partyDebounce?.cancel();
                          _partyDebounce = Timer(const Duration(milliseconds: 400), _partyReport);
                        },
                        onClose: () => setState(() => _sync = false),
                      ),
                      ),
                      ),
                    ),
                  ),
                ),
                if (_store != null && _ep != null)
                  AnimatedPositioned(
                    duration: const Duration(milliseconds: 340),
                    curve: Curves.easeOutCubic,
                    top: 0,
                    bottom: 0,
                    width: episodesW,
                    right: _episodes || tvMenus ? 0 : -episodesW,
                    child: IgnorePointer(
                      ignoring: !_episodes,
                      child: AnimatedOpacity(
                        opacity: _episodes ? 1 : 0,
                        duration: const Duration(milliseconds: 220),
                        child: TickerMode(
                          enabled: _episodes,
                          child: ExcludeFocus(
                            excluding: !_episodes,
                            child: DpadRegion(
                              node: _episodesRegion,
                              child: EpisodesPanel(
                                store: _store,
                                current: _ep!,
                                onPick: _goTo,
                                onClose: () => setState(() => _episodes = false),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                if (widget.party)
                  Positioned(
                    top: MediaQuery.paddingOf(context).top + (phone ? 64 : 84),
                    left: 0,
                    right: 0,
                    child: IgnorePointer(
                      child: AnimatedOpacity(
                        opacity: (_chrome && !_locked) || _waitingFor.isNotEmpty ? 1 : 0,
                        duration: const Duration(milliseconds: 200),
                        child: Center(child: PlayerPartyPill(host: _host, control: WatchParty.canCommand, waitingFor: _waitingFor)),
                      ),
                    ),
                  ),
                // The room: who's in the call, its chat, and a talk button on phones.
                if (widget.party && (!widget.embedded || widget.expanded))
                  Positioned(
                    left: side + MediaQuery.paddingOf(context).left,
                    top: top + (phone ? 104 : 124),
                    child: Offstage(
                      offstage: size.width < 640 && (_sync || _episodes || _panel), // they fill a narrow screen
                      child: PartyStrip(controlsUp: _chromeUp && !_locked, touch: _touch, compact: phone, onDone: _keys.requestFocus),
                    ),
                  ),
                // Skip intro / recap / preview / credits.
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 320),
                  curve: Curves.easeOutCubic,
                  right: side,
                  bottom: _chrome && !_locked ? dockH + 10 : 24 + bottomInset,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 260),
                    transitionBuilder: (child, a) => FadeTransition(
                      opacity: a,
                      child: SlideTransition(position: Tween(begin: const Offset(.15, 0), end: Offset.zero).animate(a), child: child),
                    ),
                    child: _segNow == null || _upNext != null || _sync || _episodes || _locked || _panel
                        ? const SizedBox.shrink()
                        : PlayerSkipButton(
                            key: ValueKey(_segNow),
                            segment: _segNow!,
                            position: _position,
                            duration: _duration,
                            compact: phone,
                            onTap: _skipSegment,
                          ),
                  ),
                ),
                // Up next: rides above the controls, drops lower when they hide.
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 320),
                  curve: Curves.easeOutCubic,
                  right: side,
                  left: phone ? side : null,
                  width: phone ? null : 440,
                  bottom: _chrome ? dockH + 10 : 24 + bottomInset,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 320),
                    transitionBuilder: (child, a) => FadeTransition(
                      opacity: a,
                      child: SlideTransition(position: Tween(begin: const Offset(.12, 0), end: Offset.zero).animate(a), child: child),
                    ),
                    child: _upNext == null || _sync || _episodes || _locked
                        ? const SizedBox.shrink()
                        : UpNextCard(
                            key: ValueKey('${_upNext!.season}/${_upNext!.number}'),
                            episode: _upNext!,
                            label: _nextLabel,
                            auto: _upNextAtEnd,
                            compact: phone,
                            countdown: upNextWait,
                            onPlay: () {
                              final next = _upNext;
                              if (next != null) _goTo(next, next: true);
                            },
                            onDismiss: () => setState(() {
                              if (_upNextAtEnd) {
                                _endDismissed = true;
                              } else {
                                _upNextDismissed = true;
                              }
                              _upNext = null;
                              _upNextAtEnd = false;
                            }),
                          ),
                  ),
                ),
                if (_locked)
                  Positioned(
                    left: side,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: IgnorePointer(
                        ignoring: !_lockHint,
                        child: AnimatedOpacity(
                          opacity: _lockHint ? 1 : 0,
                          duration: const Duration(milliseconds: 200),
                          child: PlayerUnlockButton(onTap: () => _setLocked(false)),
                        ),
                      ),
                    ),
                  ),
                if (_hud != null)
                  Align(
                    alignment: const Alignment(0, -.55),
                    child: IgnorePointer(child: PlayerSwipeHud(brightness: _hud == 'brightness', value: _hudValue, maxVolume: volumeTopOf(_player))),
                  ),
                // "Choose another source": the same sources list, over the video that keeps playing
                if (_sourcesOverlay)
                  Positioned.fill(
                    child: DpadRegion(
                      node: _sourcesRegion,
                      child: SourcesPage(
                        media: widget.media,
                        episode: _ep,
                        runtime: widget.runtime,
                        anime: widget.anime,
                        overlay: true,
                        playing: _pick?.stream,
                        onClose: () => setState(() => _sourcesOverlay = false),
                        onPick: _usePick,
                      ),
                    ),
                  ),
                if (isDesktopNative && !_fullscreen && !widget.embedded)
                  Positioned(top: 0, left: 0, right: 0, child: DpadRegion(node: _picture.windowBar, child: const WindowBar())),
              ]),
            ),
          ),
         ),
        ),
      ),
    );
  }
}

