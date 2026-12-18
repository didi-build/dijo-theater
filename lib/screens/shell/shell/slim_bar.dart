part of '../shell.dart';

// TV, Sunset glass: the slim side bar (the locked Movies screen board, Didi 2026-12-16), in
// place of the icon rail. A small pane of glass floating at the left, centred: Hub, Search and
// your face. Until the Hub is built, Hub opens Home; the face opens Account (AccountTv), whose
// "Everything else" opens [_SlimMorePage], a list of every other section, so nothing in the app
// is out of reach.

/// The slim bar is the frame: a TV, Sunset glass, and the setting on (Settings > Appearance).
bool get slimBarLook => tvLook && VyseColors.sunset && AppSettings.slimBar.value;

/// Its entries' ids: the sections they open, and 'profile' for the face.
const _slimIds = ['home', 'search', 'profile'];

/// How many pages the face opened are up (in any tab): the face is lit while one is.
final _slimMoreOpen = ValueNotifier<int>(0);

/// Which entry is lit for section [current]: Hub for Home, Search for Search, the face for
/// everything it leads to, and while its list or Profile & settings is open.
String _slimLit(String current) =>
    _slimMoreOpen.value > 0 || DiscordStatus.inSettings.value || !_slimIds.contains(current) ? 'profile' : current;

/// The pane's colour (the board's rgba(255,245,235,.55)).
const _slimGlass = Color(0x8CFFF5EB);

class SlimBar extends StatelessWidget {
  const SlimBar({super.key, required this.selected, required this.onSelect, required this.onMore, this.focusNodeFor});

  /// The section on screen.
  final String selected;
  final ValueChanged<String> onSelect;

  /// The face: everything else.
  final VoidCallback onMore;
  final FocusNode Function(String id)? focusNodeFor;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([_slimMoreOpen, DiscordStatus.inSettings]),
        builder: (context, _) => _bar(_slimLit(selected)),
      );

  Widget _bar(String lit) {
    return Center(
      child: Container(
        width: 52,
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(color: _slimGlass, borderRadius: BorderRadius.circular(26)),
        child: Column(mainAxisSize: MainAxisSize.min, spacing: 12, children: [
          _SlimEntry(
            key: const ValueKey('slim:home'),
            label: 'Hub',
            lit: lit == 'home',
            focusNode: focusNodeFor?.call('home'),
            onTap: () => onSelect('home'),
            icon: (c) => Icon(Icons.grid_view_rounded, size: 22, color: c),
          ),
          _SlimEntry(
            key: const ValueKey('slim:search'),
            label: 'Search',
            lit: lit == 'search',
            focusNode: focusNodeFor?.call('search'),
            onTap: () => onSelect('search'),
            icon: (c) => Icon(Icons.search_rounded, size: 22, color: c),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: _SlimEntry(
              key: const ValueKey('slim:profile'),
              label: AppSettings.displayName.value,
              lit: lit == 'profile',
              focusNode: focusNodeFor?.call('profile'),
              onTap: onMore,
              icon: (_) => const ActiveProfileFace(size: 32),
            ),
          ),
        ]),
      ),
    );
  }
}

/// One of the bar's entries: a 40 circle round its icon, white while it's the one on screen,
/// white with the soft warm glow (and a tag with its name beside the bar) while focused.
class _SlimEntry extends StatelessWidget {
  const _SlimEntry({super.key, required this.label, required this.lit, required this.onTap, required this.icon, this.focusNode});
  final String label;
  final bool lit;
  final VoidCallback onTap;
  final Widget Function(Color color) icon;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        focusNode: focusNode,
        tooltip: label,
        focusGlow: false,
        focusColor: Colors.transparent,
        builder: (context, focused, pressed) => Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
          AnimatedScale(
            scale: pressed ? .92 : (focused ? 1.08 : 1),
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: focused ? Colors.white : (lit ? Colors.white.withValues(alpha: .7) : Colors.transparent),
                boxShadow: focused ? emberGlow : const [],
              ),
              child: icon(sunsetInk),
            ),
          ),
          // the name, beside the bar, while focused (the bar itself has room for icons only)
          if (focused)
            Positioned(
              left: 40 + 18,
              child: IgnorePointer(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: .92), borderRadius: BorderRadius.circular(99)),
                  child: Text(label, maxLines: 1, softWrap: false, style: const TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w800, fontSize: 14, height: 1.2, color: sunsetInk)),
                ),
              ),
            ),
        ]),
      );
}

/// Lights the bar's face while [child] (a page the face opened) is up.
class _FaceLit extends StatefulWidget {
  const _FaceLit({required this.child});
  final Widget child;

  @override
  State<_FaceLit> createState() => _FaceLitState();
}

class _FaceLitState extends State<_FaceLit> {
  @override
  void initState() {
    super.initState();
    // (after this frame, as its end is: the bar is built in the same frame as this page)
    WidgetsBinding.instance.addPostFrameCallback((_) => _slimMoreOpen.value++);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _slimMoreOpen.value--);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// What the face opens off a TV, and Account's "Everything else" until the Hub exists: Profile & settings, then every
/// other section of the navbar, as tiles on the glass.
class _SlimMorePage extends StatefulWidget {
  const _SlimMorePage({required this.onSection, required this.onProfile});
  final ValueChanged<String> onSection;
  final VoidCallback onProfile;

  static const route = 'slim-more';

  @override
  State<_SlimMorePage> createState() => _SlimMorePageState();
}

class _SlimMorePageState extends State<_SlimMorePage> {
  ValueChanged<String> get onSection => widget.onSection;
  VoidCallback get onProfile => widget.onProfile;

  @override
  Widget build(BuildContext context) {
    final sections = [for (final s in NavLayout.visible) if (!_slimIds.contains(s.id)) s];
    return PageGround(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(Layout.inset(context), 56, 56, 56),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ValueListenableBuilder<String>(
            valueListenable: AppSettings.displayName,
            builder: (context, name, _) => Row(children: [
              const ActiveProfileFace(size: 56),
              const SizedBox(width: 18),
              Text(name, style: const TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w800, fontSize: 32, height: 1.2, letterSpacing: -.6, color: sunsetInk)),
            ]),
          ),
          const SizedBox(height: 32),
          Wrap(spacing: 16, runSpacing: 16, children: [
            _SlimTile(key: const ValueKey('slim-more:profile'), icon: Icons.settings_rounded, label: 'Profile & settings', onTap: onProfile, autofocus: true),
            for (final s in sections) _SlimTile(key: ValueKey('slim-more:${s.id}'), icon: s.activeIcon, glyph: s.glyph, label: s.label, onTap: () => onSection(s.id)),
          ]),
        ]),
      ),
    );
  }
}

class _SlimTile extends StatelessWidget {
  const _SlimTile({super.key, required this.icon, required this.label, required this.onTap, this.glyph, this.autofocus = false});
  final IconData icon;
  final String? glyph;
  final String label;
  final VoidCallback onTap;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        autofocus: autofocus,
        focusGlow: false,
        focusColor: Colors.transparent,
        builder: (context, focused, pressed) => AnimatedScale(
          scale: pressed ? .97 : 1,
          duration: const Duration(milliseconds: 120),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: 260,
            height: 64,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              color: Colors.white.withValues(alpha: focused ? 1 : .5),
              boxShadow: focused ? emberGlow : const [],
            ),
            child: Row(children: [
              if (glyph != null)
                SizedBox(width: 24, child: Text(glyph!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: sunsetInk)))
              else
                Icon(icon, size: 24, color: sunsetInk),
              const SizedBox(width: 14),
              Expanded(
                child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontFamily: brandTitleFont, fontWeight: FontWeight.w800, fontSize: 17, height: 1.2, color: sunsetInk)),
              ),
            ]),
          ),
        ),
      );
}
