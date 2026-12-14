/// What the Sources page lists, and in what order: its filters, its sorts, and an order that
/// holds still while addons are still answering. No widgets here, so it can be tested on its own.
library;

import 'addons.dart';

enum SourceSort {
  addon('Addon order'),
  seeders('Most seeded'),
  largest('Largest first'),
  smallest('Smallest first'),
  quality('Highest quality');

  const SourceSort(this.label);
  final String label;
}

enum SourceSize {
  small('Under 2 GB', 0, 2e9),
  medium('2–10 GB', 2e9, 10e9),
  large('10–30 GB', 10e9, 30e9),
  huge('Over 30 GB', 30e9, double.infinity);

  const SourceSize(this.label, this.min, this.max);
  final String label;
  final double min;
  final double max;
  bool has(AddonStream s) => s.size != null && s.size! >= min && s.size! < max;
}

enum SourceKind {
  instant('Instant'),
  p2p('Peer to peer');

  const SourceKind(this.label);
  final String label;
  bool has(AddonStream s) => this == p2p ? s.torrent : !s.torrent;
}

/// The Quality filter's choices, as [AddonStream.bucket] names them.
const sourceQualities = ['4K', '1080p', '720p', 'SD'];

/// The Source filter's choices, as [AddonStream.source] names them.
const sourceTypes = ['Remux', 'BluRay', 'WEB-DL', 'WEBRip', 'HDTV', 'DVD', 'Cam'];

/// The filters picked on the Sources page (all but the addon tab, which Clear leaves alone). A null
/// filter lets everything through.
class SourceFilters {
  const SourceFilters({this.sort = SourceSort.addon, this.quality, this.language, this.source, this.size, this.kind});

  final SourceSort sort;
  final String? quality;
  final String? language;
  final String? source;
  final SourceSize? size;
  final SourceKind? kind;

  /// Whether anything is filtered out (the sort is not a filter).
  bool get filtered => quality != null || language != null || source != null || size != null || kind != null;

  bool passes(AddonStream s) =>
      (quality == null || s.bucket == quality) &&
      (language == null || s.languages.contains(language)) &&
      (source == null || s.source == source) &&
      (size == null || size!.has(s)) &&
      (kind == null || kind!.has(s));

  @override
  bool operator ==(Object other) =>
      other is SourceFilters &&
      other.sort == sort &&
      other.quality == quality &&
      other.language == language &&
      other.source == source &&
      other.size == size &&
      other.kind == kind;

  @override
  int get hashCode => Object.hash(sort, quality, language, source, size, kind);
}

/// [streams] in [sort]'s order, then links that open elsewhere (a page, a YouTube video) after
/// everything that plays.
List<AddonStream> sortSources(Iterable<AddonStream> streams, SourceSort sort) {
  final l = streams.toList();
  switch (sort) {
    case SourceSort.addon:
      break;
    case SourceSort.seeders:
      l.sort((a, b) => (b.seeders ?? -1).compareTo(a.seeders ?? -1));
    case SourceSort.largest:
      l.sort((a, b) => (b.size ?? 0).compareTo(a.size ?? 0));
    case SourceSort.smallest:
      l.sort((a, b) => (a.size ?? 1 << 62).compareTo(b.size ?? 1 << 62));
    case SourceSort.quality:
      l.sort(Addons.byBest);
  }
  return [...l.where((s) => s.playable), ...l.where((s) => !s.playable)];
}

/// What tells one source on the list from another.
String sourceListKey(AddonStream s) =>
    '${s.addon.manifestUrl}|${s.infoHash ?? ''}|${s.nzbUrl ?? ''}|${s.fileIdx ?? ''}|${s.url}|${s.name}|${s.description}';

/// A list's order that holds still as items come in: an item on the list keeps its place (so the
/// one about to be picked never moves, nor does the row a remote's ring is on), and later ones go
/// below, in the order they are given among themselves. Another view (a sort, a filter, a tab)
/// puts the whole list in the given order afresh.
class StableOrder<T> {
  StableOrder(this.keyOf);

  final String Function(T) keyOf;
  List<String> _order = const [];
  Object? _view;

  /// Puts the list in the given order afresh on its next [apply], as another view would.
  void reset() {
    _order = const [];
    _view = null;
  }

  /// [items] (already sorted for [view]) in the held order.
  List<T> apply(Object? view, List<T> items) {
    if (view != _view) {
      _view = view;
      _order = const [];
    }
    // (two items alike in every way are told apart by their turn)
    final seen = <String, int>{};
    final keyed = <(String, T)>[
      for (final it in items)
        () {
          final k = keyOf(it);
          final n = seen[k] = (seen[k] ?? 0) + 1;
          return (n == 1 ? k : '$k#$n', it);
        }(),
    ];
    final byKey = {for (final (k, it) in keyed) k: it};
    final before = _order.toSet();
    _order = [
      for (final k in _order)
        if (byKey.containsKey(k)) k,
      for (final (k, _) in keyed)
        if (!before.contains(k)) k,
    ];
    return [for (final k in _order) byKey[k] as T];
  }
}
