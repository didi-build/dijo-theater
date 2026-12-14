part of '../../jellyfin_client.dart';

const _HubRetryPolicy _homeHubRetry = (operation: 'Jellyfin home hubs', deadline: MediaServerTimeouts.homeHubDeadline);

const _HubRetryPolicy _libraryHubRetry = (
  operation: 'Jellyfin library hubs',
  deadline: MediaServerTimeouts.libraryHubDeadline,
);

/// Home and library hubs (rows), paging more items into a hub, related items and extras. The Continue Watching hub reuses the resume and next-up queries of [_JellyfinContinueWatchingMethods].
mixin _JellyfinHubMethods on _JellyfinClientInternals, _JellyfinBrowseMethods, _JellyfinContinueWatchingMethods {
  @override
  Future<List<MediaHub>> fetchGlobalHubs({
    int limit = defaultHubPreviewLimit,
    bool includePlaybackHubs = true,
    HubFetchDiagnostics? diagnostics,
  }) async {
    // Jellyfin doesn't expose a single "hubs" endpoint, so we synthesise the
    // home rows from Latest plus optional playback rows. The richer Plex Discover surface
    // is intentionally left untranslated — see ServerCapabilities.richHubs.
    return _playbackHubSet(
      idPrefix: 'home',
      limit: limit,
      includePlaybackHubs: includePlaybackHubs,
      includeNextUp: true,
      retry: _homeHubRetry,
      latestItemTypes: 'Movie,Series,Episode',
      continueTitle: t.discover.continueWatching,
      nextUpTitle: t.discover.nextUp,
      recentTitle: t.discover.recentlyAdded,
      diagnostics: diagnostics,
    );
  }

  @override
  Future<List<MediaHub>> fetchLibraryHubs(
    String libraryId, {
    required String libraryName,
    int limit = defaultHubPreviewLimit,
    bool includePlaybackHubs = true,
    MediaKind? libraryKind,
    HubFetchDiagnostics? diagnostics,
  }) async {
    // Music libraries get their own hub set. Home passes
    // includePlaybackHubs=false because it already renders the app-level
    // playback shelf; in that mode only fetch Latest Albums. Recently Played
    // and Most Played remain available on the library's Recommended tab.
    // Branched before the Latest request below fires (futures are eager):
    // music needs the slim [_musicAlbumRowFields], not [_browseFields].
    if (libraryKind == MediaKind.artist) {
      return _fetchMusicLibraryHubs(
        libraryId,
        libraryName: libraryName,
        limit: limit,
        includePlaybackHubs: includePlaybackHubs,
        diagnostics: diagnostics,
      );
    }

    // Mirror the Jellyfin web client's per-library "Suggestions" tab:
    // Continue Watching + Next Up (TV libraries) + Recently Added.
    //
    // Issued in parallel so the recommended tab loads in one round-trip.
    // When the caller knows the library kind, skip NextUp for movie libraries;
    // Jellyfin can otherwise spend time scanning TV state only to return [].
    return _playbackHubSet(
      library: (id: libraryId, name: libraryName),
      idPrefix: 'library.$libraryId',
      limit: limit,
      includePlaybackHubs: includePlaybackHubs,
      includeNextUp: libraryKind == null || libraryKind == MediaKind.show,
      retry: _libraryHubRetry,
      continueTitle: t.discover.continueWatchingIn(library: libraryName),
      nextUpTitle: t.discover.nextUpIn(library: libraryName),
      recentTitle: t.discover.recentlyAddedIn(library: libraryName),
      diagnostics: diagnostics,
    );
  }

  /// Latest + Continue Watching + Next Up row set shared by the home and
  /// per-library surfaces. Both scopes issue the same three requests in the
  /// same order and synthesise the same three rows; they differ only in
  /// [library], the row identifier prefix, the titles, and the transport
  /// policy. The Latest request fires before the [includePlaybackHubs]
  /// short-circuit so callers that only want Recently Added still get it in
  /// one round-trip.
  Future<List<MediaHub>> _playbackHubSet({
    required String idPrefix,
    required int limit,
    required bool includePlaybackHubs,
    required bool includeNextUp,
    required _HubRetryPolicy retry,
    required String continueTitle,
    required String nextUpTitle,
    required String recentTitle,
    ({String id, String name})? library,
    String? latestItemTypes,
    HubFetchDiagnostics? diagnostics,
  }) async {
    final parentId = library?.id;
    final mapItem = library == null ? _mapItem : _libraryRowMapper(library.id, library.name);
    final latestFuture = _safeFetchItemsArray(
      _latestItemsPath,
      {
        'Limit': limit.toString(),
        'ParentId': ?parentId,
        'Fields': _hubRowFields,
        'IncludeItemTypes': ?latestItemTypes,
        ...jellyfinImageQueryParameters,
      },
      retry: retry,
      diagnostics: diagnostics,
    );

    MediaHub hub(String suffix, String title, String type, List<Map<String, dynamic>> items) =>
        JellyfinMappers.syntheticHub(
          mapItem: mapItem,
          identifier: '$idPrefix.$suffix',
          title: title,
          type: type,
          items: items,
          previewLimit: limit,
          serverId: serverId,
          serverName: serverName,
        );

    if (!includePlaybackHubs) {
      final latest = await latestFuture;
      return [hub('recent', recentTitle, 'mixed', latest)].where((h) => h.items.isNotEmpty).toList();
    }

    final Future<List<Map<String, dynamic>>> resumeRowsFuture;
    final Future<List<Map<String, dynamic>>> nextUpRowsFuture;
    if (dialect.resumeReturnsOnlyStartedItems) {
      resumeRowsFuture = _safeFetchItemsArray(
        paths.resumeItems,
        _resumeItemsQuery(limit: limit, parentId: parentId),
        retry: retry,
        diagnostics: diagnostics,
      );
      nextUpRowsFuture = includeNextUp
          ? _safeFetchItemsArray(
              '/Shows/NextUp',
              _nextUpQuery(limit: limit, parentId: parentId),
              retry: retry,
              diagnostics: diagnostics,
            )
          : Future.value(const <Map<String, dynamic>>[]);
    } else {
      // Emby: one hide-aware window request feeds both playback shelves — see
      // [_embyResumeWindowQuery].
      final splitFuture = _safeFetchItemsArray(
        paths.resumeItems,
        _embyResumeWindowQuery(parentId: parentId),
        retry: retry,
        diagnostics: diagnostics,
      ).then(_splitEmbyResumeRows);
      resumeRowsFuture = splitFuture.then((split) => split.resume);
      nextUpRowsFuture = includeNextUp
          ? splitFuture.then((split) => _stampEmbyNextUpRows(split.nextUp, parentId: parentId))
          : Future.value(const <Map<String, dynamic>>[]);
    }

    final results = await Future.wait([latestFuture, resumeRowsFuture, nextUpRowsFuture]);

    return [
      // The Emby halves are carved out of the shared window rather than capped by
      // the request, so slice both to the requested preview size the way the
      // server-side queries already do for Jellyfin.
      hub('continue', continueTitle, 'mixed', results[1].take(limit).toList(growable: false)),
      hub('nextup', nextUpTitle, 'episode', results[2].take(limit).toList(growable: false)),
      hub('recent', recentTitle, 'mixed', results.first),
    ].where((h) => h.items.isNotEmpty).toList();
  }

  /// Maps rows fetched with `ParentId` = [libraryId] and stamps that library
  /// on them. A MediaBrowser item DTO never names its library (see
  /// [JellyfinMappers.mediaItem]), so without the stamp home cannot order
  /// these rows by the user's library order or tell which library they hide.
  MediaItem? Function(Map<String, dynamic>) _libraryRowMapper(String libraryId, String libraryName) =>
      (json) => _mapItem(json)?.copyWith(libraryId: libraryId, libraryTitle: libraryName);

  /// Music-library hub set, mirroring the Jellyfin web client's music
  /// "Suggestions" tab. `/Users/{userId}/Items/Latest` natively groups a
  /// music library's new items into albums; the row carries the
  /// `latestalbums` identifier so [fetchMoreHubItemsPage] expands it with
  /// the same slim album fields. The played rows filter `IsPlayed` so
  /// unplayed tracks (PlayCount 0) never pad them.
  Future<List<MediaHub>> _fetchMusicLibraryHubs(
    String libraryId, {
    required String libraryName,
    required int limit,
    required bool includePlaybackHubs,
    HubFetchDiagnostics? diagnostics,
  }) async {
    final mapItem = _libraryRowMapper(libraryId, libraryName);
    final latestFuture = _safeFetchItemsArray(
      _latestItemsPath,
      _latestAlbumsQuery(limit: limit, parentId: libraryId),
      retry: _libraryHubRetry,
      diagnostics: diagnostics,
    );

    MediaHub latestAlbumsHub(List<Map<String, dynamic>> items) => JellyfinMappers.syntheticHub(
      mapItem: mapItem,
      identifier: 'library.$libraryId.latestalbums',
      title: t.discover.latestAlbumsIn(library: libraryName),
      type: 'album',
      items: items,
      previewLimit: limit,
      serverId: serverId,
      serverName: serverName,
    );

    if (!includePlaybackHubs) {
      return [latestAlbumsHub(await latestFuture)].where((hub) => hub.items.isNotEmpty).toList();
    }
    final results = await Future.wait([
      latestFuture,
      _safeFetchItemsArray(
        '/Items',
        _playedTracksQuery(sortBy: 'DatePlayed', limit: limit, parentId: libraryId),
        retry: _libraryHubRetry,
        diagnostics: diagnostics,
      ),
      _safeFetchItemsArray(
        '/Items',
        _playedTracksQuery(sortBy: 'PlayCount', limit: limit, parentId: libraryId),
        retry: _libraryHubRetry,
        diagnostics: diagnostics,
      ),
    ]);

    return [
      latestAlbumsHub(results.first),
      JellyfinMappers.syntheticHub(
        mapItem: mapItem,
        identifier: 'library.$libraryId.recentlyplayed',
        title: t.discover.recentlyPlayedIn(library: libraryName),
        type: 'track',
        items: results[1],
        previewLimit: limit,
        serverId: serverId,
        serverName: serverName,
      ),
      JellyfinMappers.syntheticHub(
        mapItem: mapItem,
        identifier: 'library.$libraryId.mostplayed',
        title: t.discover.mostPlayedIn(library: libraryName),
        type: 'track',
        items: results[2],
        previewLimit: limit,
        serverId: serverId,
        serverName: serverName,
      ),
    ].where((h) => h.items.isNotEmpty).toList();
  }

  /// Expand a synthetic hub so the detail screen can render beyond its
  /// preview. Recently Added uses the pageable Items endpoint with the same
  /// date-created ordering and media types as Jellyfin's Latest query.
  /// Latest Albums retains the grouped, single-page Latest endpoint.
  /// Continue Watching, Next Up, Recently Played, and Most Played use their
  /// native pageable endpoints. Unknown ids return an empty list.
  @override
  Future<List<MediaItem>> fetchMoreHubItems(String hubId, {int? limit}) async {
    try {
      final page = await fetchMoreHubItemsPage(hubId, start: 0, size: limit ?? 50);
      return page.items;
    } catch (e, st) {
      // A cancelled request says nothing about the hub's contents — let it
      // propagate so the caller classifies the fetch as disrupted, not empty.
      if (e is MediaServerHttpException && e.isCancellation) rethrow;
      appLogger.w('JellyfinClient: failed to fetch hub items for $hubId (treating as empty)', error: e, stackTrace: st);
      return const [];
    }
  }

  @override
  Future<LibraryPage<MediaItem>> fetchMoreHubItemsPage(
    String hubId, {
    int? start,
    int? size,
    AbortController? abort,
  }) async {
    final offset = start ?? 0;
    final pageSize = size ?? 50;
    final effectiveLimit = pageSize.toString();
    String? parentId;
    if (hubId.startsWith('library.')) {
      final rest = hubId.substring('library.'.length);
      final dot = rest.lastIndexOf('.');
      if (dot > 0) parentId = rest.substring(0, dot);
    }
    final tail = hubId.split('.').last;
    switch (tail) {
      case 'recent':
        return _safeFetchMediaPage(
          '/Items',
          {
            'userId': connection.userId,
            'ParentId': ?parentId,
            'Recursive': 'true',
            'StartIndex': offset.toString(),
            'Limit': effectiveLimit,
            'EnableTotalRecordCount': 'true',
            'IncludeItemTypes': 'Movie,Series,Episode,Video,MusicVideo,Photo',
            'SortBy': 'DateCreated,SortName,ProductionYear',
            'SortOrder': 'Descending,Descending,Descending',
            'Fields': _hubRowFields,
            ..._excludeVirtualItemsQuery,
            ...jellyfinImageQueryParameters,
          },
          offset: offset,
          requestedSize: pageSize,
          abort: abort,
        );
      case 'latestalbums':
        // Latest groups music into albums but does not expose StartIndex.
        if (offset > 0) return LibraryPage<MediaItem>(items: const [], totalCount: offset, offset: offset);
        return _safeFetchMediaPage(
          _latestItemsPath,
          _latestAlbumsQuery(limit: pageSize, parentId: parentId),
          offset: offset,
          requestedSize: pageSize,
          singlePage: true,
          abort: abort,
        );
      case 'continue':
        if (!dialect.resumeReturnsOnlyStartedItems) {
          // Emby: page the hide-aware window in memory — see [_embyResumeWindowQuery].
          final resume = _splitEmbyResumeRows(
            await _fetchItemsArray(paths.resumeItems, _embyResumeWindowQuery(parentId: parentId), abort: abort),
          ).resume;
          final window = resume.skip(offset).take(pageSize).toList(growable: false);
          return LibraryPage<MediaItem>(items: _mapItems(window), totalCount: resume.length, offset: offset);
        }
        return _safeFetchMediaPage(
          paths.resumeItems,
          _resumeItemsQuery(
            limit: pageSize,
            parentId: parentId,
            start: offset,
            totalCount: true,
            videoOnly: parentId == null,
          ),
          offset: offset,
          requestedSize: pageSize,
          abort: abort,
        );
      case 'nextup':
        if (dialect.supportsGlobalNextUp) {
          return _safeFetchMediaPage(
            '/Shows/NextUp',
            _nextUpQuery(limit: pageSize, parentId: parentId, start: offset, totalCount: true),
            offset: offset,
            requestedSize: pageSize,
            abort: abort,
          );
        }
        // Emby: the shelf is carved from the hide-aware window and paged in
        // memory — see [_embyResumeWindowQuery].
        final split = _splitEmbyResumeRows(
          await _fetchItemsArray(paths.resumeItems, _embyResumeWindowQuery(parentId: parentId), abort: abort),
        );
        final rows = await _stampEmbyNextUpRows(split.nextUp, parentId: parentId, abort: abort);
        final window = rows.skip(offset).take(pageSize).toList(growable: false);
        return LibraryPage<MediaItem>(items: _mapItems(window), totalCount: rows.length, offset: offset);
      case 'recentlyplayed':
      case 'mostplayed':
        return _safeFetchMediaPage(
          '/Items',
          _playedTracksQuery(
            sortBy: tail == 'mostplayed' ? 'PlayCount' : 'DatePlayed',
            limit: pageSize,
            parentId: parentId,
            start: offset,
            totalCount: true,
          ),
          offset: offset,
          requestedSize: pageSize,
          abort: abort,
        );
      default:
        return LibraryPage<MediaItem>(items: const [], totalCount: 0, offset: offset);
    }
  }

  Future<LibraryPage<MediaItem>> _safeFetchMediaPage(
    String path,
    Map<String, dynamic> queryParameters, {
    required int offset,
    required int requestedSize,
    bool singlePage = false,
    AbortController? abort,
  }) async {
    try {
      final response = await _http.get(path, queryParameters: queryParameters, abort: abort);
      throwIfHttpError(response);
      return _pagedItems(
        response.data,
        offset: offset,
        requestedSize: requestedSize,
        singlePage: singlePage,
        map: _mapItems,
      );
    } catch (e, st) {
      appLogger.w('JellyfinClient: $path failed', error: e, stackTrace: st);
      rethrow;
    }
  }

  @override
  Future<List<MediaHub>> fetchRelatedHubs(String id, {int count = 10}) async {
    final response = await _http.get(
      '/Items/${_segment(id)}/Similar',
      queryParameters: {
        'userId': connection.userId,
        'Limit': count.toString(),
        'Fields': _browseFields,
        ...jellyfinImageQueryParameters,
      },
    );
    throwIfHttpError(response);
    return [
      JellyfinMappers.syntheticHub(
        mapItem: _mapItem,
        identifier: 'item.$id.similar',
        title: t.discover.moreLikeThis,
        type: 'mixed',
        items: _itemsArray(response.data),
        serverId: serverId,
        serverName: serverName,
      ),
    ].where((h) => h.items.isNotEmpty).toList();
  }

  /// Both dialects expose local trailers separately from special features.
  /// Combine them into upstream's existing extras row, but keep remote/YouTube
  /// trailers out of scope because they are external URLs, not playable items.
  @override
  Future<List<MediaItem>> fetchExtras(String id) async {
    if (isOfflineMode) return const [];

    final results = await Future.wait([
      _safeFetchItemsArray(paths.localTrailers(id), {'userId': connection.userId, ...jellyfinImageQueryParameters}),
      _safeFetchItemsArray(paths.specialFeatures(id), {'userId': connection.userId, ...jellyfinImageQueryParameters}),
    ]);

    return _playableExtrasFromRaw(results.expand((items) => items));
  }

  List<MediaItem> _playableExtrasFromRaw(Iterable<Map<String, dynamic>> rawExtras) {
    final extras = <MediaItem>[];
    final seenIds = <String>{};

    for (final raw in rawExtras) {
      final item = _mapItem(raw);
      if (item == null || !item.kind.isVideo || !seenIds.add(item.id)) continue;
      extras.add(item);
    }

    return extras;
  }

  String get _latestItemsPath => '/Users/${_segment(connection.userId)}/Items/Latest';

  /// `/Users/{id}/Items/Latest` query behind the Latest Albums row and its
  /// see-all page — see [_musicAlbumRowFields] for the slim field set.
  Map<String, String> _latestAlbumsQuery({required int limit, String? parentId}) => {
    'Limit': limit.toString(),
    'ParentId': ?parentId,
    'Fields': _musicAlbumRowFields,
    'EnableUserData': 'false',
    ...jellyfinImageQueryParameters,
  };

  /// `/Items` query behind the Recently Played / Most Played rows and their
  /// see-all pages: played tracks only, descending by [sortBy].
  Map<String, String> _playedTracksQuery({
    required String sortBy,
    required int limit,
    String? parentId,
    int? start,
    bool totalCount = false,
  }) => {
    'userId': connection.userId,
    'ParentId': ?parentId,
    'IncludeItemTypes': 'Audio',
    'Recursive': 'true',
    'Filters': 'IsPlayed',
    'SortBy': sortBy,
    'SortOrder': 'Descending',
    'StartIndex': ?start?.toString(),
    'Limit': limit.toString(),
    'Fields': _musicTrackRowFields,
    'EnableTotalRecordCount': totalCount ? 'true' : 'false',
    ...jellyfinImageQueryParameters,
  };
}
