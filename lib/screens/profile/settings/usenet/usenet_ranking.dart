/// Settings → Usenet → your own sorting profile: how releases are ranked, in tiers and by rules.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData, FilteringTextInputFormatter;

import '../../../../core/lean.dart';
import '../../../../core/platform/platform_detector.dart' show PlatformDetector;
import '../../../../core/theme.dart';
import '../../../../data/usenet/usenet_profile_json.dart';
import '../../../../data/usenet/usenet_sources.dart';
import '../../../../widgets/common.dart';
import '../settings_kit.dart';
import 'usenet_kit.dart';

/// A part of the profile editor: its name, what it does, and its controls.
class _UBlock extends StatelessWidget {
  const _UBlock({required this.title, this.subtitle, this.child});
  final String title;
  final String? subtitle;
  final Widget? child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(title, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
      if (subtitle != null) ...[const SizedBox(height: 4), Text(subtitle!, style: TextStyle(fontSize: 12.5, color: VyseColors.textDim, height: 1.35))],
      if (child != null) ...[const SizedBox(height: 10), child!],
    ],
  );
}

/// One of several to pick together (a language, a resolution).
class _UChip extends StatelessWidget {
  const _UChip({required this.label, required this.on, required this.onTap});
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    builder: (context, hovered, _) => AnimatedContainer(
      duration: Lean.time(const Duration(milliseconds: 160)),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: on ? VyseColors.accent.withValues(alpha: .18) : Colors.white.withValues(alpha: hovered ? .09 : .05),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: on ? VyseColors.accent.withValues(alpha: .55) : VyseColors.stroke),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (on) ...[Icon(Icons.check_rounded, size: 14, color: VyseColors.accent), const SizedBox(width: 5)],
          Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: on ? VyseColors.text : VyseColors.textDim)),
        ],
      ),
    ),
  );
}

/// A numbered line in one of the profile's lists: what it is (pressed to change it, when it
/// can be), and its buttons, beside it or under it when narrow.
class _UListRow extends StatelessWidget {
  const _UListRow({required this.number, required this.title, required this.actions, this.subtitle, this.onTap});
  final int number;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final badge = Container(
      width: 30,
      height: 30,
      alignment: Alignment.center,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), color: VyseColors.accent.withValues(alpha: .16)),
      child: Text('$number', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: VyseColors.accent)),
    );
    Widget words(bool hovered) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: hovered ? .06 : 0), borderRadius: BorderRadius.circular(8)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          if (subtitle != null) ...[
            const SizedBox(height: 2),
            Text(subtitle!, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: VyseColors.textDim, height: 1.3)),
          ],
        ],
      ),
    );
    final main = onTap == null ? words(false) : Pressable(onTap: onTap, builder: (context, hovered, _) => words(hovered));
    final buttons = Wrap(spacing: 2, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: actions);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: LayoutBuilder(
        builder: (context, c) => c.maxWidth < 500
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [badge, const SizedBox(width: 6), Expanded(child: main)]),
                  const SizedBox(height: 4),
                  Align(alignment: Alignment.centerRight, child: buttons),
                ],
              )
            : Row(children: [badge, const SizedBox(width: 6), Expanded(child: main), const SizedBox(width: 8), buttons]),
      ),
    );
  }
}

String _usenetGb(num v) => v == 0 ? 'No preference' : '${v == v.roundToDouble() ? v.toInt() : v.toStringAsFixed(1)} GB';

/// Your own sorting profile: languages, sizes, how results are sorted, quality tiers and rules.
/// Answers the profile to save, or null when left.
class UsenetRankingEditor extends StatefulWidget {
  const UsenetRankingEditor({super.key, required this.initial, required this.fresh});
  final Map<String, Object?> initial;

  /// No profile was saved yet: offer a start.
  final bool fresh;

  @override
  State<UsenetRankingEditor> createState() => _URankingEditorState();
}

class _URankingEditorState extends State<UsenetRankingEditor> {
  late Map<String, dynamic> _p = _own(widget.initial);
  late final _name = TextEditingController(text: '${_p['name']}');
  String? _error;
  String? _note;
  bool _noteBad = false;

  /// A copy of [p] of our own to change (plain JSON: lists and maps that can grow).
  static Map<String, dynamic> _own(Map<String, Object?> p) => jsonDecode(jsonEncode(UsenetProfileJson.normalize(p))) as Map<String, dynamic>;

  List<dynamic> get _tiers => _p['tiers'] as List<dynamic>;
  List<dynamic> get _sort => _p['sort'] as List<dynamic>;
  List<dynamic> get _rules => _p['rules'] as List<dynamic>;
  List<dynamic> get _langs => _p['preferredLanguages'] as List<dynamic>;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _set(void Function() change) => setState(() {
    change();
    _error = null;
  });

  void _start(Map<String, Object?> p) => setState(() {
    _p = _own(p);
    _name.text = '${_p['name']}';
    _error = null;
  });

  Map<String, Object?> get _current => UsenetProfileJson.normalize({..._p, 'name': _name.text.trim()});

  bool _sorts(String key) => _sort.any((e) => (e as Map)['key'] == key);

  /// A score rule needs Rule score in the sorting: it goes second when it isn't there.
  void _scoreKey(Map rule) {
    if (rule['action'] == 'BOOST' && !_sorts('SCORE')) _sort.insert(_sort.isEmpty ? 0 : 1, {'key': 'SCORE', 'descending': true});
  }

  Future<void> _pickNum(String title, String key, List<num> choices, String Function(num) label) async {
    final current = _p[key] as num;
    final options = [...choices];
    if (!options.contains(current)) {
      options
        ..add(current)
        ..sort();
    }
    final r = await pickUsenetOption<num>(context, title: title, options: [for (final v in options) (v, label(v))], current: current);
    if (r != null) _set(() => _p[key] = r.$1);
  }

  Future<Map<String, dynamic>?> _editTier(Map tier) => showUsenetSheet<Map<String, dynamic>>(context, _UTierEditor(tier: tier));

  Future<Map<String, dynamic>?> _editRule(Map rule) => showUsenetSheet<Map<String, dynamic>>(context, _URuleEditor(rule: rule), maxWidth: 640);

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: UsenetProfileJson.export(_current)));
    if (!mounted) return;
    setState(() {
      _note = 'Copied. Paste it into VyseTV on another device, or keep it somewhere safe.';
      _noteBad = false;
    });
  }

  Future<void> _paste() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    final r = UsenetProfileJson.parse(d?.text ?? '');
    if (!mounted) return;
    if (r.profile == null) {
      setState(() {
        _note = r.problem;
        _noteBad = true;
      });
      return;
    }
    _start(r.profile!);
    setState(() {
      _note = 'Pasted. Look it over, then Save to use it.';
      _noteBad = false;
    });
  }

  void _save() {
    final p = _current;
    final bad = UsenetProfileJson.problem(p);
    if (bad != null) {
      setState(() => _error = bad);
      return;
    }
    Navigator.of(context).pop(p);
  }

  String _tierText(Map t) {
    final res = [for (final r in t['resolutions'] as List) UsenetProfileJson.resolutionLabel((r as num).toInt())];
    final q = [for (final x in t['qualities'] as List) UsenetProfileJson.qualityLabels[x] ?? '$x'];
    return '${res.isEmpty ? 'Any resolution' : res.join(', ')} · ${q.isEmpty ? 'any quality' : q.join(', ')}';
  }

  String _ruleTitle(Map r) {
    final what = switch (r['action']) {
      'EXCLUDE' => 'Exclude matches',
      'REQUIRE' => 'Require matches',
      _ => 'Score: ${(r['score'] as num).toInt()}',
    };
    return '${r['name']} · $what${r['enabled'] == false ? ' · Off' : ''}';
  }

  String _ruleText(Map r) => [
    for (final c in r['conditions'] as List)
      '${UsenetProfileJson.fieldLabels[(c as Map)['field']] ?? c['field']} ${(UsenetProfileJson.operatorLabels[c['operator']] ?? '${c['operator']}').toLowerCase()} ${c['value']}',
  ].join(r['matchAny'] == true ? ', or ' : ', and ');

  Widget _move(List<dynamic> list, int i) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      SettingsIconAction(icon: Icons.arrow_upward_rounded, tooltip: 'Move up', onTap: i == 0 ? null : () => _set(() => list.insert(i - 1, list.removeAt(i)))),
      SettingsIconAction(icon: Icons.arrow_downward_rounded, tooltip: 'Move down', onTap: i == list.length - 1 ? null : () => _set(() => list.insert(i + 1, list.removeAt(i)))),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final tv = PlatformDetector.isTV();
    final top = (_p['topPerBucket'] as num).toInt();
    final unused = UsenetProfileJson.sortKeys.where((k) => !_sorts(k)).toList();
    final codes = [...UsenetSources.languages, for (final l in _langs) if (!UsenetSources.languages.contains(l)) '$l'];
    return UsenetSheetBody(
      title: 'Your own sorting profile',
      subtitle: 'How built-in Usenet results are ordered while this is the sorting profile. Other sources keep their own order.',
      fields: [
        if (widget.fresh)
          _UBlock(
            title: 'Start from',
            subtitle: 'Balanced has quality tiers and trusted release groups to build on.',
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                SettingsButton(label: 'Balanced', icon: Icons.auto_awesome_rounded, onTap: () => _start(UsenetProfileJson.balanced())),
                SettingsButton(label: 'An empty profile', onTap: () => _start(UsenetProfileJson.empty())),
              ],
            ),
          ),
        UsenetField(controller: _name, label: 'Profile name', hint: 'My profile', maxLength: 80, last: true),
        _UBlock(
          title: 'Preferred languages',
          subtitle: 'In the order picked: releases labelled with these audio languages come first wherever Preferred language is in the sorting. Unlabelled releases stay.',
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final code in codes)
                _UChip(
                  label: _langs.contains(code) ? '${_langs.indexOf(code) + 1}. ${UsenetProfileJson.languageLabel(code)}' : UsenetProfileJson.languageLabel(code),
                  on: _langs.contains(code),
                  onTap: () => _set(() {
                    if (!_langs.remove(code) && _langs.length < 24) _langs.add(code);
                  }),
                ),
            ],
          ),
        ),
        _UBlock(
          title: 'Preferred size',
          subtitle: 'A preference, not a filter: larger releases stay, below. A season pack counts per episode when that is known; an unknown size stays eligible.',
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              UsenetPick(
                value: 'Films: ${_usenetGb(_p['preferredMovieSizeGb'] as num)}',
                onTap: () => _pickNum('Preferred film size', 'preferredMovieSizeGb', const [0, 4, 8, 12, 15, 20, 30, 40, 50, 60, 80, 100], _usenetGb),
              ),
              UsenetPick(
                value: 'Episodes: ${_usenetGb(_p['preferredEpisodeSizeGb'] as num)}',
                onTap: () => _pickNum('Preferred episode size', 'preferredEpisodeSizeGb', const [0, .5, 1, 1.5, 2, 3, 4, 5, 8, 10, 15], _usenetGb),
              ),
            ],
          ),
        ),
        _UBlock(
          title: 'Top results per category',
          subtitle: 'Keeps this many results of each resolution and quality near the top; the rest follow, still there. 0 keeps the strict order.',
          child: Align(
            alignment: Alignment.centerLeft,
            child: UsenetPick(
              value: top == 0 ? 'Strict order' : '$top',
              onTap: () => _pickNum('Top results per category', 'topPerBucket', [for (var n = 0; n <= 20; n++) n], (v) => v == 0 ? '0 (strict order)' : '${v.toInt()}'),
            ),
          ),
        ),
        _UBlock(
          title: 'Sorting priorities',
          subtitle: 'Applied from the top down. Put Rule score above Quality tier to let strong rules outweigh a tier. Releases known to fail always stay below.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < _sort.length; i++)
                () {
                  final e = _sort[i] as Map;
                  final key = '${e['key']}';
                  final desc = e['descending'] != false;
                  return _UListRow(
                    number: i + 1,
                    title: UsenetProfileJson.keyLabels[key] ?? key,
                    actions: [
                      SettingsButton(label: UsenetProfileJson.directionLabel(key, desc), icon: desc ? Icons.south_rounded : Icons.north_rounded, onTap: () => _set(() => e['descending'] = !desc)),
                      _move(_sort, i),
                      SettingsIconAction(icon: Icons.close_rounded, tooltip: 'Remove', danger: true, onTap: _sort.length == 1 ? null : () => _set(() => _sort.removeAt(i))),
                    ],
                  );
                }(),
              if (unused.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: SettingsButton(label: 'Add priority', icon: Icons.add_rounded, onTap: () => _set(() => _sort.add({'key': unused.first, 'descending': true}))),
                  ),
                ),
            ],
          ),
        ),
        _UBlock(
          title: 'Quality tiers',
          subtitle: 'The first tier a release matches is its tier. No resolutions or qualities picked matches any. Releases in no tier stay, below the named ones.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < _tiers.length; i++)
                _UListRow(
                  number: i + 1,
                  title: '${(_tiers[i] as Map)['name']}',
                  subtitle: _tierText(_tiers[i] as Map),
                  onTap: () async {
                    final t = await _editTier(_tiers[i] as Map);
                    if (t != null) _set(() => _tiers[i] = t);
                  },
                  actions: [
                    _move(_tiers, i),
                    SettingsIconAction(icon: Icons.close_rounded, tooltip: 'Remove', danger: true, onTap: () => _set(() => _tiers.removeAt(i))),
                  ],
                ),
              if (_tiers.length < 24)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: SettingsButton(
                      label: 'Add tier',
                      icon: Icons.add_rounded,
                      onTap: () async {
                        final t = await _editTier(UsenetProfileJson.newTier());
                        if (t == null) return;
                        _set(() {
                          _tiers.add(t);
                          if (!_sorts('TIER')) _sort.insert(0, {'key': 'TIER', 'descending': true});
                        });
                      },
                    ),
                  ),
                ),
            ],
          ),
        ),
        _UBlock(
          title: 'Rules',
          subtitle:
              'Every matching score rule adds its points. Require and Exclude are filters; a minimum remaining count applies one only when enough releases are left. '
              'Rules read release names and what indexers say, not the video itself.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < _rules.length; i++)
                _UListRow(
                  number: i + 1,
                  title: _ruleTitle(_rules[i] as Map),
                  subtitle: _ruleText(_rules[i] as Map),
                  onTap: () async {
                    final r = await _editRule(_rules[i] as Map);
                    if (r == null) return;
                    _set(() {
                      _rules[i] = r;
                      _scoreKey(r);
                    });
                  },
                  actions: [
                    _move(_rules, i),
                    SettingsIconAction(icon: Icons.close_rounded, tooltip: 'Remove', danger: true, onTap: () => _set(() => _rules.removeAt(i))),
                  ],
                ),
              if (_rules.length < 80)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: SettingsButton(
                      label: 'Add rule',
                      icon: Icons.add_rounded,
                      onTap: () async {
                        final r = await _editRule(UsenetProfileJson.newRule());
                        if (r == null) return;
                        _set(() {
                          _rules.add(r);
                          _scoreKey(r);
                        });
                      },
                    ),
                  ),
                ),
            ],
          ),
        ),
        _UBlock(
          title: 'Copy and paste',
          subtitle: tv
              ? 'To bring in a profile copied elsewhere, paste it on your phone: Edit on your phone, then Usenet.'
              : 'Share this profile, or bring in one copied from VyseTV elsewhere. A profile holds no passwords or API keys.',
          child: tv
              ? null
              : Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    SettingsButton(label: 'Copy', icon: Icons.copy_rounded, onTap: _copy),
                    SettingsButton(label: 'Paste', icon: Icons.content_paste_rounded, onTap: _paste),
                  ],
                ),
        ),
      ],
      footer: [
        if (_note != null) UsenetMessage(_note!, bad: _noteBad, good: !_noteBad),
        if (_error != null) UsenetMessage(_error!, bad: true),
      ],
      actions: [
        SettingsButton(label: 'Cancel', onTap: () => Navigator.of(context).pop()),
        SettingsButton(label: 'Save', icon: Icons.check_rounded, primary: true, onTap: _save),
      ],
    );
  }
}

/// A quality tier: its name, and the resolutions and qualities that belong to it.
class _UTierEditor extends StatefulWidget {
  const _UTierEditor({required this.tier});
  final Map tier;

  @override
  State<_UTierEditor> createState() => _UTierEditorState();
}

class _UTierEditorState extends State<_UTierEditor> {
  late final _name = TextEditingController(text: '${widget.tier['name'] ?? ''}');
  late final _res = <int>{for (final r in widget.tier['resolutions'] as List? ?? const []) (r as num).toInt()};
  late final _q = <String>{for (final q in widget.tier['qualities'] as List? ?? const []) '$q'};
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _done() {
    final t = <String, dynamic>{
      'name': _name.text.trim(),
      'resolutions': [for (final r in UsenetProfileJson.resolutions) if (_res.contains(r)) r],
      'qualities': [for (final q in UsenetProfileJson.qualities) if (_q.contains(q)) q],
    };
    final bad = UsenetProfileJson.tierProblem(t);
    if (bad != null) {
      setState(() => _error = bad);
      return;
    }
    Navigator.of(context).pop(t);
  }

  @override
  Widget build(BuildContext context) => UsenetSheetBody(
    title: 'Quality tier',
    subtitle: 'A release whose resolution and quality are among those picked here is in this tier. Pick none of one kind to match any.',
    fields: [
      UsenetField(controller: _name, label: 'Tier name', hint: '4K remux', maxLength: 80, last: true),
      _UBlock(
        title: 'Resolutions',
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final r in UsenetProfileJson.resolutions)
              _UChip(label: UsenetProfileJson.resolutionLabel(r), on: _res.contains(r), onTap: () => setState(() => _res.contains(r) ? _res.remove(r) : _res.add(r))),
          ],
        ),
      ),
      _UBlock(
        title: 'Qualities',
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final q in UsenetProfileJson.qualities)
              _UChip(label: UsenetProfileJson.qualityLabels[q]!, on: _q.contains(q), onTap: () => setState(() => _q.contains(q) ? _q.remove(q) : _q.add(q))),
          ],
        ),
      ),
    ],
    footer: [if (_error != null) UsenetMessage(_error!, bad: true)],
    actions: [
      SettingsButton(label: 'Cancel', onTap: () => Navigator.of(context).pop()),
      SettingsButton(label: 'Done', icon: Icons.check_rounded, primary: true, onTap: _done),
    ],
  );
}

/// A condition being edited: what it looks at, how, and the value.
class _UCondition {
  _UCondition(this.field, this.op, String value) : value = TextEditingController(text: value);
  String field;
  String op;
  final TextEditingController value;
}

/// A rule: its name, what it does (adds a score, or keeps out or keeps only what matches), and
/// its conditions.
class _URuleEditor extends StatefulWidget {
  const _URuleEditor({required this.rule});
  final Map rule;

  @override
  State<_URuleEditor> createState() => _URuleEditorState();
}

class _URuleEditorState extends State<_URuleEditor> {
  late final _name = TextEditingController(text: '${widget.rule['name'] ?? ''}');
  late bool _enabled = widget.rule['enabled'] != false;
  late String _action = UsenetProfileJson.actions.contains(widget.rule['action']) ? widget.rule['action'] as String : 'BOOST';
  late final _score = TextEditingController(text: '${(widget.rule['score'] as num? ?? 100).toInt()}');
  late final _minimum = TextEditingController(text: '${(widget.rule['minimumRemaining'] as num? ?? 0).toInt()}');
  late bool _any = widget.rule['matchAny'] == true;
  late final _conditions = <_UCondition>[
    for (final c in widget.rule['conditions'] as List? ?? const [])
      _UCondition('${(c as Map)['field'] ?? 'TITLE'}', '${c['operator'] ?? 'CONTAINS'}', '${c['value'] ?? ''}'),
  ];
  String? _error;

  @override
  void initState() {
    super.initState();
    if (_conditions.isEmpty) _conditions.add(_UCondition('TITLE', 'CONTAINS', ''));
  }

  @override
  void dispose() {
    _name.dispose();
    _score.dispose();
    _minimum.dispose();
    for (final c in _conditions) {
      c.value.dispose();
    }
    super.dispose();
  }

  static String _hint(String field) => switch (field) {
    'TITLE' => 'Part of the name, like REPACK',
    'GROUP' => 'NTb, FLUX',
    'QUALITY' => 'REMUX, BLURAY',
    'RESOLUTION' => '1080',
    'CODEC' => 'HEVC, AV1',
    'VISUAL' => 'HDR, DV',
    'AUDIO' => 'ATMOS, TRUEHD',
    'LANGUAGE' => 'en, ja',
    'INDEXER' => "An indexer's name",
    'SIZE_GB' => '20',
    'AGE_DAYS' => '30',
    'MEDIA_TYPE' => 'movie or series',
    _ => '',
  };

  Future<void> _pickField(_UCondition c) async {
    final r = await pickUsenetOption<String>(context, title: 'Looks at', options: [for (final f in UsenetProfileJson.fields) (f, UsenetProfileJson.fieldLabels[f]!)], current: c.field);
    if (r == null || r.$1 == c.field || !mounted) return;
    // a new field starts over: numbers from at least 0, the rest from "is one of"
    final numeric = UsenetProfileJson.numericFields.contains(r.$1);
    setState(() {
      c.field = r.$1;
      c.op = numeric ? 'AT_LEAST' : 'IS';
      c.value.text = numeric ? '0' : '';
      _error = null;
    });
  }

  Future<void> _pickOperator(_UCondition c) async {
    final r = await pickUsenetOption<String>(
      context,
      title: 'How it compares',
      options: [for (final o in UsenetProfileJson.operatorsFor(c.field)) (o, UsenetProfileJson.operatorLabels[o]!)],
      current: c.op,
    );
    if (r != null && mounted) setState(() => c.op = r.$1);
  }

  void _done() {
    final score = int.tryParse(_score.text.trim());
    final minimum = int.tryParse(_minimum.text.trim());
    if (_action == 'BOOST' && (score == null || score < -10000 || score > 10000)) {
      setState(() => _error = 'The score is a whole number from -10000 to 10000.');
      return;
    }
    if (_action != 'BOOST' && (minimum == null || minimum < 0 || minimum > 200)) {
      setState(() => _error = 'The minimum remaining is a whole number from 0 to 200.');
      return;
    }
    final r = <String, dynamic>{
      'name': _name.text.trim(),
      'enabled': _enabled,
      'action': _action,
      'score': _action == 'BOOST' ? score : (widget.rule['score'] as num? ?? 100).toInt(),
      'matchAny': _any,
      'conditions': [
        for (final c in _conditions) {'field': c.field, 'operator': c.op, 'value': c.op == 'MATCHES' ? c.value.text : c.value.text.trim()},
      ],
      'minimumRemaining': _action == 'BOOST' ? (widget.rule['minimumRemaining'] as num? ?? 0).toInt() : minimum,
    };
    final bad = UsenetProfileJson.ruleProblem(r);
    if (bad != null) {
      setState(() => _error = bad);
      return;
    }
    Navigator.of(context).pop(r);
  }

  @override
  Widget build(BuildContext context) {
    final digits = [FilteringTextInputFormatter.digitsOnly];
    return UsenetSheetBody(
      title: 'Rule',
      subtitle: 'Releases it matches get its score, are kept out, or are the only ones kept.',
      fields: [
        UsenetField(controller: _name, label: 'Rule name', hint: 'Prefer my favourite group', maxLength: 80),
        Row(
          children: [
            const Expanded(child: Text('On', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700))),
            SettingsSwitch(value: _enabled, onChanged: (v) => setState(() => _enabled = v)),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            UsenetPick(
              value: UsenetProfileJson.actionLabels[_action]!,
              onTap: () async {
                final r = await pickUsenetOption<String>(context, title: 'What it does', options: [for (final a in UsenetProfileJson.actions) (a, UsenetProfileJson.actionLabels[a]!)], current: _action);
                if (r != null && mounted) setState(() => _action = r.$1);
              },
            ),
            UsenetPick(
              value: _any ? 'Match any condition' : 'Match all conditions',
              onTap: () async {
                final r = await pickUsenetOption<bool>(context, title: 'Conditions', options: const [(false, 'Match all conditions'), (true, 'Match any condition')], current: _any);
                if (r != null && mounted) setState(() => _any = r.$1);
              },
            ),
          ],
        ),
        if (_action == 'BOOST')
          UsenetField(
            controller: _score,
            label: 'Score',
            hint: '100',
            keyboard: const TextInputType.numberWithOptions(signed: true),
            formatters: [FilteringTextInputFormatter.allow(RegExp(r'^-?\d{0,5}'))],
          )
        else ...[
          UsenetField(controller: _minimum, label: 'Minimum remaining results', hint: '0', keyboard: TextInputType.number, formatters: digits, maxLength: 3),
          Text(
            '0 applies the filter strictly. Higher keeps what there is when filtering would leave fewer releases than this. Releases known to fail never count.',
            style: TextStyle(fontSize: 12.5, color: VyseColors.textDim, height: 1.35),
          ),
        ],
        for (final (i, c) in _conditions.indexed)
          Container(
            key: ObjectKey(c),
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 12),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .03), borderRadius: BorderRadius.circular(12), border: Border.all(color: VyseColors.stroke)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: Text('Condition ${i + 1}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: VyseColors.textDim))),
                    if (_conditions.length > 1)
                      SettingsIconAction(
                        icon: Icons.close_rounded,
                        tooltip: 'Remove this condition',
                        danger: true,
                        onTap: () {
                          final gone = _conditions[i];
                          setState(() {
                            _conditions.removeAt(i);
                            _error = null;
                          });
                          // its box lets go of it in the next frame
                          WidgetsBinding.instance.addPostFrameCallback((_) => gone.value.dispose());
                        },
                      )
                    else
                      const SizedBox(height: 34),
                  ],
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    UsenetPick(value: UsenetProfileJson.fieldLabels[c.field] ?? c.field, onTap: () => _pickField(c)),
                    UsenetPick(value: UsenetProfileJson.operatorLabels[c.op] ?? c.op, onTap: () => _pickOperator(c)),
                  ],
                ),
                const SizedBox(height: 10),
                UsenetField(
                  controller: c.value,
                  label: 'Value',
                  hint: _hint(c.field),
                  keyboard: c.op == 'AT_LEAST' || c.op == 'AT_MOST' ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
                  maxLength: c.op == 'MATCHES' ? 256 : 512,
                ),
              ],
            ),
          ),
        if (_conditions.length < 8)
          Align(
            alignment: Alignment.centerLeft,
            child: SettingsButton(
              label: 'Add condition',
              icon: Icons.add_rounded,
              onTap: () => setState(() {
                final c = UsenetProfileJson.newCondition();
                _conditions.add(_UCondition('${c['field']}', '${c['operator']}', '${c['value']}'));
              }),
            ),
          ),
        Text(UsenetProfileJson.valuesHint, style: TextStyle(fontSize: 12.5, color: VyseColors.textDim, height: 1.4)),
      ],
      footer: [if (_error != null) UsenetMessage(_error!, bad: true)],
      actions: [
        SettingsButton(label: 'Cancel', onTap: () => Navigator.of(context).pop()),
        SettingsButton(label: 'Done', icon: Icons.check_rounded, primary: true, onTap: _done),
      ],
    );
  }
}
