part of 'account_tv.dart';

// The locked Account screen's pieces (canvas "Settings pages · locked prototype"): rows of
// translucent white that turn white with the soft warm glow when anything in them is focused,
// round option pills (the picked one ink), ember switches, and the caption style's picture tiles.
// All drawn on the 1280 x 720 board and scaled by [lockedU].

const _ember = Color(0xFFD8361A);
const _emberLight = Color(0xFFFF7A1F);

TextStyle _jakarta(double size, FontWeight weight, double u, {Color color = sunsetInk, double? height}) =>
    TextStyle(fontFamily: brandTitleFont, fontWeight: weight, fontSize: size * u, height: height, color: color);

/// A section's small heading ("Quality and sound").
class _Section extends StatelessWidget {
  const _Section(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(4 * u, 10 * u, 0, 0),
      child: Text(text, style: _jakarta(15, FontWeight.w800, u, color: sunsetInk.withValues(alpha: .55)).copyWith(letterSpacing: .3 * u)),
    );
  }
}

/// A sub-page's explanation under its title.
class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(4 * u, 0, 0, 6 * u),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 640 * u),
        child: Text(text, style: _jakarta(14, FontWeight.w600, u, color: sunsetInk.withValues(alpha: .65), height: 1.4)),
      ),
    );
  }
}

/// A row: its title and what it does on the left, its control on the right. Lit (white, the
/// soft warm glow) while anything in it is focused. [onTap]: the whole row is one control (a
/// switch, a "›" to more).
class _Row extends StatefulWidget {
  const _Row({required this.title, this.subtitle, this.trailing, this.onTap, this.focusNode, this.alert = false, this.badge});
  final FocusNode? focusNode;

  /// A small ember tag after the title ("NEW").
  final String? badge;

  /// The subtitle in red (a reset's first press).
  final bool alert;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> {
  bool _within = false;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    Widget box(bool lit) => AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          constraints: BoxConstraints(minHeight: 62 * u),
          padding: EdgeInsets.symmetric(horizontal: 20 * u, vertical: 12 * u),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16 * u),
            color: Colors.white.withValues(alpha: lit ? 1 : .45),
            boxShadow: lit ? lockedGlow(u) : const [],
          ),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Flexible(child: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: _jakarta(17, FontWeight.w800, u, height: 1.25))),
                  if (widget.badge case final b?) ...[
                    SizedBox(width: 8 * u),
                    Container(
                      padding: EdgeInsets.symmetric(horizontal: 6 * u, vertical: 2 * u),
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(6 * u), gradient: const LinearGradient(colors: [Color(0xFFE3481C), Color(0xFFFF7A1F)])),
                      child: Text(b, style: _jakarta(10, FontWeight.w800, u, color: Colors.white, height: 1.2)),
                    ),
                  ],
                ]),
                if (widget.subtitle != null && widget.subtitle!.isNotEmpty)
                  Padding(
                    padding: EdgeInsets.only(top: 2 * u),
                    child: Text(widget.subtitle!, maxLines: 2, overflow: TextOverflow.ellipsis, style: _jakarta(13, widget.alert ? FontWeight.w800 : FontWeight.w600, u, color: widget.alert ? const Color(0xFFC81E1E) : sunsetInk.withValues(alpha: .6), height: 1.3)),
                  ),
              ]),
            ),
            // (at most two thirds of a full row: a longer one shrinks rather than overflow)
            if (widget.trailing != null) ...[
              SizedBox(width: 20 * u),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: 520 * u),
                child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: widget.trailing!),
              ),
            ],
          ]),
        );
    final tap = widget.onTap;
    if (tap != null) {
      return Pressable(
        reveal: true,
        focusGlow: false,
        focusColor: Colors.transparent,
        focusRadius: 16 * u,
        tooltip: widget.title,
        focusNode: widget.focusNode,
        onTap: tap,
        builder: (context, focused, _) => box(focused),
      );
    }
    // (the row's controls are the stops; the row lights while one of them is focused)
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (f) => setState(() => _within = f),
      child: box(_within),
    );
  }
}

/// Two rows side by side ("A | B"), [flex] to one. A [hidden] second row leaves its gap: nothing
/// moves when it shows (the spec's rule).
class _Pair extends StatelessWidget {
  const _Pair(this.first, this.second, {this.flex = 1, this.hidden = false});
  final Widget first, second;
  final double flex;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(flex: (flex * 100).round(), child: first),
        SizedBox(width: 8 * u),
        Expanded(flex: 100, child: Visibility(visible: !hidden, maintainSize: true, maintainAnimation: true, maintainState: true, child: second)),
      ]),
    );
  }
}

/// Round option pills, one of them picked (ink): [values] named by [label].
class _Options<T> extends StatelessWidget {
  const _Options({required this.values, required this.picked, required this.label, required this.onPick});
  final List<T> values;
  final bool Function(T) picked;
  final String Function(T) label;
  final ValueChanged<T> onPick;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return DpadRail(
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (final (i, v) in values.indexed) ...[
          if (i > 0) SizedBox(width: 6 * u),
          _Pill(label: label(v), on: picked(v), onTap: () => onPick(v)),
        ],
      ]),
    );
  }
}

/// One option pill. Focused: the ember ring.
class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.on, required this.onTap});
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return Pressable(
      reveal: true,
      focusGlow: false,
      focusColor: Colors.transparent,
      focusRadius: 99,
      tooltip: label,
      onTap: onTap,
      builder: (context, focused, pressed) => AnimatedScale(
        scale: pressed ? .94 : 1,
        duration: const Duration(milliseconds: 120),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: EdgeInsets.symmetric(horizontal: 16 * u, vertical: 8 * u),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(99),
            color: on ? sunsetInk : Colors.white.withValues(alpha: focused ? 1 : .55),
            boxShadow: focused ? [BoxShadow(color: _emberLight, spreadRadius: 2.5 * u)] : const [],
          ),
          child: Text(label, maxLines: 1, style: _jakarta(15, FontWeight.w700, u, color: on ? Colors.white : sunsetInk, height: 1.2)),
        ),
      ),
    );
  }
}

/// A plain pill button ("Check now", "Turn all on", "Reset"). [strong]: ember (a reset's last
/// press).
class _Button extends StatelessWidget {
  const _Button({required this.label, required this.onTap, this.strong = false, this.bare = false, this.focusNode});
  final FocusNode? focusNode;
  final String label;
  final VoidCallback onTap;
  final bool strong;


  /// On the glass, not on a row (Reset caption style, Turn all on): a little brighter.
  final bool bare;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return Pressable(
      reveal: true,
      focusGlow: false,
      focusColor: Colors.transparent,
      focusRadius: 99,
      focusNode: focusNode,
      tooltip: label,
      onTap: onTap,
      builder: (context, focused, pressed) => AnimatedScale(
        scale: pressed ? .94 : 1,
        duration: const Duration(milliseconds: 120),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: EdgeInsets.symmetric(horizontal: 18 * u, vertical: 9 * u),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(99),
            gradient: strong ? const LinearGradient(colors: [Color(0xFFE3481C), _emberLight]) : null,
            color: strong
                ? null
                : (focused ? Colors.white : (bare ? Colors.white.withValues(alpha: .55) : sunsetInk.withValues(alpha: .08))),
            boxShadow: focused ? lockedGlow(u) : const [],
          ),
          child: Text(label, maxLines: 1, style: _jakarta(15, FontWeight.w800, u, color: strong ? Colors.white : sunsetInk, height: 1.2)),
        ),
      ),
    );
  }
}

/// A switch: ember when on.
class _Switch extends StatelessWidget {
  const _Switch(this.on, {this.small = false});
  final bool on;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    final w = (small ? 44 : 52) * u, h = (small ? 26 : 30) * u, knob = h - 6 * u;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: w,
      height: h,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(99),
        color: on ? null : sunsetInk.withValues(alpha: .2),
        gradient: on ? const LinearGradient(colors: [Color(0xFFE3481C), _emberLight]) : null,
      ),
      child: AnimatedAlign(
        duration: const Duration(milliseconds: 250),
        curve: const Cubic(.34, 1.56, .64, 1),
        alignment: on ? Alignment.centerRight : Alignment.centerLeft,
        child: Padding(
          padding: EdgeInsets.all(3 * u),
          child: Container(width: knob, height: knob, decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.white)),
        ),
      ),
    );
  }
}

/// A row that is one switch: OK flips [setting].
class _SwitchRow extends StatelessWidget {
  const _SwitchRow({required this.title, required this.subtitle, required this.value, required this.onChanged});
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => _Row(title: title, subtitle: subtitle, trailing: _Switch(value), onTap: () => onChanged(!value));
}

/// A setting's switch row, kept up to date.
Widget _settingSwitch(Setting<bool> setting, String title, String subtitle) => ValueListenableBuilder<bool>(
      valueListenable: setting,
      builder: (context, on, _) => _SwitchRow(title: title, subtitle: subtitle, value: on, onChanged: setting.set),
    );

/// A row's "value ›": more behind it.
class _More extends StatelessWidget {
  const _More(this.value);
  final String value;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Text(value, maxLines: 1, style: _jakarta(15, FontWeight.w700, u, color: sunsetInk.withValues(alpha: .75))),
      SizedBox(width: 6 * u),
      Icon(Icons.chevron_right_rounded, size: 22 * u, color: sunsetInk),
    ]);
  }
}

/// A caption style tile: its name over little dark screens, one picked (full, white and ember
/// rings); the others half strength. Pictures stretch to fill the tile.
class _CaptionTile<T> extends StatefulWidget {
  const _CaptionTile({required this.title, required this.values, required this.picked, required this.onPick, required this.picture, this.narrow = false});
  final String title;
  final List<T> values;
  final bool Function(T) picked;
  final ValueChanged<T> onPick;
  final Widget Function(T value, double u) picture;
  final bool narrow;

  @override
  State<_CaptionTile<T>> createState() => _CaptionTileState<T>();
}

class _CaptionTileState<T> extends State<_CaptionTile<T>> {
  bool _within = false;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (f) => setState(() => _within = f),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: EdgeInsets.fromLTRB(16 * u, 12 * u, 16 * u, 14 * u),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16 * u),
          color: Colors.white.withValues(alpha: _within ? 1 : .45),
          boxShadow: _within ? lockedGlow(u) : const [],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(widget.title, maxLines: 1, softWrap: false, style: _jakarta(16, FontWeight.w800, u, height: 1.25)),
          SizedBox(height: 10 * u),
          DpadRail(
            child: Row(children: [
              for (final (i, v) in widget.values.indexed) ...[
                if (i > 0) SizedBox(width: 10 * u),
                Expanded(child: _CaptionChoice(on: widget.picked(v), onTap: () => widget.onPick(v), tooltip: '${widget.title} ${i + 1}', child: widget.picture(v, u))),
              ],
            ]),
          ),
        ]),
      ),
    );
  }
}

/// One little dark screen of a caption tile.
class _CaptionChoice extends StatelessWidget {
  const _CaptionChoice({required this.on, required this.onTap, required this.child, required this.tooltip});
  final bool on;
  final VoidCallback onTap;
  final Widget child;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return Pressable(
      reveal: true,
      focusGlow: false,
      focusColor: Colors.transparent,
      focusRadius: 12 * u,
      tooltip: tooltip,
      onTap: onTap,
      builder: (context, focused, pressed) => AnimatedScale(
        scale: pressed ? .94 : (focused ? 1.05 : 1),
        duration: const Duration(milliseconds: 140),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: 44 * u,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12 * u),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [for (final c in const [Color(0xFF2C2238), Color(0xFF1A1420), Color(0xFF3A2216)]) c.withValues(alpha: on || focused ? 1 : .5)],
              stops: const [0, .6, 1],
            ),
            boxShadow: on
                ? [BoxShadow(color: _ember, spreadRadius: 5 * u), BoxShadow(color: Colors.white, spreadRadius: 3 * u)]
                : (focused ? [BoxShadow(color: _emberLight, spreadRadius: 2.5 * u)] : const []),
          ),
          alignment: Alignment.center,
          child: child,
        ),
      ),
    );
  }
}

/// The "Aa" on a caption picture.
Widget _aa(double u, {double size = 16, Color color = Colors.white, String? family, FontWeight weight = FontWeight.w600, Color? box, bool outline = true}) {
  final text = Text(
    'Aa',
    style: TextStyle(
      fontFamily: family ?? brandTitleFont,
      fontSize: size * u,
      fontWeight: weight,
      height: 1.1,
      color: color,
      shadows: outline ? [Shadow(color: Colors.black, blurRadius: 3 * u)] : null,
    ),
  );
  if (box == null) return text;
  return Container(padding: EdgeInsets.symmetric(horizontal: 6 * u, vertical: 2 * u), decoration: BoxDecoration(color: box, borderRadius: BorderRadius.circular(4 * u)), child: text);
}

/// A list to pick from (a language), as a glass card over the page. Pops the picked value.
Future<T?> _pickFrom<T>(BuildContext context, {required String title, required List<T> values, required T current, required String Function(T) label}) =>
    showDialog<T>(
      context: context,
      barrierColor: sunsetInk.withValues(alpha: .32),
      builder: (context) {
        final u = lockedU(context);
        return Center(
          child: Material(
            type: MaterialType.transparency,
            child: Container(
              width: 760 * u,
              constraints: BoxConstraints(maxHeight: 600 * u),
              padding: EdgeInsets.fromLTRB(32 * u, 28 * u, 32 * u, 28 * u),
              decoration: BoxDecoration(
                color: const Color.fromRGBO(255, 250, 244, .96),
                borderRadius: BorderRadius.circular(28 * u),
                boxShadow: [BoxShadow(color: sunsetInk.withValues(alpha: .35), blurRadius: 80 * u, offset: Offset(0, 30 * u))],
              ),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                LockedGradientText(title, style: _jakarta(28, FontWeight.w800, u, height: 1.15)),
                SizedBox(height: 18 * u),
                Flexible(
                  child: SingleChildScrollView(
                    child: Wrap(spacing: 8 * u, runSpacing: 8 * u, children: [
                      for (final v in values)
                        _PickPill(label: label(v), on: v == current, autofocus: v == current, onTap: () => Navigator.of(context).pop(v)),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
        );
      },
    );

class _PickPill extends StatelessWidget {
  const _PickPill({required this.label, required this.on, required this.onTap, this.autofocus = false});
  final String label;
  final bool on;
  final bool autofocus;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return Pressable(
      autofocusFallback: autofocus,
      focusGlow: false,
      focusColor: Colors.transparent,
      focusRadius: 99,
      tooltip: label,
      onTap: onTap,
      builder: (context, focused, _) => AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: EdgeInsets.symmetric(horizontal: 16 * u, vertical: 9 * u),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(99),
          color: on ? sunsetInk : (focused ? Colors.white : sunsetInk.withValues(alpha: .07)),
          boxShadow: focused ? [BoxShadow(color: _emberLight, spreadRadius: 2.5 * u), ...lockedGlow(u)] : const [],
        ),
        child: Text(label, style: _jakarta(15, FontWeight.w700, u, color: on ? Colors.white : sunsetInk, height: 1.2)),
      ),
    );
  }
}
