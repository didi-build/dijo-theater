/// Settings → Sources: the film and TV sources, their order, and their sign-ins.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:source_kit/source_kit.dart' show SourceAccount;

import '../../../core/compat.dart' show reorderTo;
import '../../../core/layout.dart';
import '../../../core/theme.dart';
import '../../../data/app_settings.dart';
import '../../../data/sources/film_sources/film_sources.dart';
import '../../../data/sources/film_sources/source_settings.dart';
import '../../../widgets/common.dart';
import 'settings_kit.dart';

/// Settings → Sources: the film and TV sources in the order the player asks them, each with a
/// switch. Drag a row by its handle or use the arrows; the order is saved and synced.
class SourcesTab extends StatelessWidget {
  const SourcesTab({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([AppSettings.sourceOrder, AppSettings.sourcesOff, for (final s in filmSourceAccounts) s.account!.signedIn]),
    builder: (context, _) {
      final list = orderedFilmSources();
      final firstOn = list.indexWhere(filmSourceOn);
      final onCount = list.where(filmSourceOn).length;
      void save(int from, int to) {
        final next = [...list];
        next.insert(to, next.removeAt(from));
        setFilmSourceOrder(next);
      }

      return Column(children: [
        for (final s in filmSourceAccounts) _SourceAccountSection(source: s),
        SettingsSection(
        title: 'Film and TV sources',
        subtitle: 'When a film or episode starts these are asked from the top down, and the first to answer plays. '
            'Drag a row or use the arrows to change the order; switch one off to skip it. Anime has servers of its own.',
        children: [
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            itemCount: list.length,
            // ignore: deprecated_member_use
            onReorder: reorderTo(save),
            proxyDecorator: (child, _, _) => Material(
              color: Colors.transparent,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xFF151826),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: VyseColors.accent.withValues(alpha: .35)),
                  boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 18, offset: Offset(0, 6))],
                ),
                child: child,
              ),
            ),
            itemBuilder: (context, i) => _SourceRow(
              key: ValueKey(list[i].id),
              source: list[i],
              index: i,
              count: list.length,
              first: i == firstOn,
              // the last one on stays on: with none, nothing would play
              locked: onCount == 1 && filmSourceOn(list[i]),
              onMove: (d) => save(i, i + d),
            ),
          ),
          SettingsRow(
            title: 'Default order',
            subtitle: 'The original order, every source on',
            trailing: SettingsButton(
              label: 'Reset',
              icon: Icons.restart_alt_rounded,
              onTap: () {
                AppSettings.sourceOrder.set('');
                AppSettings.sourcesOff.set('');
              },
            ),
          ),
        ],
        ),
      ]);
    },
  );
}

/// Settings → Sources, above the list: the token of a source that needs an account (FebBox's
/// "ui" token). The source checks it; a valid account's token is kept in the keychain, and the
/// source is switched on and put first in the list below.
class _SourceAccountSection extends StatefulWidget {
  const _SourceAccountSection({required this.source});
  final FilmSource source;

  @override
  State<_SourceAccountSection> createState() => _SourceAccountSectionState();
}

class _SourceAccountSectionState extends State<_SourceAccountSection> {
  bool _stale = false; // the source no longer takes the saved token

  SourceAccount get _account => widget.source.account!;
  String get _name => widget.source.name;

  @override
  void initState() {
    super.initState();
    if (_account.signedIn.value && _account.user.value == null) _look();
  }

  /// Whose the saved token is, for the row. (The source not reached: the row says a token is
  /// saved, and no more.)
  Future<void> _look() async {
    try {
      final u = await _account.check();
      if (mounted) setState(() => _stale = u == null);
    } catch (_) {}
  }

  Future<void> _ask() async {
    final u = await showDialog<String>(context: context, builder: (_) => _SourceTokenDialog(source: widget.source));
    if (u == null || !mounted) return;
    setState(() => _stale = false);
    showToast(context, Text('$_name is on and asked first', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.check_circle_rounded);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_account.signedIn, _account.user]),
    builder: (context, _) {
      final on = _account.signedIn.value;
      final u = _account.user.value;
      return SettingsSection(
        title: _name,
        subtitle: _account.about,
        children: [
          SettingsRow(
            title: !on ? _account.tokenName : (_stale ? 'Token not accepted' : (u == null ? 'Token saved' : 'Signed in')),
            subtitle: !on
                ? 'Add it, and $_name is switched on and asked first'
                : _stale
                ? '$_name no longer takes the saved token. Add a new one'
                : (u ?? '$_name is asked with it'),
            trailing: on ? null : SettingsButton(label: 'Add token', icon: Icons.key_rounded, primary: true, onTap: _ask),
            below: !on
                ? null
                : Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      SettingsButton(label: 'Change token', icon: Icons.key_rounded, onTap: _ask),
                      SettingsButton(
                        label: 'Remove',
                        icon: Icons.logout_rounded,
                        danger: true,
                        onTap: () {
                          setState(() => _stale = false);
                          _account.signOut();
                        },
                      ),
                    ],
                  ),
          ),
        ],
      );
    },
  );
}

/// The box a source's token is pasted into. "Check and save" asks the source whose it is: a
/// token it doesn't take stays in the box with the reason under it, and nothing is saved.
class _SourceTokenDialog extends StatefulWidget {
  const _SourceTokenDialog({required this.source});
  final FilmSource source;

  @override
  State<_SourceTokenDialog> createState() => _SourceTokenDialogState();
}

class _SourceTokenDialogState extends State<_SourceTokenDialog> {
  SourceAccount get _account => widget.source.account!;
  String get _name => widget.source.name;

  final _token = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _token.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    final text = _token.text.trim();
    if (_busy || text.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    String? u;
    var problem = "$_name didn't accept that token. Check you copied all of it";
    try {
      u = await signInFilmSource(widget.source, text);
    } catch (_) {
      problem = "Couldn't reach $_name. Try again in a moment";
    }
    if (!mounted) return;
    if (u != null) return Navigator.pop(context, u);
    setState(() {
      _busy = false;
      _error = problem;
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: VyseColors.surface,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    title: Text(_account.tokenName, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _account.howToGet,
            style: TextStyle(color: VyseColors.textDim, height: 1.35),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _token,
            autofocus: true,
            enabled: !_busy,
            autocorrect: false,
            enableSuggestions: false,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _check(),
            cursorColor: VyseColors.accent,
            style: const TextStyle(fontSize: 14),
            decoration: InputDecoration(
              hintText: 'Paste your ${_account.tokenName}',
              hintStyle: TextStyle(color: VyseColors.textFaint, fontSize: 14),
              errorText: _error,
              errorMaxLines: 3,
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Cancel')),
      TextButton(
        onPressed: _busy || _token.text.trim().isEmpty ? null : _check,
        child: Text(_busy ? 'Checking…' : 'Check and save', style: const TextStyle(fontWeight: FontWeight.w700)),
      ),
    ],
  );
}

class _SourceRow extends StatelessWidget {
  const _SourceRow({
    super.key,
    required this.source,
    required this.index,
    required this.count,
    required this.first,
    required this.locked,
    required this.onMove,
  });
  final FilmSource source;
  final int index;
  final int count;
  final bool first;
  final bool locked;
  final ValueChanged<int> onMove;

  @override
  Widget build(BuildContext context) {
    final s = source;
    final on = filmSourceOn(s);
    final ready = filmSourceReady(s); // (a source with an account: only with its token on this device)
    final phone = Layout.isPhone(context);
    final handle = ReorderableDragStartListener(
      index: index,
      child: MouseRegion(
        cursor: SystemMouseCursors.grab,
        child: Padding(
          padding: EdgeInsets.only(right: 10),
          child: Icon(Icons.drag_indicator_rounded, size: 20, color: VyseColors.textFaint),
        ),
      ),
    );
    final badge = AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: 34,
      height: 34,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(9),
        color: on ? VyseColors.accent.withValues(alpha: .16) : VyseColors.ink.withValues(alpha: .06),
      ),
      child: Text(
        '${index + 1}',
        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: on ? VyseColors.accent : VyseColors.textFaint),
      ),
    );
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(s.name, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: on ? VyseColors.text : VyseColors.textDim)),
            if (first) const SettingsKind('Asked first', Icons.bolt_rounded),
            if (s.filmsOnly) const SettingsKind('Films only', Icons.movie_outlined),
            if (s.showsOnly) const SettingsKind('Shows only', Icons.live_tv_rounded),
            if (!ready) const SettingsKind('Needs its token', Icons.key_rounded) else if (!on) const SettingsKind('Off', Icons.block_rounded),
          ],
        ),
        const SizedBox(height: 4),
        Text(s.note, style: TextStyle(fontSize: 12.5, color: VyseColors.textDim, height: 1.35)),
      ],
    );
    final controls = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SettingsIconAction(icon: Icons.arrow_upward_rounded, tooltip: 'Move up', onTap: index == 0 ? null : () => onMove(-1)),
        SettingsIconAction(icon: Icons.arrow_downward_rounded, tooltip: 'Move down', onTap: index == count - 1 ? null : () => onMove(1)),
        const SizedBox(width: 8),
        Tooltip(
          message: !ready ? 'Add its token above first' : (locked ? 'At least one source stays on' : (on ? 'Skip this source' : 'Use this source')),
          child: SettingsSwitch(value: on, onChanged: (v) => locked || !ready ? null : setFilmSourceOn(s, v)),
        ),
      ],
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (index > 0) Divider(height: 1, thickness: 1, color: VyseColors.stroke),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: phone
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [handle, badge, const SizedBox(width: 14), Expanded(child: info)]),
                    const SizedBox(height: 8),
                    Align(alignment: Alignment.centerRight, child: controls),
                  ],
                )
              : Row(children: [handle, badge, const SizedBox(width: 16), Expanded(child: info), const SizedBox(width: 16), controls]),
        ),
      ],
    );
  }
}

