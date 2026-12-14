part of '../../jellyfin_client.dart';

/// Single items (with in-flight de-duplication and a cached fallback) and their children: seasons, episodes and paged child lists.
mixin _JellyfinItemMethods on _JellyfinClientInternals, _JellyfinBrowseMethods {
  /// Jellyfin has no single-round-trip equivalent of Plex's
  /// `?includeOnDeck=1`. We approximate it for shows by chaining a second
  /// request to `/Shows/NextUp` filtered by `seriesId`. NextUp's defaults
  /// (`enableResumable=true`, `disableFirstEpisode=false`) match Plex
  /// OnDeck semantics: returns the resume episode when one exists, or S1E1
  /// when the user hasn't started. Movies and other kinds short-circuit.
  ///
  /// The detail payload carries no library field of any kind, so the owning
  /// CollectionFolder takes a `/Items/{id}/Ancestors` round trip of its own
  /// (#1970) — best-effort, like the search stamp it mirrors.
  ///
  /// The chain stays sequential — firing requests together measured no
  /// better, because they contend rather than overlap (`/Shows/NextUp` went
  /// from 380ms alone to 1395ms beside the detail fetch). Instead the item is
  /// handed to [onItemReady] the moment it lands, so the caller can paint
  /// without waiting for the ancestors or on-deck round trips (#1784).
  @override
  Future<({MediaItem? item, MediaItem? onDeckEpisode})> fetchItemWithOnDeck(
    String id, {
    void Function(MediaItem item)? onItemReady,
  }) async {
    final item = await fetchItem(id);
    if (item == null) return (item: null, onDeckEpisode: null);
    onItemReady?.call(item);
    final stamped = isOfflineMode ? item : await _withLibraryFromAncestors(item);
    if (item.kind != MediaKind.show) return (item: stamped, onDeckEpisode: null);
    final nextUp = await _safeFetchItemsArray('/Shows/NextUp', {
      'seriesId': id,
      'userId': connection.userId,
      'Limit': '1',
      'Fields': _episodeRowFields,
      if (sendNextUpRewatching) 'EnableRewatching': 'true',
      ...jellyfinImageQueryParameters,
    });
    final onDeckEpisode = nextUp.isEmpty ? null : _mapItem(nextUp.first);
    return (item: stamped, onDeckEpisode: onDeckEpisode);
  }

  /// In-flight `fetchItem` requests, keyed by item id.
  ///
  /// Opening a detail screen issues two identical full-detail GETs for the
  /// same id at the same time — `_loadFullMetadata` and, from
  /// `_initWatchlistState`, `fetchExternalIds` — and playback start adds three
  /// more. Each one makes the server rebuild the whole dto (People, Chapters
  /// and MediaSources are a DB query apiece, Trickplay several), so the
  /// duplicates are expensive on both ends (#1784).
  ///
  /// Single-flight only: once a request settles the next caller re-fetches, so
  /// nothing here can serve a stale item.
  final Map<String, Future<MediaItem?>> _inFlightItems = {};

  @override
  Future<MediaItem?> fetchItem(String id) {
    final existing = _inFlightItems[id];
    if (existing != null) return existing;

    late final Future<MediaItem?> request;
    request = _fetchItemOnce(id).whenComplete(() {
      if (identical(_inFlightItems[id], request)) _inFlightItems.remove(id);
    });
    _inFlightItems[id] = request;
    return request;
  }

  /// [fetchItem], but a fresh cached row (≤ [playbackMetadataCacheFreshness]
  /// old) short-circuits the network round trip.
  ///
  /// The single writer for this endpoint's row is [_fetchItemOnce] with the
  /// full [_detailFields] shape, so a fresh row always carries `MediaSources`,
  /// `Chapters` and `Trickplay`, and the raw DTO survives [_mapItem] — the
  /// offline path below already relies on that. Playback start and the
  /// controls' extras loader both re-request this exact payload seconds after
  /// the detail screen fetched it (#1784 documents the duplicate-fetch cost),
  /// which is what serving the fresh row removes. Purely an optimization
  /// layer: any miss, staleness, cache error or mapping failure falls through
  /// to [fetchItem] unchanged — including offline mode, where [fetchItem]
  /// reads the cache without a freshness bound.
  Future<MediaItem?> fetchItemFreshCacheFirst(String id) async {
    final endpoint = '/Users/${_segment(connection.userId)}/Items/${_segment(id)}';
    try {
      final cached = await cache.getIfFresh(ServerId(cacheServerId), endpoint, maxAge: playbackMetadataCacheFreshness);
      if (cached != null) {
        final item = _mapItem(cached);
        if (item != null) return item;
      }
    } catch (e, st) {
      appLogger.w('JellyfinClient.fetchItemFreshCacheFirst cache read failed', error: e, stackTrace: st);
    }
    return fetchItem(id);
  }

  Future<MediaItem?> _fetchItemOnce(String id) async {
    final endpoint = '/Users/${_segment(connection.userId)}/Items/${_segment(id)}';
    // Contract:
    //   - 200 with parseable Map → MediaItem
    //   - 200 with non-Map body (HTML/text proxy page, empty) → null
    //   - 404 → null (item doesn't exist server-side)
    //   - 401/403/5xx → throw [MediaServerHttpException] so the UI can
    //     surface "auth required" / "server unavailable". Falling back to
    //     a cached row here would mislead the user into thinking they're
    //     still connected — explicit cache reads belong to the offline path.
    //   - Pure transport errors (no HTTP response) → fall back to cached row
    //     when present, otherwise rethrow.
    if (isOfflineMode) {
      final cached = await cache.get(ServerId(cacheServerId), endpoint);
      if (cached is Map<String, dynamic>) return _mapItem(cached);
      return null;
    }
    try {
      final response = await _http.get(endpoint, queryParameters: {'Fields': _detailFields});
      throwIfHttpError(response);
      final data = response.data;
      if (data is! Map<String, dynamic>) return null;
      try {
        await cache.put(ServerId(cacheServerId), endpoint, data);
      } catch (e, st) {
        appLogger.w('JellyfinClient.fetchItem cache write failed', error: e, stackTrace: st);
      }
      return _mapItem(data);
    } on MediaServerHttpException catch (e) {
      if (e.statusCode == 404) return null;
      // An answered request (401/403/5xx) or a client-side cancellation must
      // surface as-is. Pure transport failures (dead socket, DNS, connect
      // timeout) carry no status code — and the HTTP layer wraps them into
      // [MediaServerHttpException], so they arrive here rather than in the
      // generic catch below. Apply the documented cache fallback (#1867).
      if (e.statusCode != null || e.isCancellation) rethrow;
      appLogger.w('JellyfinClient.fetchItem network call failed', error: e);
      final cached = await _cachedItemFallback(endpoint);
      if (cached != null) return cached;
      rethrow;
    } catch (e) {
      // Non-HTTP failure while handling the response (e.g. mapping). Same
      // best-effort fallback before surfacing.
      appLogger.w('JellyfinClient.fetchItem network call failed', error: e);
      final cached = await _cachedItemFallback(endpoint);
      if (cached != null) return cached;
      rethrow;
    }
  }

  /// Best-effort cached-row read for [_fetchItemOnce]'s failure fallbacks.
  /// Returns null on miss or on a cache/mapping error (logged) so the caller
  /// rethrows its original failure.
  Future<MediaItem?> _cachedItemFallback(String endpoint) async {
    try {
      final cached = await cache.get(ServerId(cacheServerId), endpoint);
      if (cached is Map<String, dynamic>) return _mapItem(cached);
    } catch (e, st) {
      appLogger.w('JellyfinClient.fetchItem cache fallback failed', error: e, stackTrace: st);
    }
    return null;
  }

  @override
  Future<List<MediaItem>> fetchChildren(String parentId) => _fetchChildrenInternal(parentId);

  /// [fetchChildren] plus incremental delivery: [onPage] receives the
  /// accumulated items after each intermediate page of the generic
  /// direct-children query — never for single-page listings, the final page,
  /// or the single-shot seasons response.
  Future<List<MediaItem>> _fetchChildrenInternal(
    String parentId, {
    void Function(List<MediaItem> itemsSoFar)? onPage,
  }) async {
    // Cache keys include userId so two users on the same server don't share
    // per-user UserData (watched state) baked into the response.
    final seasonsKey = '/Shows/$parentId/Seasons?userId=${connection.userId}';
    final childrenKey = '/Items?ParentId=$parentId&userId=${connection.userId}';

    if (isOfflineMode) {
      final cachedSeasons = await cache.get(ServerId(cacheServerId), seasonsKey);
      if (cachedSeasons != null) {
        final items = _itemsArray(cachedSeasons);
        if (items.isNotEmpty) return _mapItems(items);
      }
      final cachedChildren = await cache.get(ServerId(cacheServerId), childrenKey);
      if (cachedChildren != null) {
        return _mapItems(_itemsArray(cachedChildren));
      }
      return const [];
    }

    // For a series, the direct children are SEASONS (not the recursive
    // episode expansion). Match Findroid: showsApi.getSeasons(seriesId)
    // → /Shows/{seriesId}/Seasons. If the parent isn't a series this
    // returns an empty list (or 404), so we fall through.
    try {
      final seasons = await _http.get(
        '/Shows/${_segment(parentId)}/Seasons',
        queryParameters: {'userId': connection.userId, 'Fields': _browseFields, ...jellyfinImageQueryParameters},
      );
      if (seasons.statusCode == 200) {
        final data = seasons.data;
        final items = _itemsArray(data);
        if (items.isNotEmpty && data is Map<String, dynamic>) {
          await cache.put(ServerId(cacheServerId), seasonsKey, data);
          return _mapItems(items);
        }
      }
    } on MediaServerHttpException {
      // Not a series — fall through to the generic ParentId query.
    }
    // Generic direct-children query: works for season → episodes,
    // collection → items, etc. Page it so large seasons/folders don't truncate
    // at Jellyfin's per-request limit.
    final allRaw = await drainPages<Map<String, dynamic>>(
      (start, size) async {
        final response = await _http.get(
          '/Items',
          queryParameters: {
            'userId': connection.userId,
            'ParentId': parentId,
            'Fields': _episodeRowFields,
            'StartIndex': '$start',
            'Limit': '$size',
            ..._episodeOrderQueryParameters,
            ...jellyfinImageQueryParameters,
          },
        );
        throwIfHttpError(response);
        return _pagedItems(response.data, offset: start, requestedSize: size, map: (rows) => rows);
      },
      pageSize: _childrenPageSize,
      stopOnShortPage: true,
      onPage: onPage == null ? null : (raw) => onPage(_mapItems(raw)),
    );
    try {
      await cache.put(ServerId(cacheServerId), childrenKey, {'Items': allRaw, 'TotalRecordCount': allRaw.length});
    } catch (e, st) {
      appLogger.w('JellyfinClient.fetchChildren cache write failed', error: e, stackTrace: st);
    }
    return _mapItems(allRaw);
  }

  @override
  Future<LibraryPage<MediaItem>> fetchChildrenPage(
    String parentId, {
    int? start,
    int? size,
    AbortController? abort,
  }) async {
    final offset = start ?? 0;
    final pageSize = size ?? _pagedListPageSize;
    final seasonsKey = '/Shows/$parentId/Seasons?userId=${connection.userId}';
    final childrenKey = '/Items?ParentId=$parentId&userId=${connection.userId}';

    if (isOfflineMode) {
      final cachedSeasons = await cache.get(ServerId(cacheServerId), seasonsKey);
      if (cachedSeasons != null) {
        final allSeasons = _mapItems(_itemsArray(cachedSeasons));
        if (allSeasons.isNotEmpty) {
          final safeOffset = offset.clamp(0, allSeasons.length).toInt();
          final end = (safeOffset + pageSize).clamp(0, allSeasons.length).toInt();
          return LibraryPage<MediaItem>(
            items: allSeasons.sublist(safeOffset, end),
            totalCount: allSeasons.length,
            offset: offset,
          );
        }
      }
      final cached = await cache.get(ServerId(cacheServerId), childrenKey);
      final all = cached == null ? const <MediaItem>[] : _mapItems(_itemsArray(cached));
      final safeOffset = offset.clamp(0, all.length).toInt();
      final end = (safeOffset + pageSize).clamp(0, all.length).toInt();
      final pageItems = all.sublist(safeOffset, end);
      return LibraryPage<MediaItem>(items: pageItems, totalCount: all.length, offset: offset);
    }

    try {
      final seasons = await _http.get(
        '/Shows/${_segment(parentId)}/Seasons',
        queryParameters: {
          'userId': connection.userId,
          'StartIndex': offset.toString(),
          'Limit': pageSize.toString(),
          'EnableTotalRecordCount': 'true',
          'Fields': _browseFields,
          ...jellyfinImageQueryParameters,
        },
        abort: abort,
      );
      if (seasons.statusCode == 200) {
        final data = seasons.data;
        final items = _itemsArray(data);
        final rawTotal = data is Map<String, dynamic> ? data['TotalRecordCount'] : null;
        if (items.isNotEmpty || (rawTotal is int && rawTotal > 0)) {
          return _pagedItems(data, offset: offset, requestedSize: pageSize, map: _mapItems);
        }
      }
    } on MediaServerHttpException {
      // Not a series — fall through to the generic ParentId query.
    }

    final response = await _http.get(
      '/Items',
      queryParameters: {
        'userId': connection.userId,
        'ParentId': parentId,
        'StartIndex': offset.toString(),
        'Limit': pageSize.toString(),
        'EnableTotalRecordCount': 'true',
        'Fields': _episodeRowFields,
        ..._episodeOrderQueryParameters,
        ...jellyfinImageQueryParameters,
      },
      abort: abort,
    );
    throwIfHttpError(response);
    return _pagedItems(response.data, offset: offset, requestedSize: pageSize, map: _mapItems);
  }

  Future<LibraryPage<MediaItem>> fetchSeasonEpisodesPage(
    String seriesId,
    String seasonId, {
    int? start,
    int? size,
    AbortController? abort,
  }) async {
    if (isOfflineMode) {
      return fetchChildrenPage(seasonId, start: start, size: size, abort: abort);
    }

    final offset = start ?? 0;
    final pageSize = size ?? _pagedListPageSize;
    final response = await _http.get(
      '/Shows/${_segment(seriesId)}/Episodes',
      queryParameters: {
        'userId': connection.userId,
        'SeasonId': seasonId,
        'StartIndex': offset.toString(),
        'Limit': pageSize.toString(),
        'EnableTotalRecordCount': 'true',
        'IsMissing': 'false',
        'IsVirtualUnaired': 'false',
        'Fields': _episodeRowFields,
        ...jellyfinImageQueryParameters,
      },
      abort: abort,
    );
    throwIfHttpError(response);
    return _pagedItems(response.data, offset: offset, requestedSize: pageSize, map: _mapItems);
  }
}
