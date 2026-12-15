part of '../portal_browser_page.dart';

// A channel's row in the list, with its guide lines.

/// One channel with what's on. It asks for its guide when it comes on screen and gives the
/// request up if it scrolls away first, so a long list only loads what you stop on.
class _ChannelRow extends StatefulWidget {
  const _ChannelRow({
    required this.portal,
    required this.stream,
    required this.selected,
    required this.favorite,
    required this.alive,
    required this.touch,
    required this.onTap,
    required this.onFavorite,
    this.onInfo,
  });

  final VerifiedPortal portal;
  final IptvStream stream;

  /// Playing in the pane beside the list.
  final bool selected;
  final bool favorite;

  /// What the alive check found; null before it has looked.
  final bool? alive;
  final bool touch;
  final VoidCallback onTap;
  final VoidCallback onFavorite;

  /// Layouts without a details pane get an info button instead.
  final VoidCallback? onInfo;

  @override
  State<_ChannelRow> createState() => _ChannelRowState();
}

class _ChannelRowState extends State<_ChannelRow> {
  @override
  void initState() {
    super.initState();
    liveGuide.want(widget.portal, widget.stream);
    liveGuide.clock.addListener(_tick);
  }

  @override
  void didUpdateWidget(_ChannelRow old) {
    super.didUpdateWidget(old);
    if (old.stream.streamId != widget.stream.streamId || old.portal.key != widget.portal.key) {
      liveGuide.unwant(old.portal, old.stream);
      liveGuide.want(widget.portal, widget.stream);
    }
  }

  @override
  void dispose() {
    liveGuide.clock.removeListener(_tick);
    liveGuide.unwant(widget.portal, widget.stream);
    super.dispose();
  }

  /// Still on screen a while later: fetch again only if what it holds has all aired.
  void _tick() => liveGuide.refresh(widget.portal, widget.stream);

  @override
  Widget build(BuildContext context) {
    final accent = accentOf(context);
    final s = widget.stream;
    final selected = widget.selected;
    return Pressable(
      onTap: widget.onTap,
      builder: (context, hovered, _) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        padding: const EdgeInsets.only(left: 10, right: 2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(13),
          color: selected ? accent.withValues(alpha: .12) : VyseColors.ink.withValues(alpha: hovered ? .05 : 0),
          // (with a remote the ring is the outline: the playing row's own border beside it read as two
          // focus rings, a Samsung tester, 2026-11-27; its tint and play mark say it is playing)
          border: Border.all(color: selected && !InputModeTracker.isKeyboardMode(context) ? accent.withValues(alpha: .65) : Colors.transparent),
        ),
        child: Row(children: [
          _Logo(url: s.icon, size: 44),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  if (selected) ...[
                    Icon(Icons.play_arrow_rounded, size: 16, color: accent),
                    const SizedBox(width: 3),
                  ] else if (widget.alive != null) ...[
                    Container(
                      width: 6,
                      height: 6,
                      // the alive check's own green, as on the channel tiles
                      decoration: BoxDecoration(shape: BoxShape.circle, color: widget.alive! ? const Color(0xFF2BD67B) : VyseColors.textFaint),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Expanded(
                    child: Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, height: 1.25)),
                  ),
                ]),
                const SizedBox(height: 3),
                ValueListenableBuilder<List<EpgEntry>?>(
                  valueListenable: liveGuide.guideOf(widget.portal, s),
                  builder: (context, guide, _) => ValueListenableBuilder<DateTime>(
                    valueListenable: liveGuide.clock,
                    builder: (context, _, _) => _GuideLines(guide: guide),
                  ),
                ),
              ],
            ),
          ),
          _StarButton(on: widget.favorite, touch: widget.touch, onTap: widget.onFavorite),
          if (widget.onInfo != null) _IconTool(icon: Icons.info_outline_rounded, tooltip: 'Guide and details', touch: widget.touch, onTap: widget.onInfo!),
        ]),
      ),
    );
  }
}

/// The two guide lines of a row: the programme on now, then its times around a progress bar
/// with what follows. Always the same height, so a row doesn't jump when its guide arrives.
class _GuideLines extends StatelessWidget {
  const _GuideLines({required this.guide});

  /// null while it loads; empty when there is none.
  final List<EpgEntry>? guide;

  static TextStyle get _title => TextStyle(fontSize: 12.5, color: VyseColors.textDim, height: 1.25);
  static TextStyle get _time => TextStyle(fontSize: 12, color: VyseColors.textFaint, height: 1.25, fontFeatures: [FontFeature.tabularFigures()]);

  @override
  Widget build(BuildContext context) {
    final list = guide;
    if (list == null) {
      // waiting for its turn: two faint bars where the lines will be
      return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(' ', style: _title),
        const SizedBox(height: 4),
        SizedBox(height: _time.fontSize! * 1.25, child: const Align(alignment: Alignment.centerLeft, child: _Progress(0))),
      ]);
    }
    final t = DateTime.now();
    final nn = NowNext.of(list, t);
    // (a programme whose title is an id is no guide at all: see looksLikeId)
    final now = nn.now == null || looksLikeId(nn.now!.title) ? null : nn.now;
    final next = nn.next == null || looksLikeId(nn.next!.title) ? null : nn.next;
    if (now == null) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(
          next == null ? 'No guide' : 'Next  ${guideTime(next.start)}  ${next.title}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _title.copyWith(color: next == null ? VyseColors.textFaint : VyseColors.textDim),
        ),
        const SizedBox(height: 4),
        Text(' ', style: _time),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text(now.title.isEmpty ? 'Untitled' : now.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: _title),
      const SizedBox(height: 4),
      LayoutBuilder(builder: (context, box) {
        // Measured, so it can't overflow: a narrow row drops the next title first, then the
        // times, and always keeps the bar.
        final times = _timeWidth(context) * 2 + 14;
        final bar = Expanded(flex: 4, child: _Progress(nn.progress(t)));
        if (box.maxWidth < times + 24) {
          return SizedBox(height: MediaQuery.textScalerOf(context).scale(_time.fontSize!) * 1.25, child: Row(children: [bar]));
        }
        return _timeRow(now, box.maxWidth - times - 9 >= 130 ? next : null, bar);
      }),
    ]);
  }

  Widget _timeRow(EpgEntry now, EpgEntry? next, Widget bar) => Row(children: [
        Text(guideTime(now.start), style: _time),
        const SizedBox(width: 7),
        bar,
        const SizedBox(width: 7),
        Text(guideTime(now.stop), style: _time),
        if (next != null && next.title.isNotEmpty) ...[
          const SizedBox(width: 9),
          Expanded(
            flex: 7,
            child: Text.rich(
              TextSpan(children: [
                const TextSpan(text: 'Next  '),
                TextSpan(text: next.title, style: TextStyle(color: VyseColors.textDim)),
              ]),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _time,
            ),
          ),
        ],
      ]);

  /// How wide a time is drawn, measured once per font and text size.
  static Object? _timeKey;
  static double _timeW = 32;
  static double _timeWidth(BuildContext context) {
    final style = DefaultTextStyle.of(context).style.merge(_time);
    final scaler = MediaQuery.textScalerOf(context);
    final key = (style.fontFamily, scaler);
    if (key == _timeKey) return _timeW;
    final painter = TextPainter(text: TextSpan(text: '00:00', style: style), textDirection: TextDirection.ltr, textScaler: scaler, maxLines: 1)..layout();
    _timeKey = key;
    _timeW = painter.width;
    painter.dispose();
    return _timeW;
  }
}
