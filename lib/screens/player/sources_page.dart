import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/layout.dart';
import '../../core/nav.dart' show openStremioLink;
import '../../core/theme.dart';
import '../../core/platform/apple_tv.dart' show AppleTv;
import '../../core/platform/platform_detector.dart' show PlatformDetector;
import '../../core/platform/tizen_tv.dart' show LinuxTv;
import '../../core/lean.dart';
import '../../data/sources/addons.dart';
import '../../data/sources/debrid/debrid.dart' show Debrid;
import '../../data/anime/anilist.dart';
import '../../data/anime/anime_sources.dart' show AnimeTarget;
import '../../data/sources/badges.dart';
import '../../data/sources/last_source.dart';
import '../../data/sources/source_list.dart';
import '../../data/catalog/meta_addons.dart';
import '../../data/catalog/tmdb.dart';
import '../../data/playback/watch_progress.dart';
import '../../data/sources/torrents.dart';
import '../../data/usenet/usenet_engine.dart' show UsenetEngine;
import '../../data/usenet/usenet_play.dart';
import '../../data/usenet/usenet_release.dart' show UsenetReleases;
import '../../data/usenet/usenet_search.dart';
import '../../dpad/dpad_traversal.dart';
import '../../widgets/common.dart';
import '../../widgets/dialogs/debrid_consent.dart';
import '../../widgets/dialogs/link_qr.dart';
import '../../widgets/dialogs/p2p_consent.dart';
import '../../widgets/section_chrome.dart' show NetImage;
import '../../data/party/rooms.dart' show Rooms;
import '../../data/party/watch_party.dart';
import '../party/rooms_view.dart' show openRoom;
import 'player_episodes.dart' show EpisodeStore;
import 'player_page.dart';
import '../profile/profile_page.dart';
import '../../core/interface_scale.dart' show InterfaceScale;

part 'sources/header.dart';
part 'sources/controls.dart';
part 'sources/source_row.dart';
part 'sources/addon_badges.dart';

/// Streaming mode off: before a film or an episode plays, its sources from your Stremio addons,
/// to pick one. Each source reads as its addon wrote it (the way Stremio shows them),
/// with badges from your badge template under it. Anime come through here too (by Kitsu id).
/// [notice]: a line said over it as it opens (why it opened instead of the player).
/// [again]: the source it was last played from (picking it up from Continue watching), played
/// again as soon as its addon answers with it; when it doesn't, the page says so.
Future<void> openSources(BuildContext context, Media media, {PlayerEpisode? episode, int? runtime, AnimeTarget? anime, String? notice, LastSource? again, bool fromStart = false}) =>
    Navigator.of(context, rootNavigator: true).push(_fade(SourcesPage(media: media, episode: episode, runtime: runtime, anime: anime, notice: notice, again: again, fromStart: fromStart), name: SourcesPage.route));

PageRouteBuilder<void> _fade(Widget page, {String? name}) => PageRouteBuilder(
  settings: RouteSettings(name: name),
  transitionDuration: const Duration(milliseconds: 320),
  reverseTransitionDuration: const Duration(milliseconds: 220),
  pageBuilder: (_, _, _) => page,
  transitionsBuilder: (_, a, _, child) => FadeTransition(
    opacity: CurvedAnimation(parent: a, curve: Curves.easeOutCubic),
    child: child,
  ),
);

/// One addon's answer.
class _Result {
  bool loading = true;
  bool covered = true;
  String? error;
  List<AddonStream> streams = const [];
  int torrents = 0;

  /// Why a search that found nothing failed, one line each (the built-in Usenet source's
  /// indexers): said only when the whole list is empty.
  List<String> notes = const [];
}

/// What the header says about the title.
class _Info {
  const _Info({required this.title, required this.show, this.episode, this.overview = '', this.art, this.meta = const []});
  final String title; // the film's, or the episode's name
  final String show; // the show, for episodes
  final String? episode; // "Season 2 · Episode 13"
  final String overview;
  final String? art;
  final List<String> meta;
}

class SourcesPage extends StatefulWidget {
  const SourcesPage({super.key, required this.media, this.episode, this.runtime, this.anime, this.overlay = false, this.playing, this.onPick, this.onClose, this.notice, this.again, this.fromStart = false});
  final Media media;

  /// The film plays from the beginning ([openPlayer]'s fromStart).
  final bool fromStart;

  /// The source it was last played from: played again when its addon has it (see [openSources]).
  final LastSource? again;

  /// Said over the page as it opens (a title from a metadata addon that TMDB doesn't have:
  /// why it plays from your addons with Streaming mode on).
  final String? notice;
  final PlayerEpisode? episode;
  final int? runtime;
  final AnimeTarget? anime;

  /// Inside the player, over the video still playing ("Choose another source"): see-through, no
  /// art; a pick hands the stream to the player ([onPick]) and Back closes it ([onClose]).
  final bool overlay;

  /// The stream playing now, marked in the list.
  final AddonStream? playing;
  final ValueChanged<AddonPick>? onPick;
  final VoidCallback? onClose;

  /// Its route's name: a player minimized from a source picked here takes this page with it.
  static const route = 'sources';

  @override
  State<SourcesPage> createState() => _SourcesPageState();
}

class _SourcesPageState extends State<SourcesPage> {
  // (growable: the addon whose details carry streams of their own joins it)
  late final List<Addon> _addons = [...Addons.streamAddons];
  late final _results = {for (final a in _addons) a.manifestUrl: _Result()};
  AddonTarget? _target;
  late final Future<_Info> _info = _loadInfo();
  late final Future<String?> _logo = widget.anime != null ? Future.value() : HomeFeed.instance.logo(widget.media);

  // what's shown
  String? _addon; // manifest url, or null for all
  SourceSort _sort = SourceSort.addon;
  String? _quality;
  String? _language;
  String? _source;
  SourceSize? _size;
  SourceKind? _kind;

  PlayerEpisode? get _ep => widget.episode;
  Media get _m => widget.media;

  @override
  void initState() {
    super.initState();
    Badges.list.addListener(_badgesChanged);
    UsenetReleases.changed.addListener(_releasesChanged);
    _ask();
    _lookForAgain();
    final notice = widget.notice;
    if (notice != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showToast(context, Text(notice, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.info_outline_rounded);
      });
    }
  }

  @override
  void dispose() {
    Badges.list.removeListener(_badgesChanged);
    UsenetReleases.changed.removeListener(_releasesChanged);
    unawaited(Torrents.forgetPrepared()); // torrents hovered here but never played
    if (!_picked) UsenetPlay.cancelPrefetch(); // a Usenet release opened ahead and never played
    super.dispose();
  }

  void _badgesChanged() {
    if (mounted) setState(() {});
  }

  /// A Usenet release played or failed (in the player, most often): the Usenet results take
  /// their places again, one gone from your providers last with UNAVAILABLE, so it is there
  /// on the way back.
  void _releasesChanged() {
    if (!mounted) return;
    setState(() {
      final r = _results[Addon.usenet.manifestUrl];
      if (r != null && r.streams.isNotEmpty) r.streams = UsenetSearch.instance.arrange(r.streams);
      _order.reset(); // (the list is put in order afresh)
    });
  }

  /// Something was picked here (a Usenet release opened ahead is the player's then, or let go
  /// by the pick's own open).
  bool _picked = false;

  // ── the source it was played from last time ──

  bool _againDone = false;

  void _say(String text, IconData icon) => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) showToast(context, Text(text, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: icon);
  });

  /// Its addon gone from your addons: said at once.
  void _lookForAgain() {
    final a = widget.again;
    if (a == null || _addons.any(a.from)) return;
    _againDone = true;
    _say("${a.addonName} isn't one of your addons anymore, so pick another source", Icons.info_outline_rounded);
  }

  /// [addon] answered ([failed]: it didn't): the source from last time plays, or the page says
  /// it isn't there.
  void _answered(Addon addon, {bool failed = false}) {
    final a = widget.again;
    if (a == null || _againDone || _picked || !a.from(addon) || !mounted) return;
    _againDone = true;
    final r = _results[addon.manifestUrl];
    final s = failed || r == null ? null : a.find(r.streams, season: _ep?.season, episode: _ep?.number);
    if (s == null) {
      _say(failed ? "${a.addonName} didn't answer, so pick another source" : "The source you watched it on (${a.label}) isn't there anymore. Pick another", Icons.info_outline_rounded);
      return;
    }
    _say('Playing from ${a.label}, as last time', Icons.play_circle_outline_rounded);
    unawaited(_play(s));
  }

  /// The season and episode a Usenet release is opened for, as the player opens it.
  int? get _usenetSeason => widget.anime != null ? null : _ep?.season;

  /// With Usenet results on the list: the engine is started, and with Prefetch results on, the
  /// first Usenet result is opened ahead, so picking it plays at once. Not inside the player
  /// (a video plays there), nor once something was picked.
  void _warmUsenet() {
    if (widget.overlay || _picked || !mounted) return;
    final top = _shown.where((s) => s.usenet && s.playable).firstOrNull;
    if (top == null) return;
    unawaited(UsenetEngine.instance.prewarm());
    UsenetPlay.prefetch(top, season: _usenetSeason, episode: _ep?.number);
  }

  Future<void> _ask() async {
    final AddonTarget t;
    try {
      // (the badge template too, a few seconds at most: rows listed before it is in jump when
      // their badges arrive)
      final badges = Badges.ready.timeout(const Duration(seconds: 3), onTimeout: () {});
      t = await Addons.target(_m, season: _ep?.season, episode: _ep?.number, anime: widget.anime?.anime);
      await badges;
    } catch (_) {
      if (!mounted) return;
      setState(() {
        for (final r in _results.values) {
          r
            ..loading = false
            ..error = "Couldn't look the title up";
        }
      });
      return;
    }
    if (!mounted) return;
    // Streams the title's own details carry (Stremio's `streams` on a video): listed first, as
    // that addon's own. An addon that isn't one of your stream addons joins the list for them.
    final from = t.inlineFrom;
    final inline = from == null ? const <AddonStream>[] : [for (final s in t.inline) ?AddonStream.parse(from, s)];
    setState(() {
      _target = t;
      if (inline.isNotEmpty && !_addons.any((a) => a.manifestUrl == from!.manifestUrl)) {
        _addons.insert(0, from!);
        _results[from.manifestUrl] = _Result()
          ..loading = false
          ..streams = inline;
      }
    });
    for (final a in [..._addons]) {
      final r = _results[a.manifestUrl]!;
      if (!a.streams) continue; // (there only for the streams its details carry)
      final own = a.manifestUrl == from?.manifestUrl ? inline : const <AddonStream>[];
      unawaited(
        Addons.streams(
          a,
          t,
          // a plugin repository's streams as each plugin finds them (it is still looking)
          onSome: (l) {
            if (!mounted) return;
            setState(() => r.streams = [...own, ...l]);
            if (l.any((s) => s.usenet)) _warmUsenet();
          },
        ).then(
          (got) {
            // torrents among them: start the engine now, so peers are warm by the time one is picked
            if (got != null && got.streams.any((s) => s.torrent)) Torrents.warmUp();
            if (!mounted) return;
            setState(() {
              r
                ..loading = false
                ..covered = got != null || own.isNotEmpty
                ..streams = [...own, ...?got?.streams]
                ..torrents = got?.torrents ?? 0;
            });
            if (got != null && got.streams.any((s) => s.usenet)) _warmUsenet();
            _answered(a);
          },
          onError: (Object e) {
            if (!mounted) return;
            setState(() {
              r
                ..loading = false
                ..notes = e is SourceSearchFailed ? e.notes : const []
                ..error = e is SourceSearchFailed ? 'found nothing' : (e is TimeoutException ? 'took too long' : "didn't answer");
            });
            _answered(a, failed: e is! SourceSearchFailed);
          },
        ),
      );
    }
  }

  Future<_Info> _loadInfo() async {
    final ep = _ep;
    final a = widget.anime?.anime;
    String? mins(int? m) => m == null || m <= 0 ? null : (m >= 60 ? '${m ~/ 60}h ${m % 60}m' : '${m}m');
    if (a != null) {
      final x = await AnimeExtras.of(a.id).catchError((Object _) => const AnimeExtras());
      final e = ep == null ? null : x.episodes[ep.number];
      return _Info(
        title: ep == null ? a.title : (e?.title ?? ep.name ?? 'Episode ${ep.number}'),
        show: ep == null ? '' : a.title,
        episode: ep == null ? null : 'Episode ${ep.number}',
        overview: (e?.overview.isNotEmpty ?? false) ? e!.overview : a.description,
        art: x.fanart ?? a.banner ?? e?.image ?? a.cover,
        meta: [?a.year?.toString(), ?mins(e?.runtime ?? a.duration), if (a.score != null) '${(a.score! / 10).toStringAsFixed(1)} / 10'],
      );
    }
    if (ep != null) {
      final eps = await EpisodeStore(_m).season(ep.season).catchError((Object _) => const <Never>[]);
      final e = eps.where((x) => x.number == ep.number).firstOrNull;
      return _Info(
        title: e?.name ?? ep.name ?? 'Episode ${ep.number}',
        show: _m.title,
        episode: 'Season ${ep.season} · Episode ${ep.number}',
        overview: (e?.overview.isNotEmpty ?? false) ? e!.overview : _m.overview,
        art: _m.backdrop('w1280') ?? e?.stillUrl('w1280'),
        meta: [if (e?.aired != null) '${e!.aired!.year}' else ?_m.year, ?mins(e?.runtime), if (_m.rating > 0) '${_m.rating.toStringAsFixed(1)} / 10'],
      );
    }
    final d = await HomeFeed.instance.details(_m).then<MediaDetails?>((d) => d, onError: (Object _) => null);
    return _Info(
      title: _m.title,
      show: '',
      overview: d?.media.overview.isNotEmpty == true ? d!.media.overview : _m.overview,
      art: _m.backdrop('w1280'),
      meta: [?_m.year, ?mins(d?.runtime ?? widget.runtime), if (_m.rating > 0) '${_m.rating.toStringAsFixed(1)} / 10', ...?d?.genres.take(2)],
    );
  }

  // ── the list ──

  List<AddonStream> get _everything => [for (final a in _addons) ..._results[a.manifestUrl]!.streams];

  Iterable<AddonStream> get _fromAddon sync* {
    for (final a in _addons) {
      if (_addon == null || _addon == a.manifestUrl) yield* _results[a.manifestUrl]!.streams;
    }
  }

  SourceFilters get _filters => SourceFilters(sort: _sort, quality: _quality, language: _language, source: _source, size: _size, kind: _kind);

  /// The list's order: see [StableOrder] (addons and plugins answer one after another).
  final _order = StableOrder<AddonStream>(sourceListKey);

  List<AddonStream> get _shown => _order.apply((_addon, _filters), _sorted);

  List<AddonStream> get _sorted => sortSources(_fromAddon.where(_filters.passes), _sort);

  bool get _loading => _results.values.any((r) => r.loading);
  int get _torrents => _results.values.fold(0, (n, r) => n + r.torrents);
  bool get _filtered => _filters.filtered;

  void _clear() => setState(() {
    _quality = _language = _source = null;
    _size = null;
    _kind = null;
  });

  // ── playing ──

  Future<void> _play(AddonStream s) async {
    final t = _target;
    if (t == null) return;
    HapticFeedback.selectionClick();
    if (s.notice) return _showNotice(s);
    if (!s.playable) return _openLink(s.external!);
    // P2P off: ask first, and start nothing unless allowed (in your room, everyone there too)
    final party = Rooms.mine.value?.iOwn == true;
    // A Usenet release plays from your own providers, through this device's engine: nobody else
    // in a room could play it (and its link carries your indexer's key).
    if (s.usenet && party) {
      showToast(
        context,
        const Text("Usenet sources play from your own providers, so they can't be shared with your room. Pick another source.", style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        icon: Icons.info_outline_rounded,
      );
      return;
    }
    // with debrid on, torrents come from the service: nothing peer to peer to agree to
    final p2p = s.torrent && !Debrid.active;
    if (p2p && !await allowP2p(context)) return;
    if (p2p && party && mounted && !await allowP2pTogether(context)) return;
    // your room, through your debrid account: everyone there plays your link, so say so first
    // (a source changed from inside the room's player is asked there, in the player)
    if (party && !widget.overlay && s.torrent && Debrid.active && mounted && !await allowDebridInRoom(context)) return;
    if (!mounted) return;
    _picked = true;
    // a Usenet release: the ones listed after it are where the player carries on, should it not
    // play (Settings > Usenet > Automatic Usenet fallback); anything else lets go of one opened
    // ahead
    if (s.usenet) {
      UsenetFallback.hand(_shown, s);
    } else {
      UsenetPlay.cancelPrefetch();
    }
    if (widget.overlay) return widget.onPick?.call(AddonPick(s, t));
    if (party) {
      // your room: this exact source plays there for everyone
      final ep = _ep;
      try {
        await WatchParty.hostState(WatchState(
          media: _m,
          season: ep?.season,
          episode: ep?.number,
          episodeName: ep?.name,
          position: WatchProgress.resumeSeconds(_m, season: ep?.season, episode: ep?.number),
          playing: true,
          by: WatchParty.me,
          source: WatchParty.sourceJson(AddonPick(s, t)),
        ));
      } catch (_) {
        if (mounted) showToast(context, const Text("Couldn't start it in your room", style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.error_outline_rounded);
        return;
      }
      if (mounted) openRoom(Navigator.of(context), theater: true);
      return;
    }
    Navigator.of(context).push(_fade(PlayerPage(media: _m, episode: _ep, runtime: widget.runtime, anime: widget.anime, pick: AddonPick(s, t), fromStart: widget.fromStart)));
  }

  /// A source that is a link: a Stremio link opens its page in VyseTV, anything else (a web page,
  /// a YouTube video) where it lives. On a TV a page is a QR code to open on a phone: an LG's or
  /// a Samsung's browser opens and shuts again, an Apple TV has none, and many Android TVs have
  /// none either (YouTube still goes to its app on an Android TV).
  Future<void> _openLink(String link) async {
    if (await openStremioLink(context, link)) return;
    final tv = PlatformDetector.isTV() || LinuxTv.isTv || AppleTv.isTv;
    final youTube = link.contains('youtube.com/') || link.contains('youtu.be/');
    if (tv && (LinuxTv.isTv || AppleTv.isTv || !youTube)) {
      if (mounted) await showLinkQr(context, link);
      return;
    }
    final ok = await launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication).catchError((Object _) => false);
    if (ok || !mounted) return;
    if (tv) return showLinkQr(context, link);
    showToast(context, const Text("Couldn't open the link", style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.error_outline_rounded);
  }

  /// A message an addon lists among its sources (AddonStream.notice), in full.
  Future<void> _showNotice(AddonStream s) => showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: VyseDark.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text('${s.addon.name} says', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Text(s.text.isEmpty ? 'Nothing more than that.' : s.text, style: TextStyle(color: VyseDark.textDim, height: 1.5)),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
    ),
  );

  /// Back: closes the overlay (the video keeps playing), or leaves the page.
  void _close() => widget.overlay ? widget.onClose?.call() : Navigator.of(context).maybePop();

  bool _isPlaying(AddonStream s) {
    final p = widget.playing;
    if (p == null) return false;
    return p.sameAs(s);
  }

  /// VyseTV's own servers instead. A title from a metadata addon plays there as its TMDB match;
  /// one TMDB doesn't have says so and stays here.
  Future<void> _builtIn() async {
    var m = _m;
    if (m.isAddon && !m.tmdbKnown) {
      final twin = await MetaAddons.twin(m).catchError((Object _) => null);
      if (!mounted) return;
      if (twin == null || !twin.tmdbKnown) {
        showToast(
          context,
          Text("${m.title} isn't on TMDB, so VyseTV's servers can't find it", style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          icon: Icons.info_outline_rounded,
        );
        return;
      }
      m = twin;
    }
    unawaited(Navigator.of(context).pushReplacement(_fade(PlayerPage(media: m, episode: _ep, runtime: widget.runtime, anime: widget.anime, fromStart: widget.fromStart))));
  }

  void _openAddons() => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ProfilePage(addons: true)));

  // (dark in the light app: it sits over the film's picture, on the way to the player)
  @override
  Widget build(BuildContext context) => StageTheme(child: Builder(builder: _build));

  Widget _build(BuildContext context) => Focus(
    autofocus: true,
    onKeyEvent: (_, e) {
      if (e is KeyDownEvent && (e.logicalKey == LogicalKeyboardKey.escape || e.logicalKey == LogicalKeyboardKey.backspace)) {
        _close();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },
    child: Material(
      // over the player: dimmed and blurred, the video still moving underneath
      color: widget.overlay ? Colors.transparent : VyseDark.bg,
      child: _Backdrop(
        on: widget.overlay,
        child: FutureBuilder<_Info>(
          future: _info,
          builder: (context, snap) {
            // until the details arrive: what's already known, the episode line included
            final ep = _ep;
            final info =
                snap.data ??
                _Info(
                  title: ep == null ? _m.title : (ep.name ?? 'Episode ${ep.number}'),
                  show: ep == null ? '' : _m.title,
                  episode: ep == null ? null : (widget.anime != null ? 'Episode ${ep.number}' : 'Season ${ep.season} · Episode ${ep.number}'),
                  art: _m.backdrop('w1280'),
                );
            return Layout.isPhone(context) ? _phone(info) : _desktop(info);
          },
        ),
      ),
    ),
  );

  // ── phone: the art and title on top, then the list ──

  Widget _phone(_Info info) {
    final top = MediaQuery.paddingOf(context).top;
    final list = _shown;
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: SizedBox(
            height: 250 + top,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (!widget.overlay) _Art(url: info.art),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x8C000000), Color(0x00000000), Color(0xE6121212), VyseDark.bg],
                      stops: [0, .32, .82, 1],
                    ),
                  ),
                ),
                Positioned(
                  top: top + 6,
                  left: 6,
                  child: _Back(onTap: _close),
                ),
                Positioned(
                  left: 18,
                  right: 18,
                  bottom: 4,
                  child: _Heading(info: info, logo: _logo, compact: true),
                ),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(padding: const EdgeInsets.fromLTRB(18, 18, 18, 0), child: _controls(phone: true)),
        ),
        ..._listSlivers(list, const EdgeInsets.fromLTRB(12, 12, 12, 0), phone: true),
        SliverToBoxAdapter(child: SizedBox(height: 32 + MediaQuery.paddingOf(context).bottom)),
      ],
    );
  }

  // ── desktop: the list on the left; the title over its art on the right ──

  Widget _desktop(_Info info) {
    final size = MediaQuery.sizeOf(context);
    final top = Layout.windowChrome(context) + 26;
    final inset = Layout.inset(context);
    final listW = math.min(720.0, size.width * .52);
    final list = _shown;
    // "Play best" is what autoplay would pick: your autoplay order when you've set one
    final playable = [for (final s in list) if (s.playable) s];
    final best = AutoplayOrder.arrange(playable).firstOrNull ?? (playable.isEmpty ? null : ([...playable]..sort(Addons.byBest)).first);
    return Stack(
      children: [
        // the art fills the right of the window and fades into the page behind the list
        Positioned(
          top: 0,
          bottom: 0,
          right: 0,
          width: size.width * .66,
          // (lean: the same picture without the off-screen buffers, _LeanArt)
          child: Lean.on
              ? (widget.overlay ? const SizedBox.shrink() : _LeanArt(url: info.art))
              : ShaderMask(
            shaderCallback: (r) => const LinearGradient(colors: [Color(0x00FFFFFF), Color(0x99FFFFFF), Color(0xFFFFFFFF)], stops: [0, .35, .7]).createShader(r),
            blendMode: BlendMode.dstIn,
            child: ShaderMask(
              shaderCallback: (r) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFFFFFFFF), Color(0xFFFFFFFF), Color(0x00FFFFFF)],
                stops: [0, .55, 1],
              ).createShader(r),
              blendMode: BlendMode.dstIn,
              child: widget.overlay ? const SizedBox.shrink() : Opacity(opacity: .5, child: _Art(url: info.art)),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(inset, top, inset, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: listW,
                child: CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              _Back(onTap: _close),
                              const SizedBox(width: 12),
                              const Text('Sources', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -.5)),
                              const SizedBox(width: 12),
                              if (_loading)
                                const SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 1.8, color: VyseDark.textDim))
                              else
                                Text(
                                  '${_everything.length}',
                                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: VyseDark.textFaint),
                                ),
                            ],
                          ),
                          const SizedBox(height: 22),
                          _controls(phone: false),
                        ],
                      ),
                    ),
                    ..._listSlivers(list, const EdgeInsets.only(top: 14), phone: false),
                    const SliverToBoxAdapter(child: SizedBox(height: 40)),
                  ],
                ),
              ),
              const Spacer(),
              // the title, over its art
              SizedBox(
                // (what is left beside the list: a TV's 960 points have less than 30% after its insets)
                width: math.max(0.0, math.min(math.min(420.0, size.width * .3), size.width - 2 * inset - listW - 24)),
                child: Padding(
                  padding: EdgeInsets.only(top: size.height * .16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Heading(info: info, logo: _logo, compact: false),
                      if (info.overview.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Text(
                          info.overview,
                          maxLines: 6,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 14, height: 1.55, color: Color(0xD9F4F5FB)),
                        ),
                      ],
                      const SizedBox(height: 24),
                      // (two lines when the column is narrow, as on a TV)
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          if (best != null) _Primary(label: 'Play best', onTap: () => _play(best)),
                          if (!widget.overlay) _Secondary(label: 'VyseTV servers', onTap: _builtIn),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ── tabs and filters ──

  Widget _controls({required bool phone}) {
    if (_addons.isEmpty) return const SizedBox.shrink();
    final all = _everything;
    final langs = <String, int>{};
    for (final s in all) {
      for (final l in s.languages) {
        langs[l] = (langs[l] ?? 0) + 1;
      }
    }
    final langList = langs.keys.toList()..sort((a, b) => langs[b]!.compareTo(langs[a]!));
    int count(bool Function(AddonStream) f) => all.where(f).length;
    final kinds = all.any((s) => s.torrent) && all.any((s) => !s.torrent);
    final filters = <Widget>[
      _Dropdown<SourceSort>(
        icon: Icons.swap_vert_rounded,
        label: _sort.label,
        active: _sort != SourceSort.addon,
        value: _sort,
        options: [for (final s in SourceSort.values) (s, s.label, null)],
        onPick: (s) => setState(() => _sort = s ?? SourceSort.addon),
        nullable: false,
      ),
      _Dropdown<String>(
        label: _quality ?? 'Quality',
        active: _quality != null,
        value: _quality,
        options: [for (final q in sourceQualities) (q, q, count((s) => s.bucket == q))],
        onPick: (q) => setState(() => _quality = q),
      ),
      _Dropdown<String>(
        label: _source ?? 'Source',
        active: _source != null,
        value: _source,
        options: [
          for (final t in sourceTypes)
            if (all.any((s) => s.source == t)) (t, t, count((s) => s.source == t)),
        ],
        onPick: (t) => setState(() => _source = t),
      ),
      _Dropdown<SourceSize>(
        label: _size?.label ?? 'Size',
        active: _size != null,
        value: _size,
        options: [for (final z in SourceSize.values) (z, z.label, count(z.has))],
        onPick: (z) => setState(() => _size = z),
      ),
      // These two come with the streams (a language named, torrents and links both): at the end, with
      // their room kept while there is nothing to pick, so the bar never grows and pushes the list
      // down as streams come in. (A phone's bar is one row that scrolls: nothing to keep there.)
      if (langList.isNotEmpty || !phone)
        _Kept(
          shown: langList.isNotEmpty,
          child: _Dropdown<String>(
            label: _language ?? 'Language',
            active: _language != null,
            value: _language,
            options: [for (final l in langList) (l, l, langs[l])],
            onPick: (l) => setState(() => _language = l),
          ),
        ),
      if (kinds || !phone)
        _Kept(
          shown: kinds,
          child: _Dropdown<SourceKind>(
            label: _kind?.label ?? 'Type',
            active: _kind != null,
            value: _kind,
            options: [for (final k in SourceKind.values) (k, k.label, count(k.has))],
            onPick: (k) => setState(() => _kind = k),
          ),
        ),
      if (_filtered) _ClearButton(onTap: _clear),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // which addon: the app's own underlined tabs
        SizedBox(
          height: 34,
          // the tabs: one row to a D-pad, entered on the tab that is showing
          child: DpadRail(child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              _Tab(label: 'All', count: all.length, loading: _loading, selected: _addon == null, onTap: () => setState(() => _addon = null)),
              for (final a in _addons)
                _Tab(
                  label: a.name,
                  count: _results[a.manifestUrl]!.streams.length,
                  loading: _results[a.manifestUrl]!.loading,
                  failed: _results[a.manifestUrl]!.error != null,
                  selected: _addon == a.manifestUrl,
                  onTap: () => setState(() => _addon = a.manifestUrl),
                ),
            ],
          )),
        ),
        const Divider(height: 1, thickness: 1, color: VyseDark.stroke),
        const SizedBox(height: 14),
        phone
            ? SizedBox(
                height: 34,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: filters.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (_, i) => filters[i],
                ),
              )
            : Wrap(spacing: 8, runSpacing: 8, children: filters),
      ],
    );
  }

  List<Widget> _listSlivers(List<AddonStream> list, EdgeInsets pad, {required bool phone}) {
    Widget one(Widget child) => SliverPadding(
      padding: pad,
      sliver: SliverToBoxAdapter(child: child),
    );
    if (_addons.isEmpty) {
      return [
        one(
          _Note(
            title: 'No source addons',
            text: 'Install a Stremio addon in Settings › Addons and its sources show up here.',
            actions: [
              _Primary(label: 'Add addons', onTap: _openAddons),
              if (!widget.overlay) _Secondary(label: 'VyseTV servers', onTap: _builtIn),
            ],
          ),
        ),
      ];
    }
    if (list.isEmpty && _loading) {
      return [
        SliverPadding(
          padding: pad,
          sliver: SliverList.list(children: [for (var i = 0; i < 5; i++) const _Skeleton()]),
        ),
      ];
    }
    if (list.isEmpty) {
      final t = _torrents;
      // (why your Usenet indexers found nothing, when the whole list is empty)
      final notes = _filtered ? const <String>[] : [for (final r in _results.values) ...r.notes];
      return [
        one(
          _Note(
            title: _filtered ? 'Nothing matches these filters' : 'No sources',
            text: _filtered
                ? 'Loosen a filter to see more.'
                : t > 0
                ? 'Your addons found $t torrents, but this device can only play them through a debrid service set up in the addon.'
                : notes.isNotEmpty
                ? 'Your addons have nothing for this right now.\n\n${notes.join('\n')}'
                : 'Your addons have nothing for this right now.',
            actions: [
              if (_filtered) _Secondary(label: 'Clear filters', onTap: _clear),
              if (!widget.overlay) _Secondary(label: 'VyseTV servers', onTap: _builtIn),
            ],
          ),
        ),
      ];
    }
    return [
      SliverPadding(
        padding: pad,
        sliver: SliverList.builder(
          itemCount: list.length + (widget.overlay ? 0 : 1),
          itemBuilder: (context, i) => i == list.length
              ? Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Center(
                    child: TextButton(
                      onPressed: _builtIn,
                      child: const Text('Play with VyseTV’s servers instead', style: TextStyle(color: VyseDark.textDim, fontSize: 13)),
                    ),
                  ),
                )
              : _SourceRow(stream: list[i], phone: phone, playing: _isPlaying(list[i]), onTap: () => _play(list[i])),
        ),
      ),
    ];
  }
}
