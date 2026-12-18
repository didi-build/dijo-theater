// Account: the screen the slim bar's face opens on a TV, as locked on the design canvas
// ("Account / settings screen" frame and "Settings pages · locked prototype", Didi 2026-12-17;
// spec in /mnt/project-files/design/settings-locked-spec.md).
//
// A 1280 x 720 board, every size times [lockedU]: the faded SETTINGS label top left, the stacked
// "Switch profile" pill top right, a menu on the left (the profile's face and name, then "Your
// settings" and "App") and the picked page on the right. The screen opens on the menu's first
// item with its page dimmed; Up and Down swap the page in place; Right (or OK) goes into it,
// leaving its item marked; Back comes out to the menu, and out of Network or Player engine back
// to Playback.
import 'package:flutter/material.dart';

import '../../../core/lean.dart';
import '../../../core/platform/platform_detector.dart';
import '../../../core/theme.dart';
import '../../../data/app_settings.dart';
import '../../../data/net.dart';
import '../../../data/playback/intro_db.dart' show SegmentKind;
import '../../../data/playback/player_engine.dart';
import '../../../data/profiles/profiles.dart';
import '../../../data/sources/film_sources/film_sources.dart';
import '../../../data/sources/film_sources/source_settings.dart';
import '../../../data/subtitles/subtitle_style.dart';
import '../../../data/subtitles/subtitles.dart' show subtitleMode;
import '../../../data/updates/updater.dart';
import '../../../dpad/dpad_root.dart';
import '../../../dpad/dpad_traversal.dart';
import '../../../widgets/common.dart';
import '../../../dpad/gamepad.dart' show Gamepad;
import '../../../widgets/dialogs/update_dialog.dart';
import '../../../widgets/doodle_face.dart';
import '../../../widgets/locked_kit.dart';
import '../../profiles/profiles_page.dart' show openProfiles;
import '../settings/appearance_tab.dart' show ControllersSection;
import '../settings/playback_tab.dart' show DnsAddressDialog;

part 'account_kit.dart';
part 'account_pages.dart';

/// Whether the slim bar's face opens [AccountTv]: a TV in the Sunset look.
bool get accountScreenLook => PlatformDetector.isTV() && VyseColors.sunset;

enum _Page {
  playback('Playback', Icons.smart_display_outlined),
  subtitles('Subtitles', Icons.closed_caption_outlined),
  behavior('Behavior', Icons.tune_rounded),
  sources('Sources', Icons.dns_outlined),
  about('About', Icons.info_outline_rounded),
  // Playback's own pages, opened from its Advanced rows
  network('Network', null),
  engine('Player engine', null);

  const _Page(this.title, this.icon);
  final String title;
  final IconData? icon;
}

class AccountTv extends StatefulWidget {
  const AccountTv({super.key, this.onMore});

  /// Until the Hub exists: the list of every other section (a stand-in, at the menu's end).
  final VoidCallback? onMore;

  static const route = 'account';

  @override
  State<AccountTv> createState() => _AccountTvState();
}

class _AccountTvState extends State<AccountTv> {
  /// The menu's pick (one of the first five).
  _Page _picked = _Page.playback;

  /// Network or Player engine, open in Playback's place.
  _Page? _sub;

  /// Whether focus is inside the page (its menu item then stays marked, softer).
  bool _inPage = false;

  late final _items = {for (final p in _Page.values.take(5)) p: FocusNode(debugLabel: 'account:${p.name}')};
  final _back = FocusNode(debugLabel: 'account:back');
  final _networkRow = FocusNode(debugLabel: 'account:network');
  final _engineRow = FocusNode(debugLabel: 'account:engine');
  final _pageScroll = ScrollController();

  @override
  void dispose() {
    for (final n in _items.values) {
      n.dispose();
    }
    _back.dispose();
    _networkRow.dispose();
    _engineRow.dispose();
    _pageScroll.dispose();
    super.dispose();
  }

  void _pick(_Page p) {
    if (_picked == p && _sub == null) return;
    setState(() {
      _picked = p;
      _sub = null;
    });
    if (_pageScroll.hasClients) _pageScroll.jumpTo(0);
  }

  void _open(_Page sub) {
    setState(() => _sub = sub);
    if (_pageScroll.hasClients) _pageScroll.jumpTo(0);
    // (into the new page: its "‹ Playback" link is its first stop)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Dpad.giveFocus(_back);
    });
  }

  /// Out of Network or Player engine: Playback again, on the row that opened it.
  void _closeSub() {
    final row = _sub == _Page.network ? _networkRow : _engineRow;
    setState(() => _sub = null);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Dpad.giveFocus(row);
    });
  }

  bool _onBack() {
    if (_sub != null) {
      _closeSub();
      return true;
    }
    if (_inPage) {
      Dpad.giveFocus(_items[_picked]!);
      return true;
    }
    return false;
  }

  Future<void> _copy() => showDialog<void>(context: context, barrierColor: sunsetInk.withValues(alpha: .25), builder: (_) => const _CopyDialog());

  Widget _page(_Page p) => switch (p) {
        _Page.playback => _PlaybackPage(open: _open, networkRow: _networkRow, engineRow: _engineRow),
        _Page.network => const _NetworkPage(),
        _Page.engine => const _EnginePage(),
        _Page.subtitles => const _SubtitlesPage(),
        _Page.behavior => const _BehaviorPage(),
        _Page.sources => const _SourcesPage(),
        _Page.about => _AboutPage(onCopy: _copy),
      };

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    final shown = _sub ?? _picked;
    return DpadBackScope(
      onBack: _onBack,
      child: PageGround(
        cover: sunsetGlass,
        child: Stack(children: [
          Positioned(left: -20 * u, top: -14 * u, child: const LockedSpaceLabel('SETTINGS')),
          Positioned(right: 56 * u, top: 44 * u, child: const _SwitchPill()),
          Positioned(
            left: 104 * u,
            top: 176 * u,
            width: 250 * u,
            bottom: 24 * u,
            child: _Menu(
              picked: _picked,
              marked: _inPage,
              nodes: _items,
              onFocus: _pick,
              onEnter: (_) => FocusScope.of(context).focusInDirection(TraversalDirection.right),
              onMore: widget.onMore,
            ),
          ),
          Positioned(
            left: 400 * u,
            top: 176 * u,
            width: 796 * u,
            bottom: 0,
            child: Focus(
              canRequestFocus: false,
              skipTraversal: true,
              onFocusChange: (f) {
                if (f) return setState(() => _inPage = true);
                // (a pop-up from the page takes focus without leaving it: once focus has
                // landed, only a move elsewhere on this screen leaves the page)
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  final now = FocusManager.instance.primaryFocus?.context;
                  if (!mounted || (now != null && ModalRoute.of(now) != ModalRoute.of(context))) return;
                  setState(() => _inPage = false);
                });
              },
              child: Stack(children: [
                Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (_sub != null)
                    _BackLink(focusNode: _back, label: _picked.title, onTap: _closeSub)
                  else
                    SizedBox(height: 10 * u),
                  Padding(
                    padding: EdgeInsets.only(bottom: 12 * u),
                    child: Align(alignment: Alignment.centerLeft, child: LockedGradientText(shown.title, style: _jakarta(30, FontWeight.w800, u, height: 1.2).copyWith(letterSpacing: -.6 * u))),
                  ),
                  if (shown == _Page.subtitles) Padding(padding: EdgeInsets.only(bottom: 10 * u), child: const _CaptionPreview()),
                  Expanded(
                    // (cut at the top, under the title; not at the sides, where focus glows)
                    child: ClipRect(
                      clipper: const _TopClip(),
                      child: SingleChildScrollView(
                      controller: _pageScroll,
                      clipBehavior: Clip.none,
                      padding: EdgeInsets.only(bottom: 48 * u),
                      child: KeyedSubtree(key: ValueKey(shown), child: _page(shown)),
                      ),
                    ),
                  ),
                ]),
                // (the page, dimmed while the menu has focus: the ground's glass over it, no layer)
                Positioned.fill(
                  child: IgnorePointer(
                    // (soft edged: the same colour blurred past the box, so no line shows)
                    child: AnimatedContainer(
                      duration: Lean.on ? Duration.zero : const Duration(milliseconds: 200),
                      decoration: BoxDecoration(
                        color: _inPage ? _dimColour.withValues(alpha: 0) : _dimColour,
                        boxShadow: [BoxShadow(color: _inPage ? _dimColour.withValues(alpha: 0) : _dimColour, blurRadius: 28 * u, spreadRadius: 6 * u)],
                      ),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

const _dimColour = Color.fromRGBO(255, 233, 214, .3);

class _TopClip extends CustomClipper<Rect> {
  const _TopClip();

  @override
  Rect getClip(Size size) => Rect.fromLTRB(-80, 0, size.width + 80, size.height + 80);

  @override
  bool shouldReclip(_TopClip oldClipper) => false;
}

// ───────────────────────── Menu ─────────────────────────

class _Menu extends StatelessWidget {
  const _Menu({required this.picked, required this.marked, required this.nodes, required this.onFocus, required this.onEnter, this.onMore});
  final _Page picked;
  final bool marked;
  final Map<_Page, FocusNode> nodes;
  final ValueChanged<_Page> onFocus, onEnter;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    Widget item(_Page p) => _MenuItem(
          page: p,
          picked: p == picked,
          marked: marked,
          focusNode: nodes[p]!,
          first: p == _Page.playback,
          onFocus: () => onFocus(p),
          onTap: () => onEnter(p),
        );
    Widget head(String text) => Padding(
          padding: EdgeInsets.only(top: 22 * u, bottom: 8 * u),
          child: LockedGradientText(text, style: _jakarta(22, FontWeight.w800, u, height: 1.2).copyWith(letterSpacing: -.4 * u)),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const _Header(),
      Container(height: 2 * u, color: sunsetInk.withValues(alpha: .12)),
      DpadRail(
        axis: Axis.vertical,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          head('Your settings'),
          item(_Page.playback),
          SizedBox(height: 6 * u),
          item(_Page.subtitles),
          head('App'),
          item(_Page.behavior),
          SizedBox(height: 6 * u),
          item(_Page.sources),
          SizedBox(height: 6 * u),
          item(_Page.about),
          if (onMore != null) ...[
            SizedBox(height: 6 * u),
            _MenuLink(key: const ValueKey('account:more'), label: 'Everything else', icon: Icons.apps_rounded, onTap: onMore!),
          ],
        ]),
      ),
    ]);
  }
}

/// The profile's face, which makes itself once as the screen opens, and its name.
class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return ListenableBuilder(
      listenable: Listenable.merge([Profiles.active, Profiles.list, AppSettings.displayName]),
      builder: (context, _) {
        final p = Profiles.current ?? Profiles.you;
        final name = Profiles.current == null ? AppSettings.displayName.value : p.name;
        return Padding(
          padding: EdgeInsets.only(bottom: 14 * u),
          child: Row(children: [
            DoodleFace(face: p.doodleFace, color: p.doodleColor, size: 56 * u, play: !Lean.on),
            SizedBox(width: 12 * u),
            Flexible(child: LockedGradientText(name, style: _jakarta(28, FontWeight.w800, u, height: 1.2).copyWith(letterSpacing: -.6 * u))),
          ]),
        );
      },
    );
  }
}

class _MenuItem extends StatelessWidget {
  const _MenuItem({
    required this.page,
    required this.picked,
    required this.marked,
    required this.focusNode,
    required this.first,
    required this.onFocus,
    required this.onTap,
  });
  final _Page page;
  final bool picked, marked, first;
  final FocusNode focusNode;
  final VoidCallback onFocus, onTap;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return Pressable(
      focusNode: focusNode,
      autofocusFallback: first,
      reveal: true,
      focusGlow: false,
      focusColor: Colors.transparent,
      focusRadius: 14 * u,
      tooltip: page.title,
      onFocusChange: (f) {
        if (f) onFocus();
      },
      onTap: onTap,
      builder: (context, focused, _) {
        // focused: white + glow; the page's item while focus is in the page: softer white
        final lit = focused || (picked && !marked);
        final soft = picked && marked && !focused;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: EdgeInsets.symmetric(horizontal: 16 * u, vertical: 11 * u),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14 * u),
            color: lit ? Colors.white : (soft ? Colors.white.withValues(alpha: .6) : Colors.transparent),
            boxShadow: focused ? lockedGlow(u) : const [],
          ),
          child: Row(children: [
            Icon(page.icon, size: 22 * u, color: lit || soft ? _ember : sunsetInk.withValues(alpha: .72)),
            SizedBox(width: 12 * u),
            Flexible(child: Text(page.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: _jakarta(17, lit || soft ? FontWeight.w800 : FontWeight.w700, u, color: sunsetInk.withValues(alpha: lit || soft ? 1 : .72)))),
          ]),
        );
      },
    );
  }
}

/// A menu row that opens something else (the stand-in list of sections).
class _MenuLink extends StatelessWidget {
  const _MenuLink({super.key, required this.label, required this.icon, required this.onTap});
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return Pressable(
      reveal: true,
      focusGlow: false,
      focusColor: Colors.transparent,
      focusRadius: 14 * u,
      tooltip: label,
      onTap: onTap,
      builder: (context, focused, _) => AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: EdgeInsets.symmetric(horizontal: 16 * u, vertical: 11 * u),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14 * u),
          color: focused ? Colors.white : Colors.transparent,
          boxShadow: focused ? lockedGlow(u) : const [],
        ),
        child: Row(children: [
          Icon(icon, size: 22 * u, color: focused ? _ember : sunsetInk.withValues(alpha: .72)),
          SizedBox(width: 12 * u),
          Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: _jakarta(17, focused ? FontWeight.w800 : FontWeight.w700, u, color: sunsetInk.withValues(alpha: focused ? 1 : .72)))),
        ]),
      ),
    );
  }
}

/// "‹ Playback" over Network and Player engine.
class _BackLink extends StatelessWidget {
  const _BackLink({required this.focusNode, required this.label, required this.onTap});
  final FocusNode focusNode;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return Align(
      alignment: Alignment.centerLeft,
      child: Pressable(
        focusNode: focusNode,
        reveal: true,
        focusGlow: false,
        focusColor: Colors.transparent,
        focusRadius: 10 * u,
        tooltip: 'Back to $label',
        onTap: onTap,
        builder: (context, focused, _) => AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: 30 * u,
          padding: EdgeInsets.symmetric(horizontal: focused ? 10 * u : 2 * u),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(10 * u), color: focused ? Colors.white : Colors.transparent, boxShadow: focused ? lockedGlow(u) : const []),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.chevron_left_rounded, size: 20 * u, color: sunsetInk.withValues(alpha: focused ? 1 : .65)),
            SizedBox(width: 4 * u),
            Text(label, style: _jakarta(15, FontWeight.w700, u, color: sunsetInk.withValues(alpha: focused ? 1 : .65))),
          ]),
        ),
      ),
    );
  }
}

// ───────────────────────── Switch profile ─────────────────────────

/// The profiles' faces stacked (the one in use on top, first), and "Switch profile": opens the
/// picker.
class _SwitchPill extends StatelessWidget {
  const _SwitchPill();

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return ListenableBuilder(
      listenable: Listenable.merge([Profiles.active, Profiles.list]),
      builder: (context, _) {
        final me = Profiles.current ?? Profiles.you;
        final all = [me, for (final p in Profiles.list.value) if (p.id != me.id) p, if (!Profiles.isGuest) Profiles.guest];
        const size = 60.0, step = 29.0;
        return Pressable(
          reveal: true,
          focusGlow: false,
          focusColor: Colors.transparent,
          focusRadius: 40 * u,
          tooltip: 'Switch profile',
          onTap: () => openProfiles(context),
          builder: (context, focused, _) => AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: EdgeInsets.fromLTRB(10 * u, 10 * u, 22 * u, 10 * u),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(60 * u),
              color: Colors.white.withValues(alpha: focused ? 1 : .5),
              boxShadow: focused ? lockedGlow(u) : const [],
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              SizedBox(
                width: (size + step * (all.length - 1)) * u,
                height: size * u,
                child: Stack(children: [
                  // (the one in use is drawn last: on top)
                  for (final (i, p) in all.indexed.toList().reversed)
                    Positioned(
                      left: step * i * u,
                      child: Container(
                        width: size * u,
                        height: size * u,
                        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color.fromRGBO(255, 246, 236, .95), width: 3 * u)),
                        child: p.id == Profiles.guestId
                            ? Container(
                                decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFFF3D2B8)),
                                child: Icon(Icons.person_rounded, size: 30 * u, color: sunsetInk.withValues(alpha: .7)),
                              )
                            : DoodleFace(face: p.doodleFace, color: p.doodleColor, size: (size - 6) * u),
                      ),
                    ),
                ]),
              ),
              SizedBox(width: 16 * u),
              Icon(Icons.swap_horiz_rounded, size: 20 * u, color: sunsetInk),
              SizedBox(width: 8 * u),
              Text('Switch profile', style: _jakarta(16, FontWeight.w800, u)),
            ]),
          ),
        );
      },
    );
  }
}

// ───────────────────────── Copy my settings ─────────────────────────

/// Copy my settings: pick another profile, say yes, done. Copies Playback and Subtitles only.
class _CopyDialog extends StatefulWidget {
  const _CopyDialog();

  @override
  State<_CopyDialog> createState() => _CopyDialogState();
}

class _CopyDialogState extends State<_CopyDialog> {
  Profile? _to;
  bool _done = false, _busy = false;

  /// Each step's main button: focus goes there as the step shows (on purpose, so it doesn't
  /// fall to the gone control's neighbour).
  final _main = FocusNode(debugLabel: 'copy:main');

  @override
  void dispose() {
    _main.dispose();
    super.dispose();
  }

  void _step(VoidCallback change) {
    setState(change);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _main.context != null) Dpad.giveFocus(_main);
    });
  }

  Future<void> _go() async {
    final to = _to;
    if (to == null || _busy) return;
    setState(() => _busy = true);
    await Profiles.copyInto(to.id, {for (final s in _mySettings) s.key: s.value});
    if (mounted) _step(() => _done = true);
  }

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    final others = [for (final p in Profiles.list.value) if (p.id != Profiles.active.value && p.id != Profiles.guestId) p];
    final to = _to;
    final Widget body;
    if (_done && to != null) {
      body = Column(mainAxisSize: MainAxisSize.min, children: [
        DoodleFace(face: to.doodleFace, color: to.doodleColor, size: 72 * u, play: !Lean.on),
        SizedBox(height: 16 * u),
        Text('Copied to ${to.name}', style: _jakarta(24, FontWeight.w800, u)),
        SizedBox(height: 22 * u),
        _Button(label: 'Done', strong: true, focusNode: _main, onTap: () => Navigator.of(context).pop()),
      ]);
    } else if (to != null) {
      body = Column(mainAxisSize: MainAxisSize.min, children: [
        DoodleFace(face: to.doodleFace, color: to.doodleColor, size: 72 * u),
        SizedBox(height: 16 * u),
        Text('Replace ${to.name}’s settings with yours?', textAlign: TextAlign.center, style: _jakarta(24, FontWeight.w800, u)),
        SizedBox(height: 6 * u),
        Text('Their Playback and Subtitles settings become a copy of yours.', textAlign: TextAlign.center, style: _jakarta(14, FontWeight.w600, u, color: sunsetInk.withValues(alpha: .65))),
        SizedBox(height: 22 * u),
        DpadRail(
          child: Row(mainAxisSize: MainAxisSize.min, spacing: 10 * u, children: [
            _Button(label: 'Back', onTap: () => _step(() => _to = null)),
            _Button(label: 'Copy to ${to.name}', strong: true, focusNode: _main, onTap: _go),
          ]),
        ),
      ]);
    } else {
      body = Column(mainAxisSize: MainAxisSize.min, children: [
        Text('Copy your settings to…', style: _jakarta(24, FontWeight.w800, u)),
        SizedBox(height: 20 * u),
        if (others.isEmpty)
          Text('There’s no other profile yet.', style: _jakarta(15, FontWeight.w600, u, color: sunsetInk.withValues(alpha: .65)))
        else
          DpadRail(
            child: Row(mainAxisSize: MainAxisSize.min, spacing: 18 * u, children: [
              for (final (i, p) in others.indexed) _FaceChoice(profile: p, focusNode: i == 0 ? _main : null, onTap: () => _step(() => _to = p)),
            ]),
          ),
      ]);
    }
    return CallbackShortcuts(
      bindings: backBindings(() {
        if (to != null && !_done) {
          _step(() => _to = null);
        } else {
          Navigator.of(context).pop();
        }
      }),
      child: Center(
        child: Container(
          constraints: BoxConstraints(minWidth: 460 * u, maxWidth: 640 * u),
          padding: EdgeInsets.all(32 * u),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF4EA),
            borderRadius: BorderRadius.circular(24 * u),
            boxShadow: [BoxShadow(color: sunsetInk.withValues(alpha: .25), blurRadius: 40 * u, offset: Offset(0, 16 * u))],
          ),
          child: Material(type: MaterialType.transparency, child: KeyedSubtree(key: ValueKey('${to?.id}$_done'), child: body)),
        ),
      ),
    );
  }
}

class _FaceChoice extends StatelessWidget {
  const _FaceChoice({required this.profile, required this.onTap, this.focusNode});
  final Profile profile;
  final FocusNode? focusNode;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return Pressable(
      autofocusFallback: focusNode != null,
      focusNode: focusNode,
      reveal: true,
      focusGlow: false,
      focusColor: Colors.transparent,
      focusRadius: 20 * u,
      tooltip: profile.name,
      onTap: onTap,
      builder: (context, focused, _) => AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: EdgeInsets.all(10 * u),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(20 * u), color: focused ? Colors.white : Colors.transparent, boxShadow: focused ? lockedGlow(u) : const []),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          DoodleFace(face: profile.doodleFace, color: profile.doodleColor, size: 72 * u, play: focused && !Lean.on, strength: focused ? 1 : lockedDim),
          SizedBox(height: 8 * u),
          Text(profile.name, style: _jakarta(15, FontWeight.w800, u)),
        ]),
      ),
    );
  }
}
