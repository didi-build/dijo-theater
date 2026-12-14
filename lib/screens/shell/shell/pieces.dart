part of '../shell.dart';

// The shell's smaller pieces: the voice call's faces, the ambient glow, a section's navigator, the
// settings watcher, and the placeholder page.

/// Everyone in your room's voice call, as small faces at the top right of every page; a green
/// ring while they talk. Tapping opens the room.
class _VoiceDots extends StatelessWidget {
  const _VoiceDots({required this.onTap});
  final VoidCallback onTap;

  static const _green = Color(0xFF3DDC97);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([Voice.state, Voice.inCall, Voice.speaking, Rooms.mine]),
    builder: (context, _) {
      final members = Rooms.mine.value?.members ?? const <RoomMember>[];
      final call = Voice.inCall.value, talking = Voice.speaking.value;
      final people = [for (final m in members) if (call.containsKey(m.id)) m];
      if (Voice.state.value != VoiceState.on || people.isEmpty) return const SizedBox.shrink();
      final shown = people.take(6).toList();
      return Pressable(
        tooltip: 'Open the room',
        onTap: onTap,
        builder: (context, hovered, _) => Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(color: Colors.black.withValues(alpha: hovered ? .7 : .5), borderRadius: BorderRadius.circular(20)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final m in shown)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 1.5),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: talking.contains(m.id) ? _green : Colors.transparent, width: 2)),
                    child: PartyAvatar(url: m.avatarUrl, name: m.name, size: 24),
                  ),
                ),
              if (people.length > shown.length)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text('+${people.length - shown.length}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                ),
            ],
          ),
        ),
      );
    },
  );
}

/// The Appearance theme's light, laid softly over the top of every page.
class _AmbientGlow extends StatelessWidget {
  const _AmbientGlow();

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: ListenableBuilder(
          listenable: Listenable.merge([AppSettings.themeId, AppSettings.themeStyle]),
          builder: (context, _) {
            final t = AppSettings.theme;
            return AnimatedSwitcher(
              duration: const Duration(milliseconds: 500),
              // (not on the weakest TV boxes, core/lean.dart: it is the whole screen blended
              // through a round gradient for every frame of every page. On other TVs from a
              // picture of itself: core/baked_gradient.dart)
              // (VyseTV's own style only: the Solid one is the theme's colours, no light)
              child: !t.glow || Lean.weak || AppSettings.solidStyle
                  ? const SizedBox.expand()
                  : GradientBox(
                      key: ValueKey(t.id),
                      gradient: RadialGradient(
                        center: const Alignment(.7, -1.15),
                        radius: 1.25,
                        colors: [t.color.withValues(alpha: .16), t.color.withValues(alpha: .05), t.color.withValues(alpha: 0)],
                        stops: const [0, .45, 1],
                      ),
                      child: const SizedBox.expand(),
                    ),
            );
          },
        ),
      );
}

class _TabNavigator extends StatefulWidget {
  const _TabNavigator({super.key, required this.id, required this.current, required this.navigatorKey, required this.root, required this.onSettings});

  /// This tab's section, and the section on screen. While they differ this tab is the one
  /// fading out, and nothing in it can hold or take focus.
  final String id;
  final ValueListenable<String> current;
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget root;

  /// A Settings page opened (true) or closed (false) in this tab.
  final ValueChanged<bool> onSettings;

  @override
  State<_TabNavigator> createState() => _TabNavigatorState();
}

class _TabNavigatorState extends State<_TabNavigator> {
  // Nested navigators need their own HeroController for poster flights.
  final _heroes = HeroController(createRectTween: (b, e) => MaterialRectArcTween(begin: b, end: e));
  late final _settings = _SettingsWatch((opened) => widget.onSettings(opened));

  @override
  void dispose() {
    _heroes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
        valueListenable: widget.current,
        builder: (context, now, child) => ExcludeFocus(excluding: now != widget.id, child: child!),
        child: Navigator(
          key: widget.navigatorKey,
          observers: [_heroes, _settings],
          onGenerateInitialRoutes: (_, _) => [ShellRoute(child: widget.root)],
        ),
      );
}

/// Tells the shell when Settings (any route named [ProfilePage.route]) enters or leaves a tab:
/// hiding the section you're in waits for it to close.
class _SettingsWatch extends NavigatorObserver {
  _SettingsWatch(this.onChange);
  final ValueChanged<bool> onChange;

  void _report(Route<dynamic>? route, bool opened) {
    if (route?.settings.name == ProfilePage.route) onChange(opened);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _report(route, true);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _report(route, false);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => _report(route, false);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _report(oldRoute, false);
    _report(newRoute, true);
  }
}

// ───────────────────────── Placeholder for the pages we haven't built ─────────────────────────

class _PlaceholderPage extends StatelessWidget {
  const _PlaceholderPage({required this.item});
  final NavItem item;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(left: Layout.isPhone(context) ? 0 : Layout.railCollapsed),
        child: Center(
          child: FadeSlideIn(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              _NavIcon(item: item, active: true, color: VyseColors.textDim, size: 40),
              const SizedBox(height: 18),
              Text(item.label, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -.6)),
              const SizedBox(height: 6),
              Text('Coming soon.', style: TextStyle(color: VyseColors.textDim)),
            ]),
          ),
        ),
      );
}
