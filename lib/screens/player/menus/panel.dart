/// The player's side panel: its tabs, sizing ([PanelFit]), slide-in and scrolling.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/lean.dart';
import '../../../core/platform/platform_detector.dart' show PlatformDetector;
import '../../../dpad/dpad_reveal.dart';
import '../../../dpad/dpad_traversal.dart';
import '../../../dpad/input_mode_tracker.dart';
import '../../../widgets/common.dart';
import '../tv_menus.dart';
import 'menu_rows.dart';

/// The player's settings panel: a pane of frosted glass above the dock, over the video, with its
/// tabs and what's in them. It's plain Flutter, with no player in it.

abstract final class MenuInk {
  static const title = Color(0xFFF8F8FB);
  static const body = Color(0xE0FFFFFF);
  static const dim = Color(0xA3FFFFFF);
  static const faint = Color(0x66FFFFFF);
  static const hair = Color(0x14FFFFFF);
  static const hover = Color(0x12FFFFFF);

  /// Quick to arrive, slow to settle.
  static const ease = Cubic(.22, 1, .36, 1);
}

enum MenuTab {
  sources('Sources'),
  quality('Quality'),
  audio('Audio'),
  subtitles('Subtitles'),
  speed('Speed'),
  more('More'),

  /// Stream info and the report card (player_info.dart). On a TV a screen of its own, like the
  /// others; in the card it has no tab: More opens it, and More stays lit while it shows.
  info('Stream info');

  const MenuTab(this.label);
  final String label;
}

/// A phone on its side, or a short window: every pixel of height counts.
bool shortMenus(BuildContext context) => MediaQuery.sizeOf(context).height < 520;

/// On a TV a menu is the whole screen, over the picture: see tv_menus.dart. Each has a button
/// of its own on the controls (Subtitles, Audio, Sources; Settings holds quality, speed and the
/// rest side by side), so there are no tabs to go along and no list of menus to go through. The
/// desktop and phone apps keep the card above the dock.
bool get tvMenus => PlatformDetector.isTV();

/// Rows sit closer on a phone, or in a small window.
bool tightMenus(BuildContext context) {
  final s = MediaQuery.sizeOf(context);
  return s.width < 640 || s.height < 520;
}

/// Where the panel goes in a box of a given size.
@immutable
class PanelFit {
  const PanelFit({required this.right, required this.bottom, required this.maxBody, required this.narrow, this.left, this.width, this.tv = false});

  /// A TV's menu: the whole screen, in columns ([tvMenus]).
  final bool tv;
  final double? left;
  final double right;
  final double? width;
  final double bottom;
  final double maxBody;
  final bool narrow; // no room for two columns

  static const _tabs = 60.0; // the tabs and the space round them
  static const _shortTabs = 48.0;

  factory PanelFit.of(Size box, {required double side, required double top, required double dockH, required EdgeInsets safe}) {
    final w = box.width, h = box.height;
    // a phone on its side, a small window: at the right, using the whole height
    if (h < 520) {
      final bottom = 8 + safe.bottom;
      final room = w - safe.horizontal - 20;
      return PanelFit(
        right: 10 + safe.right,
        width: math.min(room, (w * .52).clamp(340.0, 480.0)),
        bottom: bottom,
        maxBody: math.max(110, h - top - bottom - 8 - _shortTabs),
        narrow: true,
      );
    }
    // a phone held upright: edge to edge
    if (w < 640) {
      return PanelFit(
        left: 10 + safe.left,
        right: 10 + safe.right,
        bottom: dockH + 6,
        maxBody: (h - dockH - top - 96 - _tabs).clamp(180.0, 480.0),
        narrow: true,
      );
    }
    final width = math.min(w - side * 2, w >= 1400 ? 640.0 : 580.0);
    return PanelFit(
      right: side,
      width: width,
      bottom: dockH + 6,
      maxBody: (h - dockH - top - 84 - _tabs).clamp(170.0, 460.0),
      narrow: width < 520,
    );
  }
}

class PlayerPanel extends StatefulWidget {
  const PlayerPanel({
    super.key,
    required this.open,
    required this.tab,
    required this.onTab,
    required this.side,
    required this.top,
    required this.dockH,
    required this.body,
    this.bodyOf,
    this.value,
  });
  final bool open;
  final MenuTab tab;
  final ValueChanged<MenuTab> onTab;
  final double side;
  final double top;
  final double dockH;
  final Widget Function(PanelFit fit) body;

  // ── on a TV only ([tvMenus]) ──

  /// Any menu's contents, not only [tab]'s: Settings shows three of them side by side.
  final Widget Function(MenuTab tab, PanelFit fit)? bodyOf;

  /// What each menu has in use, beside its name ("English", "2160p").
  final String Function(MenuTab tab)? value;

  @override
  State<PlayerPanel> createState() => _PlayerPanelState();
}

class _PlayerPanelState extends State<PlayerPanel> with SingleTickerProviderStateMixin {
  late final _t = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
    reverseDuration: const Duration(milliseconds: 170),
    value: widget.open ? 1 : 0,
  );
  late final _v = CurvedAnimation(parent: _t, curve: MenuInk.ease, reverseCurve: Curves.easeInCubic);

  @override
  void didUpdateWidget(PlayerPanel old) {
    super.didUpdateWidget(old);
    if (old.open != widget.open) widget.open ? _t.forward() : _t.reverse();
    // On a TV, another menu while one is open: once it is built, focus goes to where it starts
    // (the choice in use). In the card the same for Stream info, which More's row opens in place
    // of More itself and whose first row goes back: the row that was pressed is gone either way.
    // Back in More the ring goes to More's tab, where it is when More is opened (the list being
    // left is still sliding out, and its first row must not be taken for the menu's start).
    if (widget.open && old.open && old.tab != widget.tab && (tvMenus || widget.tab == MenuTab.info || old.tab == MenuTab.info)) {
      _focusStartSoon(onTab: !tvMenus && old.tab == MenuTab.info);
    }
  }

  void _focusStartSoon({bool onTab = false}) {
    final scope = FocusScope.of(context, createDependency: false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || InputModeTracker.currentMode != InputMode.keyboard) return;
      final start = Dpad.firstStop(scope, where: onTab ? (n) => DpadReveal.startsPageElse[n] ?? false : null);
      if (start != null) Dpad.giveFocus(start);
    });
  }

  @override
  void dispose() {
    _v.dispose();
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => tvMenus ? _tv() : LayoutBuilder(
    builder: (context, box) {
      final fit = PanelFit.of(box.biggest, side: widget.side, top: widget.top, dockH: widget.dockH, safe: MediaQuery.paddingOf(context));
      final tight = tightMenus(context);
      final short = shortMenus(context);
      // nothing is built, and nothing is blurred, while it's shut
      final content = !widget.open && _t.isDismissed
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(short ? 8 : 10, short ? 8 : 10, short ? 8 : 10, short ? 0 : 2),
                  child: MenuSegments<MenuTab>(
                    value: widget.tab == MenuTab.info ? MenuTab.more : widget.tab,
                    height: short ? 34 : (tight ? 36 : 40),
                    fontSize: tight ? 12 : 13,
                    options: [
                      for (final t in MenuTab.values)
                        if (t != MenuTab.info) (t, t.label),
                    ],
                    onChanged: widget.onTab,
                    start: true,
                  ),
                ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 340),
                  curve: MenuInk.ease,
                  alignment: Alignment.topCenter,
                  child: MenuSlide(
                    index: widget.tab.index,
                    child: ConstrainedBox(constraints: BoxConstraints(maxHeight: fit.maxBody), child: widget.body(fit)),
                  ),
                ),
              ],
            );
      return AnimatedBuilder(
        animation: _v,
        child: content,
        builder: (context, child) {
          if (child == null || _t.isDismissed) return const SizedBox.shrink();
          final v = _v.value.clamp(0.0, 1.0);
          final r = BorderRadius.circular(22);
          // The player draws the video on a native surface behind Flutter, where a
          // BackdropFilter can't see it, so the pane always takes the solid look (the blur
          // used to sit here, behind !lightEffects).
          final Widget pane = DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: r,
              // lit from above, like glass under a lamp
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  const Color(0xFF1B1D2A).withValues(alpha: .98 * v),
                  const Color(0xFF0B0C13).withValues(alpha: .98 * v),
                ],
              ),
              border: Border.all(color: Colors.white.withValues(alpha: .12 * v)),
            ),
            child: Opacity(opacity: const Interval(.1, 1).transform(v), child: child),
          );
          return Stack(
            children: [
              Positioned(
                left: fit.left,
                right: fit.right,
                width: fit.width,
                bottom: fit.bottom,
                child: IgnorePointer(
                  ignoring: !widget.open,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {}, // keep taps inside the panel from closing it
                    child: Transform.translate(
                      offset: Offset(0, 16 * (1 - v)),
                      child: Transform.scale(
                        scale: .965 + .035 * v,
                        alignment: Alignment.bottomRight,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: r,
                            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .5 * v), blurRadius: 46, offset: const Offset(0, 18))],
                          ),
                          child: ClipRRect(borderRadius: r, child: pane),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      );
    },
  );

  // ── On a TV: the whole screen ──

  String _valueOf(MenuTab t) => widget.value?.call(t).trim() ?? '';

  /// The menus Settings shows side by side.
  static const _settings = [MenuTab.quality, MenuTab.speed, MenuTab.more];

  Widget _pane(MenuTab t, PanelFit fit) => widget.bodyOf?.call(t, fit) ?? (t == widget.tab ? widget.body(fit) : const SizedBox.shrink());

  Widget _tv() => AnimatedBuilder(
    animation: _v,
    builder: (context, _) {
      if (!widget.open && _t.isDismissed) return const SizedBox.shrink();
      const fit = PanelFit(right: 0, bottom: 0, maxBody: double.infinity, narrow: false, tv: true);
      final tab = widget.tab;
      final settings = _settings.contains(tab);
      // (the same widgets from the first frame of the fade to the last: a row that was rebuilt
      // as it finished would be a new row, and the ring on it would be gone)
      return IgnorePointer(
        ignoring: !widget.open,
        child: Opacity(
          // (a fade is an off-screen buffer the size of the screen while it lasts: a TV on the
          // lighter interface gets the menu at once, see core/lean.dart)
          opacity: Lean.on ? 1 : _v.value.clamp(0.0, 1.0),
          // (the shade is painted over the picture, which is never moved or shrunk for a menu)
          child: TvMenuScreen(
            child: MediaQuery(
              // a size up from the card: read from the sofa
              data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.1)),
              child: settings
                  ? TvMenuFrame(
                      title: 'Settings',
                      // (it opens with the ring in the menu that was asked for)
                      child: TvRails([for (final t in _settings) TvMenuScope(start: t == tab, child: _pane(t, fit))]),
                    )
                  : TvMenuFrame(title: tab.label, detail: _valueOf(tab), child: TvMenuScope(child: _pane(tab, fit))),
            ),
          ),
        ),
      );
    },
  );
}

/// Changes what it shows by sliding the way you moved, and only the new one sets the height.
class MenuSlide extends StatefulWidget {
  const MenuSlide({super.key, required this.index, required this.child});
  final int index;
  final Widget child;

  @override
  State<MenuSlide> createState() => _MenuSlideState();
}

class _MenuSlideState extends State<MenuSlide> {
  double _way = 1;

  @override
  void didUpdateWidget(MenuSlide old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) _way = widget.index > old.index ? 1 : -1;
  }

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: const Duration(milliseconds: 280),
    switchInCurve: MenuInk.ease,
    switchOutCurve: Curves.easeOut,
    layoutBuilder: (current, previous) => Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.hardEdge,
      children: [
        for (final p in previous) Positioned(top: 0, left: 0, right: 0, child: p),
        ?current,
      ],
    ),
    transitionBuilder: (child, a) {
      final arriving = child.key == ValueKey(widget.index);
      return FadeTransition(
        opacity: a,
        child: SlideTransition(position: Tween(begin: Offset(.06 * _way * (arriving ? 1 : -1), 0), end: Offset.zero).animate(a), child: child),
      );
    },
    child: KeyedSubtree(key: ValueKey(widget.index), child: widget.child),
  );
}

/// Each row arrives just after the one above it.
class Rise extends StatelessWidget {
  const Rise({super.key, required this.index, required this.child});
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final delay = math.min(index, 8) * 22.0;
    final total = 320 + delay;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total.round()),
      curve: Interval(delay / total, 1, curve: MenuInk.ease),
      builder: (context, v, child) => Opacity(
        opacity: v.clamp(0.0, 1.0),
        child: Transform.translate(offset: Offset(0, (1 - v) * 10), child: child),
      ),
      child: child,
    );
  }
}

/// A list that fades out at its ends rather than being cut off.
class MenuScroll extends StatelessWidget {
  const MenuScroll({super.key, required this.children, this.padding = const EdgeInsets.fromLTRB(8, 6, 8, 12)});
  final List<Widget> children;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => EdgeFade(
    shader: (r) => LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: const [Color(0x00FFFFFF), Colors.white, Colors.white, Color(0x00FFFFFF)],
      stops: [0, math.min(.2, 8 / r.height), math.max(.8, 1 - 20 / r.height), 1],
    ).createShader(r),
    child: SingleChildScrollView(
      padding: padding,
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    ),
  );
}
