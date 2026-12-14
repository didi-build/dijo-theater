part of '../../jellyfin_client.dart';

const _HubRetryPolicy _libraryLookupRetry = (
  operation: 'Jellyfin library lookup',
  deadline: MediaServerTimeouts.libraryLookup,
);

/// Lookups by external id (TMDB, IMDb, TVDB).
mixin _JellyfinExternalIdMethods on _JellyfinClientInternals, _JellyfinBrowseMethods {
  /// Jellyfin removed `anyProviderIdEquals` (silently ignored on 10.11.10, so
  /// it returns the unfiltered page), leaving a title search verified against
  /// each candidate's inline `ProviderIds`. [plexGuid] is a Plex-only hint and
  /// has no meaning in Jellyfin's provider-id model, so it is ignored.
  ///
  /// Every title runs concurrently and every id-verified candidate of every
  /// title is returned: one movie can sit in both a 4K library and an HD
  /// library as two separate items (#1754), and a copy filed under another
  /// language's title is only reachable through that title (#2098). Id
  /// verification is the only correctness gate, so a title that hit cannot
  /// make its siblings redundant. [year] narrows the entry's own title to a
  /// ±1 window — `SearchTerm` is a substring match and the first page of a
  /// short title can fill with other shows.
  ///
  /// Jellyfin cannot report season ordering to a non-admin: on 10.11.10,
  /// `/Library/VirtualFolders` returns 403 and Series items omit
  /// `DisplayOrder`. Resolve against an unknown provider rather than guessing
  /// from `ProviderIds`, so only seasons on which TVDB and TMDB agree are gated.
  @override
  Future<List<MediaItem>?> findByExternalIds(
    ExternalIds ids, {
    required MediaKind kind,
    List<String> titles = const [],
    int? year,
    String? plexGuid,
    ExternalSeasonRef? season,
  }) async {
    final itemType = switch (kind) {
      MediaKind.movie => 'Movie',
      MediaKind.show => 'Series',
      _ => null,
    };
    if (itemType == null || !ids.hasAny || titles.isEmpty) return null;

    final seasonIndex = season?.agreedSeason;
    final shouldGateSeason = kind == MediaKind.show && seasonIndex != null && seasonIndex > 1;
    // Not `seasonIndex`: when the two providers disagree the season number is
    // unusable but the entry is still a sequel, and the ±1 window around a
    // sequel's own year excludes the parent show (its year is season one's).
    final skipYearWindow = season?.isSequel ?? false;

    // The window narrows the entry's own title only; broader forms are meant
    // to reach the parent show, whose year is not the entry's.
    final years = year != null && !skipYearWindow ? '${year - 1},$year,${year + 1}' : null;
    final pages = await Future.wait([
      for (var index = 0; index < titles.length; index++)
        _fetchItemsArray('/Items', {
          'userId': connection.userId,
          'SearchTerm': titles[index],
          'Recursive': 'true',
          'Limit': '50',
          'IncludeItemTypes': itemType,
          'Fields': 'ProviderIds,$_browseFields',
          'years': ?(index == 0 ? years : null),
          ...jellyfinImageQueryParameters,
        }, retry: _libraryLookupRetry),
    ]);
    final seen = <String>{};
    final matches = [
      for (final page in pages)
        for (final item in _mapItems(ExternalIds.jellyfinCandidatesMatching(page, ids)))
          if (seen.add(item.id)) item,
    ];
    if (matches.isEmpty) return const [];

    final kept = shouldGateSeason ? await _keepMatchesWithSeason(matches, seasonIndex) : matches;
    return Future.wait([for (final item in kept) _withLibraryFromAncestors(item)]);
  }

  /// Keep only the series that actually have [seasonIndex]. One
  /// `fetchChildren` per candidate, issued concurrently because the match list
  /// is deliberately never truncated (see
  /// [MediaServerClient.findByExternalIds]).
  Future<List<MediaItem>> _keepMatchesWithSeason(List<MediaItem> items, int seasonIndex) async {
    final kept = await Future.wait([
      for (final item in items)
        fetchChildren(
          item.id,
        ).then((children) => children.any((child) => child.kind == MediaKind.season && child.index == seasonIndex)),
    ]);
    return [
      for (var index = 0; index < items.length; index++)
        if (kept[index]) items[index],
    ];
  }
}
