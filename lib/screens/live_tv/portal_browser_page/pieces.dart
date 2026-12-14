part of '../portal_browser_page.dart';

// The portal browser's small pieces: cards, titles, tabs, tools, chips, the search box, category tiles, logos, notes and skeletons.

/// A pane of the browser: a quiet card.
class _Card extends StatelessWidget {
  const _Card({required this.child, this.clip = true});
  final Widget child;
  final bool clip;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: VyseColors.surface.withValues(alpha: .72),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: VyseColors.stroke),
        ),
        child: clip ? ClipRRect(borderRadius: BorderRadius.circular(17), child: child) : child,
      );
}

class _PaneScrollbar extends StatelessWidget {
  const _PaneScrollbar({required this.controller, required this.child});
  final ScrollController controller;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final accent = accentOf(context);
    return ScrollbarTheme(
      data: ScrollbarThemeData(
        thickness: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.hovered) || s.contains(WidgetState.dragged) ? 7 : 4),
        thumbColor: WidgetStateProperty.resolveWith((s) {
          if (s.contains(WidgetState.dragged)) return accent;
          return VyseColors.ink.withValues(alpha: s.contains(WidgetState.hovered) ? .5 : .2);
        }),
        radius: const Radius.circular(8),
        crossAxisMargin: 2,
        mainAxisMargin: 6,
        minThumbLength: 40,
      ),
      child: Scrollbar(controller: controller, thumbVisibility: !_touchDevice, child: child),
    );
  }
}

class _PaneTitle extends StatelessWidget {
  const _PaneTitle({required this.title, required this.meta, this.inline = false});
  final String title;
  final String meta;

  /// One line, for short screens.
  final bool inline;

  @override
  Widget build(BuildContext context) {
    final big = TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: VyseColors.text, height: 1.2);
    final small = TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: VyseColors.textDim, fontFeatures: [FontFeature.tabularFigures()]);
    if (inline) {
      return Text.rich(
        TextSpan(children: [
          TextSpan(text: title, style: big),
          if (meta.isNotEmpty) TextSpan(text: '   $meta', style: small),
        ]),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: big),
        if (meta.isNotEmpty) ...[const SizedBox(height: 2), Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: small)],
      ],
    );
  }
}

/// Live / Movies / Series, wearing the theme's colour.
class _SectionTabs extends StatelessWidget {
  const _SectionTabs({required this.value, required this.onChanged, required this.touch, this.expand = false});
  final IptvSection value;
  final ValueChanged<IptvSection> onChanged;
  final bool touch;
  final bool expand;

  static const _items = [(IptvSection.live, 'Live'), (IptvSection.vod, 'Movies'), (IptvSection.series, 'Series')];

  @override
  Widget build(BuildContext context) {
    final accent = accentOf(context), on = onAccentOf(context);
    Widget tab((IptvSection, String) it) {
      final selected = it.$1 == value;
      final child = Pressable(
        onTap: () => onChanged(it.$1),
        builder: (context, hovered, _) => AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: touch ? 40 : 34,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            color: selected ? accent : VyseColors.ink.withValues(alpha: hovered ? .08 : 0),
          ),
          child: Text(
            it.$2,
            maxLines: 1,
            style: TextStyle(
              fontSize: 13,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              color: selected ? on : (hovered ? VyseColors.text : VyseColors.textDim),
            ),
          ),
        ),
      );
      return expand ? Expanded(child: child) : child;
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        color: VyseColors.ink.withValues(alpha: .05),
        border: Border.all(color: VyseColors.stroke),
      ),
      child: Row(mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min, children: [for (final it in _items) tab(it)]),
    );
  }
}

/// Square icon button for pane headers: a hover wash with a mouse, a full target for a finger.
class _IconTool extends StatelessWidget {
  const _IconTool({required this.icon, required this.onTap, this.tooltip, this.active = false, this.touch = false});
  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;
  final bool active;
  final bool touch;

  @override
  Widget build(BuildContext context) {
    final accent = accentOf(context);
    final d = touch ? 44.0 : 34.0;
    return Pressable(
      tooltip: tooltip,
      onTap: onTap,
      builder: (context, hovered, _) => Container(
        width: d,
        height: d,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          color: active ? accent.withValues(alpha: hovered ? .24 : .16) : VyseColors.ink.withValues(alpha: hovered ? .1 : 0),
        ),
        child: Icon(icon, size: 19, color: active ? accent : (hovered ? VyseColors.text : VyseColors.textDim)),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = accentOf(context);
    return Pressable(
      onTap: onTap,
      builder: (context, hovered, _) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: selected ? accent : VyseColors.ink.withValues(alpha: hovered ? .12 : .07),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: selected ? onAccentOf(context) : VyseColors.textDim,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}

class _AccentButton extends StatelessWidget {
  const _AccentButton({required this.label, required this.onTap, this.icon, this.height = 44});
  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final double height;

  @override
  Widget build(BuildContext context) {
    final accent = accentOf(context), hot = accentHotOf(context), on = onAccentOf(context);
    return Pressable(
      onTap: onTap,
      builder: (context, hovered, pressed) => AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: hovered || pressed ? hot : accent),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[Icon(icon, size: 19, color: on), const SizedBox(width: 6)],
            Text(label, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: on)),
          ],
        ),
      ),
    );
  }
}

/// Small search box for a pane header; its focus ring wears the theme.
class _PaneSearch extends StatefulWidget {
  const _PaneSearch({required this.controller, required this.hint, required this.touch, this.autofocus = false, this.onClose});
  final TextEditingController controller;
  final String hint;
  final bool touch;
  final bool autofocus;

  /// Short screens: the box only appears on demand, and closes again.
  final VoidCallback? onClose;

  @override
  State<_PaneSearch> createState() => _PaneSearchState();
}

class _PaneSearchState extends State<_PaneSearch> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_changed);
    widget.controller.addListener(_changed);
    if (widget.autofocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
  }

  @override
  void didUpdateWidget(_PaneSearch old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_changed);
      widget.controller.addListener(_changed);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    _focus.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _clearOrClose() {
    if (widget.controller.text.isNotEmpty) {
      widget.controller.clear();
      _focus.requestFocus();
    } else if (widget.onClose != null) {
      widget.onClose!();
    } else {
      _focus.unfocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = accentOf(context);
    final focused = _focus.hasFocus;
    final hasText = widget.controller.text.isNotEmpty;
    final h = widget.touch ? 44.0 : 38.0;
    return GestureDetector(
      onTap: _focus.requestFocus,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: h,
        padding: const EdgeInsets.only(left: 12, right: 3),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: VyseColors.ink.withValues(alpha: focused ? .08 : .05),
          border: Border.all(color: focused ? accent.withValues(alpha: .6) : VyseColors.ink.withValues(alpha: .08), width: focused ? 1.4 : 1),
        ),
        child: Row(children: [
          Icon(Icons.search_rounded, size: 18, color: focused ? accent : VyseColors.textDim),
          const SizedBox(width: 9),
          Expanded(
            child: CallbackShortcuts(
              bindings: backBindings(_clearOrClose), // Escape, a remote's Back, a controller's B
              child: TextField(
                controller: widget.controller,
                focusNode: _focus,
                textInputAction: TextInputAction.search,
                cursorColor: accent,
                cursorWidth: 1.6,
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: VyseColors.text),
                decoration: InputDecoration.collapsed(hintText: widget.hint, hintStyle: TextStyle(fontSize: 13.5, color: VyseColors.textFaint)),
              ),
            ),
          ),
          if (hasText || widget.onClose != null)
            Pressable(
              tooltip: hasText ? 'Clear' : 'Close search',
              onTap: _clearOrClose,
              builder: (context, hovered, _) => SizedBox(
                width: h - 6,
                height: h - 6,
                child: Icon(Icons.close_rounded, size: 16, color: hovered ? VyseColors.text : VyseColors.textDim),
              ),
            ),
          // on a TV: say what to look for
          if (VoiceSearch.offered) ...[
            VoiceSearchButton(controller: widget.controller, prompt: widget.hint, size: h - 12),
            const SizedBox(width: 3),
          ],
        ]),
      ),
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({required this.label, required this.count, required this.selected, required this.onTap, this.icon});
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final accent = accentOf(context);
    return Pressable(
      onTap: onTap,
      builder: (context, hovered, _) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 1.5),
        padding: const EdgeInsets.only(left: 12, right: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          color: selected ? accent.withValues(alpha: .14) : VyseColors.ink.withValues(alpha: hovered ? .06 : 0),
          border: Border.all(color: selected ? accent.withValues(alpha: .6) : Colors.transparent),
        ),
        child: Row(children: [
          if (icon != null) ...[Icon(icon, size: 16, color: selected ? accent : VyseColors.textDim), const SizedBox(width: 8)],
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected || hovered ? VyseColors.text : VyseColors.textDim,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), color: selected ? accent : VyseColors.ink.withValues(alpha: .07)),
            child: Text(
              fmtThousands(count),
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: selected ? onAccentOf(context) : VyseColors.textDim,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Channel logo on a soft tile, the way studio logos sit elsewhere in the app.
class _Logo extends StatelessWidget {
  const _Logo({required this.url, required this.size});
  final String url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final fallback = Icon(Icons.live_tv_rounded, size: size * .42, color: VyseColors.textFaint);
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * .13),
      decoration: BoxDecoration(color: VyseColors.ink.withValues(alpha: .05), borderRadius: BorderRadius.circular(size * .24)),
      child: url.isEmpty
          ? fallback
          : CachedNetworkImage(
              imageUrl: url,
              fit: BoxFit.contain,
              memCacheWidth: 160,
              fadeInDuration: const Duration(milliseconds: 200),
              errorWidget: (_, _, _) => fallback,
            ),
    );
  }
}

class _StarButton extends StatelessWidget {
  const _StarButton({required this.on, required this.touch, required this.onTap});
  final bool on;
  final bool touch;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final d = touch ? 44.0 : 34.0;
    return Pressable(
      tooltip: on ? 'Remove from favorites' : 'Add to favorites',
      onTap: onTap,
      builder: (context, hovered, _) => SizedBox(
        width: d,
        height: d,
        child: Icon(
          on ? Icons.star_rounded : Icons.star_border_rounded,
          size: 21,
          color: on ? accentOf(context) : (hovered ? VyseColors.text : VyseColors.textFaint),
        ),
      ),
    );
  }
}

/// Progress through a programme, in the theme's colour.
class _Progress extends StatelessWidget {
  const _Progress(this.value, {this.height = 3});
  final double value;
  final double height;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(height),
        child: ColoredBox(
          color: VyseColors.ink.withValues(alpha: .1),
          child: SizedBox(
            height: height,
            child: Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: value.clamp(0.0, 1.0),
                heightFactor: 1,
                child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [accentOf(context), accentHotOf(context)]))),
              ),
            ),
          ),
        ),
      );
}

class _PaneNote extends StatelessWidget {
  const _PaneNote({required this.icon, required this.title, required this.body, this.action});
  final IconData icon;
  final String title;
  final String body;
  final (String, VoidCallback)? action;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(shape: BoxShape.circle, color: VyseColors.ink.withValues(alpha: .05)),
                child: Icon(icon, size: 25, color: VyseColors.textDim),
              ),
              const SizedBox(height: 14),
              Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              const SizedBox(height: 5),
              Text(body, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: VyseColors.textDim, height: 1.4)),
              if (action != null) ...[
                const SizedBox(height: 16),
                _AccentButton(label: action!.$1, onTap: action!.$2, height: 40),
              ],
            ],
          ),
        ),
      );
}

class _RowSkeleton extends StatelessWidget {
  const _RowSkeleton({required this.height});
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 18),
          child: Row(children: [
            SkeletonBox(width: 44, height: 44, radius: 11),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBox(width: 150, height: 11, radius: 5),
                  SizedBox(height: 9),
                  SkeletonBox(width: double.infinity, height: 8, radius: 4),
                ],
              ),
            ),
            SizedBox(width: 30),
          ]),
        ),
      );
}
