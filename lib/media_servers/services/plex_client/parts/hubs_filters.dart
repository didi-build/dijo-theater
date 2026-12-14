part of '../../plex_client.dart';

/// Hubs, library folders, filters and sort options.
mixin _PlexHubFilterMethods on _PlexClientInternals {
  Future<List<MediaFilter>> getLibraryFilters(String sectionId) async {
    if (sectionId == 'shared') return [];
    final response = await _getWithFailover('/library/sections/$sectionId/filters');
    return _extractDirectoryList(response, MediaFilter.fromJson);
  }

  /// Get first characters (alphabet index) for a library section
  Future<List<LibraryFirstCharacter>> getFirstCharacters(
    String sectionId, {
    int? type,
    Map<String, dynamic>? filters,
  }) async {
    final queryParams = <String, dynamic>{};
    if (type != null) queryParams['type'] = type;
    if (filters != null) queryParams.addAll(filters);

    final response = await _getWithFailover(
      '/library/sections/$sectionId/firstCharacter',
      queryParameters: queryParams,
    );
    return _extractDirectoryList(response, (json) {
      // The Plex /firstCharacter endpoint returns rows with `key`/`title`/
      // `size` (size is a string in the wire payload).
      return LibraryFirstCharacter(
        key: (json['key'] as String?) ?? '',
        title: (json['title'] as String?) ?? '',
        size: int.tryParse((json['size'] ?? '').toString()) ?? 0,
      );
    });
  }

  /// Get filter values (e.g., list of genres, years, etc.)
  Future<List<MediaFilterValue>> getFilterValues(String filterKey) async {
    final response = await _getWithFailover(filterKey);
    return _extractDirectoryList(response, MediaFilterValue.fromJson);
  }

  /// Get available sort options for a library section
  ///
  /// If [libraryType] is provided (e.g., 'movie', 'show'), it's used for fallback
  /// sorts without needing to re-fetch the library sections list.
  @override
  Future<List<MediaSort>> fetchSortOptions(String sectionId, {String? libraryType}) async {
    if (sectionId == 'shared') {
      return [
        MediaSort(
          key: 'titleSort',
          descKey: 'titleSort:desc',
          title: t.libraries.sortLabels.title,
          defaultDirection: 'asc',
        ),
        MediaSort(
          key: 'taggingCreatedAt',
          descKey: 'taggingCreatedAt:desc',
          title: t.libraries.sortLabels.dateShared,
          defaultDirection: 'desc',
        ),
      ];
    }
    try {
      // Music sections serve per-type sort lists: the bare endpoint returns
      // the section default (artist) sorts; `?type=9|10` returns album/track
      // sorts. Video libraries keep the bare call — their section type
      // already pins the list.
      final musicType = switch (libraryType?.toLowerCase()) {
        'album' => PlexMetadataType.album,
        'track' => PlexMetadataType.track,
        _ => null,
      };
      final response = await _getWithFailover(
        '/library/sections/$sectionId/sorts',
        queryParameters: musicType == null ? null : {'type': musicType},
      );
      final sorts = _extractDirectoryList(response, MediaSort.fromJson);

      // Fallback: return common sort options if API doesn't provide them
      final base = sorts.isNotEmpty ? sorts : _getFallbackSorts(libraryType);
      return _withExtraSorts(base, libraryType);
    } catch (e) {
      appLogger.e('Failed to get library sorts: $e');
      // Return fallback sort options on error
      return _withExtraSorts(_getFallbackSorts(libraryType), libraryType);
    }
  }

  /// Append sort options that Plex honors via the `sort=` parameter but does not
  /// advertise in `/library/sections/{id}/sorts`.
  ///
  /// Date Added (`addedAt`), plays (`viewCount`), and the signed-in user's
  /// rating (`userRating`) sort correctly on video libraries, so we surface
  /// them client-side (mirroring how the Jellyfin sort list is built). De-duped
  /// by key so we never double up if a future Plex version starts advertising
  /// them.
  ///
  /// `clip` covers home-video / "Other Videos" sections. Those are
  /// `type="movie"` on the wire — only [PlexMappers.mediaLibrary] folds their
  /// `subtype="clip"` into [MediaKind.clip] so they render folder-first with
  /// wide cards (#2036) — so they accept exactly the same unadvertised `sort=`
  /// keys as a matched movie section. Unmatched files carry no critic/audience
  /// rating, which makes the viewer's own rating the only score they can be
  /// ordered by.
  List<MediaSort> _withExtraSorts(List<MediaSort> base, String? libraryType) {
    const typesWithExtraSorts = {'movie', 'show', 'clip'};
    if (!typesWithExtraSorts.contains(libraryType?.toLowerCase())) return base;

    final keys = base.map((s) => s.key).toSet();
    final extras = [
      _dateAddedSort(),
      MediaSort(
        key: 'viewCount',
        descKey: 'viewCount:desc',
        title: t.libraries.sortLabels.playCount,
        defaultDirection: 'desc',
      ),
      MediaSort(
        key: 'userRating',
        descKey: 'userRating:desc',
        title: t.libraries.sortLabels.userRating,
        defaultDirection: 'desc',
      ),
    ].where((s) => !keys.contains(s.key));

    return [...base, ...extras];
  }

  MediaSort _dateAddedSort() {
    return MediaSort(
      key: 'addedAt',
      descKey: 'addedAt:desc',
      title: t.libraries.sortLabels.dateAdded,
      defaultDirection: 'desc',
    );
  }

  /// Build fallback sort options based on library type.
  ///
  /// If [libraryType] is null, returns generic sorts without the show-specific options.
  List<MediaSort> _getFallbackSorts(String? libraryType) {
    final fallbackSorts = <MediaSort>[
      MediaSort(key: 'titleSort', title: t.libraries.sortLabels.title, defaultDirection: 'asc'),
      _dateAddedSort(),
    ];

    // Add "Latest Episode Air Date" only for TV show libraries
    if (libraryType?.toLowerCase() == 'show') {
      fallbackSorts.add(
        MediaSort(
          key: 'episode.originallyAvailableAt',
          descKey: 'episode.originallyAvailableAt:desc',
          title: t.libraries.sortLabels.latestEpisodeAirDate,
          defaultDirection: 'desc',
        ),
      );
    }

    fallbackSorts.addAll([
      MediaSort(
        key: 'originallyAvailableAt',
        descKey: 'originallyAvailableAt:desc',
        title: t.libraries.sortLabels.releaseDate,
        defaultDirection: 'desc',
      ),
      MediaSort(key: 'rating', descKey: 'rating:desc', title: t.libraries.sortLabels.rating, defaultDirection: 'desc'),
    ]);

    return fallbackSorts;
  }

  /// Shared transport for the hub endpoints: bounded transient retry with no
  /// endpoint failover (a hub row is not worth flipping the active endpoint),
  /// isolate-offloaded parsing, and log-and-empty on failure so one dead hub
  /// row never takes down the screen around it.
  ///
  /// [failureLabel] names the hub set in the failure log line.
  Future<List<PlexHubDto>> _fetchHubs({
    required String path,
    required Map<String, dynamic> queryParameters,
    required String operation,
    required Duration deadline,
    required String failureLabel,
    int? librarySectionID,
    String? librarySectionTitle,
    bool Function(PlexMetadataDto)? filter,
    HubFetchDiagnostics? diagnostics,
  }) async {
    try {
      final response = await retryTransientMediaServerCall(
        operation: operation,
        deadline: deadline,
        call: (timeout, abort) => _getWithFailover(
          path,
          queryParameters: queryParameters,
          timeout: timeout,
          abort: abort,
          allowEndpointFailover: false,
        ),
      );
      final sid = serverId;
      final sname = serverName;
      final data = response.data as Map<String, dynamic>;
      return await tryIsolateRun(
        () => _processHubResponse(
          data,
          sid,
          sname,
          librarySectionID: librarySectionID,
          librarySectionTitle: librarySectionTitle,
          filter: filter,
        ),
      );
    } catch (e) {
      diagnostics?.recordFailure(e);
      appLogger.e('Failed to get $failureLabel: $e');
    }
    return [];
  }

  /// Get library hubs (recommendations for a specific library section)
  /// Returns a list of recommendation hubs like "Trending Movies", "Top in Genre", etc.
  Future<List<PlexHubDto>> _getLibraryHubs(
    String sectionId, {
    int limit = defaultHubPreviewLimit,
    String? libraryName,
    HubFetchDiagnostics? diagnostics,
  }) => _fetchHubs(
    path: '/hubs/sections/$sectionId',
    queryParameters: {'count': limit, 'includeGuids': 1},
    operation: 'Plex library hubs',
    deadline: MediaServerTimeouts.libraryHubDeadline,
    failureLabel: 'library hubs',
    librarySectionID: _librarySectionIdFromString(sectionId),
    librarySectionTitle: libraryName,
    diagnostics: diagnostics,
    filter: _videoOrMusicHubItem,
  );

  /// Get global hubs (home page recommendations)
  /// Returns actual home page hubs like "Recently Added Movies", "Recently Added TV", etc.
  /// This matches the official Plex client's home page layout.
  Future<List<PlexHubDto>> _getGlobalHubs({int limit = defaultHubPreviewLimit, HubFetchDiagnostics? diagnostics}) =>
      _fetchHubs(
        path: _providerPromotedHubKey ?? _providerHomeHubKey ?? '/hubs',
        queryParameters: {'count': limit, 'includeGuids': 1},
        operation: 'Plex global hubs',
        deadline: MediaServerTimeouts.homeHubDeadline,
        failureLabel: 'global hubs',
        diagnostics: diagnostics,
      );

  /// Get related hubs for a specific metadata item (collections, similar, "more from" director/actor)
  Future<List<PlexHubDto>> _getRelatedHubs(String ratingKey, {int count = 10}) => _fetchHubs(
    path: '/hubs/metadata/$ratingKey/related',
    queryParameters: {'count': count},
    operation: 'Plex related hubs',
    deadline: MediaServerTimeouts.libraryHubDeadline,
    failureLabel: 'related hubs',
    filter: _videoOrCollectionHubItem,
  );

  static final RegExp _collectionChildrenPath = RegExp(r'^/library/collections/[^/]+/children/?$');

  /// Largest page a request for [hubKey] may ask for. A collection hub's key
  /// is `/library/collections/{id}/children`, which PMS caps (#2468); other
  /// hub keys take the regular fetch-all page size.
  int _hubRequestPageSize(String hubKey) {
    final path = Uri.tryParse(hubKey)?.path ?? hubKey;
    return _collectionChildrenPath.hasMatch(path)
        ? _PlexCollectionMethods._collectionChildrenMaxPageSize
        : _plexFetchAllPageSize;
  }

  /// Get full content from a hub using its hub key
  /// Returns the complete list of metadata items in the hub
  Future<List<PlexMetadataDto>> _getHubContent(String hubKey) async {
    try {
      final hubSectionID = _librarySectionIdFromString(hubKey);
      final items = await _fetchAllPages(
        (start, size, abort) =>
            _fetchPaginatedList(hubKey, start: start, size: size, abort: abort, librarySectionID: hubSectionID),
        pageSize: _hubRequestPageSize(hubKey),
      );
      return items.where(_videoOrMusicHubItem).toList();
    } catch (e, st) {
      appLogger.e('Failed to get hub content', error: e, stackTrace: st);
      return [];
    }
  }

  Future<_LibraryContentResult> _getHubContentPage(
    String hubKey, {
    int? start,
    int? size,
    AbortController? abort,
  }) async {
    final filteredOffset = start ?? 0;
    final pageSize = size ?? _plexFetchAllPageSize;
    final maxRawPageSize = _hubRequestPageSize(hubKey);
    // The loop below fills the page across as many raw requests as it takes,
    // so a capped hub just makes more, smaller requests.
    final rawPageSize = maxRawPageSize < _plexFetchAllPageSize
        ? maxRawPageSize
        : (pageSize > _plexFetchAllPageSize ? pageSize : _plexFetchAllPageSize);
    final hubSectionID = _librarySectionIdFromString(hubKey);
    final pageItems = <PlexMetadataDto>[];
    var rawOffset = 0;
    var filteredSeen = 0;
    var rawTotal = 0;
    var rawFinished = false;

    while (pageItems.length < pageSize && !rawFinished) {
      final result = await _fetchPaginatedList(
        hubKey,
        start: rawOffset,
        size: rawPageSize,
        abort: abort,
        librarySectionID: hubSectionID,
      );
      rawTotal = result.totalSize;
      final rawItems = result.items;
      rawOffset += rawItems.length;

      for (final item in rawItems) {
        // Same filter as the library-hub preview rows, so a music hub's
        // "View All" lists what its row showed.
        if (!_videoOrMusicHubItem(item)) continue;
        if (filteredSeen >= filteredOffset && pageItems.length < pageSize) {
          pageItems.add(item);
        }
        filteredSeen++;
      }

      rawFinished = rawItems.isEmpty || rawOffset >= rawTotal;
    }

    final totalSize = rawFinished ? filteredSeen : filteredOffset + pageItems.length + 1;
    return _LibraryContentResult(items: pageItems, totalSize: totalSize);
  }

  /// Extract both Metadata and Directory entries from response
  /// Folders can come back as either type
  /// Automatically tags all items with this client's serverId and serverName
  List<PlexMetadataDto> _extractMetadataAndDirectories(
    MediaServerResponse response, {
    int? librarySectionID,
    String? librarySectionTitle,
  }) {
    final List<PlexMetadataDto> items = [];
    final container = _getMediaContainer(response);

    if (container != null) {
      final containerSectionID = _librarySectionIdFromJson(container) ?? librarySectionID;
      final containerSectionTitle = _librarySectionTitleFromJson(container) ?? librarySectionTitle;
      // Extract Metadata entries - try full parsing first
      if (container['Metadata'] != null) {
        for (final json in container['Metadata'] as List) {
          try {
            // Try to parse with full PlexMetadataDto.fromJson first
            items.add(
              _createTaggedMetadataWithLibrary(
                json as Map<String, dynamic>,
                librarySectionID: containerSectionID,
                librarySectionTitle: containerSectionTitle,
              ),
            );
          } catch (e) {
            // If full parsing fails, use minimal safe parsing
            appLogger.d('Using minimal parsing for metadata item: $e');
            try {
              items.add(
                PlexMetadataDto(
                  ratingKey: json['key'] ?? json['ratingKey'] ?? '',
                  key: json['key'] ?? '',
                  type: json['type'] ?? 'folder',
                  title: json['title'] ?? 'Untitled',
                  thumb: json['thumb'],
                  art: json['art'],
                  year: json['year'],
                  librarySectionID: _librarySectionIdFromJson(json) ?? containerSectionID,
                  librarySectionTitle: _librarySectionTitleFromJson(json) ?? containerSectionTitle,
                  serverId: serverId,
                  serverName: serverName,
                ),
              );
            } catch (e2) {
              appLogger.e('Failed to parse metadata item: $e2');
            }
          }
        }
      }

      // Extract Directory entries (folders)
      if (container['Directory'] != null) {
        for (final json in container['Directory'] as List) {
          try {
            // Try to parse as PlexMetadataDto first
            items.add(
              _createTaggedMetadataWithLibrary(
                json as Map<String, dynamic>,
                librarySectionID: containerSectionID,
                librarySectionTitle: containerSectionTitle,
              ),
            );
          } catch (e) {
            // If that fails, use minimal folder representation
            try {
              items.add(
                PlexMetadataDto(
                  ratingKey: json['key'] ?? json['ratingKey'] ?? '',
                  key: json['key'] ?? '',
                  type: json['type'] ?? 'folder',
                  title: json['title'] ?? 'Untitled',
                  thumb: json['thumb'],
                  art: json['art'],
                  librarySectionID: _librarySectionIdFromJson(json) ?? containerSectionID,
                  librarySectionTitle: _librarySectionTitleFromJson(json) ?? containerSectionTitle,
                  serverId: serverId,
                  serverName: serverName,
                ),
              );
            } catch (e2) {
              appLogger.e('Failed to parse directory item: $e2');
            }
          }
        }
      }
    }

    return items;
  }

  /// Get root folders for a library section
  /// Returns the top-level folder structure for filesystem-based browsing.
  /// Transport/HTTP failures propagate so the folder tree can show a real
  /// error instead of an empty listing.
  Future<List<PlexMetadataDto>> _getLibraryFolders(String sectionId) async {
    final response = await _getWithFailover(
      '/library/sections/$sectionId/folder',
      queryParameters: {'includeCollections': 0},
    );
    return _extractMetadataAndDirectories(response, librarySectionID: _librarySectionIdFromString(sectionId));
  }

  /// Get children of a specific folder
  /// Returns files and subfolders within the given folder.
  /// Transport/HTTP failures propagate so the folder tree can show a real
  /// error instead of an empty listing.
  Future<List<PlexMetadataDto>> _getFolderChildren(
    String folderKey, {
    String? librarySectionID,
    String? librarySectionTitle,
  }) async {
    final response = await _getWithFailover(folderKey);
    return _extractMetadataAndDirectories(
      response,
      librarySectionID: _librarySectionIdFromString(folderKey) ?? _librarySectionIdFromString(librarySectionID),
      librarySectionTitle: librarySectionTitle,
    );
  }

  /// Plex publishes its filterable fields and, per field type, the operators
  /// it can evaluate in `/library/sections/{id}/all?includeMeta=1`. That is
  /// the only source for exclusion, ranges and text matching; the legacy
  /// `/filters` listing knows nothing but `string`/`integer`/`boolean` and is
  /// kept as the fallback for servers that answer no metadata.
  ///
  /// Values stay lazy either way — [LibraryFilterResult.cachedValues] is
  /// empty and the editor fetches a category's values when it is opened.
  @override
  Future<LibraryFilterResult> fetchLibraryFiltersWithValues(String libraryId, {MediaKind? libraryKind}) async {
    if (libraryId == 'shared') return LibraryFilterResult.empty;
    final typeId = PlexMetadataType.forKind(libraryKind);
    try {
      final response = await _getWithFailover(
        '/library/sections/$libraryId/all',
        // Both pagination parameters: PMS ignores a lone `Size=0` and answers
        // with the entire section (measured: 271 items / 462 KB on a show
        // library, versus 0 items / 11 KB with `Start=0` present).
        queryParameters: {'includeMeta': 1, ..._buildPaginationParams(0, 0), 'type': ?typeId},
      );
      final filters = _parseFilterMetadata(response, libraryId: libraryId, typeId: typeId);
      if (filters.isNotEmpty) return LibraryFilterResult(filters: filters, cachedValues: const {});
      appLogger.d('Plex section $libraryId returned no filter metadata; falling back to /filters');
    } on MediaServerHttpException catch (e, stackTrace) {
      if (e.isCancellation) rethrow;
      appLogger.w('Plex filter metadata unavailable for section $libraryId', error: e, stackTrace: stackTrace);
    }
    final legacy = await getLibraryFilters(libraryId);
    return LibraryFilterResult(filters: legacy, cachedValues: const {});
  }

  /// Plex Web's Categories tab: one row per genre, keyed by the genre filter
  /// that selects it (`/library/sections/2/all?genre=239`).
  ///
  /// PMS composes each tile image itself as
  /// `/photo/:/transcode?blendColor=RRGGBB&width=2560&height=1440&url=<art>`.
  /// The art and the tint are split back apart so the tile fetches the art at
  /// its own size through [thumbnailUrl] and paints the tint itself, as it
  /// does for backends that publish none.
  @override
  Future<List<LibraryGenre>> fetchLibraryGenres(String libraryId, {required MediaKind libraryKind}) async {
    final response = await _getWithFailover('/library/sections/$libraryId/categories');
    final directories = _getMediaContainer(response)?['Directory'];
    if (directories is! List) return const [];
    final genres = <LibraryGenre>[];
    for (final entry in directories.whereType<Map<String, dynamic>>()) {
      final title = entry['title'];
      final key = entry['key'];
      if (title is! String || title.isEmpty || key is! String) continue;
      final value = Uri.tryParse(key)?.queryParameters[MediaFilterField.genre];
      if (value == null || value.isEmpty) continue;
      final (:artPath, :accentRgb) = _splitCategoryThumb(entry['thumb']);
      genres.add(LibraryGenre(title: title, filterValue: value, artPath: artPath, accentRgb: accentRgb));
    }
    return genres;
  }

  static ({String? artPath, int? accentRgb}) _splitCategoryThumb(Object? thumb) {
    if (thumb is! String || thumb.isEmpty) return (artPath: null, accentRgb: null);
    final query = Uri.tryParse(thumb)?.queryParameters ?? const <String, String>{};
    final art = query['url'];
    final blend = query['blendColor'];
    return (
      artPath: art != null && art.isNotEmpty ? art : thumb,
      accentRgb: blend == null ? null : int.tryParse(blend, radix: 16),
    );
  }

  /// Parse `Meta.Type[].Field[]` (the filterable fields for the browsed type)
  /// against `Meta.FieldType[].Operator[]` (what each field type can compare).
  List<MediaFilter> _parseFilterMetadata(MediaServerResponse response, {required String libraryId, int? typeId}) {
    final meta = _getMediaContainer(response)?['Meta'];
    if (meta is! Map<String, dynamic>) return const [];

    final operatorsByFieldType = <String, List<LibraryFilterOperator>>{};
    final fieldTypes = meta['FieldType'];
    if (fieldTypes is List) {
      for (final entry in fieldTypes.whereType<Map<String, dynamic>>()) {
        final fieldType = entry['type'];
        final operators = entry['Operator'];
        if (fieldType is! String || operators is! List) continue;
        final parsed = operators
            .whereType<Map<String, dynamic>>()
            .map((op) => _plexOperatorFor(op['key']))
            .whereType<LibraryFilterOperator>()
            .toList();
        if (parsed.isNotEmpty) operatorsByFieldType[fieldType] = parsed;
      }
    }

    final types = meta['Type'];
    if (types is! List) return const [];
    Map<String, dynamic>? browsedType;
    for (final entry in types.whereType<Map<String, dynamic>>()) {
      final fields = entry['Field'];
      if (fields is! List || fields.isEmpty) continue;
      // `active` marks the type the request actually queried; without a
      // `type=` parameter Plex marks the section's own type.
      if (entry['active'] == true) {
        browsedType = entry;
        break;
      }
      browsedType ??= entry;
    }
    if (browsedType == null) return const [];

    // Plex qualifies a field with its owning type (`show.genre`) whenever the
    // section holds more than one type. The bare name is equivalent for the
    // browsed type and is what the value endpoints and saved selections use,
    // so strip only that prefix and leave cross-type fields qualified.
    final ownPrefix = '${browsedType['type']}.';
    final filters = <MediaFilter>[];
    for (final field in (browsedType['Field'] as List).whereType<Map<String, dynamic>>()) {
      final rawKey = field['key'];
      final fieldType = field['type'];
      final title = field['title'];
      if (rawKey is! String || rawKey.isEmpty || fieldType is! String || title is! String) continue;
      final wireField = rawKey.startsWith(ownPrefix) ? rawKey.substring(ownPrefix.length) : rawKey;
      final bareField = wireField.contains('.') ? wireField.split('.').last : wireField;
      filters.add(
        MediaFilter(
          filter: wireField,
          filterType: _plexFilterTypeFor(fieldType),
          key: _plexFilterValuesKey(fieldType, bareField, libraryId: libraryId, typeId: typeId),
          title: title,
          type: 'filter',
          operators: operatorsByFieldType[fieldType] ?? MediaFilter.defaultOperatorsFor(_plexFilterTypeFor(fieldType)),
          // `duration` is milliseconds and `mediaSize` is bytes; without the
          // unit the editor would send the number as typed and `duration>>=90`
          // would match every item.
          unit: MediaFilterUnit.fromPlexSubType(field['subType']),
        ),
      );
    }
    if (filters.isEmpty) return const [];

    // Undocumented but supported on movie and episode queries: a substring
    // match over the item's full file path, which is the only way to filter
    // by filename or folder. A show-type query answers 500 for it, so it is
    // offered only where it works. [libraryKind] is a library kind, so only
    // the movie case is reachable today; episode queries would need the
    // schema refetched for the browsed grouping (see #2397 follow-up).
    if (typeId == PlexMetadataType.movie) {
      filters.add(
        MediaFilter(
          filter: MediaFilterField.file,
          filterType: MediaFilterType.string,
          key: '',
          title: t.libraries.filterCategories.filePath,
          type: 'filter',
          operators: const [LibraryFilterOperator.is_, LibraryFilterOperator.isNot],
        ),
      );
    }
    return filters;
  }

  static LibraryFilterOperator? _plexOperatorFor(Object? key) => switch (key) {
    '=' => LibraryFilterOperator.is_,
    '!=' => LibraryFilterOperator.isNot,
    '>>=' => LibraryFilterOperator.atLeast,
    '<<=' => LibraryFilterOperator.atMost,
    '==' => LibraryFilterOperator.matches,
    '!==' => LibraryFilterOperator.notMatches,
    '<=' => LibraryFilterOperator.beginsWith,
    '>=' => LibraryFilterOperator.endsWith,
    _ => null,
  };

  /// Plex's field-type vocabulary is wider than the editor's; anything that
  /// enumerates values behaves like a tag, and the rest map straight across.
  static String _plexFilterTypeFor(String plexFieldType) => switch (plexFieldType) {
    'boolean' => MediaFilterType.boolean,
    'integer' => MediaFilterType.integer,
    'date' => MediaFilterType.date,
    'string' => MediaFilterType.string,
    _ => MediaFilterType.tag,
  };

  /// Value-listing endpoint for a field, or empty when Plex has no list for
  /// it (free text, sizes, durations, dates).
  static String _plexFilterValuesKey(String plexFieldType, String bareField, {required String libraryId, int? typeId}) {
    const listedIntegers = {'year', 'decade'};
    final listed = switch (plexFieldType) {
      'boolean' || 'string' || 'date' => false,
      'integer' => listedIntegers.contains(bareField),
      _ => true,
    };
    if (!listed) return '';
    final suffix = typeId == null ? '' : '?type=$typeId';
    return '/library/sections/$libraryId/$bareField$suffix';
  }

  @override
  Future<List<MediaHub>> fetchGlobalHubs({
    int limit = defaultHubPreviewLimit,
    bool includePlaybackHubs = true,
    HubFetchDiagnostics? diagnostics,
  }) async {
    final hubs = await _getGlobalHubs(limit: limit, diagnostics: diagnostics);
    return hubs.map((h) => PlexMappers.mediaHub(h)).toList();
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
    // libraryName is unused: Plex's /hubs/sections/{id} returns hubs already
    // titled per-library (e.g. "Recently Added in Movies").
    final hubs = await _getLibraryHubs(libraryId, limit: limit, libraryName: libraryName, diagnostics: diagnostics);
    return hubs.map((h) => PlexMappers.mediaHub(h)).toList();
  }

  @override
  Future<List<MediaHub>> fetchRelatedHubs(String id, {int count = 10}) async {
    final hubs = await _getRelatedHubs(id, count: count);
    return hubs.map((h) => PlexMappers.mediaHub(h)).toList();
  }

  /// Plex-specific: hub content as neutral [MediaItem]s.
  Future<List<MediaItem>> fetchHubContent(String hubKey) async {
    final raw = await _getHubContent(hubKey);
    return raw.map((m) => PlexMappers.mediaItem(m)).toList();
  }

  @override
  Future<List<MediaItem>> fetchMoreHubItems(String hubId, {int? limit}) => fetchHubContent(hubId);

  @override
  Future<LibraryPage<MediaItem>> fetchMoreHubItemsPage(
    String hubId, {
    int? start,
    int? size,
    AbortController? abort,
  }) async {
    final result = await _getHubContentPage(hubId, start: start, size: size, abort: abort);
    return LibraryPage<MediaItem>(
      items: result.items.map((m) => PlexMappers.mediaItem(m)).toList(),
      totalCount: result.totalSize,
      offset: start ?? 0,
    );
  }

  /// Plex folder listings are Directory rows with no usable `type` (mapped to
  /// [MediaKind.unknown]) or an explicit `folder` type, identified by their
  /// relative `/folder` key. Classify them as [MediaKind.folder] and stamp
  /// [MediaItem.backendFolderKey] so the tree and the children fetch stay
  /// free of raw-map reads.
  MediaItem _classifyFolderRow(MediaItem item) {
    final key = item.raw?['key'] as String?;
    final isFolder =
        item.kind == MediaKind.folder || item.kind == MediaKind.unknown || (key?.contains('/folder') ?? false);
    if (!isFolder) return item;
    return item.copyWith(kind: MediaKind.folder, backendFolderKey: key);
  }

  /// Top-level folders in a library. Single response — [onPage] never fires.
  @override
  Future<List<MediaItem>> fetchLibraryFolders(
    String libraryId, {
    void Function(List<MediaItem> itemsSoFar)? onPage,
  }) async {
    final raw = await _getLibraryFolders(libraryId);
    return raw.map((m) => _classifyFolderRow(PlexMappers.mediaItem(m))).toList();
  }

  /// Contents of a folder (files and subfolders), via the folder row's
  /// [MediaItem.backendFolderKey]. Single response — [onPage] never fires.
  @override
  Future<List<MediaItem>> fetchFolderChildren(
    MediaItem folder, {
    String? libraryId,
    String? libraryTitle,
    void Function(List<MediaItem> itemsSoFar)? onPage,
  }) async {
    final folderKey = folder.backendFolderKey;
    if (folderKey == null) return const [];
    final raw = await _getFolderChildren(
      folderKey,
      librarySectionID: libraryId ?? folder.libraryId,
      librarySectionTitle: libraryTitle ?? folder.libraryTitle,
    );
    return raw.map((m) => _classifyFolderRow(PlexMappers.mediaItem(m))).toList();
  }
}
