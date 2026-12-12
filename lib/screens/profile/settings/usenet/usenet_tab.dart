/// Settings → Usenet: built-in Usenet, VyseTV's own source of Usenet releases. Your Newznab
/// indexers are searched from this device, and what they find plays straight from your NNTP
/// providers through the Usenet engine (lib/data/usenet). The master switch is the built-in
/// Usenet addon's own on and off (Settings → Addons shows the same one). Providers, indexers,
/// filters and sorting are kept in the keychain (UsenetSourcesStore); the engine's settings are
/// this device's (AppSettings.usenet*). Every change is saved as it is made.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/platform/platform_detector.dart' show PlatformDetector;
import '../../../../core/theme.dart';
import '../../../../data/app_settings.dart';
import '../../../../data/phone_edit/phone_session.dart';
import '../../../../data/sources/addons.dart';
import '../../../../data/usenet/newznab.dart' show Newznab;
import '../../../../data/usenet/usenet_engine.dart' show UsenetEngine;
import '../../../../data/usenet/usenet_play.dart' show UsenetPlay;
import '../../../../data/usenet/usenet_profile_json.dart';
import '../../../../data/usenet/usenet_sources.dart';
import '../../../../widgets/common.dart';
import '../../phone_edit_dialog.dart';
import '../settings_kit.dart';
import 'usenet_editors.dart';
import 'usenet_kit.dart';
import 'usenet_ranking.dart';
import 'usenet_stats_view.dart' show UsenetDiagnosticsCard, UsenetStatisticsSection;
import 'usenet_tuner_dialog.dart' show showConnectionTuner;

/// Whether built-in Usenet is on: the built-in addon's own switch.
bool get _usenetOn => Addons.list.value.where((a) => a.manifestUrl == Addon.usenet.manifestUrl).firstOrNull?.enabled ?? false;

/// Turns built-in Usenet on or off, here or in Settings → Addons. The first time it goes on, a
/// notice says what using your own indexers and providers from this device means: Cancel leaves
/// it off (and the notice comes again next time). Turning it off never asks.
Future<void> _setUsenetOn(BuildContext context, bool on) async {
  if (!on) {
    Addons.setEnabled(Addon.usenet, false);
    return;
  }
  await UsenetSourcesStore.load();
  if (!UsenetSourcesStore.current.value.firstUseAccepted) {
    if (!context.mounted) return;
    final yes = await showDialog<bool>(context: context, builder: (_) => const _UsenetNotice()) ?? false;
    if (!yes) return;
    final problem = await storeUsenet(UsenetSourcesStore.current.value.copyWith(firstUseAccepted: true), own: true);
    if (problem != null) {
      if (context.mounted) showToast(context, Text(problem, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.error_outline_rounded);
      return;
    }
  }
  Addons.setEnabled(Addon.usenet, true);
}

/// Settings → Addons: the built-in Usenet row's switch goes through [_setUsenetOn] (the notice);
/// every other addon's is set as it is.
void setAddonOn(BuildContext context, Addon a, bool on) {
  if (a.manifestUrl == Addon.usenet.manifestUrl) {
    unawaited(_setUsenetOn(context, on));
  } else {
    Addons.setEnabled(a, on);
  }
}

/// The notice shown before built-in Usenet is first turned on. True: Turn on.
class _UsenetNotice extends StatelessWidget {
  const _UsenetNotice();

  static const _points = [
    "Your indexers and providers see this device's IP address, as they would with any other app you use at home.",
    'API keys and logins stay on this device, in its keychain. They never go to your VyseTV account.',
    'Every search uses API hits on each indexer that is on. Give indexers with low limits a lower priority, and turn on Search lower priorities only as fallback.',
    'Each indexer and provider still applies its own rules and limits.',
  ];

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: VyseColors.surface,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    title: const Text('Built-in Usenet', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
    content: SizedBox(
      width: 460,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              "VyseTV connects to your indexers and Usenet providers straight from this device, with your own accounts. Nothing goes through a VyseTV server or anyone else's.",
              style: TextStyle(fontSize: 14, color: VyseColors.text, height: 1.4),
            ),
            const SizedBox(height: 6),
            for (final p in _points)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 5,
                      height: 5,
                      margin: const EdgeInsets.only(top: 8),
                      decoration: BoxDecoration(color: VyseColors.accent, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Text(p, style: TextStyle(fontSize: 13.5, color: VyseColors.textDim, height: 1.4))),
                  ],
                ),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
      TextButton(
        onPressed: () => Navigator.pop(context, true),
        child: Text('Turn on', style: TextStyle(fontWeight: FontWeight.w800, color: VyseColors.accent)),
      ),
    ],
  );
}

/// Settings → Addons, under the built-in Usenet row: what it still needs before it can search.
class UsenetAddonNote extends StatefulWidget {
  const UsenetAddonNote({super.key, required this.on});
  final bool on;

  @override
  State<UsenetAddonNote> createState() => _UsenetAddonNoteState();
}

class _UsenetAddonNoteState extends State<UsenetAddonNote> {
  @override
  void initState() {
    super.initState();
    UsenetSourcesStore.load();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<UsenetSources>(
    valueListenable: UsenetSourcesStore.current,
    builder: (context, s, _) {
      final text = !s.configured
          ? 'Add a provider and an indexer in Settings > Usenet to use it.'
          : (widget.on && !s.usable ? 'Turn on at least one provider and one indexer in Settings > Usenet to search.' : null);
      if (text == null) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(text, style: TextStyle(fontSize: 12.5, color: widget.on ? usenetCaution : VyseColors.textDim, height: 1.35)),
      );
    },
  );
}

/// Settings → Usenet.
class UsenetTab extends StatefulWidget {
  const UsenetTab({super.key});

  @override
  State<UsenetTab> createState() => _UsenetTabState();
}

class _UsenetTabState extends State<UsenetTab> {
  /// Which sections are open, kept while VyseTV runs. Closed at first, but for providers and
  /// indexers while there are none: what still has to be set up opens by itself.
  static final _open = <String, bool>{};
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    Addons.start();
    UsenetSourcesStore.load().then((_) {
      if (!mounted) return;
      final s = UsenetSourcesStore.current.value;
      _open.putIfAbsent('providers', () => s.providers.isEmpty);
      _open.putIfAbsent('indexers', () => s.indexers.isEmpty);
      setState(() => _loaded = true);
    });
  }

  bool _isOpen(String id) => _open[id] ?? false;
  void _flip(String id) => setState(() => _open[id] = !_isOpen(id));

  UsenetSources get _now => UsenetSourcesStore.current.value;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([UsenetSourcesStore.current, Addons.list, usenetSaveError]),
    builder: (context, _) {
      final s = _now;
      final error = usenetSaveError.value;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!UsenetEngine.supported)
            const UsenetBanner(
              icon: Icons.info_outline_rounded,
              text: "This device can't run the Usenet engine, so Usenet releases don't play here. Your providers and indexers are kept all the same.",
            ),
          if (!_loaded)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(child: SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2))),
            )
          else if (UsenetSourcesStore.unreadable)
            const UsenetBanner(
              bad: true,
              icon: Icons.error_outline_rounded,
              text: "Your Usenet sources couldn't be read from this device's keychain, so they can't be shown or changed. Restart VyseTV and try again.",
            )
          else ...[
            _master(context, s),
            _providers(context, s),
            _indexers(context, s),
            _search(context, s),
          ],
          if (error != null) UsenetBanner(bad: true, icon: Icons.error_outline_rounded, text: error),
          _playback(context),
          _diagnostics(),
        ],
      );
    },
  );

  // ── built-in Usenet on or off ──

  Widget _master(BuildContext context, UsenetSources s) {
    final on = _usenetOn;
    return UsenetCard(
      title: 'Built-in Usenet',
      subtitle: 'Your own Newznab indexers find releases, and your own Usenet providers play them, straight from this device.',
      children: [
        UsenetRow(
          title: 'Search built-in indexers',
          subtitle:
              "Usenet results show with your addons' sources (with Streaming mode off). Logins and API keys stay in this device's keychain and never go to your VyseTV account.",
          trailing: SettingsSwitch(value: on, onChanged: (v) => unawaited(_setUsenetOn(context, v))),
        ),
        if (on && !s.usable) const UsenetWarn('Add and turn on at least one provider and one indexer to search.'),
        if (PlatformDetector.isTV() && PhoneSession.available)
          UsenetRow(
            title: 'Set up from your phone',
            subtitle: 'Type server addresses, passwords and API keys on your phone instead of with the remote.',
            control: SettingsButton(label: 'Edit on your phone', icon: Icons.qr_code_2_rounded, onTap: () => showPhoneEditDialog(context)),
          ),
      ],
    );
  }

  // ── providers ──

  Widget _providers(BuildContext context, UsenetSources s) {
    final n = s.providers.length, on = s.providers.where((p) => p.enabled).length;
    return UsenetFold(
      icon: Icons.dns_outlined,
      title: 'NNTP providers',
      summary: n == 0 ? 'None added yet' : '$n ${n == 1 ? 'provider' : 'providers'}, $on on',
      open: _isOpen('providers'),
      onToggle: () => _flip('providers'),
      children: [
        for (final (i, p) in s.providers.indexed)
          UsenetSourceRow(
            title: p.name,
            subtitle: '${i + 1}. ${p.host}:${p.port} • ${p.connections} ${p.connections == 1 ? 'connection' : 'connections'} • Priority ${p.priority}',
            on: p.enabled,
            onTap: () => _providerOptions(context, p),
          ),
        if (n < UsenetSources.maxProviders)
          UsenetAddRow(title: 'Add NNTP provider', subtitle: usenetProviderHint, onTap: () => _editProvider(context, null))
        else
          const UsenetWarn('That is as many providers as there can be (64).'),
      ],
    );
  }

  Future<void> _editProvider(BuildContext context, UsenetProvider? p) async {
    final r = await showUsenetSheet<UsenetEditorExit>(context, UsenetProviderEditor(provider: p));
    if (r == UsenetEditorExit.phone && context.mounted) await showPhoneEditDialog(context);
  }

  Future<void> _providerOptions(BuildContext context, UsenetProvider p) async {
    final list = _now.providers;
    final i = list.indexWhere((x) => x.id == p.id);
    if (i < 0) return;
    final a = await showDialog<UsenetSourceAction>(
      context: context,
      builder: (_) => UsenetSourceOptions(
        name: p.name,
        priority: p.priority,
        enabled: p.enabled,
        canUp: i > 0 && list[i - 1].priority == p.priority,
        canDown: i + 1 < list.length && list[i + 1].priority == p.priority,
        tune: true,
      ),
    );
    if (a == null || !context.mounted) return;
    UsenetProvider? saved() => _now.providers.where((x) => x.id == p.id).firstOrNull;
    List<UsenetProvider> changed(UsenetProvider Function(UsenetProvider) f) => [for (final x in _now.providers) x.id == p.id ? f(x) : x];
    switch (a) {
      case UsenetSourceAction.edit:
        final now = saved();
        if (now != null) await _editProvider(context, now);
      case UsenetSourceAction.priority:
        final r = await pickUsenetOption<int>(context, title: 'Priority', subtitle: usenetProviderHint, options: usenetPriorities, current: p.priority);
        if (r != null) await storeUsenet(_now.copyWith(providers: changed((x) => x.copyWith(priority: r.$1))));
      case UsenetSourceAction.tune:
        // the saved provider is measured, never what an editor holds
        final now = saved();
        if (now == null) return;
        // (Apply saves the port, the encryption and the connections it found itself)
        await showConnectionTuner(context, now);
      case UsenetSourceAction.toggle:
        await storeUsenet(_now.copyWith(providers: changed((x) => x.copyWith(enabled: !x.enabled))));
      case UsenetSourceAction.up || UsenetSourceAction.down:
        final l = [..._now.providers];
        final at = l.indexWhere((x) => x.id == p.id);
        final to = at + (a == UsenetSourceAction.up ? -1 : 1);
        if (at < 0 || to < 0 || to >= l.length || l[to].priority != l[at].priority) return;
        l.insert(to, l.removeAt(at));
        await storeUsenet(_now.copyWith(providers: l));
      case UsenetSourceAction.delete:
        if (!await confirmUsenetDelete(context)) return;
        await storeUsenet(_now.copyWith(providers: [for (final x in _now.providers) if (x.id != p.id) x]));
    }
  }

  // ── indexers ──

  Widget _indexers(BuildContext context, UsenetSources s) => ValueListenableBuilder<int>(
    valueListenable: Newznab.instance.changed,
    builder: (context, _, _) {
      final n = s.indexers.length, on = s.indexers.where((x) => x.enabled).length;
      // (a row's pause, problem or counts left; Newznab says when one changes, a pause's end too)
      final rows = <Widget>[];
      for (final (i, x) in s.indexers.indexed) {
        final status = Newznab.instance.statusLine(x);
        rows.add(
          UsenetSourceRow(
            title: x.name,
            subtitle: ['${i + 1}. ${x.shownEndpoint}', 'Priority ${x.priority}', ?status].join(' • '),
            on: x.enabled,
            onTap: () => _indexerOptions(context, x),
          ),
        );
      }
      return UsenetFold(
        icon: Icons.manage_search_rounded,
        title: 'Newznab indexers',
        summary: n == 0 ? 'None added yet' : '$n ${n == 1 ? 'indexer' : 'indexers'}, $on on',
        open: _isOpen('indexers'),
        onToggle: () => _flip('indexers'),
        children: [
          ...rows,
          if (n < UsenetSources.maxIndexers)
            UsenetAddRow(title: 'Add Newznab indexer', subtitle: usenetIndexerHint, onTap: () => _editIndexer(context, null))
          else
            const UsenetWarn('That is as many indexers as there can be (20).'),
          UsenetRow(
            title: 'Search lower priorities only as fallback',
            subtitle: 'Off: every indexer is searched. On: lower-priority indexers are searched only when the higher ones find nothing, which saves API hits.',
            trailing: SettingsSwitch(value: s.indexerFallback, onChanged: (v) => unawaited(storeUsenet(_now.copyWith(indexerFallback: v)))),
          ),
          UsenetRow(
            title: 'Hide repeated releases',
            subtitle: 'A release found by several indexers is listed once, from the indexer with the highest priority.',
            trailing: SettingsSwitch(value: s.hideDuplicates, onChanged: (v) => unawaited(storeUsenet(_now.copyWith(hideDuplicates: v)))),
          ),
        ],
      );
    },
  );

  Future<void> _editIndexer(BuildContext context, UsenetIndexer? x) async {
    final r = await showUsenetSheet<UsenetEditorExit>(context, UsenetIndexerEditor(indexer: x));
    if (r == UsenetEditorExit.phone && context.mounted) await showPhoneEditDialog(context);
  }

  Future<void> _indexerOptions(BuildContext context, UsenetIndexer x) async {
    final list = _now.indexers;
    final i = list.indexWhere((y) => y.id == x.id);
    if (i < 0) return;
    final a = await showDialog<UsenetSourceAction>(
      context: context,
      builder: (_) => UsenetSourceOptions(
        name: x.name,
        priority: x.priority,
        enabled: x.enabled,
        canUp: i > 0 && list[i - 1].priority == x.priority,
        canDown: i + 1 < list.length && list[i + 1].priority == x.priority,
        tune: false,
      ),
    );
    if (a == null || !context.mounted) return;
    List<UsenetIndexer> changed(UsenetIndexer Function(UsenetIndexer) f) => [for (final y in _now.indexers) y.id == x.id ? f(y) : y];
    switch (a) {
      case UsenetSourceAction.edit:
        final now = _now.indexers.where((y) => y.id == x.id).firstOrNull;
        if (now != null) await _editIndexer(context, now);
      case UsenetSourceAction.priority:
        final r = await pickUsenetOption<int>(context, title: 'Priority', subtitle: usenetIndexerPriorityHint, options: usenetPriorities, current: x.priority);
        if (r != null) await storeUsenet(_now.copyWith(indexers: changed((y) => y.copyWith(priority: r.$1))));
      case UsenetSourceAction.tune:
        return;
      case UsenetSourceAction.toggle:
        await storeUsenet(_now.copyWith(indexers: changed((y) => y.copyWith(enabled: !y.enabled))));
      case UsenetSourceAction.up || UsenetSourceAction.down:
        final l = [..._now.indexers];
        final at = l.indexWhere((y) => y.id == x.id);
        final to = at + (a == UsenetSourceAction.up ? -1 : 1);
        if (at < 0 || to < 0 || to >= l.length || l[to].priority != l[at].priority) return;
        l.insert(to, l.removeAt(at));
        await storeUsenet(_now.copyWith(indexers: l));
      case UsenetSourceAction.delete:
        if (!await confirmUsenetDelete(context)) return;
        await storeUsenet(_now.copyWith(indexers: [for (final y in _now.indexers) if (y.id != x.id) y]));
    }
  }

  // ── search results ──

  Widget _search(BuildContext context, UsenetSources s) {
    final custom = s.customProfile;
    final builtIn = s.preset != UsenetPreset.original && s.preset != UsenetPreset.custom;
    final auto = s.maxResults == 0 ? 1000 : (s.maxResults > 200 ? s.maxResults : 200);
    String presetName(UsenetPreset p) => p == UsenetPreset.custom ? UsenetProfileJson.nameOf(custom) : p.label;

    Future<void> pick(String title, String? subtitle, List<int> choices, int current, String Function(int) label, UsenetSources Function(UsenetSources, int) apply) async {
      final options = [...choices];
      if (!options.contains(current)) {
        options
          ..add(current)
          ..sort();
      }
      final r = await pickUsenetOption<int>(context, title: title, subtitle: subtitle, options: [for (final v in options) (v, label(v))], current: current);
      if (r != null) await storeUsenet(apply(_now, r.$1));
    }

    Widget toggle(String title, String? subtitle, bool value, UsenetSources Function(UsenetSources, bool) apply) =>
        UsenetRow(title: title, subtitle: subtitle, trailing: SettingsSwitch(value: value, onChanged: (v) => unawaited(storeUsenet(apply(_now, v)))));

    String noLimit(int v, String Function(int) f) => v == 0 ? 'No limit' : f(v);

    return UsenetFold(
      icon: Icons.filter_list_rounded,
      title: 'Search results',
      summary: 'Sorting, quality, size and age filters',
      open: _isOpen('search'),
      onToggle: () => _flip('search'),
      children: [
        UsenetRow(
          title: 'Sorting profile',
          subtitle: UsenetProfileJson.presetDescription(s.preset),
          control: UsenetPick(
            value: presetName(s.preset),
            onTap: () async {
              final r = await pickUsenetOption<UsenetPreset>(
                context,
                title: 'Sorting profile',
                subtitle: 'How built-in Usenet results are ordered. Other sources keep their own order.',
                options: [for (final p in UsenetPreset.values) if (p != UsenetPreset.custom || custom != null) (p, presetName(p))],
                current: s.preset,
              );
              if (r != null) await storeUsenet(_now.copyWith(preset: r.$1));
            },
          ),
        ),
        if (builtIn)
          UsenetRow(
            title: 'Preferred language',
            subtitle: 'Releases labelled with this audio language come before quality and size. Other and unlabelled releases stay available.',
            control: UsenetPick(
              value: UsenetProfileJson.languageLabel(s.preferredLanguage),
              onTap: () async {
                final r = await pickUsenetOption<String>(
                  context,
                  title: 'Preferred language',
                  options: [('', UsenetProfileJson.languageLabel('')), for (final c in UsenetSources.languages) (c, UsenetProfileJson.languageLabel(c))],
                  current: s.preferredLanguage,
                );
                if (r != null) await storeUsenet(_now.copyWith(preferredLanguage: r.$1));
              },
            ),
          ),
        UsenetRow(
          title: 'Your own sorting profile',
          subtitle: custom == null
              ? 'Quality tiers, priorities and scoring rules of your own. Once it is saved, it is the sorting profile.'
              : '${UsenetProfileJson.nameOf(custom)}: ${UsenetProfileJson.summary(custom)}. ${s.preset == UsenetPreset.custom ? 'In use.' : 'Pick it above to use it.'}',
          control: SettingsButton(label: custom == null ? 'Create' : 'Edit', icon: custom == null ? Icons.add_rounded : Icons.edit_outlined, onTap: () => _editProfile(context)),
        ),
        if (PlatformDetector.isTV() && PhoneSession.available)
          UsenetRow(
            title: 'Edit sorting from your phone',
            subtitle: 'Choose a profile and a language on your phone, or paste a profile of your own there.',
            control: SettingsButton(label: 'Edit on your phone', icon: Icons.qr_code_2_rounded, onTap: () => showPhoneEditDialog(context)),
          ),
        if (s.preset == UsenetPreset.original)
          UsenetRow(
            title: 'Sort results',
            control: UsenetPick(
              value: _usenetSortLabel(s.sort),
              onTap: () async {
                final r = await pickUsenetOption<UsenetSort>(
                  context,
                  title: 'Sort results',
                  options: [for (final o in UsenetSort.values) (o, _usenetSortLabel(o))],
                  current: s.sort,
                );
                if (r != null) await storeUsenet(_now.copyWith(sort: r.$1));
              },
            ),
          ),
        UsenetRow(
          title: 'Minimum resolution',
          control: UsenetPick(
            value: noLimit(s.minResolution, (v) => '${v}p'),
            onTap: () => pick('Minimum resolution', null, const [0, 480, 720, 1080, 2160], s.minResolution, (v) => noLimit(v, (v) => '${v}p'), (n, v) => n.copyWith(minResolution: v)),
          ),
        ),
        UsenetRow(
          title: 'Maximum release size',
          control: UsenetPick(
            value: noLimit(s.maxSizeGb, (v) => '$v GB'),
            onTap: () => pick('Maximum release size', 'A season pack counts per episode when the season says how many it has.', const [0, 5, 10, 20, 40, 80, 120, 200], s.maxSizeGb,
                (v) => noLimit(v, (v) => '$v GB'), (n, v) => n.copyWith(maxSizeGb: v)),
          ),
        ),
        UsenetRow(
          title: 'Maximum release age',
          control: UsenetPick(
            value: noLimit(s.maxAgeDays, (v) => '$v days'),
            onTap: () => pick('Maximum release age', null, const [0, 30, 90, 365, 1000, 3000, 5000], s.maxAgeDays, (v) => noLimit(v, (v) => '$v days'), (n, v) => n.copyWith(maxAgeDays: v)),
          ),
        ),
        UsenetRow(
          title: 'Maximum results',
          subtitle: "Results shown in all, from every indexer, after the filters and sorting. An indexer's own fetch limit stays as it is.",
          control: UsenetPick(
            value: noLimit(s.maxResults, (v) => '$v'),
            onTap: () => pick('Maximum results', null, const [0, 10, 25, 50, 100, 200, 500], s.maxResults, (v) => noLimit(v, (v) => '$v'), (n, v) => n.copyWith(maxResults: v)),
          ),
        ),
        UsenetRow(
          title: 'Default fetch limit',
          subtitle: 'Results read per search from each indexer that has no limit of its own. Each page is an API hit. Auto follows Maximum results above 200, up to 1000.',
          control: UsenetPick(
            value: s.defaultFetch == 0 ? 'Auto ($auto)' : '${s.defaultFetch}',
            onTap: () => pick('Default fetch limit', null, const [0, 100, 200, 500, 1000], s.defaultFetch, (v) => v == 0 ? 'Auto ($auto)' : '$v', (n, v) => n.copyWith(defaultFetch: v)),
          ),
        ),
        toggle('Exclude CAM, telesync and screener releases', null, s.excludeLowQuality, (n, v) => n.copyWith(excludeLowQuality: v)),
        toggle(
          'Exclude full Blu-ray and DVD discs',
          "Hides whole-disc releases. A Blu-ray disc plays from its main film; a DVD disc doesn't play. Remuxes of a disc always show.",
          s.excludeFullDisc,
          (n, v) => n.copyWith(excludeFullDisc: v),
        ),
        toggle(
          'Show results as each indexer answers',
          'Off: the list shows once every indexer has answered, or after 5 seconds if one is slow, and fills in from there. On: it grows and reorders as each answers.',
          s.progressiveResults,
          (n, v) => n.copyWith(progressiveResults: v),
        ),
        toggle(
          'Show available releases first',
          'Releases marked AVAILABLE played lately with your providers, here or in another episode of the same pack. On: they come first whatever the sorting, and fallback tries them first.',
          s.availableFirst,
          (n, v) => n.copyWith(availableFirst: v),
        ),
        toggle(
          'Show release names',
          "Each result shows its release name above its details. Hidden, the release group ends the details.",
          s.showReleaseNames,
          (n, v) => n.copyWith(showReleaseNames: v),
        ),
      ],
    );
  }

  Future<void> _editProfile(BuildContext context) async {
    final saved = _now.customProfile;
    final p = await showUsenetSheet<Map<String, Object?>>(
      context,
      UsenetRankingEditor(initial: saved ?? UsenetProfileJson.balanced(), fresh: saved == null),
      maxWidth: 760,
    );
    if (p == null) return;
    await storeUsenet(_now.copyWith(customProfile: () => p, preset: UsenetPreset.custom));
  }

  // ── playback and engine ──

  Widget _playback(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      AppSettings.usenetAllowPrivate,
      AppSettings.usenetSearchUserAgent,
      AppSettings.usenetDownloadUserAgent,
      AppSettings.usenetFallback,
      AppSettings.usenetFallbackMax,
      AppSettings.usenetHoleFilling,
      AppSettings.usenetMaxMissing,
      AppSettings.usenetMaxConsecutiveMissing,
      AppSettings.usenetPrefetch,
      AppSettings.usenetCacheNzb,
      AppSettings.usenetFastMkv,
      AppSettings.usenetFastNzb,
      AppSettings.usenetPrewarm,
      AppSettings.usenetProfile,
      AppSettings.usenetReadAhead,
      AppSettings.usenetMaxConnections,
    ]),
    builder: (context, _) {
      final missing = AppSettings.usenetMaxMissing.value.clamp(1, 50);
      final inRow = AppSettings.usenetMaxConsecutiveMissing.value.clamp(1, missing < 10 ? missing : 10);
      String automatic(int v) => v == 0 ? 'Automatic' : '$v';

      Future<void> pick(Setting<int> setting, String title, String? subtitle, List<int> choices, String Function(int) label, {void Function(int)? also}) async {
        final options = [...choices];
        if (!options.contains(setting.value)) {
          options
            ..add(setting.value)
            ..sort();
        }
        final r = await pickUsenetOption<int>(context, title: title, subtitle: subtitle, options: [for (final v in options) (v, label(v))], current: setting.value);
        if (r == null) return;
        setting.set(r.$1);
        also?.call(r.$1);
      }

      final profile = AppSettings.usenetProfile.value;
      const profiles = [('low-memory', 'Low memory'), ('balanced', 'Balanced'), ('throughput', 'High throughput')];
      final profileName = profiles.where((p) => p.$1 == profile).firstOrNull?.$2 ?? 'Balanced';

      return UsenetFold(
        icon: Icons.tune_rounded,
        title: 'Playback and engine',
        summary: 'Fallback, missing articles, startup and connections',
        open: _isOpen('playback'),
        onToggle: () => _flip('playback'),
        children: [
          UsenetRow(
            title: 'Allow self-hosted servers',
            subtitle:
                'Lets providers, and NZB and provider addresses from addons, be on your local network or this device. Only for addons and services you trust. '
                'Link-local addresses stay blocked. Applies to the next stream.',
            trailing: SettingsToggle(AppSettings.usenetAllowPrivate),
          ),
          _uaRow(
            context,
            AppSettings.usenetSearchUserAgent,
            'Search User-Agent',
            'How VyseTV names itself to indexers: searches, capability checks and Test indexer. Change it only if an indexer asks for another.',
          ),
          _uaRow(
            context,
            AppSettings.usenetDownloadUserAgent,
            'NZB download User-Agent',
            "How VyseTV names itself when it downloads an NZB. An addon's own User-Agent comes first. Change it only if an indexer asks for another.",
          ),
          UsenetRow(
            title: 'Automatic Usenet fallback',
            subtitle: "When a Usenet release won't play, the next Usenet results are tried, up to the attempts below. Torrents and other sources never switch by themselves.",
            trailing: SettingsToggle(AppSettings.usenetFallback),
          ),
          UsenetRow(
            title: 'Maximum fallback attempts',
            subtitle: 'Up to this many other releases are tried (1 to 50), all within two minutes of preparing. Applies from the next pick.',
            control: UsenetPick(
              value: '${AppSettings.usenetFallbackMax.value.clamp(1, 50)}',
              onTap: () => pick(AppSettings.usenetFallbackMax, 'Maximum fallback attempts', null, [for (var n = 1; n <= 50; n++) n], (v) => '$v'),
            ),
          ),
          UsenetRow(
            title: 'Fill missing articles',
            subtitle: 'Carries on through small gaps in a damaged video. What is missing can glitch the picture or sound, and some videos still fail. Applies to the next stream.',
            trailing: SettingsToggle(AppSettings.usenetHoleFilling),
          ),
          if (AppSettings.usenetHoleFilling.value) ...[
            UsenetRow(
              title: 'Maximum missing articles',
              subtitle: 'In all, across one playback (1 to 50). Lower turns damaged releases away sooner.',
              control: UsenetPick(
                value: '$missing',
                onTap: () => pick(
                  AppSettings.usenetMaxMissing,
                  'Maximum missing articles',
                  null,
                  [for (var n = 1; n <= 50; n++) n],
                  (v) => '$v',
                  // never more in a row than in all
                  also: (v) {
                    if (AppSettings.usenetMaxConsecutiveMissing.value > v) AppSettings.usenetMaxConsecutiveMissing.set(v);
                  },
                ),
              ),
            ),
            UsenetRow(
              title: 'Maximum missing in a row',
              subtitle: 'The largest gap allowed at once (1 to 10). Lower allows only smaller gaps. Header articles a video needs are never filled.',
              control: UsenetPick(
                value: '$inRow',
                onTap: () => pick(AppSettings.usenetMaxConsecutiveMissing, 'Maximum missing in a row', null, [for (var n = 1; n <= (missing < 10 ? missing : 10); n++) n], (v) => '$v'),
              ),
            ),
          ],
          UsenetRow(
            title: 'Prefetch the first Usenet result',
            subtitle: 'Prepares the first Usenet result as soon as the sources list shows, and keeps it ready for up to two minutes. Uses provider connections and some data.',
            trailing: SettingsToggle(AppSettings.usenetPrefetch),
          ),
          UsenetRow(
            title: 'Cache NZB files',
            subtitle: 'Keeps NZB files of up to 64 MB each, 256 MB in all, across restarts. One unused for 14 days goes, and the least used go first when room is needed. Turned off, the ones kept are deleted.',
            trailing: SettingsToggle(AppSettings.usenetCacheNzb),
          ),
          UsenetRow(
            title: 'Fast MKV start',
            subtitle: 'Prepares the start of a video and its seek index together. Uses a little more data and memory. Applies to the next stream.',
            trailing: SettingsToggle(AppSettings.usenetFastMkv),
          ),
          UsenetRow(
            title: 'Fast NZB fetch',
            subtitle: 'Asks for NZB files compressed, so playback starts sooner. Applies to the next stream.',
            trailing: SettingsToggle(AppSettings.usenetFastNzb),
          ),
          UsenetRow(
            title: 'Pre-warm the Usenet engine',
            subtitle: 'Keeps the engine ready while you browse. Uses extra memory; by itself it opens no provider connections.',
            trailing: SettingsSwitch(
              value: AppSettings.usenetPrewarm.value,
              onChanged: (v) {
                AppSettings.usenetPrewarm.set(v);
                if (v) unawaited(UsenetEngine.instance.foregrounded());
              },
            ),
          ),
          UsenetRow(
            title: 'Performance profile',
            subtitle: 'How much memory the engine works with, and how far it reads ahead. Applies to the next stream.',
            control: UsenetPick(
              value: profileName,
              onTap: () async {
                final r = await pickUsenetOption<String>(context, title: 'Performance profile', options: profiles, current: profile);
                if (r != null) AppSettings.usenetProfile.set(r.$1);
              },
            ),
          ),
          UsenetRow(
            title: 'Read-ahead segments',
            subtitle: "How many upcoming segments are prepared, within the profile's memory.",
            control: UsenetPick(
              value: automatic(AppSettings.usenetReadAhead.value),
              onTap: () => pick(AppSettings.usenetReadAhead, 'Read-ahead segments', null, const [0, 2, 4, 8, 16, 24, 32, 48, 64, 96, 128, 256, 512], automatic),
            ),
          ),
          UsenetRow(
            title: 'Maximum connections',
            subtitle: "In all, across your providers. Automatic: each provider's own connection allowance, or what an addon's servers say.",
            control: UsenetPick(
              value: automatic(AppSettings.usenetMaxConnections.value),
              onTap: () => pick(
                AppSettings.usenetMaxConnections,
                'Maximum connections',
                'The highest priority gets its share first; each lower one keeps one connection for when it is needed.',
                const [0, 4, 8, 12, 16, 20, 24, 32, 40, 50, 60, 80, 100, 150, 200, 300, 500],
                automatic,
              ),
            ),
          ),
        ],
      );
    },
  );

  Widget _uaRow(BuildContext context, Setting<String> setting, String title, String subtitle) {
    final mine = setting.value.trim();
    final shown = mine.isEmpty || !UsenetPlay.validUserAgent(mine) ? '${UsenetPlay.defaultUserAgent} (default)' : mine;
    return UsenetRow(
      title: title,
      subtitle: subtitle,
      control: UsenetPick(
        value: shown,
        icon: Icons.edit_outlined,
        onTap: () => showDialog<void>(context: context, builder: (_) => UsenetUserAgentDialog(setting: setting, title: title, subtitle: subtitle)),
      ),
    );
  }

  // ── diagnostics ──

  Widget _diagnostics() => UsenetFold(
    icon: Icons.insights_rounded,
    title: 'Diagnostics',
    summary: 'Startup timings and source statistics',
    open: _isOpen('diagnostics'),
    onToggle: () => _flip('diagnostics'),
    apart: true,
    children: const [UsenetDiagnosticsCard(), UsenetStatisticsSection()],
  );
}

String _usenetSortLabel(UsenetSort s) => switch (s) {
  UsenetSort.quality => 'Best resolution first',
  UsenetSort.largest => 'Largest first',
  UsenetSort.smallest => 'Smallest first',
  UsenetSort.newest => 'Newest first',
  UsenetSort.indexer => 'Indexer priority',
};
