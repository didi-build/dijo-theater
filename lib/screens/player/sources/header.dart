part of '../sources_page.dart';

// The Sources page's header: the backdrop, the title's art, the back button and the heading.

/// Over the player: the video, blurred and dimmed, behind the list.
class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.on, required this.child});
  final bool on;
  final Widget child;

  @override
  Widget build(BuildContext context) => !on
      ? child
      : Stack(
          children: [
            Positioned.fill(
              // Lean (a TV): dimmed only. The video is on a surface of its own behind the
              // interface, where a blur can't reach it, so this one blurred nothing and still
              // cost an off-screen copy of the screen for every frame.
              child: Lean.on
                  ? const ColoredBox(color: Color(0xB8121212))
                  : ClipRect(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                  child: const ColoredBox(color: Color(0xB8121212)),
                ),
              ),
            ),
            Positioned.fill(child: child),
          ],
        );
}

/// The art as the two masks and the fade leave it, without them (lean, core/lean.dart): at half
/// strength, melting into the page on the left and at the bottom. Over a page of one colour, a
/// picture faded and masked away is that picture under veils of the page's colour, and those
/// are plain draws where each mask is an off-screen copy of two thirds of the screen.
class _LeanArt extends StatelessWidget {
  const _LeanArt({required this.url});
  final String? url;

  @override
  Widget build(BuildContext context) {
    const bg = VyseDark.bg;
    final u = url;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (u == null)
          ColoredBox(color: Color.lerp(bg, VyseDark.surface, .5)!)
        else
          LayoutBuilder(
            builder: (context, c) => CachedNetworkImage(
              imageUrl: u,
              fit: BoxFit.cover,
              alignment: Alignment.topCenter,
              memCacheWidth: _wideDecode(context, c),
              fadeInDuration: const Duration(milliseconds: 400),
              color: bg.withValues(alpha: .5),
              colorBlendMode: BlendMode.srcOver,
              placeholder: (_, _) => const ColoredBox(color: bg),
              errorWidget: (_, _, _) => const ColoredBox(color: bg),
            ),
          ),
        Scrim.left(alphas: [1, .4, 0], stops: [0, .35, .7]),
        Scrim.bottom(alphas: [1, 0], stops: [0, .45]),
      ],
    );
  }
}

class _Art extends StatelessWidget {
  const _Art({required this.url});
  final String? url;

  @override
  Widget build(BuildContext context) => url == null
      ? const ColoredBox(color: VyseDark.surface)
      : LayoutBuilder(
          builder: (context, c) => CachedNetworkImage(
            imageUrl: url!,
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
            memCacheWidth: _wideDecode(context, c),
            fadeInDuration: const Duration(milliseconds: 400),
            placeholder: (_, _) => const ColoredBox(color: VyseDark.bg),
            errorWidget: (_, _, _) => const ColoredBox(color: VyseDark.bg),
          ),
        );
}

/// The decode width of a backdrop (16:9 at the widest) covering a box of [c]: as wide as it is
/// drawn, which in a box taller than 16:9 is wider than the box.
int? _wideDecode(BuildContext context, BoxConstraints c) =>
    NetImage.decodeWidthFor(context, math.max(c.maxWidth, c.maxHeight.isFinite ? c.maxHeight * 16 / 9 : 0), most: 3840);

class _Back extends StatelessWidget {
  const _Back({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    builder: (context, hovered, _) => AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white.withValues(alpha: hovered ? .14 : .07),
      ),
      child: const Icon(Icons.arrow_back_rounded, size: 20, color: VyseDark.text),
    ),
  );
}

/// The title as its logo (or its name), the episode, and a line of facts.
class _Heading extends StatelessWidget {
  const _Heading({required this.info, required this.logo, required this.compact});
  final _Info info;
  final Future<String?> logo;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final name = info.show.isNotEmpty ? info.show : info.title;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        FutureBuilder<String?>(
          future: logo,
          builder: (context, snap) => snap.data == null
              ? Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: compact ? 28 : 36, height: 1.05, fontWeight: FontWeight.w800, letterSpacing: -1),
                )
              : ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: compact ? 56 : 92, maxWidth: compact ? 240 : 360),
                  child: CachedNetworkImage(
                    imageUrl: snap.data!,
                    fit: BoxFit.contain,
                    alignment: Alignment.bottomLeft,
                    memCacheWidth: NetImage.decodeWidthFor(context, compact ? 240 : 360),
                    errorWidget: (_, _, _) => Text(name, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
                  ),
                ),
        ),
        if (info.episode != null) ...[
          SizedBox(height: compact ? 10 : 16),
          Text(
            info.episode!.toUpperCase(),
            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 1.3, color: VyseDark.textDim),
          ),
          const SizedBox(height: 3),
          Text(
            info.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: compact ? 17 : 20, fontWeight: FontWeight.w700, letterSpacing: -.3),
          ),
        ],
        if (info.meta.isNotEmpty) ...[
          SizedBox(height: compact ? 6 : 10),
          Text(
            info.meta.join('   ·   '),
            style: const TextStyle(fontSize: 13, color: VyseDark.textDim, fontWeight: FontWeight.w600),
          ),
        ],
      ],
    );
  }
}
