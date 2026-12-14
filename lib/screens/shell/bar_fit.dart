/// The phone bottom bar's arithmetic, kept apart from its widgets so it can be tested alone.
library;

/// With More: which sections fit in a bar of [most] destinations (Profile included) and which go
/// behind More. When every section fits beside Profile, there is no More; otherwise More takes a
/// place too, so the bar holds `most - 2` sections.
({List<T> shown, List<T> more}) splitForMore<T>(List<T> items, int most) {
  final shown = items.length <= most - 1 ? items : items.take(most - 2).toList();
  return (shown: shown, more: items.skip(shown.length).toList());
}

/// The sliding bar: the scroll offset that puts the item at [index] (each [itemExtent] wide) in
/// the middle of a [viewport]-wide bar, kept within `0..maxExtent`.
double centeredOffset(int index, double itemExtent, double viewport, double maxExtent) =>
    (index * itemExtent - (viewport - itemExtent) / 2).clamp(0.0, maxExtent);
