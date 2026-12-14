/// What a portal's browser lists: its categories (Favorites and All first), the channels, films
/// or series in the open one, narrowed by search, and in the order picked. No widgets here, so it
/// is tested on its own.
library;

import '../../core/format.dart' show fmtThousands;
import '../../models/iptv/iptv_models.dart';

enum ChannelSort { portal, az, za }

/// Stands in for a category id: the Favorites entry isn't one of the portal's categories.
const favoritesCategoryId = '\u0000favorites';

/// Whether [id] means every category, as portals and the browser write it.
bool isAllCategory(String? id) => id == null || id.isEmpty || id == 'all' || id == '*';

/// What a section holds, more than one: channels, movies or series.
String sectionNoun(IptvSection section) => switch (section) {
  IptvSection.live => 'channels',
  IptvSection.vod => 'movies',
  IptvSection.series => 'series',
};

/// [n] of what [section] holds, in words: "1 channel", "12,400 movies".
String countedStreams(IptvSection section, int n) {
  final one = switch (section) {
    IptvSection.live => 'channel',
    IptvSection.vod => 'movie',
    IptvSection.series => 'series',
  };
  return '${fmtThousands(n)} ${n == 1 ? one : sectionNoun(section)}';
}

/// The open category's [streams] ([categoryId], or all of them), or with [favorite] given the
/// favorites instead; then those whose name has [query] in it, and with [working] given only those
/// it says work.
List<IptvStream> filterStreams(
  Iterable<IptvStream> streams, {
  String? categoryId,
  String query = '',
  bool Function(IptvStream)? favorite,
  bool Function(IptvStream)? working,
}) {
  final all = isAllCategory(categoryId);
  final q = query.trim().toLowerCase();
  return [
    for (final s in streams)
      if ((favorite != null ? favorite(s) : all || s.categoryId == categoryId) &&
          (q.isEmpty || s.name.toLowerCase().contains(q)) &&
          (working == null || working(s)))
        s,
  ];
}

/// [streams] in [sort]'s order: as the portal gives them, or by name either way.
List<IptvStream> sortStreams(List<IptvStream> streams, ChannelSort sort) {
  if (sort == ChannelSort.portal) return streams;
  final keyed = [for (final s in streams) (s.name.toLowerCase(), s)]..sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final k in sort == ChannelSort.az ? keyed : keyed.reversed) k.$2];
}

/// How many of [streams] each category holds, and how many are favorites ([favorite], when given).
({Map<String, int> byCategory, int favorites}) countStreams(Iterable<IptvStream> streams, {bool Function(IptvStream)? favorite}) {
  final counts = <String, int>{};
  var fav = 0;
  for (final s in streams) {
    counts[s.categoryId] = (counts[s.categoryId] ?? 0) + 1;
    if (favorite != null && favorite(s)) fav++;
  }
  return (byCategory: counts, favorites: fav);
}

/// The category list as shown: Favorites (when [favorites], its count, is given) and All first,
/// then the portal's [categories] that hold something (all of them before the counts are known),
/// A to Z when [az], and each narrowed by [query].
List<({String id, String name, int count})> portalCategories(
  List<IptvCategory> categories,
  Map<String, int> counts, {
  required String allLabel,
  required int allCount,
  int? favorites,
  String query = '',
  bool az = false,
}) {
  final q = query.trim().toLowerCase();
  bool hit(String name) => q.isEmpty || name.toLowerCase().contains(q);
  final portal = [
    for (final c in categories)
      if (((counts[c.id] ?? 0) > 0 || counts.isEmpty) && hit(c.name)) c,
  ];
  if (az) portal.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return [
    if (favorites != null && hit('Favorites')) (id: favoritesCategoryId, name: 'Favorites', count: favorites),
    if (hit(allLabel)) (id: '', name: allLabel, count: allCount),
    for (final c in portal) (id: c.id, name: c.name, count: counts[c.id] ?? 0),
  ];
}

/// The portal's own categories among [ids] (Favorites and All aren't counted).
int realCategoryCount(Iterable<String> ids) => ids.where((id) => id.isNotEmpty && id != favoritesCategoryId).length;
