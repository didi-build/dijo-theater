part of '../sources_page.dart';

// An addon's logo and a source's badges: on the Sources page, and in the player.

/// The addon's own logo (its first letter when it has none), named in a tooltip.
class AddonLogo extends StatelessWidget {
  const AddonLogo({super.key, required this.addon, required this.size});
  final Addon addon;
  final double size;

  @override
  Widget build(BuildContext context) {
    final letter = Container(
      color: const Color(0x1FFFFFFF),
      alignment: Alignment.center,
      child: Text(
        addon.name.isEmpty ? '?' : addon.name.characters.first.toUpperCase(),
        style: TextStyle(fontSize: size * .42, fontWeight: FontWeight.w800, color: VyseDark.textDim),
      ),
    );
    return Tooltip(
      message: addon.name,
      waitDuration: tooltipWait(const Duration(milliseconds: 400)),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * .24),
        child: SizedBox.square(
          dimension: size,
          child: addon.logo == null
              ? letter
              : CachedNetworkImage(
                  imageUrl: addon.logo!,
                  fit: BoxFit.cover,
                  memCacheWidth: (size * 3).round(),
                  placeholder: (_, _) => const ColoredBox(color: Color(0x14FFFFFF)),
                  errorWidget: (_, _, _) => letter,
                ),
        ),
      ),
    );
  }
}

/// The badges, as their images at one height (or as text tags, for badges without one).
class BadgeRow extends StatelessWidget {
  const BadgeRow({super.key, required this.badges, this.height = 19});
  final List<SourceBadge> badges;
  final double height;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 7,
    runSpacing: 7,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [for (final b in badges) _BadgeView(badge: b, height: height)],
  );
}

class _BadgeView extends StatelessWidget {
  const _BadgeView({required this.badge, required this.height});
  final SourceBadge badge;
  final double height;

  static String _plain(String s) => s.replaceAll(RegExp(r'[^\x20-\x7E]'), '').trim();

  @override
  Widget build(BuildContext context) {
    final b = badge;
    final tag = Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        color: b.tag != null && (b.tag! >> 24) > 0 ? Color(b.tag!) : const Color(0x1AFFFFFF),
        border: b.border != null && (b.border! >> 24) > 0 ? Border.all(color: Color(b.border!)) : null,
      ),
      // (as wide as its words: a tag in a row of badges doesn't take the row)
      child: Center(
        widthFactor: 1,
        child: Text(
          _plain(b.name),
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
            letterSpacing: .3,
            color: b.text != null && (b.text! >> 24) > 0 ? Color(b.text!) : VyseDark.textDim,
          ),
        ),
      ),
    );
    if (b.image == null) return tag;
    return Tooltip(
      message: _plain(b.name),
      waitDuration: tooltipWait(const Duration(milliseconds: 500)),
      child: CachedNetworkImage(
        imageUrl: b.image!,
        height: height,
        fit: BoxFit.contain,
        memCacheHeight: (height * 3).round(), // some are 2000 px wide; keep them light
        fadeInDuration: const Duration(milliseconds: 150),
        placeholder: (_, _) => SizedBox(height: height, width: height * 2),
        errorWidget: (_, _, _) => tag,
      ),
    );
  }
}
