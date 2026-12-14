part of '../../plex_client.dart';

/// Libraries, items and their children, search, and Continue Watching, plus the backend-neutral fetches built on them.
mixin _PlexBrowseMethods on _PlexClientInternals {
  /// Get library sections
  /// Returns libraries automatically tagged with this client's serverId and serverName.
  /// Prefers /media/providers data (includes individually shared items),
  /// falls back to /library/sections for old servers.
  Future<List<PlexLibraryDto>> _getLibraries() async {
    if (_providerLibraries.isNotEmpty) return _providerLibraries;
    // Fallback for old servers that don't support /media/providers
    final response = await _getWithFailover('/library/sections');
    return _extractLibraryList(response);
  }

  Future<_LibraryContentResult> _getLibraryContent(
    String sectionId, {
    int? start,
    int? size,
    Map<String, dynamic>? filters,
    AbortController? abort,
  }) async {
    final queryParams = _buildPaginationParams(start, size);
    if (filters != null) queryParams.addAll(filters);
    final endpoint = sectionId == 'shared' ? '/library/shared/all' : '/library/sections/$sectionId/all';
    final response = await _getWithFailover(endpoint, queryParameters: queryParams, abort: abort);
    return _extractLibraryContentResult(
      response,
      librarySectionID: _librarySectionIdFromString(sectionId),
      start: start,
      requestedSize: size,
    );
  }

  /// Get metadata by rating key with images (includes clearLogo), optionally
  /// with the show's OnDeck episode.
  /// Uses cache when offline or as fallback on network error; OnDeck is only
  /// available from the network response, so cached results never carry one.
  /// Always fetches with chapters/markers but caches at base endpoint.
  @override
  Future<({PlexMetadataDto? metadata, PlexMetadataDto? onDeckEpisode})> _getMetadataWithImages(
    String ratingKey, {
    bool includeOnDeck = false,
    bool Function(Object error)? shouldFallback,
  }) async {
    // Cache key is always the base endpoint (no query params)
    final cacheKey = '/library/metadata/$ratingKey';

    return await fetchWithCacheFallback<({PlexMetadataDto? metadata, PlexMetadataDto? onDeckEpisode})>(
          cacheKey: cacheKey,
          shouldFallback: shouldFallback,
          networkCall: () => _http.get(
            '/library/metadata/$ratingKey',
            queryParameters: {
              'includeChapters': 1,
              'includeMarkers': 1,
              if (includeOnDeck) 'includeOnDeck': 1,
              'checkFiles': 1,
              'includeStreams': 1,
            },
          ),
          parseCache: (cachedData) =>
              (metadata: _parseMetadataWithImagesFromCachedResponse(cachedData), onDeckEpisode: null),
          parseResponse: (response) {
            final container = _getMediaContainer(response);
            final containerSectionID = _librarySectionIdFromJson(container);
            final containerSectionTitle = _librarySectionTitleFromJson(container);
            final metadataJson = _getFirstMetadataJson(response);
            if (metadataJson == null) return (metadata: null, onDeckEpisode: null);

            final metadata = _tagMetadataWithLibrary(
              PlexMetadataDto.fromJsonWithImages(metadataJson),
              librarySectionID: _librarySectionIdFromJson(metadataJson) ?? containerSectionID,
              librarySectionTitle: _librarySectionTitleFromJson(metadataJson) ?? containerSectionTitle,
            );

            // OnDeck is nested inside Metadata as a Map with a 'Metadata' key.
            PlexMetadataDto? onDeckEpisode;
            final onDeckData = includeOnDeck ? metadataJson['OnDeck'] : null;
            if (onDeckData is Map && onDeckData['Metadata'] != null) {
              onDeckEpisode = _createTaggedMetadataWithLibrary(
                onDeckData['Metadata'] as Map<String, dynamic>,
                librarySectionID: metadata.librarySectionID ?? containerSectionID,
                librarySectionTitle: metadata.librarySectionTitle ?? containerSectionTitle,
              );
            }

            return (metadata: metadata, onDeckEpisode: onDeckEpisode);
          },
        ) ??
        (metadata: null, onDeckEpisode: null);
  }

  PlexMetadataDto? _parseMetadataWithImagesFromCachedResponse(Map<String, dynamic> cached) {
    final container = cached['MediaContainer'] is Map<String, dynamic>
        ? cached['MediaContainer'] as Map<String, dynamic>
        : null;
    final firstMetadata = PlexCacheParser.extractFirstMetadata(cached);
    if (firstMetadata != null) {
      return _tagMetadataWithLibrary(
        PlexMetadataDto.fromJsonWithImages(firstMetadata),
        librarySectionID: _librarySectionIdFromJson(firstMetadata) ?? _librarySectionIdFromJson(container),
        librarySectionTitle: _librarySectionTitleFromJson(firstMetadata) ?? _librarySectionTitleFromJson(container),
      );
    }
    return null;
  }

  /// Search across all libraries including individually shared items.
  /// Uses /library/search (same endpoint as Plex Web) which finds shared content.
  /// `movies` does not cover libraries on the Personal Media agent ("Other
  /// Videos", home videos); those answer only to the `otherVideos` category.
  /// A saturated mixed-type response is supplemented with concurrent requests
  /// for categories Plex omitted so one large library cannot starve another.
  Future<List<PlexMetadataDto>> _search(String query, {int limit = 100, AbortController? abort}) async {
    const allSearchTypes = 'movies,tv,music,otherVideos';
    final primary = await _searchByTypes(query, searchTypes: allSearchTypes, limit: limit, abort: abort);
    final results = primary.items;
    if (limit <= 0 || primary.rawCount < limit) return results;

    // Personal-media rows are `type: movie` too; only the guid tells them apart.
    var hasMovie = false;
    var hasPersonalMedia = false;
    final presentTypes = <String?>{};
    for (final item in results) {
      presentTypes.add(item.type);
      if (_isPersonalMediaGuid(item.guid)) {
        hasPersonalMedia = true;
      } else if (item.type == 'movie') {
        hasMovie = true;
      }
    }
    final missingSearchTypes = <String>[
      if (!hasMovie) 'movies',
      if (!presentTypes.contains('show')) 'tv',
      if (!presentTypes.any(const {'artist', 'album', 'track'}.contains)) 'music',
      if (!hasPersonalMedia) 'otherVideos',
    ];
    if (missingSearchTypes.isEmpty) return results;

    appLogger.i(
      'Plex search response saturated; fetching omitted media categories '
      '(${missingSearchTypes.join(',')}; ${results.length} usable results)',
    );
    final supplemental = await Future.wait([
      for (final searchTypes in missingSearchTypes)
        _searchSupplementalByTypes(query, searchTypes: searchTypes, limit: limit, abort: abort),
    ]);
    abort?.throwIfAborted();

    final deduplicated = <String, PlexMetadataDto>{};
    for (final item in [...results, ...supplemental.expand((items) => items)]) {
      final identity = item.ratingKey.isNotEmpty
          ? item.ratingKey
          : '${item.type ?? ''}:${item.guid ?? ''}:${item.title ?? ''}';
      deduplicated.putIfAbsent(identity, () => item);
    }
    return deduplicated.values.toList();
  }

  /// Personal Media agent guids: `tv.plex.agents.none://<id>` on current
  /// servers, `com.plexapp.agents.none://...` on legacy libraries.
  static bool _isPersonalMediaGuid(String? guid) => guid != null && guid.contains('.agents.none://');

  Future<List<PlexMetadataDto>> _searchSupplementalByTypes(
    String query, {
    required String searchTypes,
    required int limit,
    AbortController? abort,
  }) async {
    try {
      final result = await _searchByTypes(query, searchTypes: searchTypes, limit: limit, abort: abort);
      return result.items;
    } catch (e, st) {
      abort?.throwIfAborted();
      if (e is MediaServerHttpException && e.isCancellation) rethrow;
      appLogger.w('Plex supplemental $searchTypes search failed; keeping primary results', error: e, stackTrace: st);
      return const [];
    }
  }

  Future<({List<PlexMetadataDto> items, int rawCount})> _searchByTypes(
    String query, {
    required String searchTypes,
    required int limit,
    AbortController? abort,
  }) async {
    final response = await _getWithFailover(
      '/library/search',
      queryParameters: {
        'query': query,
        'limit': limit,
        'searchTypes': searchTypes,
        'includeCollections': 1,
        'includeExternalMedia': 1,
        'X-Plex-Container-Size': limit,
      },
      abort: abort,
    );

    final results = <PlexMetadataDto>[];
    final container = _getMediaContainer(response);
    if (container == null) return (items: results, rawCount: 0);

    final searchResults = container['SearchResult'] as List?;
    if (searchResults == null) return (items: results, rawCount: 0);

    for (final result in searchResults) {
      try {
        if (result is! Map) continue;
        final metadata = result['Metadata'];
        if (metadata is! Map<String, dynamic>) continue;

        final type = metadata['type'] as String?;
        const allowedTypes = {'movie', 'show', 'artist', 'album', 'track'};
        if (!allowedTypes.contains(type)) continue;

        // Library-aware: search rows normally carry `librarySectionID`, but the
        // tolerant resolver also accepts the `librarySectionKey` /
        // `targetLibrarySectionID` forms. Without a section id the item cannot
        // be matched against the user's hidden libraries.
        results.add(_createTaggedMetadataWithLibrary(metadata));
      } catch (e) {
        appLogger.w('Failed to parse search result', error: e);
      }
    }

    return (items: results, rawCount: searchResults.length);
  }

  /// Get continue watching items via the hubs system.
  /// Prefer the provider's dedicated Continue Watching feature key when
  /// advertised; fall back to Plex Web's legacy hubs query. Both respect the
  /// server's OnDeckWindow preference (unlike /library/onDeck).
  Future<List<PlexMetadataDto>> _getContinueWatching({int? count = 20}) async {
    final continueWatchingHubKey = _providerContinueWatchingHubKey;
    final queryParameters = <String, dynamic>{'count': ?count, 'includeGuids': 1};
    if (continueWatchingHubKey == null) {
      queryParameters['identifier'] = 'home.continue,home.ondeck';
    }

    final response = await retryTransientMediaServerCall(
      operation: 'Plex continue watching hubs',
      deadline: MediaServerTimeouts.homeHubDeadline,
      call: (timeout, abort) => _getWithFailover(
        continueWatchingHubKey ?? '/hubs',
        queryParameters: queryParameters,
        timeout: timeout,
        abort: abort,
        allowEndpointFailover: false,
      ),
    );
    final sid = serverId;
    final sname = serverName;
    final data = response.data as Map<String, dynamic>;
    final hubs = await tryIsolateRun(() => _processHubResponse(data, sid, sname));
    // Deduplicate across home.continue and home.ondeck hubs.
    // Like plex-web, episodes from the same show (same grandparentRatingKey)
    // are deduplicated, preferring the in-progress item (has viewOffset).
    final items = hubs.expand((hub) => hub.items).toList();
    final result = <PlexMetadataDto>[];
    for (final item in items) {
      final isEpisode = item.type?.toLowerCase() == 'episode';
      final gpKey = item.grandparentRatingKey;
      if (isEpisode && gpKey != null) {
        final idx = result.indexWhere((e) => e.type?.toLowerCase() == 'episode' && e.grandparentRatingKey == gpKey);
        if (idx != -1) {
          if (result[idx].viewOffset == null && item.viewOffset != null) {
            result[idx] = item;
          }
          continue;
        }
      }
      result.add(item);
    }
    return _backfillMissingLogos(result);
  }

  /// Some PMS versions (before the ~1.43 hub refresh) omit the show's
  /// inherited `clearLogo` image from episode/season hub rows while the
  /// show's own metadata still carries it, so the hero and other logo
  /// surfaces fall back to the title even though the detail page works.
  /// Resolve every missing owner's logo in one bulk metadata request
  /// (`/library/metadata` accepts comma-joined rating keys) and stamp it on
  /// the rows — the same grandparent lookup Plex Web performs. Best-effort:
  /// a failed lookup never fails the shelf (it is retried on the next
  /// refresh).
  Future<List<PlexMetadataDto>> _backfillMissingLogos(List<PlexMetadataDto> items) async {
    final missingByOwner = <String, List<int>>{};
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (item.clearLogo != null && item.clearLogo!.isNotEmpty) continue;
      final ownerKey = switch (item.type?.toLowerCase()) {
        'episode' => item.grandparentRatingKey,
        'season' => item.parentRatingKey,
        _ => null,
      };
      if (ownerKey == null || ownerKey.isEmpty) continue;
      missingByOwner.putIfAbsent(ownerKey, () => []).add(i);
    }
    if (missingByOwner.isEmpty) return items;

    try {
      final response = await _getWithFailover(
        '/library/metadata/${missingByOwner.keys.join(',')}',
        allowEndpointFailover: false,
      );
      final metadata = _getMediaContainer(response)?['Metadata'] as List? ?? const [];
      final logosByKey = <String, String>{};
      for (final entry in metadata) {
        final json = entry as Map<String, dynamic>;
        final ratingKey = json['ratingKey']?.toString();
        final logo = PlexMetadataDto.fromJsonWithImages(json).clearLogo;
        if (ratingKey == null || ratingKey.isEmpty || logo == null || logo.isEmpty) continue;
        logosByKey[ratingKey] = logo;
      }
      for (final entry in missingByOwner.entries) {
        final logo = logosByKey[entry.key];
        if (logo == null) continue;
        for (final index in entry.value) {
          items[index] = items[index].copyWith(clearLogo: logo);
        }
      }
    } catch (e, st) {
      appLogger.d('Failed to backfill continue-watching logos', error: e, stackTrace: st);
    }
    return items;
  }

  /// Get children of a metadata item (e.g., seasons for a show, episodes for a season).
  /// Walks every page so large shows (many seasons) aren't truncated by a
  /// server-forced container limit; uses cache when offline or as fallback on
  /// network error. (Large *episode* lists load lazily via [fetchChildrenPage];
  /// this full-fetch is for the seasons list and other complete-list callers.)
  Future<List<PlexMetadataDto>> _getChildren(String ratingKey) async {
    final endpoint = '/library/metadata/$ratingKey/children';

    return await fetchWithCacheFallback<List<PlexMetadataDto>>(
          cacheKey: endpoint,
          networkCall: () => _getAllPagesResponse(endpoint, queryParameters: {'includeStreams': 1}),
          parseCache: (cachedData) => _parseMetadataListFromCachedResponse(cachedData),
          parseResponse: (response) => _extractMetadataList(response),
        ) ??
        [];
  }

  /// Page through direct children of a metadata item (e.g. episodes of a
  /// season). This uses `/children`; playable descendant paging uses
  /// `/grandchildren` and intentionally has different semantics.
  Future<_LibraryContentResult> _getChildrenPage(String ratingKey, {int? start, int? size, AbortController? abort}) =>
      _fetchPaginatedList(
        '/library/metadata/$ratingKey/children',
        start: start,
        size: size,
        abort: abort,
        queryParameters: {'includeStreams': 1},
      );

  /// Page through playable episodes beneath a show or season. Uses
  /// `/grandchildren` rather than `/allLeaves` because the live server returns
  /// 0 items for `/allLeaves` on a season.
  Future<_LibraryContentResult> _getGrandchildrenPage(
    String ratingKey, {
    int? start,
    int? size,
    AbortController? abort,
  }) => _fetchPaginatedList(
    '/library/metadata/$ratingKey/grandchildren',
    start: start,
    size: size,
    abort: abort,
    queryParameters: {'includeStreams': 1},
  );

  /// Get extras for a metadata item (trailers, behind-the-scenes, etc.)
  /// Uses cache when offline or as fallback on network error
  Future<List<PlexMetadataDto>> _getExtras(String ratingKey) async {
    final endpoint = '/library/metadata/$ratingKey/extras';

    return await fetchWithCacheFallback<List<PlexMetadataDto>>(
          cacheKey: endpoint,
          networkCall: () => _http.get(endpoint),
          parseCache: (cachedData) => _parseMetadataListFromCachedResponse(cachedData),
          parseResponse: (response) => _extractMetadataList(response),
        ) ??
        [];
  }

  @override
  Future<List<MediaLibrary>> fetchLibraries() async {
    final libraries = await _getLibraries();
    return libraries.map((l) => PlexMappers.mediaLibrary(l)).toList();
  }

  @override
  Future<MediaItem?> fetchItem(String id) async {
    try {
      final (:metadata, onDeckEpisode: _) = await _getMetadataWithImages(
        id,
        shouldFallback: _shouldFallbackPlexItemLookup,
      );
      return metadata == null ? null : PlexMappers.mediaItem(metadata);
    } on MediaServerHttpException catch (error) {
      if (error.statusCode == 404) return null;
      rethrow;
    }
  }

  /// The item's current server-side metadata for the metadata editor. Unlike
  /// [fetchItem] it never falls back to the API cache: the editor diffs tag
  /// edits against these values, so a stale copy would re-add or drop tags.
  Future<MediaItem?> fetchEditableItem(String id) async {
    final MediaServerResponse response;
    try {
      response = await _getWithFailover('/library/metadata/$id');
    } on MediaServerHttpException catch (error) {
      if (error.statusCode == 404) return null;
      rethrow;
    }
    final metadataJson = _getFirstMetadataJson(response);
    if (metadataJson == null) return null;
    final container = _getMediaContainer(response);
    final metadata = _tagMetadataWithLibrary(
      PlexMetadataDto.fromJsonWithImages(metadataJson),
      librarySectionID: _librarySectionIdFromJson(metadataJson) ?? _librarySectionIdFromJson(container),
      librarySectionTitle: _librarySectionTitleFromJson(metadataJson) ?? _librarySectionTitleFromJson(container),
    );
    return PlexMappers.mediaItem(metadata);
  }

  @override
  Future<List<MediaItem>> fetchChildren(String parentId) async {
    final children = await _getChildren(parentId);
    return children.map((m) => PlexMappers.mediaItem(m)).toList();
  }

  @override
  Future<LibraryPage<MediaItem>> fetchChildrenPage(
    String parentId, {
    int? start,
    int? size,
    AbortController? abort,
  }) async {
    final result = await _getChildrenPage(parentId, start: start, size: size, abort: abort);
    return LibraryPage<MediaItem>(
      items: result.items.map((m) => PlexMappers.mediaItem(m)).toList(),
      totalCount: result.totalSize,
      offset: start ?? 0,
    );
  }

  @override
  Future<List<MediaItem>> fetchPlayableDescendants(String parentId) async {
    // Albums parent their tracks directly and `/grandchildren` returns
    // nothing for them — branch to `/children`. Artists and shows/seasons
    // one-shot via `/grandchildren` (artist → every track, show/season →
    // every episode). The kind lookup rides the cached metadata row
    // (cache-first — detail screens pre-warm it), so the common path adds
    // no extra round-trip.
    if (await _fetchItemKind(parentId) == MediaKind.album) {
      return fetchChildren(parentId);
    }
    final leaves = await _fetchAllPages(
      (start, size, abort) => _getGrandchildrenPage(parentId, start: start, size: size, abort: abort),
    );
    return leaves.map((m) => PlexMappers.mediaItem(m)).toList();
  }

  /// Item kind for [ratingKey] via the cache-first metadata row. Returns
  /// [MediaKind.unknown] when the item can't be resolved so callers fall
  /// back to their default branch.
  Future<MediaKind> _fetchItemKind(String ratingKey) async {
    try {
      final metadataJson = await _fetchRawMetadataJsonCacheFirst(ratingKey);
      return MediaKind.fromString(metadataJson?['type'] as String?);
    } catch (e) {
      appLogger.w('Failed to resolve item kind for $ratingKey', error: e);
      return MediaKind.unknown;
    }
  }

  @override
  Future<LibraryPage<MediaItem>> fetchPlayableDescendantsPage(
    String parentId, {
    int? start,
    int? size,
    AbortController? abort,
  }) async {
    final result = await _getGrandchildrenPage(parentId, start: start, size: size, abort: abort);
    return LibraryPage<MediaItem>(
      items: result.items.map((m) => PlexMappers.mediaItem(m)).toList(),
      totalCount: result.totalSize,
      offset: start ?? 0,
    );
  }

  /// Full-series fallback for episode navigation when Plex `/playQueues`
  /// creation is unavailable. Grandchildren includes watched episodes; sort
  /// locally per [SettingsService.specialsOrdering]. Under `respectServer`
  /// that is Specials-last, the order of the server queue this fallback
  /// replaces (Plex Web's continuous show queue, #2770).
  @override
  Future<List<MediaItem>?> fetchClientSideEpisodeQueue(String seriesId) async {
    final episodes = await fetchPlayableDescendants(seriesId);
    sortEpisodesByWatchOrder(episodes);
    return episodes;
  }

  @override
  Future<LibraryPage<MediaItem>> fetchLibraryPagedContent(
    String libraryId, {
    required LibraryQuery query,
    MediaKind? libraryKind,
    AbortController? abort,
  }) async {
    // Translate the neutral query back to Plex's flat key=value query. The
    // section endpoint takes filters verbatim, operators and all —
    // `PlexLibraryQueryTranslator` lowers every clause.
    final filters = const PlexLibraryQueryTranslator().toQueryParameters(query);
    // Browse tab always asked for collections; preserve as Plex's default
    // server behaviour can vary across versions.
    filters['includeCollections'] = '1';
    final result = await fetchLibraryPage(
      libraryId,
      start: query.offset,
      size: query.limit,
      filters: filters,
      abort: abort,
    );
    return LibraryPage<MediaItem>(items: result.items, totalCount: result.totalSize, offset: query.offset);
  }

  /// [excludedLibraryIds] is unused: `/library/search` has no section-scoping
  /// parameter, and every row carries its `librarySectionID`, so the caller
  /// filters hidden libraries out of the mapped results.
  @override
  Future<List<MediaItem>> searchItems(
    String query, {
    int limit = 100,
    AbortController? abort,
    Set<String> excludedLibraryIds = const {},
  }) async {
    final results = await _search(query, limit: limit, abort: abort);
    return results.map((m) => PlexMappers.mediaItem(m)).toList();
  }

  /// `/library/search?searchTypes=people` answers actors and directors only,
  /// one row per library section the person has titles in, in Plex score
  /// order; `limit` counts those rows. People share no request with
  /// [searchItems] because a mixed `searchTypes` splits a single `limit`.
  ///
  /// Rows in [excludedLibraryIds] are dropped before de-duplicating by person
  /// id, so someone hidden in one section still surfaces through another.
  @override
  Future<List<MediaPerson>> searchPeople(
    String query, {
    int limit = defaultPeopleSearchLimit,
    AbortController? abort,
    Set<String> excludedLibraryIds = const {},
  }) async {
    // Generous: one person can fill a row per section.
    const rowLimit = 100;
    final response = await _getWithFailover(
      '/library/search',
      queryParameters: {'query': query, 'limit': rowLimit, 'searchTypes': 'people', 'X-Plex-Container-Size': rowLimit},
      abort: abort,
    );
    final searchResults = _getMediaContainer(response)?['SearchResult'];
    if (searchResults is! List) return const [];

    final people = <String, MediaPerson>{};
    for (final result in searchResults) {
      if (people.length >= limit) break;
      try {
        if (result is! Map) continue;
        final directory = result['Directory'];
        if (directory is! Map<String, dynamic>) continue;

        final sectionId = _librarySectionIdFromJson(directory);
        if (sectionId != null && excludedLibraryIds.contains(sectionId.toString())) continue;

        final person = PlexMappers.personFromSearchResultJson(directory, serverId: serverId, serverName: serverName);
        if (person != null) people.putIfAbsent(person.id, () => person);
      } catch (e) {
        appLogger.w('Failed to parse people search result', error: e);
      }
    }
    return people.values.toList();
  }

  /// [excludedLibraryIds] is unused: every row carries its `librarySectionID`,
  /// so the caller filters hidden libraries out of the mapped results.
  @override
  Future<List<MediaItem>> fetchContinueWatching({int? count = 20, Set<String> excludedLibraryIds = const {}}) async {
    final items = await _getContinueWatching(count: count);
    return items.map((m) => PlexMappers.mediaItem(m)).toList();
  }

  /// Plex-specific: extras (trailers, behind-the-scenes) for a media item.
  @override
  Future<List<MediaItem>> fetchExtras(String ratingKey) async {
    final raw = await _getExtras(ratingKey);
    return raw.map((m) => PlexMappers.mediaItem(m)).toList();
  }

  /// Plex-specific: paginated library content with raw Plex filter map,
  /// returning neutral [MediaItem]s. The aggregation bridge uses this when it
  /// has Plex-specific filter strings (`unwatched=1`, `genre=...`) to forward.
  Future<({List<MediaItem> items, int totalSize})> fetchLibraryPage(
    String sectionId, {
    int? start,
    int? size,
    Map<String, dynamic>? filters,
    AbortController? abort,
  }) async {
    final result = await _getLibraryContent(sectionId, start: start, size: size, filters: filters, abort: abort);
    return (items: result.items.map((m) => PlexMappers.mediaItem(m)).toList(), totalSize: result.totalSize);
  }

  /// Full item with on-deck episode from a single `/library/metadata/{id}`
  /// round-trip. Implements [MediaServerClient.fetchItemWithOnDeck]. Both
  /// halves arrive together, so there is no window in which the item is known
  /// and on-deck is not — `onItemReady` is intentionally never invoked.
  @override
  Future<({MediaItem? item, MediaItem? onDeckEpisode})> fetchItemWithOnDeck(
    String id, {
    void Function(MediaItem item)? onItemReady,
  }) async {
    try {
      final (metadata: itemDto, onDeckEpisode: onDeckDto) = await _getMetadataWithImages(
        id,
        includeOnDeck: true,
        shouldFallback: _shouldFallbackPlexItemLookup,
      );
      return (
        item: itemDto == null ? null : PlexMappers.mediaItem(itemDto),
        onDeckEpisode: onDeckDto == null ? null : PlexMappers.mediaItem(onDeckDto),
      );
    } on MediaServerHttpException catch (error) {
      if (error.statusCode == 404) {
        return (item: null, onDeckEpisode: null);
      }
      rethrow;
    }
  }
}
