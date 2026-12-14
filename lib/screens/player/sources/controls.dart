part of '../sources_page.dart';

// The Sources page's controls: the addon tabs, the filter dropdowns and Clear.

/// A filter that is there only once the streams give it something to pick: until then its room is
/// kept, blank, and nothing can land on it.
class _Kept extends StatelessWidget {
  const _Kept({required this.shown, required this.child});
  final bool shown;
  final Widget child;

  @override
  Widget build(BuildContext context) => Visibility(
    visible: shown,
    maintainSize: true,
    maintainAnimation: true,
    maintainState: true,
    child: ExcludeFocus(excluding: !shown, child: child),
  );
}

class _Tab extends StatelessWidget {
  const _Tab({required this.label, required this.count, required this.loading, required this.selected, required this.onTap, this.failed = false});
  final String label;
  final int count;
  final bool loading;
  final bool failed;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    railEntry: selected, // where a D-pad comes into the row of tabs
    builder: (context, hovered, _) => Padding(
      padding: const EdgeInsets.only(right: 26),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  color: selected || hovered ? VyseDark.text : VyseDark.textDim,
                ),
              ),
              const SizedBox(width: 7),
              if (loading)
                const SizedBox.square(dimension: 10, child: CircularProgressIndicator(strokeWidth: 1.5, color: VyseDark.textFaint))
              else if (failed)
                const Tooltip(
                  message: "This addon didn't answer",
                  child: Icon(Icons.error_outline_rounded, size: 14, color: Color(0xFFF26B6B)),
                )
              else
                Text(
                  '$count',
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: VyseDark.textFaint),
                ),
            ],
          ),
          const SizedBox(height: 9),
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            height: 2,
            width: selected ? 24 : 0,
            decoration: BoxDecoration(color: VyseColors.accent, borderRadius: BorderRadius.circular(1)),
          ),
        ],
      ),
    ),
  );
}

/// A filter as a small button that opens its choices; it reads as the choice once one is made.
class _Dropdown<T> extends StatelessWidget {
  const _Dropdown({
    required this.label,
    required this.active,
    required this.value,
    required this.options,
    required this.onPick,
    this.icon,
    this.nullable = true,
  });
  final String label;
  final bool active;
  final T? value;
  final List<(T, String, int?)> options; // value, label, how many
  final ValueChanged<T?> onPick;
  final IconData? icon;
  final bool nullable;

  Future<void> _open(BuildContext context) async {
    final box = context.findRenderObject()! as RenderBox;
    final at = box.localToGlobal(Offset(0, box.size.height + 6));
    final picked = await showMenu<Object>(
      context: context,
      color: const Color(0xFF151827),
      elevation: 12,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: VyseDark.stroke),
      ),
      position: RelativeRect.fromLTRB(InterfaceScale.inApp(at).dx, InterfaceScale.inApp(at).dy, InterfaceScale.inApp(at).dx + 1, InterfaceScale.inApp(at).dy + 1),
      items: [
        if (nullable) _item('Any', null, value == null),
        for (final (v, l, n) in options) _item(l, n, v == value, value: v),
      ],
    );
    if (picked == null) return;
    onPick(picked is _Any ? null : picked as T);
  }

  PopupMenuItem<Object> _item(String label, int? count, bool on, {Object? value}) => PopupMenuItem<Object>(
    value: value ?? const _Any(),
    height: 38,
    child: SizedBox(
      width: 180,
      child: Row(
        children: [
          SizedBox(width: 22, child: on ? Icon(Icons.check_rounded, size: 16, color: VyseColors.accent) : null),
          Expanded(
            child: Text(label, style: TextStyle(fontSize: 13.5, fontWeight: on ? FontWeight.w700 : FontWeight.w500)),
          ),
          if (count != null) Text('$count', style: const TextStyle(fontSize: 12.5, color: VyseDark.textFaint)),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: () => _open(context),
    builder: (context, hovered, _) => AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      height: 34,
      padding: EdgeInsets.fromLTRB(icon == null ? 13 : 10, 0, 9, 0),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        color: active ? Colors.white.withValues(alpha: hovered ? .18 : .13) : Colors.white.withValues(alpha: hovered ? .08 : .04),
        border: Border.all(color: active ? Colors.white.withValues(alpha: .22) : VyseDark.stroke),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 16, color: active ? VyseDark.text : VyseDark.textDim), const SizedBox(width: 6)],
          Text(
            label,
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: active ? VyseDark.text : VyseDark.textDim),
          ),
          const SizedBox(width: 3),
          Icon(Icons.expand_more_rounded, size: 17, color: active ? VyseDark.text : VyseDark.textFaint),
        ],
      ),
    ),
  );
}

class _Any {
  const _Any();
}

class _ClearButton extends StatelessWidget {
  const _ClearButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    builder: (context, hovered, _) => SizedBox(
      height: 34,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(
            'Clear',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: hovered ? VyseDark.text : VyseColors.accent),
          ),
        ),
      ),
    ),
  );
}
