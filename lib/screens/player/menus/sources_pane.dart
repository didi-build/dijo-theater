/// The Sources menu: the streams found for this title and the film sources still being asked.
library;

import 'package:flutter/material.dart';

import '../../../core/theme.dart';
import '../../../widgets/common.dart';
import '../tv_menus.dart';
import 'audio_pane.dart';
import 'menu_rows.dart';
import 'panel.dart';

enum SourceState { loading, ready, dead }

class MenuSource {
  const MenuSource({required this.name, this.note, this.quality, this.state = SourceState.ready, this.current = false, this.onTap});
  final String name;
  final String? note;
  final String? quality;
  final SourceState state;
  final bool current;
  final VoidCallback? onTap;
}

class SourcesPane extends StatelessWidget {
  const SourcesPane({super.key, required this.sources, this.now, this.onMore});
  final List<MenuSource> sources;
  final Widget? now; // what's playing, when it came from an addon
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    var i = 0;
    final tv = TvMenuScope.isIn(context);
    return _column(
      tv: tv,
      children: [
        if (now != null) Rise(index: i++, child: now!),
        for (final s in sources)
          Rise(
            index: i++,
            child: MenuRow(
              title: s.name,
              detail: switch (s.state) {
                SourceState.dead => 'Not working for this one · retry',
                SourceState.loading => 'Checking…',
                SourceState.ready => s.note,
              },
              value: s.quality,
              quiet: s.state == SourceState.dead,
              selected: s.current,
              live: true,
              leading: switch (s.state) {
                SourceState.dead => const _Dot(color: Color(0xFFFF5A5F)),
                SourceState.loading => const SizedBox.square(dimension: 10, child: CircularProgressIndicator(strokeWidth: 1.5, color: MenuInk.body)),
                SourceState.ready => null,
              },
              onTap: s.onTap,
            ),
          ),
        if (onMore != null)
          Rise(
            index: i++,
            child: MenuOnward(title: 'Choose another source', detail: 'Your addons’ list, over the video', onTap: onMore!),
          ),
      ],
    );
  }

  /// One column on a TV; the card's list everywhere else.
  static Widget _column({required bool tv, required List<Widget> children}) =>
      tv ? TvRail(title: 'Servers', width: 470, children: children) : MenuScroll(children: children);
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 8,
    height: 8,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: color,
      boxShadow: [BoxShadow(color: color.withValues(alpha: .55), blurRadius: 7)],
    ),
  );
}

/// One way to play from a film source: a Movy server, or one of a source's links.
class MenuLink {
  const MenuLink({required this.name, this.quality, this.format, this.audio, this.state, this.current = false, this.unsupported = false, this.onTap});
  final String name;

  /// This player can't play this kind of link (DASH in the Linux build): trying again won't help.
  final bool unsupported;
  final String? quality; // '1080p', '4K'… when it's known
  final String? format; // 'HLS', 'MP4', 'MKV'…
  final String? audio; // dubbed into this language
  final SourceState? state; // null: not tried yet
  final bool current;
  final VoidCallback? onTap;
}

class MenuFilmSource {
  const MenuFilmSource({
    required this.id,
    required this.name,
    required this.note,
    this.servers = false,
    this.state,
    this.links = const [],
    this.onOpen,
  });
  final String id;
  final String name;
  final String note;
  final bool servers; // its links are servers, each asked when it's tried (Movy)
  final SourceState? state; // its own lookup; null: not looked up yet
  final List<MenuLink> links;
  final VoidCallback? onOpen; // look it up (again)
}

/// Film and TV sources in the order they're asked. Each opens to its links, with their quality
/// and format, the way a subtitle language opens to its files. Nothing is looked up until it's
/// reached in the search, or opened here.
class FilmSourcesPane extends StatefulWidget {
  const FilmSourcesPane({super.key, required this.sources, this.hostOrder = false});
  final List<MenuFilmSource> sources;
  final bool hostOrder; // a party guest: the host's list and order
  @override
  State<FilmSourcesPane> createState() => _FilmSourcesPaneState();
}

class _FilmSourcesPaneState extends State<FilmSourcesPane> {
  String? _open; // the source being browsed

  @override
  Widget build(BuildContext context) {
    if (TvMenuScope.isIn(context)) return _tvRails();
    final open = widget.sources.where((s) => s.id == _open).firstOrNull;
    return MenuSlide(index: open == null ? 0 : 1, child: open == null ? _sources() : _links(open));
  }

  void _openSource(MenuFilmSource s) {
    setState(() => _open = s.id);
    if (s.state == null || s.state == SourceState.dead) s.onOpen?.call();
    // (on a TV its links are the column beside it: OK on a source goes on into them)
    if (TvMenuScope.isIn(context)) stepRightSoon(this);
  }

  /// On a TV: the sources in one column and, beside it, the links of the one opened (the one
  /// playing, until another is opened). Nothing is looked up until its source is opened.
  Widget _tvRails() {
    final sources = widget.sources;
    final playing = sources.where((s) => s.links.any((l) => l.current)).firstOrNull;
    final open = sources.where((s) => s.id == _open).firstOrNull ?? playing;
    return TvRails([
      TvRail(
        title: widget.hostOrder ? "In the host's order" : 'In your order',
        width: 330,
        children: [
          for (var n = 0; n < sources.length; n++)
            // the menu opens on the source that is playing (its link does nothing when pressed, so
            // the ring does not stop on it); with nothing playing, on the first source
            _source(n + 1, sources[n], start: playing == null ? n == 0 : identical(sources[n], playing), entry: open == null ? n == 0 : identical(sources[n], open)),
          TvNote(widget.hostOrder ? 'The host’s Settings → Sources sets this list' : 'Change the order in Settings → Sources'),
        ],
      ),
      if (open != null)
        TvRail(title: open.name, width: 420, count: open.links.isEmpty ? null : open.links.length, children: _tvLinks(open)),
    ]);
  }

  List<Widget> _tvLinks(MenuFilmSource s) {
    if (s.state == SourceState.loading && s.links.isEmpty) return [TvNote('Looking for links on ${s.name}…', busy: true)];
    if (s.state == SourceState.dead) {
      return [
        TvNote('${s.name} has nothing for this one'),
        if (s.onOpen != null) MenuOnward(title: 'Look again', detail: 'Asks ${s.name} once more', onTap: s.onOpen!),
      ];
    }
    if (s.links.isEmpty) return [TvNote(s.note)];
    // (coming in from the sources: the first link there is something to do with)
    final into = s.links.where((l) => !l.current && l.state != SourceState.loading).firstOrNull;
    return [for (final l in s.links) _link(l, entry: identical(l, into))];
  }

  Widget _sources() {
    var i = 0;
    return MenuScroll(
      children: [
        MenuCaption(widget.hostOrder ? "IN THE HOST'S ORDER" : 'IN YOUR ORDER'),
        for (var n = 0; n < widget.sources.length; n++) Rise(index: i++, child: _source(n + 1, widget.sources[n])),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 2),
          child: Text(
            widget.hostOrder ? 'The host’s Settings → Sources sets this list' : 'Change the order in Settings → Sources',
            style: const TextStyle(fontSize: 11.5, color: MenuInk.faint),
          ),
        ),
      ],
    );
  }

  Widget _source(int rank, MenuFilmSource s, {bool? start, bool entry = false}) {
    final now = s.links.where((l) => l.current).firstOrNull;
    final trying = s.links.where((l) => l.state == SourceState.loading).firstOrNull;
    final looking = s.state == SourceState.loading || trying != null;
    final dead = s.state == SourceState.dead;
    final failed = s.links.where((l) => l.state == SourceState.dead && !l.current).length;
    final unit = s.servers ? 'server' : 'link';
    final best = _best(s.links);
    final detail = now != null
        ? 'Playing ${now.name}'
        : s.state == SourceState.loading
        ? 'Looking for links…'
        : trying != null
        ? 'Trying ${trying.name}…'
        : dead
        ? 'Nothing for this one · look again'
        : s.state == null || (s.servers && failed == 0)
        ? s.note
        : [
            '${s.links.length} ${s.links.length == 1 ? unit : '${unit}s'}',
            if (best != null && !s.servers) 'up to $best',
            if (failed > 0) '$failed didn’t play',
          ].join(' · ');
    return MenuRow(
      title: s.name,
      detail: detail,
      value: now?.quality,
      selected: now != null,
      start: start,
      entry: entry,
      quiet: dead,
      chevron: true,
      leading: SizedBox(
        width: 18,
        child: Center(
          child: looking
              ? const SizedBox.square(dimension: 11, child: CircularProgressIndicator(strokeWidth: 1.5, color: MenuInk.body))
              : dead
              ? const _Dot(color: Color(0xFFFF5A5F))
              : Text(
                  '$rank',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: now != null ? VyseColors.accent : MenuInk.faint,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
        ),
      ),
      onTap: () => _openSource(s),
    );
  }

  static const _ranks = ['4K', '2160p', '1440p', '1080p', '720p', '480p', '360p'];

  /// The best quality a source's links say they have.
  static String? _best(List<MenuLink> links) {
    String? best;
    for (final l in links) {
      final r = _ranks.indexOf(l.quality ?? '');
      if (r >= 0 && (best == null || r < _ranks.indexOf(best))) best = l.quality;
    }
    return best;
  }

  Widget _links(MenuFilmSource s) {
    final looking = s.state == SourceState.loading || (s.state == null && !s.servers);
    final unit = s.servers ? 'servers' : 'links';
    return MenuScroll(
      children: [
        Pressable(
          onTap: () => setState(() => _open = null),
          builder: (context, hovered, _) => Padding(
            padding: const EdgeInsets.fromLTRB(6, 4, 12, 6),
            child: Row(
              children: [
                Icon(Icons.chevron_left_rounded, size: 23, color: hovered ? Colors.white : MenuInk.dim),
                const SizedBox(width: 3),
                Expanded(
                  child: Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, letterSpacing: -.15, color: MenuInk.title)),
                ),
                const SizedBox(width: 8),
                if (s.links.isNotEmpty) Text('${s.links.length} $unit', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: MenuInk.faint)),
              ],
            ),
          ),
        ),
        if (looking && s.links.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
            child: Row(
              children: [
                const SizedBox.square(dimension: 15, child: CircularProgressIndicator(strokeWidth: 1.8, color: Colors.white)),
                const SizedBox(width: 12),
                Expanded(child: Text('Looking for links on ${s.name}…', style: const TextStyle(fontSize: 13, color: MenuInk.body))),
              ],
            ),
          )
        else if (s.state == SourceState.dead) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
            child: Text('${s.name} has nothing for this one', style: const TextStyle(fontSize: 13, color: MenuInk.dim)),
          ),
          if (s.onOpen != null) MenuOnward(title: 'Look again', detail: 'Asks ${s.name} once more', onTap: s.onOpen!),
        ] else
          for (var i = 0; i < s.links.length; i++) Rise(index: i, child: _link(s.links[i])),
      ],
    );
  }

  Widget _link(MenuLink l, {bool entry = false}) {
    final dead = !l.current && l.state == SourceState.dead;
    final trying = l.state == SourceState.loading;
    return MenuRow(
      title: l.name,
      detail: l.current
          ? 'Playing now'
          : trying
          ? 'Checking it plays…'
          : dead
          ? (l.unsupported ? 'This player can’t play ${l.format ?? 'these'} links' : 'Didn’t play · try again')
          : null,
      value: l.quality ?? (l.format == 'HLS' ? 'Auto' : null),
      tags: [
        if (l.audio != null) MenuTag(audioTag(l.audio!), strong: true),
        if (l.format != null) MenuTag(l.format!),
      ],
      selected: l.current,
      entry: entry,
      live: true,
      quiet: dead,
      leading: trying
          ? const SizedBox.square(dimension: 10, child: CircularProgressIndicator(strokeWidth: 1.5, color: MenuInk.body))
          : dead
          ? const _Dot(color: Color(0xFFFF5A5F))
          : null,
      onTap: l.current || trying ? null : l.onTap,
    );
  }
}

/// What's playing from an addon: its logo, its line, its badges.
class MenuNow extends StatelessWidget {
  const MenuNow({super.key, required this.title, required this.leading, this.badges});
  final String title;
  final Widget leading;
  final Widget? badges;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(13, 8, 13, 10),
    child: Row(
      children: [
        leading,
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: -.1, color: MenuInk.title)),
              if (badges != null) Padding(padding: const EdgeInsets.only(top: 5), child: badges),
            ],
          ),
        ),
        const SizedBox(width: 10),
        const LiveBars(),
      ],
    ),
  );
}
