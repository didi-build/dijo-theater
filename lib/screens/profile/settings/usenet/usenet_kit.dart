/// The pieces Settings → Usenet is built from: its cards, rows, fields, dialogs and pickers, the
/// words and colours they share, and saving what you change.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LengthLimitingTextInputFormatter, TextInputFormatter;

import '../../../../core/layout.dart';
import '../../../../core/lean.dart';
import '../../../../core/theme.dart';
import '../../../../data/usenet/usenet_sources.dart';
import '../../../../dpad/dpad_traversal.dart';
import '../../../../widgets/common.dart';
import '../../../party/party_widgets.dart';
import '../settings_kit.dart';

const _usenetGood = Color(0xFF3DDC97);

/// Amber, for a warning that isn't an error.
const usenetCaution = Color(0xFFFFC23A);

/// Under a provider's priority: what priorities do.
const usenetProviderHint = 'Providers of the same priority share the work. Lower priorities are only asked for articles the higher ones are missing.';

/// Under an indexer's address.
const usenetIndexerHint = "Enter the indexer's address; the API path (usually /api) is added to it. Newznab indexers work, and Prowlarr and NZBHydra too.";

/// Under an indexer's priority.
const usenetIndexerPriorityHint =
    'Priority orders your indexers. It decides which copy of a repeated release is kept when Hide repeated releases is on, '
    'and which indexers are searched first when Search lower priorities only as fallback is on.';

/// Under how many results an indexer is read for.
const usenetFetchHint =
    'Results read per search from this indexer before the filters. Unlimited reads every page there is, which can take longer and uses more API hits. '
    'NZBHydra counts as one indexer.';

/// Why the last save of your Usenet sources didn't go through, for the line under them.
final usenetSaveError = ValueNotifier<String?>(null);

String _usenetPriorityLabel(int n) => n == 1 ? '1 (highest)' : (n == 5 ? '5 (lowest)' : '$n');

/// The priorities a provider or indexer can have, with their names.
final usenetPriorities = [for (var n = 1; n <= 5; n++) (n, _usenetPriorityLabel(n))];

/// Saves [next] as your Usenet sources. Null when it was saved, or when it took effect but the
/// keychain didn't keep it (the line under the sources says so). Otherwise why it wasn't saved:
/// [own] callers show that themselves (an editor, under its fields); for the rest the line does.
Future<String?> storeUsenet(UsenetSources next, {bool own = false}) async {
  final problem = await UsenetSourcesStore.save(next);
  if (problem == null) {
    usenetSaveError.value = null;
    return null;
  }
  final applied = jsonEncode(UsenetSourcesStore.current.value.toJson()) == jsonEncode(next.normalized().toJson());
  if (applied || !own) usenetSaveError.value = problem;
  return applied ? null : problem;
}

/// A sheet of fields: a dialog, or on a phone a sheet from the bottom (on the root navigator,
/// so the navbar never covers its foot).
Future<T?> showUsenetSheet<T>(BuildContext context, Widget child, {double maxWidth = 540}) {
  if (Layout.isPhone(context)) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      useSafeArea: true,
      backgroundColor: const Color(0xFF0B0D16),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (context) => Padding(padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom), child: child),
    );
  }
  return showDialog<T>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: .65),
    builder: (context) => Dialog(
      backgroundColor: const Color(0xFF0B0D16),
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: VyseColors.stroke)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: child),
    ),
  );
}

/// One of a few values, in a list: the one in use is ticked, and a D-pad starts on it. Answers
/// the value picked (in a record, as it can be null), or null when closed.
Future<(T,)?> pickUsenetOption<T>(BuildContext context, {required String title, String? subtitle, required List<(T, String)> options, required T current}) => showDialog<(T,)>(
  context: context,
  builder: (ctx) => _UDialog(
    title: title,
    subtitle: subtitle,
    close: 'Cancel',
    children: [
      for (final (v, label) in options)
        DpadStart(
          start: v == current,
          child: _UOption(
            title: label,
            selected: v == current,
            trailing: v == current ? Icon(Icons.check_rounded, size: 18, color: VyseColors.accent) : null,
            onTap: () => Navigator.of(ctx).pop((v,)),
          ),
        ),
    ],
  ),
);

/// Asks before a provider or indexer is deleted. True when you said yes.
Future<bool> confirmUsenetDelete(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: VyseColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Delete source', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        content: Text('Remove this source, and its saved password or API key, from this device?', style: TextStyle(color: VyseColors.textDim, height: 1.4)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete source', style: TextStyle(color: settingsDanger, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    ) ??
    false;

/// A titled card of Usenet settings (as a Settings section, with room for rows that press).
class UsenetCard extends StatelessWidget {
  const UsenetCard({super.key, required this.title, required this.children, this.subtitle});
  final String title;
  final String? subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 22),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -.4)),
        if (subtitle != null) ...[const SizedBox(height: 5), Text(subtitle!, style: TextStyle(fontSize: 13, color: VyseColors.textDim, height: 1.35))],
        const SizedBox(height: 14),
        DecoratedBox(
          decoration: BoxDecoration(color: settingsCard, borderRadius: BorderRadius.circular(14), border: Border.all(color: VyseColors.stroke)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) Divider(height: 1, thickness: 1, color: VyseColors.stroke, indent: 10, endIndent: 10),
                  children[i],
                ],
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

/// A section that opens and closes: its header (what it is, a summary) is one press.
class UsenetFold extends StatelessWidget {
  const UsenetFold({super.key, required this.icon, required this.title, required this.summary, required this.open, required this.onToggle, this.children = const [], this.apart = false});
  final IconData icon;
  final String title;
  final String summary;
  final bool open;
  final VoidCallback onToggle;
  final List<Widget> children;

  /// What it holds comes under its header as items of their own (reports a remote reaches one
  /// by one), not inside its card.
  final bool apart;

  @override
  Widget build(BuildContext context) {
    final header = Pressable(
      onTap: onToggle,
      builder: (context, hovered, _) => Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: hovered ? .04 : 0), borderRadius: BorderRadius.circular(14)),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(color: VyseColors.accent.withValues(alpha: .13), borderRadius: BorderRadius.circular(10)),
              child: Icon(icon, size: 19, color: VyseColors.accent),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: -.2)),
                  const SizedBox(height: 3),
                  Text(summary, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: VyseColors.textDim, height: 1.3)),
                ],
              ),
            ),
            const SizedBox(width: 10),
            AnimatedRotation(
              turns: open ? .5 : 0,
              duration: Lean.time(const Duration(milliseconds: 200)),
              child: Icon(Icons.expand_more_rounded, color: VyseColors.textDim),
            ),
          ],
        ),
      ),
    );
    final card = BoxDecoration(color: settingsCard, borderRadius: BorderRadius.circular(14), border: Border.all(color: VyseColors.stroke));
    if (apart) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DecoratedBox(decoration: card, child: header),
            if (open)
              for (final c in children) Padding(padding: const EdgeInsets.only(top: 12), child: c),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: DecoratedBox(
        decoration: card,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            if (open) ...[
              Divider(height: 1, thickness: 1, color: VyseColors.stroke),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < children.length; i++) ...[
                      if (i > 0) Divider(height: 1, thickness: 1, color: VyseColors.stroke, indent: 10, endIndent: 10),
                      children[i],
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A setting: what it is, and its control. A small one ([trailing], a switch) stays beside the
/// words; a wider one ([control], a value to pick or a button) goes under them when the row is
/// narrow.
class UsenetRow extends StatelessWidget {
  const UsenetRow({super.key, required this.title, this.subtitle, this.trailing, this.control});
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget? control;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 16),
    child: LayoutBuilder(
      builder: (context, c) {
        final below = control != null && c.maxWidth < 460;
        final words = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Text(subtitle!, style: TextStyle(fontSize: 13, color: VyseColors.textDim, height: 1.35)),
            ],
          ],
        );
        final side = trailing ?? (below ? null : control);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [Expanded(child: words), if (side != null) ...[const SizedBox(width: 16), side]]),
            if (below) ...[const SizedBox(height: 12), control!],
          ],
        );
      },
    ),
  );
}

/// The value in use, to press for the others.
class UsenetPick extends StatelessWidget {
  const UsenetPick({super.key, required this.value, required this.onTap, this.icon = Icons.expand_more_rounded});
  final String value;
  final VoidCallback onTap;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    builder: (context, hovered, _) => Container(
      constraints: const BoxConstraints(maxWidth: 230),
      padding: const EdgeInsets.fromLTRB(14, 9, 9, 9),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: hovered ? .12 : .07), borderRadius: BorderRadius.circular(10)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(value, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 5),
          Icon(icon, size: 17, color: VyseColors.textDim),
        ],
      ),
    ),
  );
}

/// A provider or an indexer in its list: press it for what can be done with it.
class UsenetSourceRow extends StatelessWidget {
  const UsenetSourceRow({super.key, required this.title, required this.subtitle, required this.on, required this.onTap});
  final String title;
  final String subtitle;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Pressable(
      onTap: onTap,
      builder: (context, hovered, _) => Container(
        padding: const EdgeInsets.fromLTRB(10, 11, 6, 11),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: hovered ? .05 : 0), borderRadius: BorderRadius.circular(10)),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: on ? VyseColors.text : VyseColors.textDim),
                  ),
                  const SizedBox(height: 3),
                  Text(subtitle, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: VyseColors.textDim, height: 1.35)),
                ],
              ),
            ),
            const SizedBox(width: 10),
            SettingsKind(on ? 'On' : 'Off', on ? Icons.check_rounded : Icons.block_rounded),
            const SizedBox(width: 2),
            Icon(Icons.chevron_right_rounded, size: 20, color: VyseColors.textFaint),
          ],
        ),
      ),
    ),
  );
}

/// The last row of a list: adds a provider or an indexer.
class UsenetAddRow extends StatelessWidget {
  const UsenetAddRow({super.key, required this.title, required this.subtitle, required this.onTap});
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Pressable(
      onTap: onTap,
      builder: (context, hovered, _) => Container(
        padding: const EdgeInsets.fromLTRB(10, 11, 10, 11),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: hovered ? .05 : 0), borderRadius: BorderRadius.circular(10)),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(color: VyseColors.accent.withValues(alpha: .15), shape: BoxShape.circle),
              child: Icon(Icons.add_rounded, size: 19, color: VyseColors.accent),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 3),
                  Text(subtitle, style: TextStyle(fontSize: 12.5, color: VyseColors.textDim, height: 1.35)),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// A warning line in amber, with its icon.
class UsenetWarn extends StatelessWidget {
  const UsenetWarn(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(10, 12, 10, 14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.warning_amber_rounded, size: 17, color: usenetCaution),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: const TextStyle(fontSize: 13, color: usenetCaution, height: 1.35))),
      ],
    ),
  );
}

/// A one-line notice across a card, in the accent colour or, [bad], in red.
class UsenetBanner extends StatelessWidget {
  const UsenetBanner({super.key, required this.icon, required this.text, this.bad = false});
  final IconData icon;
  final String text;
  final bool bad;

  @override
  Widget build(BuildContext context) {
    final color = bad ? settingsDanger : VyseColors.accent;
    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: .4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 19, color: color),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: TextStyle(fontSize: 13.5, color: VyseColors.text, height: 1.4))),
        ],
      ),
    );
  }
}

/// A short list in a dialog: options, a choice, an action each.
class _UDialog extends StatelessWidget {
  const _UDialog({required this.title, required this.children, this.subtitle, this.close = 'Close'});
  final String title;
  final String? subtitle;
  final List<Widget> children;
  final String close;

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: VyseColors.surfaceHi,
    insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: VyseColors.stroke)),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 20, 18, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            ),
            if (subtitle != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
                child: Text(subtitle!, style: TextStyle(fontSize: 13, color: VyseColors.textDim, height: 1.35)),
              ),
            const SizedBox(height: 12),
            Flexible(
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
              ),
            ),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(close)),
            ),
          ],
        ),
      ),
    ),
  );
}

class _UOption extends StatelessWidget {
  const _UOption({required this.title, required this.onTap, this.icon, this.subtitle, this.value, this.trailing, this.danger = false, this.selected = false});
  final IconData? icon;
  final String title;
  final String? subtitle;
  final String? value;
  final Widget? trailing;
  final bool danger;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 2),
    child: Pressable(
      onTap: onTap,
      builder: (context, hovered, _) => Container(
        padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
        decoration: BoxDecoration(
          color: selected ? VyseColors.accent.withValues(alpha: .14) : Colors.white.withValues(alpha: hovered ? .06 : 0),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: 19, color: danger ? settingsDanger : VyseColors.textDim),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14.5, fontWeight: selected ? FontWeight.w800 : FontWeight.w600, color: danger ? settingsDanger : VyseColors.text),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(subtitle!, style: TextStyle(fontSize: 12.5, color: VyseColors.textDim, height: 1.3)),
                  ],
                ],
              ),
            ),
            if (value != null) ...[
              const SizedBox(width: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 140),
                child: Text(value!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: VyseColors.textDim)),
              ),
            ],
            if (trailing != null) ...[const SizedBox(width: 10), trailing!],
          ],
        ),
      ),
    ),
  );
}

/// How a switch looks, inside something that is pressed as a whole.
class _USwitchLook extends StatelessWidget {
  const _USwitchLook(this.on);
  final bool on;

  @override
  Widget build(BuildContext context) => Container(
    width: 42,
    height: 24,
    padding: const EdgeInsets.all(3),
    alignment: on ? Alignment.centerRight : Alignment.centerLeft,
    decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: on ? VyseColors.accent : Colors.white.withValues(alpha: .14)),
    child: Container(width: 18, height: 18, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle)),
  );
}

/// What can be done to a provider or indexer from its options.
enum UsenetSourceAction { edit, priority, tune, toggle, up, down, delete }

/// What can be done with a provider or an indexer.
class UsenetSourceOptions extends StatelessWidget {
  const UsenetSourceOptions({super.key, required this.name, required this.priority, required this.enabled, required this.canUp, required this.canDown, required this.tune});
  final String name;
  final int priority;
  final bool enabled;
  final bool canUp;
  final bool canDown;

  /// A provider's: Tune connections.
  final bool tune;

  @override
  Widget build(BuildContext context) {
    void pick(UsenetSourceAction a) => Navigator.of(context).pop(a);
    return _UDialog(
      title: name,
      children: [
        _UOption(icon: Icons.edit_outlined, title: 'Edit', onTap: () => pick(UsenetSourceAction.edit)),
        _UOption(icon: Icons.low_priority_rounded, title: 'Priority', value: _usenetPriorityLabel(priority), onTap: () => pick(UsenetSourceAction.priority)),
        if (tune)
          _UOption(
            icon: Icons.speed_rounded,
            title: 'Tune connections',
            subtitle: 'Find the connection limit, port and connection allowance that work best on this network',
            onTap: () => pick(UsenetSourceAction.tune),
          ),
        _UOption(
          icon: enabled ? Icons.toggle_on_outlined : Icons.toggle_off_outlined,
          title: 'On',
          subtitle: enabled ? 'Used for searching and playing' : 'Kept, but not used',
          trailing: _USwitchLook(enabled),
          onTap: () => pick(UsenetSourceAction.toggle),
        ),
        if (canUp) _UOption(icon: Icons.arrow_upward_rounded, title: 'Move up', onTap: () => pick(UsenetSourceAction.up)),
        if (canDown) _UOption(icon: Icons.arrow_downward_rounded, title: 'Move down', onTap: () => pick(UsenetSourceAction.down)),
        _UOption(icon: Icons.delete_outline_rounded, title: 'Delete source', danger: true, onTap: () => pick(UsenetSourceAction.delete)),
      ],
    );
  }
}

/// How an editor was left: saved, or for the phone (Set up from your phone).
enum UsenetEditorExit { saved, phone }

/// An editor's sheet: its title, its fields (they scroll), and its messages and buttons, which
/// stay in view under them.
class UsenetSheetBody extends StatelessWidget {
  const UsenetSheetBody({super.key, required this.title, required this.fields, required this.actions, this.subtitle, this.footer = const []});
  final String title;
  final String? subtitle;
  final List<Widget> fields;
  final List<Widget> footer;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -.4)),
            if (subtitle != null) ...[const SizedBox(height: 6), Text(subtitle!, style: TextStyle(fontSize: 13, color: VyseColors.textDim, height: 1.4))],
          ],
        ),
      ),
      Flexible(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 12, 22, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < fields.length; i++) ...[if (i > 0) const SizedBox(height: 16), fields[i]],
            ],
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(22, 6, 22, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final f in footer) Padding(padding: const EdgeInsets.only(bottom: 10), child: f),
            Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: actions),
          ],
        ),
      ),
    ],
  );
}

/// A line under an editor's fields: a problem, a result, or what is happening.
class UsenetMessage extends StatelessWidget {
  const UsenetMessage(this.text, {super.key, this.bad = false, this.good = false, this.busy = false});
  final String text;
  final bool bad;
  final bool good;
  final bool busy;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (busy)
        const Padding(padding: EdgeInsets.only(top: 1), child: SizedBox.square(dimension: 15, child: CircularProgressIndicator(strokeWidth: 2)))
      else
        Icon(bad ? Icons.error_outline_rounded : (good ? Icons.check_circle_rounded : Icons.info_outline_rounded), size: 17, color: bad ? settingsDanger : (good ? _usenetGood : VyseColors.textDim)),
      const SizedBox(width: 8),
      Expanded(child: Text(text, style: TextStyle(fontSize: 13, color: bad ? settingsDanger : VyseColors.textDim, height: 1.35))),
    ],
  );
}

/// A text box with its name above it. The keyboard's Next goes to the box below.
class UsenetField extends StatelessWidget {
  const UsenetField({super.key, 
    required this.controller,
    required this.label,
    this.hint,
    this.keyboard,
    this.obscure = false,
    this.onReveal,
    this.formatters,
    this.last = false,
    this.maxLength,
    this.onSubmitted,
  });
  final TextEditingController controller;
  final String label;
  final String? hint;
  final TextInputType? keyboard;
  final bool obscure;

  /// Shows or hides what is typed (a password, a key): only when asked.
  final VoidCallback? onReveal;
  final List<TextInputFormatter>? formatters;
  final bool last;
  final int? maxLength;
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Padding(
        padding: const EdgeInsets.only(left: 2, bottom: 6),
        child: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: VyseColors.textDim)),
      ),
      TextField(
        controller: controller,
        keyboardType: keyboard,
        obscureText: obscure,
        autocorrect: false,
        enableSuggestions: false,
        inputFormatters: [...?formatters, if (maxLength != null) LengthLimitingTextInputFormatter(maxLength)],
        textInputAction: last ? TextInputAction.done : TextInputAction.next,
        onSubmitted: onSubmitted == null ? null : (_) => onSubmitted!(),
        onTapOutside: dismissKeyboard,
        style: const TextStyle(fontSize: 14.5),
        cursorColor: VyseColors.accent,
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: TextStyle(color: VyseColors.textFaint, fontSize: 14),
          isDense: true,
          filled: true,
          fillColor: Colors.white.withValues(alpha: .05),
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          suffixIcon: onReveal == null
              ? null
              : IconButton(
                  tooltip: obscure ? 'Show' : 'Hide',
                  iconSize: 18,
                  color: VyseColors.textDim,
                  onPressed: onReveal,
                  icon: Icon(obscure ? Icons.visibility_rounded : Icons.visibility_off_rounded),
                ),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: VyseColors.stroke)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: VyseColors.stroke)),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: VyseColors.accent.withValues(alpha: .7), width: 1.5)),
        ),
      ),
    ],
  );
}

/// In a new provider's or indexer's editor on a TV: type it on the phone instead.
class UsenetPhoneRow extends StatelessWidget {
  const UsenetPhoneRow({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    builder: (context, hovered, _) => Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: VyseColors.accent.withValues(alpha: hovered ? .14 : .08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: VyseColors.accent.withValues(alpha: .35)),
      ),
      child: Row(
        children: [
          Icon(Icons.qr_code_2_rounded, size: 22, color: VyseColors.accent),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Set up from your phone', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
                SizedBox(height: 3),
                Text(
                  'Type server addresses, passwords and API keys on your phone instead of with the remote.',
                  style: TextStyle(fontSize: 12.5, color: VyseColors.textDim, height: 1.35),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
