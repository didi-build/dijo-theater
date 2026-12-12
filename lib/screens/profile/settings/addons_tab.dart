/// Settings → Addons: Stremio addons, scraper plugin repositories and the TMDB key.
library;

import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/layout.dart';
import '../../../core/nav.dart' show ShellRoute;
import '../../../core/theme.dart';
import '../../../data/app_settings.dart';
import '../../../data/catalog/meta_addons.dart' show MetaAddons;
import '../../../data/catalog/tmdb_key.dart' show TmdbKey;
import '../../../data/sources/addons.dart';
import '../../../data/sources/plugins/js_plugins.dart' show PluginEntry, PluginLog, PluginRepoInfo, PluginRepos;
import '../../../data/sources/plugins/plugin_catalogs.dart' show PluginCatalogs;
import '../../../widgets/common.dart';
import '../../home/addon_home.dart' show AddonHome;
import '../plugin_index_page.dart';
import 'settings_kit.dart';
import 'usenet/usenet_tab.dart';

/// Settings > Addons: sources come from your addons and plugins only with Streaming mode off. Says
/// which way it is, with the switch right there (the button stays put either way, so a remote's
/// focus does too).
class _StreamingModeNote extends StatelessWidget {
  const _StreamingModeNote();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: AppSettings.streamingMode,
    builder: (context, on, _) {
      final text = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(on ? 'Streaming mode is on' : 'Streaming mode is off', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(
            on
                ? "Videos play from VyseTV's own sources, so your addons and plugins aren't used for sources. To use them, turn Streaming mode off."
                : 'When you play something, you pick a source from your addons and plugins.',
            style: TextStyle(fontSize: 13, color: VyseColors.textDim, height: 1.35),
          ),
        ],
      );
      final button = SettingsButton(
        label: on ? 'Turn off Streaming mode' : 'Turn Streaming mode back on',
        icon: on ? Icons.toggle_off_outlined : Icons.toggle_on_outlined,
        primary: on,
        onTap: () => AppSettings.streamingMode.set(!on),
      );
      final icon = Icon(on ? Icons.info_outline_rounded : Icons.check_circle_outline_rounded, size: 20, color: on ? VyseColors.accent : VyseColors.textDim);
      return Container(
        margin: const EdgeInsets.only(bottom: 30),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: on ? VyseColors.accent.withValues(alpha: .1) : Colors.white.withValues(alpha: .03),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: on ? VyseColors.accent.withValues(alpha: .45) : VyseColors.stroke),
        ),
        child: LayoutBuilder(
          builder: (context, c) => c.maxWidth >= 560
              ? Row(
                  children: [
                    icon,
                    const SizedBox(width: 14),
                    Expanded(child: text),
                    const SizedBox(width: 16),
                    button,
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [icon, const SizedBox(width: 12), Expanded(child: text)],
                    ),
                    const SizedBox(height: 14),
                    button,
                  ],
                ),
        ),
      );
    },
  );
}

/// Settings → Addons.
class AddonsTab extends StatefulWidget {
  const AddonsTab({super.key});

  @override
  State<AddonsTab> createState() => _AddonsTabState();
}

class _AddonsTabState extends State<AddonsTab> {
  final _link = TextEditingController();
  bool _busy = false;
  String? _message;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    Addons.start();
  }

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  Future<void> _install() async {
    final text = _link.text.trim();
    if (text.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final a = await Addons.install(text);
      _link.clear();
      _failed = false;
      final gives = [if (a.catalogs.isNotEmpty) 'catalogs', if (a.meta) 'details', if (a.streams) 'sources', if (a.subtitles) 'subtitles'];
      final what = gives.length < 2 ? gives.join() : '${gives.take(gives.length - 1).join(', ')} and ${gives.last}';
      _message = a.plugins
          ? '${a.name} is installed (${a.description}). Their sources show with your other addons.'
          : '${a.name} is installed ($what).${a.catalogs.isNotEmpty ? ' Its catalogs are on Home, Discover and search.' : ''}';
    } catch (e) {
      _failed = true;
      _message = '$e';
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      const _StreamingModeNote(),
      SettingsSection(
        title: 'Add an addon',
        subtitle: 'Paste a Stremio addon link, or a plugin repository (a repo.json or a scraper list). Metadata addons add their catalogs to Home, Discover and search; '
            'stream addons and plugins fill the sources screen (with Streaming mode off); subtitle addons add their files to every video.',
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _link,
                        enabled: !_busy,
                        onSubmitted: (_) => _install(),
                        style: const TextStyle(fontSize: 14),
                        decoration: InputDecoration(
                          hintText: 'https://…/manifest.json,  stremio://…  or a repo.json',
                          hintStyle: TextStyle(color: VyseColors.textFaint),
                          isDense: true,
                          filled: true,
                          fillColor: VyseColors.ink.withValues(alpha: .05),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                          prefixIcon: Icon(Icons.link_rounded, size: 18, color: VyseColors.textDim),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: VyseColors.stroke)),
                          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: VyseColors.stroke)),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: VyseColors.accent.withValues(alpha: .7)),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    _busy
                        ? const SizedBox(width: 92, child: Center(child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))))
                        : SettingsButton(label: 'Install', icon: Icons.add_rounded, primary: true, onTap: _install),
                  ],
                ),
                // a plugin repository's scripts coming down
                if (_busy)
                  ValueListenableBuilder(
                    valueListenable: PluginRepos.installing,
                    builder: (context, i, _) => i == null || i.total == 0
                        ? const SizedBox.shrink()
                        : Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: Text('Downloading its plugins: ${i.done} of ${i.total}', style: TextStyle(fontSize: 13, color: VyseColors.textDim)),
                          ),
                  ),
                if (_message != null) ...[
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(_failed ? Icons.error_outline_rounded : Icons.check_circle_rounded, size: 16, color: _failed ? settingsDanger : const Color(0xFF3DDC97)),
                      const SizedBox(width: 8),
                      Expanded(child: Text(_message!, style: TextStyle(fontSize: 13, color: _failed ? settingsDanger : VyseColors.textDim, height: 1.35))),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
      SettingsSection(
        title: 'Find plugins',
        subtitle: 'Scraper repositories from the community, checked every day. Search them and add one with a press.',
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Align(
              alignment: Alignment.centerLeft,
              child: SettingsButton(
                label: 'Browse plugins',
                icon: Icons.travel_explore_rounded,
                primary: true,
                onTap: () => Navigator.of(context).push(ShellRoute<void>(child: const PluginIndexPage())),
              ),
            ),
          ),
        ],
      ),
      const _TmdbKeySection(),
      ValueListenableBuilder<List<Addon>>(
        valueListenable: Addons.list,
        builder: (context, list, _) => SettingsSection(
          title: 'Your addons',
          subtitle: list.isEmpty
              ? null
              : 'Home rows and sources follow this order. Torrent results play with P2P streaming (Playback) or your debrid service (Debrid).',
          children: list.isEmpty
              ? [
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: 22),
                    child: Text('No addons yet. Paste one above.', style: TextStyle(fontSize: 13.5, color: VyseColors.textDim)),
                  ),
                ]
              : [for (final (i, a) in list.indexed) _AddonRow(addon: a, first: i == 0, last: i == list.length - 1)],
        ),
      ),
      const _AddonLists(),
    ],
  );
}

/// Settings → Addons → TMDB key, above Your addons: your own key from themoviedb.org, used for
/// everything VyseTV asks TMDB instead of VyseTV's. TMDB checks it; it is kept in the keychain.
class _TmdbKeySection extends StatelessWidget {
  const _TmdbKeySection();

  Future<void> _ask(BuildContext context) async {
    final saved = await showDialog<bool>(context: context, builder: (_) => const _TmdbKeyDialog());
    if (saved != true || !context.mounted) return;
    showToast(context, const Text('Your TMDB key is used now', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.check_circle_rounded);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([TmdbKey.own, TmdbKey.stale]),
    builder: (context, _) {
      final own = TmdbKey.own.value;
      final stale = TmdbKey.stale.value;
      return SettingsSection(
        title: 'TMDB key',
        subtitle: "Use your own key from themoviedb.org (Settings > API) instead of VyseTV's. It stays in this device's keychain and never goes to your VyseTV account.",
        children: [
          SettingsRow(
            title: !own ? "VyseTV's key is used" : (stale ? 'Key not accepted' : 'Your key'),
            subtitle: !own
                ? 'Add yours to use it instead'
                : (stale ? "TMDB no longer accepts your key, so VyseTV's is used. Add a new one" : 'TMDB is asked with your key'),
            trailing: own ? null : SettingsButton(label: 'Add your key', icon: Icons.key_rounded, primary: true, onTap: () => _ask(context)),
            below: !own
                ? null
                : Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      SettingsButton(label: 'Change key', icon: Icons.key_rounded, onTap: () => _ask(context)),
                      SettingsButton(label: 'Remove', icon: Icons.delete_outline_rounded, danger: true, onTap: TmdbKey.remove),
                    ],
                  ),
          ),
        ],
      );
    },
  );
}

/// The box a TMDB key is pasted into. "Check and save" asks TMDB: a key TMDB doesn't take stays
/// in the box with the reason under it, and nothing is saved.
class _TmdbKeyDialog extends StatefulWidget {
  const _TmdbKeyDialog();

  @override
  State<_TmdbKeyDialog> createState() => _TmdbKeyDialogState();
}

class _TmdbKeyDialogState extends State<_TmdbKeyDialog> {
  final _key = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    final text = _key.text.trim();
    if (_busy || text.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    var saved = false;
    var problem = "TMDB didn't accept that key. Check you copied all of it";
    try {
      saved = await TmdbKey.save(text);
    } catch (_) {
      problem = "Couldn't reach TMDB. Try again in a moment";
    }
    if (!mounted) return;
    if (saved) return Navigator.pop(context, true);
    setState(() {
      _busy = false;
      _error = problem;
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: VyseColors.surface,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    title: const Text('TMDB key', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Sign in at themoviedb.org, open Settings > API, and copy your API key or your API Read Access Token.',
            style: TextStyle(color: VyseColors.textDim, height: 1.35),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _key,
            autofocus: true,
            enabled: !_busy,
            autocorrect: false,
            enableSuggestions: false,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _check(),
            cursorColor: VyseColors.accent,
            style: const TextStyle(fontSize: 14),
            decoration: InputDecoration(
              hintText: 'Paste your API key or API Read Access Token',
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
        onPressed: _busy || _key.text.trim().isEmpty ? null : _check,
        child: Text(_busy ? 'Checking…' : 'Check and save', style: const TextStyle(fontWeight: FontWeight.w700)),
      ),
    ],
  );
}

/// Addons to install from the lists your addons offer (Stremio's addon catalogs: Cinemeta has
/// an Official and a Community list). Shown when one of yours has a list.
class _AddonLists extends StatefulWidget {
  const _AddonLists();

  @override
  State<_AddonLists> createState() => _AddonListsState();
}

class _AddonListsState extends State<_AddonLists> {
  static const _first = 20; // shown before "Show all"
  String? _picked; // the list on show (its key)
  Future<List<Addon>>? _future;
  String? _futureOf;
  bool _all = false;
  final _busy = <String>{};
  final _failed = <String, String>{};

  static String _key((Addon, AddonCatalog) l) => '${l.$1.manifestUrl}|${l.$2.id}';

  /// One per list (a list offered for each kind is the same list: its "all kinds" copy, or the
  /// first), from your addons that are on.
  static List<(Addon, AddonCatalog)> _lists(List<Addon> installed) {
    final out = <String, (Addon, AddonCatalog)>{};
    for (final a in installed) {
      if (!a.enabled || a.builtIn) continue;
      for (final c in a.addonCatalogs) {
        final k = _key((a, c));
        if (out[k] == null || c.type == 'all') out[k] = (a, c);
      }
    }
    return out.values.toList();
  }

  Future<void> _install(Addon a) async {
    setState(() {
      _busy.add(a.manifestUrl);
      _failed.remove(a.manifestUrl);
    });
    try {
      await Addons.install(a.manifestUrl);
    } catch (e) {
      _failed[a.manifestUrl] = '$e';
    }
    if (mounted) setState(() => _busy.remove(a.manifestUrl));
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<List<Addon>>(
    valueListenable: Addons.list,
    builder: (context, installed, _) {
      final lists = _lists(installed);
      if (lists.isEmpty) return const SizedBox.shrink();
      final picked = lists.where((l) => _key(l) == _picked).firstOrNull ?? lists.first;
      if (_futureOf != _key(picked)) {
        _futureOf = _key(picked);
        _future = MetaAddons.addonList(picked.$1, picked.$2);
      }
      bool has(Addon a) => installed.any((x) => x.manifestUrl == a.manifestUrl || x.id == a.id);
      return SettingsSection(
        title: 'Find addons',
        subtitle: 'From the lists your addons offer. Installing one adds it to Your addons.',
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final l in lists)
                  SettingsButton(
                    label: '${l.$2.name} · ${l.$1.name}',
                    primary: _key(l) == _key(picked),
                    onTap: () => setState(() {
                      _picked = _key(l);
                      _all = false;
                    }),
                  ),
              ],
            ),
          ),
          FutureBuilder<List<Addon>>(
            future: _future,
            builder: (context, snap) {
              if (snap.hasError) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Text("Couldn't load this list from ${picked.$1.name}.", style: TextStyle(fontSize: 13.5, color: VyseColors.textDim)),
                );
              }
              final found = snap.data;
              if (found == null) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))),
                );
              }
              if (found.isEmpty) {
                return Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Text('This list is empty.', style: TextStyle(fontSize: 13.5, color: VyseColors.textDim)),
                );
              }
              final shown = _all ? found : found.take(_first).toList();
              return Column(
                children: [
                  for (final (i, a) in shown.indexed) ...[
                    if (i > 0) Divider(height: 1, thickness: 1, color: VyseColors.stroke),
                    _ListedAddon(
                      addon: a,
                      installed: has(a),
                      busy: _busy.contains(a.manifestUrl),
                      error: _failed[a.manifestUrl],
                      onInstall: () => _install(a),
                    ),
                  ],
                  if (shown.length < found.length) ...[
                    Divider(height: 1, thickness: 1, color: VyseColors.stroke),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: SettingsButton(label: 'Show all ${found.length}', onTap: () => setState(() => _all = true)),
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ],
      );
    },
  );
}

/// An addon in one of those lists: what it gives, and Install (Set up, for one that needs it
/// first; Installed, once it is yours).
class _ListedAddon extends StatelessWidget {
  const _ListedAddon({required this.addon, required this.installed, required this.busy, required this.onInstall, this.error});
  final Addon addon;
  final bool installed;
  final bool busy;
  final String? error;
  final VoidCallback onInstall;

  @override
  Widget build(BuildContext context) {
    final a = addon;
    final phone = Layout.isPhone(context);
    final logo = ClipRRect(
      borderRadius: BorderRadius.circular(11),
      child: SizedBox.square(
        dimension: 42,
        child: a.logo == null ? _Initial(a.name) : CachedNetworkImage(imageUrl: a.logo!, fit: BoxFit.cover, errorWidget: (_, _, _) => _Initial(a.name)),
      ),
    );
    final Widget action = installed
        ? const SettingsKind('Installed', Icons.check_rounded)
        : busy
        ? const SizedBox(width: 92, child: Center(child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))))
        : a.needsSetup
        ? SettingsButton(
            label: 'Set up',
            icon: Icons.tune_rounded,
            onTap: () => launchUrl(Uri.parse(a.configureUrl ?? '${a.base}/configure'), mode: LaunchMode.externalApplication),
          )
        : SettingsButton(label: 'Install', icon: Icons.add_rounded, primary: true, onTap: onInstall);
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(a.name, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
            if (a.version.isNotEmpty) Text('v${a.version}', style: TextStyle(fontSize: 12, color: VyseColors.textFaint)),
            if (a.catalogs.isNotEmpty) const SettingsKind('Catalogs', Icons.view_carousel_outlined),
            if (a.meta) const SettingsKind('Details', Icons.info_outline_rounded),
            if (a.streams) const SettingsKind('Sources', Icons.play_circle_outline_rounded),
            if (a.subtitles) const SettingsKind('Subtitles', Icons.closed_caption_outlined),
          ],
        ),
        if (a.description.isNotEmpty) ...[
          const SizedBox(height: 5),
          Text(a.description, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: VyseColors.textDim, height: 1.35)),
        ],
        if (error != null) ...[
          const SizedBox(height: 6),
          Text(error!, style: const TextStyle(fontSize: 12.5, color: settingsDanger, height: 1.35)),
        ],
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: phone
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [logo, const SizedBox(width: 14), Expanded(child: info)]),
                const SizedBox(height: 10),
                Align(alignment: Alignment.centerRight, child: action),
              ],
            )
          : Row(children: [logo, const SizedBox(width: 16), Expanded(child: info), const SizedBox(width: 16), action]),
    );
  }
}

/// What the plugins said on their last runs, newest at the bottom: what they found, their own
/// lines, what failed.
Future<void> _showPluginLog(BuildContext context) => showDialog<void>(
  context: context,
  builder: (ctx) => AlertDialog(
    backgroundColor: VyseColors.surface,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    title: const Text('Plugin log', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
    content: SizedBox(
      width: double.maxFinite,
      height: 360,
      child: ValueListenableBuilder<List<String>>(
        valueListenable: PluginLog.lines,
        builder: (context, lines, _) => lines.isEmpty
            ? Center(
                child: Text('Nothing yet. Plugins write here when they look for a title.', textAlign: TextAlign.center, style: TextStyle(color: VyseColors.textDim)),
              )
            : ListView(
                reverse: true, // (opens on the newest)
                children: [
                  for (final l in lines.reversed)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(l, style: TextStyle(fontSize: 12, height: 1.35, fontFamily: 'monospace', color: VyseColors.textDim)),
                    ),
                ],
              ),
      ),
    ),
    actions: [
      SettingsButton(label: 'Clear', icon: Icons.delete_sweep_outlined, onTap: PluginLog.clear),
      SettingsButton(label: 'Close', icon: Icons.close_rounded, primary: true, onTap: () => Navigator.pop(ctx)),
    ],
  ),
);

/// A plugin repository's plugins that list titles to browse, each on or off: those on put their
/// catalogs on Home, Discover and search, and their titles' pages come from them.
Future<void> _showPluginCatalogs(BuildContext context, Addon a) => showDialog<void>(
  context: context,
  builder: (ctx) => AlertDialog(
    backgroundColor: VyseColors.surface,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    title: const Text('Catalogs to browse', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
    content: SizedBox(width: double.maxFinite, height: 420, child: _PluginCatalogList(addon: a)),
    actions: [SettingsButton(label: 'Done', icon: Icons.check_rounded, primary: true, onTap: () => Navigator.pop(ctx))],
  ),
);

class _PluginCatalogList extends StatefulWidget {
  const _PluginCatalogList({required this.addon});
  final Addon addon;

  @override
  State<_PluginCatalogList> createState() => _PluginCatalogListState();
}

class _PluginCatalogListState extends State<_PluginCatalogList> {
  late final Future<PluginRepoInfo> _info = _read();
  late final Set<String> _on = {...?widget.addon.browse};

  /// Its comic plugins turned off (the others' catalogs are in Manga).
  late final Set<String> _comicsOff = {...widget.addon.comicsOff};

  /// The repository as this device has it; read again when the copy here predates its plugins'
  /// catalogs (a Vega provider's come down again with them).
  Future<PluginRepoInfo> _read() async {
    final url = widget.addon.manifestUrl;
    var info = await PluginRepos.local(url) ?? await PluginRepos.install(url);
    final stale = info.plugins.any((p) => p.stale);
    if (stale) info = await PluginRepos.install(url);
    // none picked yet (added before catalogs were read): a scraper list's that list titles are on
    final unpicked = widget.addon.browse == null;
    if (unpicked) _on.addAll([for (final p in info.plugins) if (!p.vega && !p.comic && p.catalogs.isNotEmpty) p.id]);
    if (stale || unpicked) await Addons.setBrowse(widget.addon, [..._on]);
    return info;
  }

  bool _isOn(PluginEntry p) => p.comic ? !_comicsOff.contains(p.id) : _on.contains(p.id);

  void _flip(PluginEntry p) {
    setState(() {
      final set = p.comic ? _comicsOff : _on;
      set.contains(p.id) ? set.remove(p.id) : set.add(p.id);
    });
    unawaited(Addons.setBrowse(widget.addon, [..._on], comicsOff: [..._comicsOff]));
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<PluginRepoInfo>(
    future: _info,
    builder: (context, snap) {
      if (snap.hasError) {
        return Center(
          child: Text("Couldn't read its plugins: ${snap.error}", textAlign: TextAlign.center, style: TextStyle(color: VyseColors.textDim)),
        );
      }
      final info = snap.data;
      if (info == null) {
        return Center(
          child: ValueListenableBuilder(
            valueListenable: PluginRepos.installing,
            builder: (context, i, _) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2)),
                const SizedBox(height: 14),
                Text(
                  i == null || i.total == 0 ? 'Reading its plugins…' : 'Reading its plugins: ${i.done} of ${i.total}',
                  style: TextStyle(fontSize: 13, color: VyseColors.textDim),
                ),
              ],
            ),
          ),
        );
      }
      // (comic plugins fed Manga, which this app no longer has)
      final listing = [for (final p in info.plugins) if (p.catalogs.isNotEmpty && !p.comic) p];
      if (listing.isEmpty) {
        return Center(
          child: Text(
            "None of its plugins lists titles to browse. They still find sources for what you play.",
            textAlign: TextAlign.center,
            style: TextStyle(color: VyseColors.textDim, height: 1.35),
          ),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "Turned on, a plugin's catalogs show on Home, Discover and search, and its titles open on their own pages.",
            style: TextStyle(fontSize: 13, color: VyseColors.textDim, height: 1.35),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: ListView(
              children: [
                for (final (i, p) in listing.indexed)
                  _PluginBrowseRow(plugin: p, on: _isOn(p), first: i == 0, onTap: () => _flip(p)),
              ],
            ),
          ),
        ],
      );
    },
  );
}

/// One plugin in [_PluginCatalogList]: its name, its catalogs, and whether they show. The whole
/// row is the switch (one stop for a remote).
class _PluginBrowseRow extends StatelessWidget {
  const _PluginBrowseRow({required this.plugin, required this.on, required this.first, required this.onTap});
  final PluginEntry plugin;
  final bool on;
  final bool first;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final names = [for (final c in plugin.catalogs) if (!c.searchOnly) c.name];
    final what = [
      if (names.isNotEmpty) '${names.length} catalog${names.length == 1 ? '' : 's'}: ${names.take(4).join(', ')}${names.length > 4 ? '…' : ''}',
      if (plugin.catalogs.any((c) => c.search)) 'search',
    ].join(' · ');
    return Pressable(
      onTap: onTap,
      autofocus: first,
      builder: (context, hovered, _) => AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), color: Colors.white.withValues(alpha: hovered ? .08 : .04)),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(PluginCatalogs.plainName(plugin.name), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
                  if (what.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(what, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: VyseColors.textDim, height: 1.3)),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            // (the row is what a press or OK turns: this only shows it)
            ExcludeFocus(child: IgnorePointer(child: SettingsSwitch(value: on, onChanged: (_) {}))),
          ],
        ),
      ),
    );
  }
}

/// A Stremio addon's catalogs, each on or off: those on are its rows on Home (the first five;
/// the rest are cards under "More from …") and its lists on Discover. The same as a plugin
/// repository's "Catalogs to browse", for the user, 2026-11-27: "make the same happen for stremio
/// addons".
Future<void> _showAddonCatalogs(BuildContext context, Addon a) => showDialog<void>(
  context: context,
  builder: (ctx) => AlertDialog(
    backgroundColor: VyseColors.surface,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    title: Text('Rows on Home · ${a.name}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
    content: SizedBox(width: double.maxFinite, height: 420, child: _AddonCatalogList(addon: a)),
    actions: [SettingsButton(label: 'Done', icon: Icons.check_rounded, primary: true, onTap: () => Navigator.pop(ctx))],
  ),
);

class _AddonCatalogList extends StatefulWidget {
  const _AddonCatalogList({required this.addon});
  final Addon addon;

  /// The catalogs of [a] that can be on Home or Discover (not those only a search answers).
  static List<AddonCatalog> listed(Addon a) => [for (final c in a.catalogs) if (c.board || c.browsable) c];

  @override
  State<_AddonCatalogList> createState() => _AddonCatalogListState();
}

class _AddonCatalogListState extends State<_AddonCatalogList> {
  late final Set<String> _off = {...widget.addon.catalogsOff};

  void _flip(AddonCatalog c) {
    final key = Addon.catalogKey(c);
    setState(() => _off.contains(key) ? _off.remove(key) : _off.add(key));
    Addons.setCatalogsOff(widget.addon, [..._off]);
  }

  @override
  Widget build(BuildContext context) {
    final all = _AddonCatalogList.listed(widget.addon);
    // where each one that is on lands: the first rows on Home, then cards
    var rows = 0;
    String where(AddonCatalog c) {
      if (_off.contains(Addon.catalogKey(c))) return 'Off';
      if (c.board && rows < AddonHome.rows) {
        rows++;
        return 'A row on Home';
      }
      return 'A card under "More from ${widget.addon.name}", and on Discover';
    }

    final rowsOf = [for (final c in all.where((c) => c.board)) (c, where(c)), for (final c in all.where((c) => !c.board)) (c, where(c))];
    final order = {for (final r in rowsOf) r.$1: r.$2};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Turned off, a catalog leaves Home and Discover, and the next one takes its place. Search still asks it.',
          style: TextStyle(fontSize: 13, color: VyseColors.textDim, height: 1.35),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: ListView(
            children: [
              for (final (i, c) in all.indexed)
                _CatalogSwitchRow(
                  name: MetaAddons.catalogTitle(c),
                  what: order[c] ?? '',
                  on: !_off.contains(Addon.catalogKey(c)),
                  first: i == 0,
                  onTap: () => _flip(c),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// One catalog in [_AddonCatalogList]: its name, where it shows, and the switch. The whole row is
/// the switch (one stop for a remote), as a plugin's in "Catalogs to browse".
class _CatalogSwitchRow extends StatelessWidget {
  const _CatalogSwitchRow({required this.name, required this.what, required this.on, required this.first, required this.onTap});
  final String name;
  final String what;
  final bool on;
  final bool first;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    autofocus: first,
    builder: (context, hovered, _) => AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), color: Colors.white.withValues(alpha: hovered ? .08 : .04)),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
                if (what.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(what, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: VyseColors.textDim, height: 1.3)),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          // (the row is what a press or OK turns: this only shows it)
          ExcludeFocus(child: IgnorePointer(child: SettingsSwitch(value: on, onChanged: (_) {}))),
        ],
      ),
    ),
  );
}

class _AddonRow extends StatelessWidget {
  const _AddonRow({required this.addon, required this.first, required this.last});
  final Addon addon;
  final bool first;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final a = addon;
    final usenet = a.manifestUrl == Addon.usenet.manifestUrl;
    final phone = Layout.isPhone(context);
    final logo = ClipRRect(
      borderRadius: BorderRadius.circular(11),
      child: SizedBox.square(
        dimension: 46,
        child: a.logo == null
            ? _Initial(a.name)
            : CachedNetworkImage(imageUrl: a.logo!, fit: BoxFit.cover, errorWidget: (_, _, _) => _Initial(a.name)),
      ),
    );
    final controls = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SettingsIconAction(icon: Icons.arrow_upward_rounded, tooltip: 'Move up', onTap: first ? null : () => Addons.move(a, -1)),
        SettingsIconAction(icon: Icons.arrow_downward_rounded, tooltip: 'Move down', onTap: last ? null : () => Addons.move(a, 1)),
        if (a.configureUrl != null)
          SettingsIconAction(
            icon: Icons.tune_rounded,
            tooltip: 'Configure (then paste the new link above)',
            onTap: () => launchUrl(Uri.parse(a.configureUrl!), mode: LaunchMode.externalApplication),
          ),
        // which of its plugins' catalogs to browse, and what its plugins said (a TV has no log of
        // its own to read)
        if (a.plugins) SettingsIconAction(icon: Icons.view_carousel_outlined, tooltip: 'Catalogs to browse', onTap: () => _showPluginCatalogs(context, a)),
        // which of a Stremio addon's catalogs are rows on Home (as a plugin repository's, above)
        if (!a.plugins && !a.builtIn && _AddonCatalogList.listed(a).isNotEmpty)
          SettingsIconAction(icon: Icons.view_carousel_outlined, tooltip: 'Rows on Home', onTap: () => _showAddonCatalogs(context, a)),
        if (a.plugins) SettingsIconAction(icon: Icons.receipt_long_rounded, tooltip: 'Plugin log', onTap: () => _showPluginLog(context)),
        // built-in Usenet is set up on a tab of its own
        if (usenet) SettingsIconAction(icon: Icons.tune_rounded, tooltip: 'Usenet settings', onTap: () => openSettingsTab(context, SettingsTab.usenet)),
        // a built-in addon is part of the app: it is turned off, not removed
        if (!a.builtIn) SettingsIconAction(icon: Icons.delete_outline_rounded, tooltip: 'Remove', danger: true, onTap: () => Addons.remove(a)),
        const SizedBox(width: 8),
        // (built-in Usenet's first time on shows its notice first)
        SettingsSwitch(value: a.enabled, onChanged: (on) => setAddonOn(context, a, on)),
      ],
    );
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(a.name, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: a.enabled ? VyseColors.text : VyseColors.textDim)),
            if (a.version.isNotEmpty) Text('v${a.version}', style: TextStyle(fontSize: 12, color: VyseColors.textFaint)),
            if (a.builtIn) const SettingsKind('Built in', Icons.verified_outlined),
            if (a.plugins) const SettingsKind('Plugins', Icons.code_rounded),
            if (a.catalogs.isNotEmpty || a.manifestUrl == Addon.tmdb.manifestUrl) const SettingsKind('Catalogs', Icons.view_carousel_outlined),
            if (a.meta) const SettingsKind('Details', Icons.info_outline_rounded),
            if (a.streams) const SettingsKind('Sources', Icons.play_circle_outline_rounded),
            if (a.subtitles) const SettingsKind('Subtitles', Icons.closed_caption_outlined),
          ],
        ),
        if (a.description.isNotEmpty) ...[
          const SizedBox(height: 5),
          Text(a.description, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: VyseColors.textDim, height: 1.35)),
        ],
        // built-in Usenet: what it still needs before it can search
        if (usenet) UsenetAddonNote(on: a.enabled),
        // TMDB off with nothing in its place: say what that leaves
        if (a.manifestUrl == Addon.tmdb.manifestUrl && !a.enabled && Addons.catalogAddons.isEmpty) ...[
          const SizedBox(height: 6),
          const Text(
            'With TMDB off and no metadata addon on, Home, Discover and search have nothing to show.',
            style: TextStyle(fontSize: 12.5, color: settingsDanger, height: 1.35),
          ),
        ],
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: phone
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [logo, const SizedBox(width: 14), Expanded(child: info)]),
                const SizedBox(height: 10),
                Align(alignment: Alignment.centerRight, child: controls),
              ],
            )
          : Row(
              children: [
                logo,
                const SizedBox(width: 16),
                Expanded(child: info),
                const SizedBox(width: 16),
                controls,
              ],
            ),
    );
  }
}

class _Initial extends StatelessWidget {
  const _Initial(this.name);
  final String name;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: VyseColors.accent.withValues(alpha: .18),
    child: Center(
      child: Text(name.isEmpty ? '?' : name.characters.first.toUpperCase(), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
    ),
  );
}
