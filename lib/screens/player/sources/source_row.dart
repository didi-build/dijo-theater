part of '../sources_page.dart';

// One source on the Sources page, and the rows around it: its text, badges and notes, and the skeleton shown while addons answer.

/// One source: its addon's logo, the description as the addon wrote it, and the template's badges
/// underneath.
/// Where a source that is a link goes: VyseTV (a Stremio link), YouTube, the browser (on a TV, a
/// phone), or nowhere: a message from the addon.
class _Opens extends StatelessWidget {
  const _Opens({required this.link, this.notice = false});
  final String link;
  final bool notice;

  @override
  Widget build(BuildContext context) {
    final tv = PlatformDetector.isTV() || LinuxTv.isTv || AppleTv.isTv;
    final youTube = link.contains('youtube.com/') || link.contains('youtu.be/');
    final where = notice
        ? 'A message from the addon, not a source'
        : StremioLink.parse(link) != null
        ? 'Opens in VyseTV'
        : (youTube && !LinuxTv.isTv && !AppleTv.isTv ? 'Opens on YouTube' : (tv ? 'Opens on your phone (QR code)' : 'Opens in your browser'));
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(notice ? Icons.info_outline_rounded : Icons.open_in_new_rounded, size: 14, color: VyseColors.accent),
        const SizedBox(width: 6),
        Flexible(
          child: Text(where, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: VyseColors.accent)),
        ),
      ],
    );
  }
}

class _SourceRow extends StatelessWidget {
  const _SourceRow({required this.stream, required this.phone, required this.onTap, this.playing = false});
  final AddonStream stream;
  final bool phone;
  final VoidCallback onTap;
  final bool playing; // the one on screen now (in the player's overlay)

  static Widget get _now => Text(
    'NOW PLAYING',
    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 1.2, color: VyseColors.accent),
  );

  @override
  Widget build(BuildContext context) {
    final s = stream;
    // a release name is one long word: it may break at its dots ("…REMUX.DV.HDR.HEVC.TrueHD…")
    final description = s.usenet ? [for (final l in s.description.split('\n')) l.contains(' ') ? l : l.replaceAll('.', '.​')].join('\n') : s.description;
    // a Usenet release: how it went before (AVAILABLE, UNAVAILABLE, an episode of the same
    // upload that failed or played), a season pack, a full disc, before the template's badges
    final badges = [if (s.usenet) for (final b in UsenetSearch.badgesOf(s)) _usenetBadge(b), ...s.badges];
    // the built-in Usenet source's results lead with what the release is ("4K WEB-DL • DV • HEVC")
    final headline = s.usenet && s.addon.manifestUrl == Addon.usenet.manifestUrl && s.name.trim().isNotEmpty ? s.name.trim() : null;
    // a torrent starts fetching its file list as soon as you point at it or press it
    void prepare() {
      if (s.torrent && !Debrid.active) Torrents.prepare(s.infoHash!, trackers: s.trackers, title: s.release);
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: MouseRegion(
        onEnter: (_) => prepare(),
        child: Listener(
          onPointerDown: (_) => prepare(),
          child: Pressable(
            onTap: onTap,
            builder: (context, hovered, pressed) => AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              padding: EdgeInsets.fromLTRB(phone ? 14 : 18, 14, phone ? 14 : 16, 14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                color: pressed ? const Color(0x1FFFFFFF) : (hovered ? const Color(0x14FFFFFF) : const Color(0x0BFFFFFF)),
                border: playing ? Border.all(color: VyseColors.accent.withValues(alpha: .55)) : null,
              ),
              child: phone
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (playing) ...[_now, const SizedBox(height: 8)],
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            AddonLogo(addon: s.addon, size: 34),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (headline != null) ...[Text(headline, maxLines: 1, overflow: TextOverflow.ellipsis, softWrap: false, style: _headStyle), const SizedBox(height: 3)],
                                  if (description.isNotEmpty) Text(description, maxLines: 7, overflow: TextOverflow.ellipsis, style: _descStyle),
                                  if (!s.playable) ...[SizedBox(height: description.isEmpty ? 0 : 8), _Opens(link: s.external!, notice: s.notice)],
                                ],
                              ),
                            ),
                            if (s.torrent) ...[const SizedBox(width: 6), _CopyMagnet(stream: s)],
                          ],
                        ),
                        if (badges.isNotEmpty) ...[const SizedBox(height: 12), BadgeRow(badges: badges)],
                      ],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AddonLogo(addon: s.addon, size: 44),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (playing) ...[_now, const SizedBox(height: 6)],
                              if (headline != null) ...[Text(headline, maxLines: 1, overflow: TextOverflow.ellipsis, softWrap: false, style: _headStyle), const SizedBox(height: 3)],
                              if (description.isNotEmpty) Text(description, maxLines: 7, overflow: TextOverflow.ellipsis, style: _descStyle),
                              if (!s.playable) ...[SizedBox(height: description.isEmpty ? 0 : 8), _Opens(link: s.external!, notice: s.notice)],
                              if (badges.isNotEmpty) ...[SizedBox(height: description.isEmpty ? 0 : 12), BadgeRow(badges: badges)],
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        AnimatedOpacity(
                          duration: const Duration(milliseconds: 140),
                          opacity: hovered ? 1 : 0,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (s.torrent) ...[_CopyMagnet(stream: s), const SizedBox(width: 6)],
                              const Padding(
                                padding: EdgeInsets.only(top: 2),
                                child: Icon(Icons.play_arrow_rounded, size: 22, color: VyseDark.text),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }

  static const _descStyle = TextStyle(fontSize: 13, height: 1.5, color: Color(0xFFB4B9D2));
  static const _headStyle = TextStyle(fontSize: 14, height: 1.4, fontWeight: FontWeight.w700, color: VyseDark.text);

  static final _never = RegExp(r'(?!)');

  /// A Usenet badge as a text tag, white on its own colour.
  static SourceBadge _usenetBadge(UsenetBadge b) => SourceBadge(
    id: 'usenet:${b.text}',
    group: 'usenet',
    name: b.text,
    pattern: _never,
    tag: switch (b.kind) {
      UsenetBadgeKind.available => 0xFF198754,
      UsenetBadgeKind.unavailable => 0xFF6C757D,
      UsenetBadgeKind.failed => 0xFFFD7E14,
      UsenetBadgeKind.played => 0xFF0AA2C0,
      UsenetBadgeKind.pack => 0xFF6F42C1,
      UsenetBadgeKind.other => 0xFF0B5ED7,
    },
    text: 0xFFFFFFFF,
  );
}

/// Copies a torrent source's magnet link, for opening it in another app.
class _CopyMagnet extends StatelessWidget {
  const _CopyMagnet({required this.stream});
  final AddonStream stream;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Copy magnet link',
    onPressed: () {
      Clipboard.setData(ClipboardData(text: Torrents.magnet(stream.infoHash!, trackers: stream.trackers, title: stream.release)));
      showToast(context, const Text('Magnet link copied', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.link_rounded);
    },
    icon: const Icon(Icons.link_rounded),
    iconSize: 18,
    color: VyseDark.textDim,
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints.tightFor(width: 28, height: 28),
  );
}

class _Primary extends StatelessWidget {
  const _Primary({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    builder: (context, hovered, pressed) => AnimatedScale(
      scale: pressed ? .97 : 1,
      duration: const Duration(milliseconds: 100),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        height: 42,
        padding: const EdgeInsets.fromLTRB(16, 0, 20, 0),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), color: hovered ? const Color(0xFFE6E7EE) : Colors.white),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.play_arrow_rounded, size: 22, color: Colors.black),
            const SizedBox(width: 6),
            Text(
              label,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Colors.black),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Secondary extends StatelessWidget {
  const _Secondary({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    builder: (context, hovered, pressed) => AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      height: 42,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        color: Colors.white.withValues(alpha: hovered ? .16 : .09),
      ),
      child: Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
    ),
  );
}

class _Note extends StatelessWidget {
  const _Note({required this.title, required this.text, required this.actions});
  final String title;
  final String text;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        Text(text, style: const TextStyle(fontSize: 13.5, color: VyseDark.textDim, height: 1.45)),
        const SizedBox(height: 16),
        Wrap(spacing: 10, runSpacing: 10, children: actions),
      ],
    ),
  );
}

/// A row-shaped placeholder that breathes while addons answer.
class _Skeleton extends StatefulWidget {
  const _Skeleton();

  @override
  State<_Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<_Skeleton> with SingleTickerProviderStateMixin {
  late final _c = Lean.loop(AnimationController(vsync: this, duration: const Duration(milliseconds: 1000)), reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (context, _) {
      final a = .04 + .03 * Curves.easeInOut.transform(_c.value);
      Widget bar(double w, double h) => Container(
        width: w,
        height: h,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(4),
          color: Colors.white.withValues(alpha: a),
        ),
      );
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: const Color(0x0BFFFFFF)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              bar(120, 13),
              const SizedBox(height: 10),
              bar(260, 10),
              const SizedBox(height: 7),
              bar(200, 10),
              const SizedBox(height: 12),
              bar(170, 17),
            ],
          ),
        ),
      );
    },
  );
}
