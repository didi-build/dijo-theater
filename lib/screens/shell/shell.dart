import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import '../../core/baked_gradient.dart';
import '../../core/layout.dart';
import '../../core/nav.dart';
import '../../core/nav_sections.dart';
import '../../core/theme.dart';
import '../../core/tv_theme.dart';
import '../../core/lean.dart';
import '../../data/account/account.dart';
import '../../data/app_settings.dart';
import '../../data/sources/debrid/debrid.dart' show Debrid;
import '../../data/party/alerts.dart';
import '../../data/party/dms.dart';
import '../../data/party/lounges.dart';
import '../../data/party/friends.dart';
import '../../data/party/party_music.dart';
import '../../data/party/watch_party.dart';
import '../../data/catalog/discover.dart';
import '../../data/discord/discord_status.dart';
import '../../data/updates/updater.dart';
import '../../dpad/covered_route_focus_boundary.dart';
import '../../dpad/dpad_reveal.dart';
import '../../dpad/dpad_root.dart' show DpadBackScope;
import '../../dpad/dpad_traversal.dart';
import '../../dpad/input_mode_tracker.dart';
import '../../dpad/key_event_utils.dart';
import '../../core/platform/apple_tv.dart';
import '../../core/platform/platform_detector.dart' show PlatformDetector;
import '../../core/platform/tizen_tv.dart' show LinuxTv;
import '../../widgets/dialogs/update_dialog.dart';
import '../../widgets/common.dart';
import '../../widgets/doodle_face.dart' show ActiveProfileFace;
import '../home/movies_screen_tv.dart' show HomeRoot, MoviesRoot, ShowsRoot;
import '../../widgets/tv.dart';
import '../../widgets/dialogs/p2p_consent.dart';
import '../../widgets/music_widgets.dart' show MiniPlayer;
import '../anime/anime_page.dart';
import '../discover/discover_page.dart';
import '../downloads/downloads_page.dart';
import '../live_tv/live_tv_page.dart';
import '../library/history_page.dart';
import '../library/my_list_page.dart';
import 'bar_fit.dart';
import 'floating.dart';
import '../party/dm_page.dart' show openDm, MiniChat;
import '../party/party_page.dart';
import '../party/party_widgets.dart' show PartyAvatar;
import '../../data/party/rooms.dart';
import '../../data/party/voice.dart';
import '../party/rooms_view.dart' show openRoom;
import '../party/lounges_view.dart' show openLounge;
import '../music/music_shell.dart';
import '../profile/profile_avatar.dart';
import '../profile/account/account_tv.dart';
import '../profile/profile_page.dart';
import '../search/search_page.dart';
import '../search/search_tv.dart';
import '../servers/servers_page.dart';

// The app's frame: [AppShell] here (sections, focus regions, Back), and its pieces in shell/:
//   rail.dart        desktop / tablet icon rail ([SideRail], [Avatar])
//   slim_bar.dart    TV in Sunset glass: the slim side bar in the rail's place ([SlimBar])
//   bottom_bar.dart  phone bottom bar ([BottomBar]); its arithmetic is in bar_fit.dart
//   window_bar.dart  desktop window chrome ([WindowBar])
//   pieces.dart      voice-call faces, ambient glow, a section's navigator, the placeholder page
part 'shell/pieces.dart';
part 'shell/rail.dart';
part 'shell/bottom_bar.dart';
part 'shell/window_bar.dart';
part 'shell/slim_bar.dart';

/// The update box is on its way up by itself (or has been) this run of the app: once per start.
bool _updateOffered = false;

/// What each sidebar entry shows, by its id (the sections themselves are in core/nav_sections.dart;
/// their place in the navbar is the user's to change). Movies / TV / Anime / Top Rated are
/// Discover with presets.
Widget _tabRoot(NavItem item) => switch (item.id) {
      // (a TV in Sunset glass: the locked Hub, its tiles opening the spaces)
      'home' => HomeRoot(onSpace: (id) => _AppShellState._live?._select(id)),
      'discover' => const DiscoverPage(),
      'search' => const SearchPage(),
      // (a TV in Sunset glass: the locked Movies screen)
      'movies' => const MoviesRoot(
          fallback: DiscoverPage(
            title: 'Movies',
            subtitle: 'Every film on TMDB',
            initial: DiscoverQuery(type: MediaType.movie),
          ),
        ),
      // (a TV in Sunset glass: the locked TV Shows screen)
      'tv' => const ShowsRoot(
          fallback: DiscoverPage(
            title: 'TV Shows',
            subtitle: 'Series from around the world',
            initial: DiscoverQuery(type: MediaType.tv),
          ),
        ),
      'anime' => const AnimePage(),
      'top' => const DiscoverPage(
          title: 'Top Rated',
          subtitle: 'The highest-rated titles of all time',
          initial: DiscoverQuery(sort: SortBy.topRated),
        ),
      'party' => const PartyPage(),
      'list' => const MyListPage(),
      'downloads' => const DownloadsPage(),
      'history' => const HistoryPage(),
      'servers' => const ServersPage(),
      'music' => const MusicShell(),
      'live' => const LiveTvPage(),
      _ => _PlaceholderPage(item: item),
    };

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();

  /// For a page over the shell (the sources page, the player: they open on the app's own
  /// navigator) that opens a page belonging beside the rail: the navigator of the tab on screen,
  /// once what covers the shell has closed. Null when there's no shell.
  static NavigatorState? uncover() {
    final s = _AppShellState._live;
    if (s == null || !s.mounted) return null;
    final route = s._route;
    if (route != null && route.isActive) rootNavigatorKey.currentState?.popUntil((r) => r == route);
    return s._nav(s._current).currentState;
  }
}

class _AppShellState extends State<AppShell> {
  static _AppShellState? _live;

  /// The route the shell is on (the intro may be under it).
  ModalRoute<Object?>? _route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  /// The section on screen, by id. The app opens on the first one the navbar shows.
  String _current = NavLayout.visible.first.id;

  /// Whether that section has been in the navbar since it opened. One that never was (Party,
  /// hidden, opened by a notification) stays until you leave it; one that was and got switched
  /// off in Settings is left for the first section (see [_settle]).
  bool _inBar = true;

  /// Settings pages open inside the section on screen (they live in its navigator).
  int _settingsOpen = 0;
  bool _railOpen = false;
  StreamSubscription<(String, DmMessage)>? _dms;
  StreamSubscription<ReplyNotice>? _replies;
  StreamSubscription<String>? _p2pAsks;
  WatchState? _lastWatch;
  Set<String>? _requests; // who had asked to be friends, as of the last update

  /// Someone new asked to be friends (the first load only notes who's already waiting).
  /// A newer version turned up (the check runs by itself after start-up): the update box comes
  /// up once, when nothing else is over the app. Over a player or another box it waits.
  void _updateChanged() {
    final u = Updater.instance.newer;
    if (u == null || Updater.instance.stage != UpdateStage.available || _updateOffered || !Updater.instance.shouldOffer(u)) return;
    _updateOffered = true;
    void offer([int tries = 0]) {
      // opened from Settings in the meantime, or no longer on offer: nothing to bring up
      if (!mounted || Updater.instance.shownThisRun || Updater.instance.newer == null || Updater.instance.busy) return;
      if (Navigator.of(context, rootNavigator: true).canPop()) {
        // something is open on top (the player, a dialog): look again in a while
        if (tries < 40) Timer(const Duration(minutes: 3), () => offer(tries + 1));
        return;
      }
      showUpdateDialog(context);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => offer());
    // (a frame is asked for: on a still screen none may come until a key is pressed, and the box
    // would then come up under that key press instead of now)
    WidgetsBinding.instance.scheduleFrame();
  }

  void _friendsChanged() {
    final lists = Friends.lists.value;
    if (identical(lists, FriendLists.empty)) {
      _requests = null; // signed out, or another account
      return;
    }
    final was = _requests;
    _requests = {for (final p in lists.incoming) p.id};
    if (was == null || !mounted || Account.user.value?.statusMode == 'dnd') return;
    final fresh = [for (final p in lists.incoming) if (!was.contains(p.id)) p];
    if (fresh.isEmpty) return;
    showToast(
      context,
      Text(
        fresh.length == 1 ? '${fresh.first.name} sent you a friend request' : '${fresh.length} new friend requests',
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
      icon: Icons.person_add_alt_1_rounded,
    );
  }

  /// The host started something in your room: say so (unless you're already watching).
  void _watchChanged() {
    final s = WatchParty.state.value, was = _lastWatch;
    _lastWatch = s;
    if (s == null || s.mine || WatchParty.playerOpen > 0 || s.sameTitle(was) || !mounted) return;
    if (s.isMusic && (was?.isMusic == true || PartyMusic.listening.value)) return; // said once, not every song
    showToast(
      context,
      Text(
        s.isMusic ? 'Music is on in your room. Open the room to listen along.' : '${s.media.title} is on in your room. Open the room to watch together.',
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
      icon: Icons.groups_rounded,
    );
  }

  // ── D-pad: the shell's three regions (see lib/dpad/dpad_traversal.dart) ──
  // Arrows stay inside the navbar, the page or the window buttons; these say how to cross.
  late final _navRegion = DpadRegionNode(debugLabel: 'navbar', onExit: _leaveNav);
  late final _pageRegion = DpadRegionNode(debugLabel: 'page', onExit: _leavePage);
  late final _windowRegion = DpadRegionNode(debugLabel: 'window buttons', onExit: _leaveWindow);

  /// One focus node per navbar entry (by section id, and 'profile'), so focus can be put on
  /// the entry of the section on screen.
  final _navNodes = <String, FocusNode>{};
  FocusNode _navNode(String id) => _navNodes.putIfAbsent(id, () => FocusNode(debugLabel: 'navbar: $id'));

  /// The section on screen, for the tab navigators: the one fading out gives up focus at once.
  late final _section = ValueNotifier<String>(_current);

  bool get _phone => Layout.isPhone(context);
  bool get _dpad => InputModeTracker.currentMode == InputMode.keyboard;

  /// Off the page: Left reaches the rail (Down reaches the bottom bar on a phone).
  bool _leavePage(TraversalDirection d) {
    // the now-playing bar floats over the foot of the page: Down off the page reaches it
    if (d == TraversalDirection.down && _intoNowPlaying()) return true;
    return d == (_phone ? TraversalDirection.down : TraversalDirection.left) && _focusNav();
  }

  // The now-playing bar (a song going on while you browse) is a place of its
  // own between the page and, on a phone, the navbar under it.
  late final _nowRegion = DpadRegionNode(debugLabel: 'now playing', onExit: _leaveNowPlaying);

  bool _intoNowPlaying() => _nowRegion.context != null && Dpad.stopsUnder(_nowRegion).isNotEmpty && Dpad.enter(_nowRegion);

  bool _leaveNowPlaying(TraversalDirection d) => switch (d) {
        TraversalDirection.up => _focusPage(),
        TraversalDirection.down => _phone && _focusNav(),
        TraversalDirection.left => !_phone && _focusNav(),
        _ => false,
      };

  /// Off the navbar: Right (Up on a phone) is back to the page, where you left it. Up from
  /// the top of the rail reaches the window buttons.
  bool _leaveNav(TraversalDirection d) {
    // (on a phone the now-playing bar sits just above the navbar: it is the first step up)
    if (_phone && d == TraversalDirection.up && _intoNowPlaying()) return true;
    if (d == (_phone ? TraversalDirection.up : TraversalDirection.right)) return _focusPage();
    if (!_phone && d == TraversalDirection.up) return Dpad.enter(_windowRegion);
    return false;
  }

  bool _leaveWindow(TraversalDirection d) => (d == TraversalDirection.down || d == TraversalDirection.left) && _focusNav();

  /// Focus onto the navbar: the entry of the section on screen, when the bar shows it.
  bool _focusNav() => Dpad.enter(_navRegion, prefer: _navNodes[slimBarLook ? _slimLit(_current) : _current]);

  // A page that wants the whole screen on a phone (a conversation, a room) says so from its
  // initState and takes it back in its dispose: in the middle of a frame, when nothing
  // outside that page may be rebuilt. So the bar follows once that frame is done. (Rebuilt
  // then and there, a debug build threw instead and left the bar over the page's text box.)
  late final _barHiders = ValueNotifier<int>(hideBottomBar.value);

  void _barAsked() {
    void follow() => _barHiders.value = hideBottomBar.value;
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) => follow());
    } else {
      follow();
    }
  }

  bool _focusPage() => Dpad.enter(_pageRegion);

  @override
  void initState() {
    super.initState();
    _live = this;
    DiscordStatus.section.value = _current; // ("Browsing Home" on a computer's Discord status)
    // the minimized player and the floating chat live over every page from here on
    WidgetsBinding.instance.addPostFrameCallback((_) => FloatingLayer.attach());
    WatchParty.state.addListener(_watchChanged);
    // the room's host wants to play a torrent together: P2P streaming is off here, so ask
    _p2pAsks = WatchParty.p2pAsks.listen((who) async {
      if (!mounted) return;
      unawaited(WatchParty.replyP2p(Debrid.active || await allowP2p(context, who: who)));
    });
    Friends.lists.addListener(_friendsChanged);
    NavLayout.changes.addListener(_layoutChanged);
    AppSettings.slimBar.addListener(_layoutChanged);
    hideBottomBar.addListener(_barAsked);
    // (to the navbar entry it was entered from, which the navbar remembers)
    FloatingLayer.onLeave = () => Dpad.enter(_navRegion);
    Updater.instance.addListener(_updateChanged);
    unawaited(Updater.instance.initialize());
    if (AppleTv.isTv) FocusManager.instance.addListener(_menuToSystem);
    // a tapped notification: the conversation, or the room, in the Party tab (also when the
    // navbar hides Party: it opens anyway, with nothing lit in the bar)
    PartyAlerts.onOpen = (target) {
      if (!mounted) return;
      if (_current != 'party') _go('party');
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final nav = _nav('party').currentState;
        if (nav == null) return;
        if (target == 'room') {
          openRoom(nav);
        } else if (target.startsWith('lounge:')) {
          final id = target.substring(7);
          final l = [...Lounges.mine.value, ...Lounges.official.value].where((l) => l.id == id).firstOrNull;
          openLounge(nav, l ?? Lounge(id: id, name: 'Lounge'));
        } else if (target.startsWith('dm:')) {
          final p = Dms.threads.value.where((t) => t.partner.id == target.substring(3)).firstOrNull?.partner;
          if (p != null && Dms.openWith != p.id) openDm(nav, p);
        }
      });
    };
    // someone replied to you, in a lounge that isn't on screen or in your room while its chat isn't
    _replies = Lounges.notices.listen((n) {
      final m = n.message;
      if (!mounted || Account.user.value?.statusMode == 'dnd' || PartyMutes.has(m.user)) return;
      if (n.kind == 'lounge' && Lounges.openId == n.placeId) return;
      if (n.kind == 'room' && PartyAlerts.roomChatsOpen > 0) return;
      showToast(
        context,
        Text.rich(
          TextSpan(children: [
            TextSpan(text: '${m.name} replied in ${n.placeName}  ', style: const TextStyle(fontWeight: FontWeight.w800)),
            TextSpan(text: m.body.replaceAll('\n', ' '), style: TextStyle(color: VyseColors.textDim)),
          ]),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 13, color: VyseColors.text),
        ),
        icon: Icons.reply_rounded,
        onTap: () => PartyAlerts.onOpen?.call(n.kind == 'lounge' ? 'lounge:${n.placeId}' : 'room'),
      );
    });
    // a DM arriving while its chat isn't open (and not on Do not disturb)
    _dms = Dms.events.listen((ev) {
      final (action, m) = ev;
      if (action != 'create' || m.mine || Dms.openWith == m.sender || Account.user.value?.statusMode == 'dnd' || PartyMutes.has(m.sender) || !mounted) {
        return;
      }
      final from = Dms.threads.value.where((t) => t.partner.id == m.sender).firstOrNull?.partner;
      final who = from?.name ?? 'A friend';
      showToast(
        context,
        Text.rich(
          TextSpan(children: [
            TextSpan(text: '$who  ', style: const TextStyle(fontWeight: FontWeight.w800)),
            TextSpan(text: m.body.replaceAll('\n', ' '), style: TextStyle(color: VyseColors.textDim)),
          ]),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 13, color: VyseColors.text),
        ),
        icon: Icons.chat_bubble_rounded,
        // pressing it opens their chat in a small window that stays over whatever you're doing
        onTap: from == null ? null : () => MiniChat.open(from),
      );
    });
  }

  @override
  void dispose() {
    if (_live == this) _live = null;
    FloatingLayer.onLeave = null;
    FloatingLayer.detach();
    WatchParty.state.removeListener(_watchChanged);
    Friends.lists.removeListener(_friendsChanged);
    NavLayout.changes.removeListener(_layoutChanged);
    AppSettings.slimBar.removeListener(_layoutChanged);
    hideBottomBar.removeListener(_barAsked);
    Updater.instance.removeListener(_updateChanged);
    if (AppleTv.isTv) {
      FocusManager.instance.removeListener(_menuToSystem);
      AppleTv.setMenuToSystem(false);
    }
    _dms?.cancel();
    _replies?.cancel();
    _p2pAsks?.cancel();
    _navRegion.dispose();
    _pageRegion.dispose();
    _windowRegion.dispose();
    _nowRegion.dispose();
    for (final n in _navNodes.values) {
      n.dispose();
    }
    _section.dispose();
    super.dispose();
  }

  /// One navigator per tab, so details pages open beside the rail instead of over it.
  final _navigators = <String, GlobalKey<NavigatorState>>{};
  GlobalKey<NavigatorState> _nav(String id) => _navigators.putIfAbsent(id, GlobalKey<NavigatorState>.new);

  /// Apple TV: at the top (the first section, its navbar entry focused, nothing open over it)
  /// the remote's Menu goes to the system and the Apple TV's home screen comes up, as in any
  /// Apple TV app; anywhere else it is the app's Back ([_onSystemBack]). Asked again whenever
  /// focus moves, which it does whenever any of those changes.
  void _menuToSystem() {
    if (!mounted) return;
    final top =
        _current == NavLayout.visible.first.id &&
        _navRegion.hasFocus &&
        !FloatingLayer.region.hasFocus &&
        !(_nav(_current).currentState?.canPop() ?? false) &&
        !(rootNavigatorKey.currentState?.canPop() ?? false);
    AppleTv.setMenuToSystem(top);
  }

  void _go(String id) {
    setState(() {
      _current = id;
      _inBar = NavLayout.shows(id);
      _settingsOpen = 0; // a tab's navigator starts over each time it's shown
    });
    _section.value = id;
    DiscordStatus.section.value = id;
    DiscordStatus.inSettings.value = false;
  }

  /// Search open over the page (the slim bar's locked Search, search_tv.dart).
  bool _searching = false;

  void _openSearch() => setState(() => _searching = true);

  /// Search closes, the bar's row shrinking back to its magnifier, which keeps focus.
  void _closeSearch() {
    if (!_searching) return;
    // (focus first, while Search is still there: else it would go to a neighbour of the bar)
    if (_dpad) Dpad.giveFocus(_navNode('search'));
    setState(() => _searching = false);
  }

  void _select(String id) {
    // (on the slim bar Search opens over the page you're on, rather than as a page of its own)
    if (id == 'search' && slimBarLook && !Layout.isPhone(context)) {
      _openSearch();
      return;
    }
    if (id == _current) {
      // Tapping the current tab again returns to its root (e.g. Home from a details page).
      _nav(id).currentState?.popUntil((r) => r.isFirst);
    } else {
      _go(id);
    }
    // With a D-pad, choosing a section is also going to it: focus moves onto its page (and
    // the rail closes), as the pointer moves off the rail after a click.
    if (_dpad) _focusPage();
  }

  /// The navbar changed (Settings → Appearance, or another device through the account): the
  /// rail and the bottom bar redraw, and the section on screen is checked.
  void _layoutChanged() {
    if (!mounted) return;
    setState(() {});
    _settle();
  }

  /// The section on screen was switched off: go to the first one still showing. Not while
  /// Settings is open inside it, or the page with the switch would vanish under the hand that
  /// flipped it; that case is settled when Settings closes.
  void _settle() {
    if (!mounted) return;
    if (NavLayout.shows(_current)) {
      _inBar = true;
    } else if (_inBar && _settingsOpen == 0) {
      _go(NavLayout.visible.first.id);
    }
  }

  /// A Settings page opened or closed in the navigator of section [id].
  void _settingsRoute(String id, bool opened) {
    if (id != _current) return; // the tab fading out
    if (opened) {
      _settingsOpen++;
    } else {
      if (_settingsOpen > 0) _settingsOpen--;
      // after the pop that reported it has finished
      scheduleMicrotask(_settle);
    }
    DiscordStatus.inSettings.value = _settingsOpen > 0;
  }

  /// Profile & settings open inside the current tab, so Back returns to where you were.
  void _openProfile() {
    final nav = _nav(_current).currentState;
    if (nav == null) return;
    var open = false;
    nav.popUntil((r) {
      open = r.settings.name == ProfilePage.route;
      return true;
    });
    if (!open) nav.push(ShellRoute(settings: const RouteSettings(name: ProfilePage.route), child: const ProfilePage()));
    if (_dpad) _focusPage();
  }

  /// The slim bar's face: Account on a TV in the Sunset look (Didi's locked screen), else
  /// everything the bar has no room for ([_SlimMorePage]). Inside the current tab like Profile &
  /// settings, so Back returns to where you were.
  void _openMore() {
    final nav = _nav(_current).currentState;
    if (nav == null) return;
    final account = accountScreenLook;
    final name = account ? AccountTv.route : _SlimMorePage.route;
    var open = false;
    nav.popUntil((r) {
      open = r.settings.name == name;
      return true;
    });
    if (!open) {
      nav.push(ShellRoute(
        settings: RouteSettings(name: name),
        child: _FaceLit(child: account ? AccountTv(onMore: _openSections) : _sectionsPage()),
      ));
    }
    if (_dpad) _focusPage();
  }

  /// Until the Hub exists, Account's "Everything else": every section the bar has no room for.
  void _openSections() {
    final nav = _nav(_current).currentState;
    if (nav == null) return;
    nav.push(ShellRoute(settings: const RouteSettings(name: _SlimMorePage.route), child: _FaceLit(child: _sectionsPage())));
    if (_dpad) _focusPage();
  }

  Widget _sectionsPage() => _SlimMorePage(
        onProfile: _openProfile,
        onSection: (id) {
          // (the list leaves with the choice: going back to that tab later shows its own page)
          _nav(_current).currentState?.popUntil((r) => r.settings.name != _SlimMorePage.route && r.settings.name != AccountTv.route);
          _select(id);
        },
      );

  /// Back, whoever sent it: the system (Android's button or gesture) or a key (Escape, a
  /// remote's Back, a controller's B, which DpadRoot turns into this). One press, one thing:
  /// leave the page that is open in this section; else, with a D-pad, step from the page to
  /// the navbar; else go to the first section; else leave the app (not on a desktop, where
  /// Escape must never close the window).
  void _onSystemBack() {
    final byKey = BackKeyCoordinator.consumeIfHandled();
    // out of the mini player or the floating chat: back to the navbar, where they are entered
    if (byKey && FloatingLayer.region.hasFocus) {
      Dpad.enter(_navRegion);
      return;
    }
    // a page with pages of its own inside it (Music) goes back one of those first
    if (DpadBackScope.handle()) return;
    final nav = _nav(_current).currentState;
    // home is the first section the navbar shows, whichever that is
    final home = NavLayout.visible.first.id;
    if (nav != null && nav.canPop()) {
      nav.pop();
      return;
    }
    // A key while a mouse or a finger is in charge only ever leaves a page: Escape must not
    // send a desktop user to another section.
    if (byKey && !_dpad) return;
    if (byKey && !_navRegion.hasFocus && _focusNav()) return;
    if (_current != home) {
      _go(home);
      if (byKey) {
        _focusNav();
        // A section's navigator takes focus for itself when it first appears (Flutter's
        // Navigator autofocuses, whoever holds focus). This Back was to the navbar: once the
        // new section is up and has done that, focus goes back where it was put.
        WidgetsBinding.instance.addPostFrameCallback((_) => scheduleMicrotask(() {
              if (mounted && !_navRegion.hasFocus) _focusNav();
            }));
      }
    } else if (!isDesktopNative) {
      // An LG or a Samsung TV asks first: there Back is the remote's busiest key, and one press
      // too many closed the app (an LG tester, 2026-11-27: "Add a confirmation prompt when
      // exiting the app via the back button").
      if (LinuxTv.isTv) {
        unawaited(_askToLeave());
      } else {
        SystemNavigator.pop();
      }
    }
  }

  bool _asking = false;

  /// "Leave VyseTV?", with Stay where Enter lands. Back closes it, staying.
  Future<void> _askToLeave() async {
    if (_asking) return;
    _asking = true;
    try {
      final leave = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: VyseColors.panel,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text('Leave VyseTV?', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          actions: [
            TextButton(autofocus: true, onPressed: () => Navigator.pop(ctx, false), child: const Text('Stay')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: VyseColors.accent, foregroundColor: Colors.black),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Leave', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      );
      if (leave == true) await SystemNavigator.pop();
    } finally {
      _asking = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final phone = Layout.isPhone(context);
    final id = _current;

    // keyed by the section, not by its place in the navbar: reordering leaves the page alone
    final page = AnimatedSwitcher(
      duration: const Duration(milliseconds: 380),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, a) => FadeTransition(opacity: a, child: child),
      child: _TabNavigator(
        key: ValueKey(id),
        id: id,
        current: _section,
        navigatorKey: _nav(id),
        root: _tabRoot(navItem(id)),
        onSettings: (opened) => _settingsRoute(id, opened),
      ),
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onSystemBack();
      },
      // while the player or a dialog is over the shell, nothing in it can take focus (R7)
      child: CoveredRouteFocusBoundary(child: _scaffold(context, phone, page)),
    );
  }

  bool _sheet(bool phone, int full) => VyseColors.sunset && !phone && full == 0 && !slimBarLook;

  Widget _scaffold(BuildContext context, bool phone, Widget page) {
    // read above the Scaffold: inside it, the keyboard's height is already taken out
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    // the navbar's sections: the user's order, without the ones they hid
    final sections = NavLayout.visible;
    // (the sunset, once, behind the shell and every section in it: a page opened over the
    // shell paints its own, and the shell is not drawn under it)
    // Sunset glass, "one sheet" (Didi, 2026-12-15): the pages sit on one pane of the rail's
    // glass that fills the screen beside it, painted with the sunset (on a TV, in the same
    // picture); the sunset shows round its edge
    return PageGround(
     material: false,
     // (with the slim bar: the glass fills the screen, and the bar floats on it, as on the board)
     sheet: VyseColors.sunset && !phone && !slimBarLook ? _sheetInsets : null,
     cover: slimBarLook ? sunsetGlass : null,
     child: Scaffold(
      backgroundColor: Colors.transparent,
      body: ValueListenableBuilder<int>(
        valueListenable: fullWindow,
        builder: (context, full, _) => Stack(children: [
        Positioned.fill(
          // what the shell's own furniture covers: a focused control is scrolled clear of it
          // (the bottom bar only while it is there: a conversation or a room hides it)
          child: ValueListenableBuilder<int>(
            valueListenable: _barHiders,
            child: DpadRegion(
              node: _pageRegion,
              // (and nothing of the page goes past the sheet's edge as it scrolls)
              child: _sheet(phone, full) ? ClipRRect(clipper: const _SheetClip(), child: page) : page,
            ),
            builder: (context, hiders, region) => DpadInsets(
              insets: full > 0
                  ? EdgeInsets.zero
                  : EdgeInsets.only(
                      top: Layout.windowChrome(context),
                      left: phone ? 0 : Layout.railCollapsed,
                      bottom: phone && hiders == 0 ? 80 + MediaQuery.paddingOf(context).bottom : 0,
                    ),
              child: region!,
            ),
          ),
        ),
        if (full == 0) ...[
        // its own layer: the page scrolling underneath doesn't repaint it
        const Positioned.fill(child: RepaintBoundary(child: _AmbientGlow())),
        if (!phone && slimBarLook) ...[
          if (_searching) const Positioned.fill(key: ValueKey('search glass'), child: SearchGlassTv()),
          Positioned(
            // (keyed: the glass coming and going before it mustn't rebuild the bar, and lose its focus)
            key: const ValueKey('slim bar'),
            left: 14,
            top: 0,
            bottom: 0,
            // (Search keeps the remote's arrows to itself while it's open)
            child: DpadRegion(
              node: _navRegion,
              child: SlimBar(selected: _current, onSelect: _select, onMore: _openMore, focusNodeFor: _navNode),
            ),
          ),
          if (_searching) Positioned.fill(key: const ValueKey('search'), child: SearchTv(onClose: _closeSearch, shows: _current == 'tv')),
        ]
        else if (!phone) ...[
          // Darkens the page behind the labels while the rail is open.
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: _railOpen ? 1 : 0,
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOut,
                // (the page's colour all the way across the open rail, then fading: it faded from the start,
                // and a bright poster behind the labels drowned the ring on them, a Samsung
                // tester, 2026-11-27)
                // (Sunset glass: no veil; the open rail casts a soft shadow to its right over the
                // page instead, Didi 2026-12-15)
                child: VyseColors.sunset
                    // (a gradient strip, not a blurred shadow: the same on a TV, for less)
                    ? const Stack(children: [
                        Positioned(
                          left: Layout.railExpanded - 12,
                          top: 10,
                          bottom: 10,
                          width: 72,
                          child: GradientBox(gradient: LinearGradient(colors: [Color(0x66501400), Color(0x00501400)])),
                        ),
                      ])
                    : LayoutBuilder(builder: (context, c) {
                  final w = c.maxWidth <= 0 ? 1.0 : c.maxWidth;
                  final rail = (Layout.railExpanded / w).clamp(.1, .6).toDouble();
                  // (on a TV from a strip of itself, core/baked_gradient.dart)
                  return GradientBox(
                    gradient: LinearGradient(
                      colors: [VyseColors.bg.withValues(alpha: .95), VyseColors.bg.withValues(alpha: .9), VyseColors.bg.withValues(alpha: 0)],
                      stops: [0, rail, (rail + .25).clamp(rail, 1.0).toDouble()],
                    ),
                  );
                }),
              ),
            ),
          ),
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            child: DpadRegion(
              node: _navRegion,
              child: SideRail(
                items: sections,
                selected: _current,
                onSelect: _select,
                onProfile: _openProfile,
                onOpenChanged: (v) => setState(() => _railOpen = v),
                region: _navRegion,
                focusNodeFor: _navNode,
              ),
            ),
          ),
        ],
        // Now-playing bar: above the bottom bar on phones, floating bottom-center elsewhere. Not on
        // a TV, where it would sit over every page with no way to put it away (Music has its own).
        // (Left out, not replaced: everything in this Stack is positioned, and one child that is
        // not would size the whole Stack to itself.)
        if (!PlatformDetector.isTV()) ...[
          if (phone)
            Positioned(left: 8, right: 8, bottom: 68 + MediaQuery.paddingOf(context).bottom, child: DpadRegion(node: _nowRegion, child: const MiniPlayer()))
          // Music on a desktop has its own player bar along the bottom
          else if (!(_current == 'music' && Layout.of(context) == FormFactor.desktop))
            Positioned(
              left: Layout.railCollapsed + 24,
              right: 24,
              bottom: 20,
              child: Center(child: SizedBox(width: 560, child: DpadRegion(node: _nowRegion, child: const MiniPlayer()))),
            ),
        ],
        if (phone)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            // out of the way while typing (it would sit right on top of the text box) and on
            // pages that ask for the whole screen
            child: ValueListenableBuilder<int>(
              valueListenable: _barHiders,
              builder: (_, hiders, _) => hiders > 0 || keyboardOpen
                  ? const SizedBox.shrink()
                  : DpadRegion(
                      node: _navRegion,
                      child: BottomBar(items: sections, selected: _current, onSelect: _select, onProfile: _openProfile, focusNodeFor: _navNode),
                    ),
            ),
          ),
        if (isDesktopNative) Positioned(top: 0, left: 0, right: 0, child: DpadRegion(node: _windowRegion, child: const WindowBar())),
        // who's in your room's call, on every page
        Positioned(top: Layout.windowChrome(context) + 10, right: phone ? 12 : 18, child: _VoiceDots(onTap: () => PartyAlerts.onOpen?.call('room'))),
        ],
      ]),
      ),
    ),
    );
  }
}

/// Sunset glass's sheet: where the pages sit, beside the rail (painted by [PageGround];
/// [_SheetClip] keeps the pages inside it).
const _sheetInsets = EdgeInsets.fromLTRB(Layout.railCollapsed + 4, 10, 10, 10);
const _sheetRadius = Radius.circular(28);

class _SheetClip extends CustomClipper<RRect> {
  const _SheetClip();
  @override
  RRect getClip(Size size) => RRect.fromRectAndRadius(_sheetInsets.deflateRect(Offset.zero & size), _sheetRadius);
  @override
  bool shouldReclip(_SheetClip old) => false;
}
