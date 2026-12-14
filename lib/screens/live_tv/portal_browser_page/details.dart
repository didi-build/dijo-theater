part of '../portal_browser_page.dart';

// A channel's details, and the strip with what is on now and next.

/// A channel's fuller picture: what's on, how far in, the blurb, and what follows. Asks for the
/// longer schedule once when it opens.
class _ChannelDetails extends StatefulWidget {
  const _ChannelDetails({required this.portal, required this.stream, required this.category, required this.touch, this.onWatch});
  final VerifiedPortal portal;
  final IptvStream stream;
  final String category;
  final bool touch;

  /// Shown as a Watch button where the channel isn't already playing beside it.
  final VoidCallback? onWatch;

  @override
  State<_ChannelDetails> createState() => _ChannelDetailsState();
}

class _ChannelDetailsState extends State<_ChannelDetails> {
  @override
  void initState() {
    super.initState();
    _ask();
    liveGuide.clock.addListener(_ask);
  }

  @override
  void didUpdateWidget(_ChannelDetails old) {
    super.didUpdateWidget(old);
    if (old.stream.streamId != widget.stream.streamId) _ask();
  }

  @override
  void dispose() {
    liveGuide.clock.removeListener(_ask);
    super.dispose();
  }

  /// The loader keeps it to one request per channel every ten minutes.
  void _ask() => liveGuide.wantSchedule(widget.portal, widget.stream);

  static String _left(Duration d) {
    final m = d.inMinutes;
    if (m < 1) return 'ending now';
    if (m < 60) return '$m min left';
    return '${m ~/ 60} h ${m % 60} min left';
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.stream;
    final sub = [if (widget.category.isNotEmpty) widget.category, if (widget.portal.name.isNotEmpty) widget.portal.name].join('  ·  ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(children: [
          _Logo(url: s.icon, size: 52),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(s.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, height: 1.2)),
                if (sub.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: VyseColors.textDim)),
                ],
              ],
            ),
          ),
          ValueListenableBuilder<Set<String>>(
            valueListenable: LiveFavorites.ids,
            builder: (context, _, _) => _StarButton(
              on: LiveFavorites.has(widget.portal, s),
              touch: widget.touch,
              onTap: () => LiveFavorites.toggle(widget.portal, s, url: xtreamUrl(widget.portal, s, IptvSection.live)),
            ),
          ),
        ]),
        if (widget.onWatch != null) ...[
          const SizedBox(height: 16),
          _AccentButton(icon: Icons.play_arrow_rounded, label: 'Watch', onTap: widget.onWatch!),
        ],
        const SizedBox(height: 20),
        ValueListenableBuilder<List<EpgEntry>?>(
          valueListenable: liveGuide.guideOf(widget.portal, s),
          builder: (context, guide, _) => ValueListenableBuilder<DateTime>(
            valueListenable: liveGuide.clock,
            builder: (context, _, _) => _schedule(context, guide),
          ),
        ),
      ],
    );
  }

  Widget _schedule(BuildContext context, List<EpgEntry>? guide) {
    final quiet = TextStyle(fontSize: 13, color: VyseColors.textFaint);
    if (guide == null) return Text('Loading the guide', style: quiet);
    final t = DateTime.now();
    final now = NowNext.of(guide, t).now;
    final later = [
      for (final e in guide)
        if (e.start.isAfter(t)) e,
    ].take(6).toList();
    if (now == null && later.isEmpty) return Text('No guide for this channel', style: quiet);
    final label = TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1, color: VyseColors.textFaint);
    final time = TextStyle(fontSize: 12.5, color: VyseColors.textDim, fontFeatures: [FontFeature.tabularFigures()]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (now != null) ...[
          Text('ON NOW', style: label.copyWith(color: accentOf(context))),
          const SizedBox(height: 6),
          Text(now.title.isEmpty ? 'Untitled' : now.title, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, height: 1.25)),
          const SizedBox(height: 4),
          Text('${guideTime(now.start)} – ${guideTime(now.stop)}  ·  ${_left(now.stop.difference(t))}', style: time),
          const SizedBox(height: 10),
          _Progress(NowNext(now, null).progress(t), height: 4),
          if (now.description.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(now.description.trim(), maxLines: 5, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: VyseColors.textDim, height: 1.45)),
          ],
          const SizedBox(height: 22),
        ],
        if (later.isNotEmpty) ...[
          Text('UP NEXT', style: label),
          const SizedBox(height: 8),
          for (final e in later)
            Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                ConstrainedBox(constraints: const BoxConstraints(minWidth: 50), child: Text(guideTime(e.start), style: time)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(e.title.isEmpty ? 'Untitled' : e.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5)),
                ),
              ]),
            ),
        ],
      ],
    );
  }
}

/// Now / next over the picture in full screen, like the full player's strip.
class _NowNextStrip extends StatefulWidget {
  const _NowNextStrip({required this.portal, required this.stream});
  final VerifiedPortal portal;
  final IptvStream stream;

  @override
  State<_NowNextStrip> createState() => _NowNextStripState();
}

class _NowNextStripState extends State<_NowNextStrip> {
  @override
  void initState() {
    super.initState();
    liveGuide.want(widget.portal, widget.stream);
    liveGuide.clock.addListener(_tick);
  }

  @override
  void didUpdateWidget(_NowNextStrip old) {
    super.didUpdateWidget(old);
    if (old.stream.streamId != widget.stream.streamId) {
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

  void _tick() => liveGuide.refresh(widget.portal, widget.stream);

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<List<EpgEntry>?>(
        valueListenable: liveGuide.guideOf(widget.portal, widget.stream),
        builder: (context, guide, _) => ValueListenableBuilder<DateTime>(
          valueListenable: liveGuide.clock,
          builder: (context, _, _) {
            final t = DateTime.now();
            final nn = NowNext.of(guide ?? const [], t);
            final now = nn.now, next = nn.next;
            if (now == null) return const SizedBox.shrink();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(children: [
                  Text('NOW  ', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: accentOf(context), letterSpacing: .6)),
                  Expanded(
                    child: Text(now.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                  ),
                  Text('${guideTime(now.start)} – ${guideTime(now.stop)}', style: TextStyle(fontSize: 12, color: VyseColors.textDim)),
                ]),
                const SizedBox(height: 6),
                _Progress(nn.progress(t)),
                if (next != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Next  ${guideTime(next.start)}  ${next.title}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: VyseColors.textDim),
                  ),
                ],
              ],
            );
          },
        ),
      );
}
