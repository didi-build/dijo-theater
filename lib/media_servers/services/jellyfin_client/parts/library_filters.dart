part of '../../jellyfin_client.dart';

/// Library filter facets, genres and sort options. Jellyfin answers `/Items/Filters`; Emby lists each facet on its own route.
mixin _JellyfinLibraryFilterMethods on _JellyfinClientInternals, _JellyfinBrowseMethods {
  /// Jellyfin's `/Items/Filters` returns Genres / OfficialRatings / Tags /
  /// Years in one call. Emby has no aggregate or official-rating route, so its
  /// branch concurrently reads `/Genres`, `/Tags`, and `/Years`. The
  /// unwatched/unplayed boolean remains synthetic because both dialects expose
  /// it as an `/Items` query filter. Keys are translated to Plex's filter
  /// naming so a selection round-trips through the neutral clause model
  /// unchanged; the synthesised `MediaFilter.key` keeps the historic
  /// `jellyfin:` prefix so existing cached preferences remain valid.
  @override
  Future<LibraryFilterResult> fetchLibraryFiltersWithValues(String libraryId, {MediaKind? libraryKind}) async {
    // MediaBrowser can negate the played state (`Filters=IsPlayed`) but
    // nothing else: `/Items` has no `IsNotFavorite`, and `isFavorite=false`
    // is a UserData join that also drops every item the user never touched
    // (0 of 250 series on a library with no favorites). The value facets have
    // no per-field exclusion either, so both declare equality only and the
    // editor hides the include/exclude control for them.
    const booleanOperators = [LibraryFilterOperator.is_, LibraryFilterOperator.isNot];
    const valueOperators = [LibraryFilterOperator.is_];
    final filters = <MediaFilter>[
      MediaFilter(
        filter: MediaFilterField.unwatched,
        filterType: MediaFilterType.boolean,
        key: 'jellyfin:unwatched',
        title: libraryKind?.isMusic == true
            ? t.libraries.filterCategories.unplayed
            : t.libraries.filterCategories.unwatched,
        type: 'filter',
        operators: booleanOperators,
      ),
      MediaFilter(
        filter: MediaFilterField.favorite,
        filterType: MediaFilterType.boolean,
        key: 'jellyfin:favorite',
        title: t.libraries.filterCategories.favorites,
        type: 'filter',
        operators: valueOperators,
      ),
    ];
    final data = await _safeFetchFilterPayload(libraryId);
    if (data == null) return LibraryFilterResult(filters: filters, cachedValues: const {});
    List<String> stringList(Object? raw) {
      if (raw is! List) return const [];
      return raw.whereType<String>().where((s) => s.isNotEmpty).toList();
    }

    List<String> yearList(Object? raw) {
      if (raw is! List) return const [];
      return raw
          .map(
            (year) => switch (year) {
              final num value => value.toInt().toString(),
              final String value => value,
              _ => '',
            },
          )
          .where((year) => year.isNotEmpty)
          .toList();
    }

    final raw = <String, List<String>>{
      'genre': stringList(data['Genres']),
      'contentRating': stringList(data['OfficialRatings']),
      'tag': stringList(data['Tags']),
      'year': yearList(data['Years']),
    };

    const order = ['genre', 'year', 'contentRating', 'tag'];
    final titles = {
      'genre': t.libraries.filterCategories.genre,
      'year': t.libraries.filterCategories.year,
      'contentRating': t.libraries.filterCategories.contentRating,
      'tag': t.libraries.filterCategories.tag,
    };
    final values = <String, List<MediaFilterValue>>{};
    for (final key in order) {
      final entries = raw[key];
      if (entries == null || entries.isEmpty) continue;
      filters.add(
        MediaFilter(
          filter: key,
          filterType: key == MediaFilterField.year ? MediaFilterType.integer : MediaFilterType.tag,
          key: 'jellyfin:$key',
          title: titles[key] ?? key,
          type: 'filter',
          operators: valueOperators,
        ),
      );
      final sorted = List<String>.from(entries);
      if (key == 'year') {
        sorted.sort((a, b) => (int.tryParse(b) ?? 0).compareTo(int.tryParse(a) ?? 0));
      } else {
        sorted.sort();
      }
      values[key] = sorted.map((v) => MediaFilterValue(key: v, title: v)).toList();
    }
    return LibraryFilterResult(filters: filters, cachedValues: values);
  }

  /// `/Genres` scoped to the library and to the item type its Browse tab
  /// lists: unscoped, a show library also reports genres no show carries
  /// (2 of 32 on Jellyfin 10.11), and those tiles would filter Browse down to
  /// nothing. A genre is selected by name, as in
  /// [fetchLibraryFiltersWithValues]. Emby serves the same route (see
  /// [_fetchFilterFacet]).
  @override
  Future<List<LibraryGenre>> fetchLibraryGenres(String libraryId, {required MediaKind libraryKind}) async {
    final rows = await _fetchItemsArray('/Genres', {
      'UserId': connection.userId,
      'ParentId': libraryId,
      'Recursive': 'true',
      'IncludeItemTypes': ?switch (libraryKind) {
        MediaKind.movie => 'Movie',
        MediaKind.show => 'Series',
        _ => null,
      },
      'SortBy': 'SortName',
      'EnableImageTypes': 'Primary',
      'ImageTypeLimit': '1',
      'EnableTotalRecordCount': 'false',
    });
    final genres = <LibraryGenre>[];
    for (final row in rows) {
      final id = row['Id'];
      final name = row['Name'];
      if (name is! String || name.isEmpty) continue;
      final imageTags = row['ImageTags'];
      final primaryTag = imageTags is Map<String, dynamic> ? imageTags['Primary'] : null;
      genres.add(
        LibraryGenre(
          title: name,
          filterValue: name,
          artPath: id is String && id.isNotEmpty && primaryTag is String && primaryTag.isNotEmpty
              ? '/Items/${_segment(id)}/Images/Primary?tag=${Uri.encodeComponent(primaryTag)}'
              : null,
        ),
      );
    }
    return genres;
  }

  Future<Map<String, dynamic>?> _safeFetchFilterPayload(String libraryId) async {
    if (!dialect.supportsAggregateItemFilters) {
      // Emby 4.9.5 returns 404 for `/Items/Filters`; its three facet routes below are verified 200.
      return _safeFetchFilterFacets(libraryId);
    }

    try {
      final response = await _http.get(
        '/Items/Filters',
        queryParameters: {'userId': connection.userId, 'ParentId': libraryId},
        timeout: _filtersTimeout,
      );
      throwIfHttpError(response);
      final data = response.data;
      return data is Map<String, dynamic> ? data : null;
    } on MediaServerHttpException catch (e, st) {
      if (!e.isTransient) rethrow;
      appLogger.w('JellyfinClient: /Items/Filters timed out (filters disabled)', error: e, stackTrace: st);
      return null;
    }
  }

  /// Reassemble the `/Items/Filters` payload from Emby's per-facet routes.
  ///
  /// Note the route spellings: Emby serves the ratings facet at
  /// `/OfficialRatings`, not the `/Items/OfficialRatings` form its siblings
  /// might suggest (that one 404s). Jellyfin has none of these four and answers
  /// the aggregate route instead.
  ///
  /// Same failure policy as the Jellyfin aggregate above: a transient failure
  /// leaves that facet empty, anything else (auth, 5xx, cancellation) throws
  /// so a real outage does not look like a library with no genres.
  Future<Map<String, dynamic>> _safeFetchFilterFacets(String libraryId) async {
    Future<List<String>> facet(String endpoint) async {
      try {
        return await _fetchFilterFacet(endpoint, libraryId);
      } on MediaServerHttpException catch (e, st) {
        if (!e.isTransient) rethrow;
        appLogger.w('MediaBrowserClient: $endpoint filter facet unreachable (facet empty)', error: e, stackTrace: st);
        return const [];
      }
    }

    final facets = await Future.wait([facet('/Genres'), facet('/OfficialRatings'), facet('/Tags'), facet('/Years')]);
    return {'Genres': facets[0], 'OfficialRatings': facets[1], 'Tags': facets[2], 'Years': facets[3]};
  }

  @override
  Future<List<String>> _fetchFilterFacet(String endpoint, String? libraryId) async {
    final response = await _http.get(
      endpoint,
      // `Recursive=true` is required: without it Emby only considers the
      // library view's direct children and every facet comes back empty
      // (measured against Emby 4.9.5 — `/Years` returns 0 vs 15 rows).
      // A null [libraryId] scopes the facet server-wide, which is what tag
      // suggestions want: MediaBrowser item DTOs carry no library id.
      queryParameters: {'UserId': connection.userId, 'ParentId': ?libraryId, 'Recursive': 'true'},
    );
    throwIfHttpError(response);
    final data = response.data;
    if (data is! Map<String, dynamic>) return const [];
    final items = data['Items'];
    if (items is! List) return const [];
    final names = <String>[];
    for (final item in items) {
      if (item is! Map<String, dynamic>) continue;
      final name = item['Name'];
      if (name is String && name.isNotEmpty) names.add(name);
    }
    return names;
  }

  /// Jellyfin has no `/sorts` listing endpoint, so this returns a hardcoded
  /// list based on the broad sort set Streamyfin exposes. Keys remain
  /// backend-neutral where upstream already had saved preferences (`rating`,
  /// `lastViewedAt`, …); [JellyfinLibraryQueryTranslator] maps them to
  /// Jellyfin's `SortBy`/`SortOrder` at request time.
  @override
  Future<List<MediaSort>> fetchSortOptions(String libraryId, {String? libraryType}) async {
    final sorts = [
      MediaSort(key: 'title', descKey: 'title:desc', title: t.libraries.sortLabels.title, defaultDirection: 'asc'),
      MediaSort(
        key: 'rating',
        descKey: 'rating:desc',
        title: t.libraries.sortLabels.communityRating,
        defaultDirection: 'desc',
      ),
      MediaSort(
        key: 'criticRating',
        descKey: 'criticRating:desc',
        title: t.libraries.sortLabels.criticRating,
        defaultDirection: 'desc',
      ),
      MediaSort(
        key: 'addedAt',
        descKey: 'addedAt:desc',
        title: t.libraries.sortLabels.dateAdded,
        defaultDirection: 'desc',
      ),
      MediaSort(
        key: 'lastViewedAt',
        descKey: 'lastViewedAt:desc',
        title: t.libraries.sortLabels.datePlayed,
        defaultDirection: 'desc',
      ),
      MediaSort(
        key: 'viewCount',
        descKey: 'viewCount:desc',
        title: t.libraries.sortLabels.playCount,
        defaultDirection: 'desc',
      ),
      MediaSort(
        key: 'productionYear',
        descKey: 'productionYear:desc',
        title: t.libraries.sortLabels.productionYear,
        defaultDirection: 'desc',
      ),
      MediaSort(
        key: 'runtime',
        descKey: 'runtime:desc',
        title: t.libraries.sortLabels.runtime,
        defaultDirection: 'desc',
      ),
      MediaSort(
        key: 'officialRating',
        descKey: 'officialRating:desc',
        title: t.libraries.sortLabels.officialRating,
        defaultDirection: 'asc',
      ),
      MediaSort(
        key: 'originallyAvailableAt',
        descKey: 'originallyAvailableAt:desc',
        title: t.libraries.sortLabels.premiereDate,
        defaultDirection: 'desc',
      ),
      MediaSort(
        key: 'startDate',
        descKey: 'startDate:desc',
        title: t.libraries.sortLabels.startDate,
        defaultDirection: 'asc',
      ),
      MediaSort(
        key: 'airTime',
        descKey: 'airTime:desc',
        title: t.libraries.sortLabels.airTime,
        defaultDirection: 'asc',
      ),
      MediaSort(key: 'studio', descKey: 'studio:desc', title: t.libraries.sortLabels.studio, defaultDirection: 'asc'),
      MediaSort(key: 'random', title: t.libraries.sortLabels.random, defaultDirection: 'asc'),
    ];

    if (libraryType?.toLowerCase() == 'show') {
      sorts.insert(
        4,
        MediaSort(
          key: 'episode.addedAt',
          descKey: 'episode.addedAt:desc',
          title: t.libraries.sortLabels.lastEpisodeDateAdded,
          defaultDirection: 'desc',
        ),
      );
    }

    return sorts;
  }
}
