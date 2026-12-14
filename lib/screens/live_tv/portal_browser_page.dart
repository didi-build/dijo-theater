import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../../core/accent.dart';
import '../../core/format.dart';
import '../../core/layout.dart';
import '../../core/nav.dart';
import '../../core/theme.dart';
import '../../data/live_tv/live_favorites.dart';
import '../../data/live_tv/live_guide.dart';
import '../../data/live_tv/iptv_playback.dart';
import '../../data/live_tv/live_tv.dart';
import '../../data/live_tv/portal_listing.dart';
import '../../data/live_tv/portal_names.dart';
import '../../models/iptv/iptv_models.dart';
import '../../services/iptv/iptv_controller.dart';
import '../../dpad/dpad_root.dart' show backBindings;
import '../../dpad/input_mode_tracker.dart';
import '../../widgets/common.dart';
import '../../widgets/voice_search.dart';
import 'live_tv_widgets.dart';
import '../../widgets/page_scrollbar.dart';
import '../../widgets/section_chrome.dart';
import 'live_tv_pages.dart' show SeriesPage;
import 'iptv_video.dart';
import 'live_tv_player_page.dart';
import 'portal_browser_player.dart';
import '../../core/platform/platform_detector.dart' show PlatformDetector;

part 'portal_browser_page/layout.dart';
part 'portal_browser_page/pieces.dart';
part 'portal_browser_page/channel_row.dart';
part 'portal_browser_page/details.dart';

typedef _Cat = ({String id, String name, int count, IconData? icon});

bool get _touchDevice => (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS) && !PlatformDetector.isTV(); // (a TV has no touchscreen)

/// One portal, browsed the way a TV guide reads: categories, the channels in the open one with
/// what's on now, and the picture.
///
/// Wide windows show all three side by side and play the channel in the right pane. Tablets show
/// categories and channels, and open the full player. Phones take it a step at a time:
/// categories, then channels, with Back stepping out again. Movies and series keep their poster
/// grid in place of the channel list.
class PortalBrowserPage extends StatefulWidget {
  const PortalBrowserPage({super.key, required this.portal, this.controller});
  final VerifiedPortal portal;

  /// Where the portal's lists come from. The app leaves this to the IPTV controller; the layout
  /// test hands in a made-up portal.
  final IptvController? controller;

  @override
  State<PortalBrowserPage> createState() => _PortalBrowserPageState();
}

/// The portal's own categories among those shown (Favorites and All aren't counted).
int _realCount(List<_Cat> cats) => realCategoryCount(cats.map((c) => c.id));

/// One list at a time: phones, and windows too narrow for two decent panes beside the rail.
bool _stepped(BuildContext context) {
  final w = MediaQuery.sizeOf(context).width;
  return w < 640 || w - Layout.inset(context) - pageRight(context) < 560;
}

class _PortalBrowserPageState extends State<PortalBrowserPage> {
  /// [setState] for the layout part (portal_browser_page/layout.dart), whose extension may not
  /// call it itself, it being protected.
  void _set(VoidCallback fn) => setState(fn);

  final _catScroll = ScrollController();
  final _listScroll = ScrollController();
  final _gridScroll = ScrollController();
  final _text = TextEditingController(); // within the open category
  final _catText = TextEditingController(); // the category list
  final _alive = AliveChecker();
  final _playerKey = GlobalKey();
  Timer? _debounce;

  IptvSection _section = IptvSection.live;
  bool _workingOnly = false;
  bool _favorites = false; // the Favorites entry is open
  bool _catAz = false;
  ChannelSort _sort = ChannelSort.portal;

  // Short screens keep each search box behind its icon.
  bool _catSearch = false;
  bool _listSearch = false;

  /// The channel in the player pane.
  IptvStream? _watching;
  bool _expanded = false;
  LocalHistoryEntry? _expandEntry;

  /// Phones: past the category list. Back (the system's too) steps out through [_stepEntry].
  bool _channelsStep = false;
  LocalHistoryEntry? _stepEntry;
  bool _keepStep = false;
  bool _wasPhone = false;

  double _rowExtent = 74;

  // Everything derived from the portal's lists is worked out once per change, not per frame.
  int _dataTick = 0;
  Object? _listSig;
  List<IptvStream> _listMemo = const [];
  Object? _countSig;
  Map<String, int> _counts = const {};
  Map<String, String> _catNames = const {};
  int _favCount = 0;

  late final IptvController _data = widget.controller ?? iptv;

  VerifiedPortal get _portal => widget.portal;
  bool get _live => _section == IptvSection.live;

  @override
  void initState() {
    super.initState();
    _data.addListener(_dataChanged);
    _text.addListener(_searchChanged);
    _catText.addListener(_rebuild);
    liveGuide.addWatcher();
    LiveFavorites.load();
    _open(_section);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Turning a phone changes how Back works: the step only exists in the one-pane layout.
    final phone = _stepped(context);
    if (phone == _wasPhone) return;
    _wasPhone = phone;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_stepped(context)) {
        if (_channelsStep) _addStepEntry();
      } else {
        _dropStepEntry();
      }
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _data.removeListener(_dataChanged);
    liveGuide.removeWatcher();
    _alive.dispose();
    _catScroll.dispose();
    _listScroll.dispose();
    _gridScroll.dispose();
    _text.dispose();
    _catText.dispose();
    if (_expanded) {
      if (isDesktopNative) unawaited(windowManager.setFullScreen(false));
      // after this frame: the tree is locked while pages are being taken down
      WidgetsBinding.instance.addPostFrameCallback((_) => fullWindow.value--);
    }
    super.dispose();
  }

  void _dataChanged() => _dataTick++;

  void _rebuild() {
    if (mounted) setState(() {});
  }

  void _searchChanged() {
    _rebuild(); // the list narrows as you type; the controller hears a moment later
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () => _data.setBrowserSearch(_text.text.trim()));
  }

  // ───────────────────────── State changes ─────────────────────────

  void _open(IptvSection s) {
    _collapse();
    _dropStepEntry();
    setState(() {
      _section = s;
      _workingOnly = false;
      _favorites = false;
      _channelsStep = false;
      _listSearch = false;
      if (s != IptvSection.live) _watching = null;
    });
    _text.clear();
    _alive.stop();
    _data.openSection(_portal, s);
    for (final c in [_catScroll, _listScroll, _gridScroll]) {
      if (c.hasClients) c.jumpTo(0);
    }
  }

  void _resetList() {
    if (_text.text.isNotEmpty) _text.clear();
    _listSearch = false;
    for (final c in [_listScroll, _gridScroll]) {
      if (c.hasClients) c.jumpTo(0);
    }
  }

  void _pickCategory(String id) {
    _resetList();
    _favorites = false;
    _data.selectBrowserCategory(id);
    setState(_enterChannels);
  }

  void _pickFavorites() {
    _resetList();
    setState(() {
      _favorites = true;
      _enterChannels();
    });
  }

  void _enterChannels() {
    _channelsStep = true;
    if (_stepped(context)) _addStepEntry();
  }

  void _addStepEntry() {
    if (_stepEntry != null) return;
    final route = ModalRoute.of(context);
    if (route == null) return;
    final entry = LocalHistoryEntry(onRemove: () {
      _stepEntry = null;
      if (mounted && !_keepStep) setState(() => _channelsStep = false);
    });
    route.addLocalHistoryEntry(entry);
    _stepEntry = entry;
  }

  /// Forgets the Back step without leaving the channel list (the layout has room for both now).
  void _dropStepEntry() {
    final entry = _stepEntry;
    if (entry == null) return;
    _keepStep = true;
    entry.remove();
    _keepStep = false;
  }

  void _backToCategories() {
    final entry = _stepEntry;
    if (entry != null) {
      entry.remove();
    } else {
      setState(() => _channelsStep = false);
    }
  }

  /// The player takes the whole window (and the screen, on a computer), like a room's theater.
  void _expand() {
    if (_expanded || _watching == null) return;
    setState(() => _expanded = true);
    fullWindow.value++;
    if (isDesktopNative) unawaited(windowManager.setFullScreen(true));
    final route = ModalRoute.of(context);
    if (route != null) {
      final entry = LocalHistoryEntry(onRemove: () {
        _expandEntry = null;
        _collapse();
      });
      route.addLocalHistoryEntry(entry);
      _expandEntry = entry;
    }
  }

  void _collapse() {
    final entry = _expandEntry;
    if (entry != null) {
      entry.remove(); // comes back here through onRemove
      return;
    }
    if (!_expanded) return;
    _expanded = false;
    fullWindow.value--;
    if (isDesktopNative) unawaited(windowManager.setFullScreen(false));
    if (mounted) setState(() {});
  }

  void _toggleExpanded() => _expanded ? _collapse() : _expand();

  void _stepChannel(int dir) {
    final list = _visible();
    if (list.isEmpty) return;
    final at = list.indexWhere((s) => s.streamId == _watching?.streamId);
    final next = at < 0 ? 0 : (at + dir) % list.length;
    setState(() => _watching = list[next]);
    _reveal(next);
  }

  /// Keeps the playing channel's row in view while zapping.
  void _reveal(int index) {
    if (!_listScroll.hasClients) return;
    final pos = _listScroll.position;
    final y = index * _rowExtent;
    if (y < pos.pixels || y + _rowExtent > pos.pixels + pos.viewportDimension) {
      _listScroll.jumpTo((y - (pos.viewportDimension - _rowExtent) / 2).clamp(0.0, pos.maxScrollExtent));
    }
  }

  void _tapStream(List<IptvStream> list, int i, {required bool embedded}) {
    if (_section == IptvSection.series) {
      Navigator.of(context).push(ShellRoute(child: SeriesPage(portal: _portal, series: list[i])));
      return;
    }
    if (embedded && _live) {
      setState(() => _watching = list[i]);
      return;
    }
    if (_section == IptvSection.vod) {
      // a film: in the film player, which has the audio and subtitle menus (IptvPlayback)
      openIptvVideo(context, IptvPlayback.film(iptvFilm(_portal, list[i]), portal: portalLabel(_portal)));
      return;
    }
    openLivePlayer(context, [for (final x in list) LiveItem.stream(_portal, x, _section)], i);
  }

  void _checkCategory() {
    final list = _filtered(workingOnly: false);
    _alive.check([for (final s in list) (s.streamId, xtreamUrl(_portal, s, IptvSection.live))]);
  }

  /// A channel's details where there's no pane for them: its guide and a way to watch.
  void _showInfo(List<IptvStream> list, int i) {
    final s = list[i];
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: VyseColors.surface,
      constraints: const BoxConstraints(maxWidth: 560),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (sheet) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * .78),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: _ChannelDetails(
              portal: _portal,
              stream: s,
              category: _catNames[s.categoryId] ?? '',
              touch: _touchDevice,
              onWatch: () {
                Navigator.of(sheet).pop();
                _tapStream(list, i, embedded: false);
              },
            ),
          ),
        ),
      ),
    );
  }

  // ───────────────────────── What's in the lists ─────────────────────────

  bool get _ready => _data.activePortal?.key == _portal.key && _data.activeSection == _section && !_data.isLoading;

  String get _noun => sectionNoun(_section);

  String _counted(int n) => countedStreams(_section, n);

  String get _title => PortalNames.of(_portal.key) ?? (_portal.name.isEmpty ? 'Portal' : _portal.name);

  String _meta(bool ready) => [
        if (_portal.expiry.isNotEmpty) 'Expires ${_portal.expiry}',
        if (ready) _counted(_data.browserAllStreams.length),
      ].join('  ·  ');

  String _categoryTitle() {
    if (_favorites) return 'Favorites';
    final id = _data.browserSelectedCategoryId;
    if (isAllCategory(id)) return 'All $_noun';
    return _catNames[id] ?? 'All $_noun';
  }

  /// The open category (or the favorites), narrowed by the search box.
  List<IptvStream> _filtered({required bool workingOnly}) {
    final favs = LiveFavorites.ids.value;
    return filterStreams(
      _data.browserAllStreams,
      categoryId: _data.browserSelectedCategoryId,
      query: _text.text,
      favorite: _favorites ? (s) => favs.contains(LiveFavorites.keyOf(_portal, s)) : null,
      working: workingOnly ? (s) => _alive.results[s.streamId] == true : null,
    );
  }

  /// What the list shows, in the order picked.
  List<IptvStream> _visible() {
    final sig = (
      _dataTick,
      _section,
      _favorites,
      _data.browserSelectedCategoryId,
      _text.text.trim().toLowerCase(),
      _sort,
      _workingOnly,
      _workingOnly ? _alive.done : 0,
      _favorites ? identityHashCode(LiveFavorites.ids.value) : 0,
    );
    if (sig == _listSig) return _listMemo;
    final out = sortStreams(_filtered(workingOnly: _workingOnly), _sort);
    _listSig = sig;
    return _listMemo = out;
  }

  void _recount() {
    final favs = LiveFavorites.ids.value;
    final sig = (_dataTick, _section, identityHashCode(favs));
    if (sig == _countSig) return;
    _countSig = sig;
    final (byCategory: counts, favorites: fav) = countStreams(
      _data.browserAllStreams,
      favorite: favs.isEmpty ? null : (s) => favs.contains(LiveFavorites.keyOf(_portal, s)),
    );
    _counts = counts;
    _favCount = fav;
    // (ones starred before Live TV had a Favorites list get what that list needs, now their
    // portal's channels are here)
    // (After this frame: this runs in a build, and the list has listeners of its own.)
    if (_live && fav > 0) {
      final portal = _portal, streams = _data.browserAllStreams;
      WidgetsBinding.instance.addPostFrameCallback((_) => LiveFavorites.adopt(portal, streams, (s) => xtreamUrl(portal, s, IptvSection.live)));
    }
    _catNames = {for (final c in _data.categories) c.id: c.name};
  }

  /// The category list as shown: Favorites and All first, then the portal's, narrowed by search.
  List<_Cat> _cats() {
    return [
      for (final c in portalCategories(
        _data.categories,
        _counts,
        allLabel: 'All $_noun',
        allCount: _data.browserAllStreams.length,
        favorites: _live ? _favCount : null,
        query: _catText.text,
        az: _catAz,
      ))
        (id: c.id, name: c.name, count: c.count, icon: c.id == favoritesCategoryId ? Icons.star_rounded : null),
    ];
  }

  // ───────────────────────── Layout ─────────────────────────

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: VyseColors.bg,
        child: ListenableBuilder(
          listenable: Listenable.merge([_data, _alive, LiveFavorites.ids]),
          builder: (context, _) {
            final ready = _ready;
            if (ready) _recount();
            final list = ready ? _visible() : const <IptvStream>[];
            final watching = _live ? _watching : null;
            if (_expanded && watching != null) return _player(watching, list, expanded: true);
            return LayoutBuilder(
              builder: (context, box) => _stepped(context) ? _steps(context, box.biggest, ready, list) : _panes(context, box.biggest, ready, list),
            );
          },
        ),
      );

  // ───────────────────────── Categories ─────────────────────────

  // ───────────────────────── Channels / posters ─────────────────────────

  // ───────────────────────── The picture ─────────────────────────
}
