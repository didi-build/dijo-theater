part of '../../jellyfin_client.dart';

/// `IncludeItemTypes` for a scoped search of one non-music library, narrowed to
/// what its kind can hold. Emby 4.11 answers a library-scoped search of a large
/// TV library in ~70 ms for `Series,Episode` but takes 11–12 s once
/// `MusicAlbum,Audio` join the list (#2581). Episodes are included so a user
/// can find a single episode by name. A library of unknown kind (mixed
/// content, books) keeps the broad list.
String _searchItemTypesFor(MediaKind libraryKind) => switch (libraryKind) {
  MediaKind.movie => 'Movie',
  MediaKind.show => 'Series,Episode',
  // Home video and music video libraries.
  MediaKind.clip => 'Video,MusicVideo',
  _ => 'Movie,Series,Episode,MusicAlbum,Audio',
};

/// Title types a person's filmography lists. People search checks each
/// candidate against the same set, so a person it returns never opens an empty
/// [MediaServerClient.fetchPersonMediaPage].
const _personMediaItemTypes = 'Movie,Series';

/// Search across libraries, people search and person pages.
mixin _JellyfinSearchMethods on _JellyfinClientInternals, _JellyfinBrowseMethods {
  @override
  Future<List<MediaItem>> searchItems(
    String query, {
    int limit = 100,
    AbortController? abort,
    Set<String> excludedLibraryIds = const {},
  }) async {
    // Jellyfin search rows cannot be attributed to a library after the fact:
    // there is no library field, and `ParentId` (which this request does not
    // even ask for) resolves to a season or physical folder, never the owning
    // CollectionFolder. Searching one scoped request per visible library is
    // therefore the only way a hit ever learns which library it came from
    // (#1970) — and the only way a hidden library can be excluded at all.
    final libraries = await _searchLibraryViews(abort: abort);
    final visible = [
      for (final library in libraries)
        // A photo library holds nothing search surfaces.
        if (!excludedLibraryIds.contains(library.id) && library.kind != MediaKind.photo) library,
    ];
    if (visible.isEmpty) return const [];

    // Each leg keeps the full candidate budget. Splitting it would cap a
    // library that holds every match (two visible libraries, 100 matches in
    // one, would return 50), and the caller's pre-ranking budget guarantee is
    // worth more than the payload saved.
    const concurrency = 3;
    // Legs can overlap: `/Artists` resolves parentId to an *ancestor* filter,
    // so an artist with tracks in two visible music libraries comes back from
    // both. Ranking does not deduplicate, so the first hit wins here — the
    // same merge the Plex search does across its supplemental legs.
    final deduplicated = <String, MediaItem>{};
    for (var start = 0; start < visible.length; start += concurrency) {
      abort?.throwIfAborted();
      final batch = visible.skip(start).take(concurrency);
      final results = await Future.wait([
        for (final library in batch) _searchLibrary(library, query, limit: limit, abort: abort),
      ]);
      for (final items in results) {
        for (final item in items) {
          deduplicated.putIfAbsent(item.id, () => item);
        }
      }
    }
    return deduplicated.values.toList();
  }

  /// Search a single library. Results are stamped with it, which is the only
  /// way a Jellyfin search hit ever learns which library it came from.
  Future<List<MediaItem>> _searchLibrary(
    MediaLibrary library,
    String query, {
    required int limit,
    AbortController? abort,
  }) async {
    // MusicAlbum is a folder DTO: requesting UserData or count fields makes
    // small servers compute recursive unplayed/count data per album (#1552).
    // Keep albums and Audio leaves on separate requests so albums can disable
    // UserData while tracks retain their cheap direct play-state lookup.
    final itemFutures = library.kind == MediaKind.artist
        ? <Future<List<Map<String, dynamic>>>>[
            _fetchItemsArray('/Items', {
              'userId': connection.userId,
              'SearchTerm': query,
              'Recursive': 'true',
              'Limit': limit.toString(),
              'IncludeItemTypes': 'MusicAlbum',
              'ParentId': library.id,
              'Fields': _musicAlbumRowFields,
              'EnableUserData': 'false',
              'EnableTotalRecordCount': 'false',
              ...jellyfinImageQueryParameters,
            }, abort: abort),
            _fetchItemsArray('/Items', {
              'userId': connection.userId,
              'SearchTerm': query,
              'Recursive': 'true',
              'Limit': limit.toString(),
              'IncludeItemTypes': 'Audio',
              'ParentId': library.id,
              'Fields': _musicTrackRowFields,
              'EnableTotalRecordCount': 'false',
              ...jellyfinImageQueryParameters,
            }, abort: abort),
          ]
        : library.kind == MediaKind.movie && dialect.searchesMovieLibrariesByMediaType
        // Emby answers `IncludeItemTypes=Movie` searches in seconds on large
        // libraries; `MediaTypes=Video` returns the same rows in milliseconds.
        ? <Future<List<Map<String, dynamic>>>>[
            _fetchItemsArray('/Items', {
              'userId': connection.userId,
              'SearchTerm': query,
              'Recursive': 'true',
              'Limit': limit.toString(),
              'MediaTypes': 'Video',
              'ParentId': library.id,
              'Fields': _browseFields,
              'EnableTotalRecordCount': 'false',
              ...jellyfinImageQueryParameters,
            }, abort: abort).then(
              (rows) => [
                for (final row in rows)
                  if (row['Type'] == 'Movie') row,
              ],
            ),
          ]
        : <Future<List<Map<String, dynamic>>>>[
            _fetchItemsArray('/Items', {
              'userId': connection.userId,
              'SearchTerm': query,
              'Recursive': 'true',
              'Limit': limit.toString(),
              'IncludeItemTypes': _searchItemTypesFor(library.kind),
              'ParentId': library.id,
              'Fields': _browseFields,
              'EnableTotalRecordCount': 'false',
              ...jellyfinImageQueryParameters,
            }, abort: abort),
          ];
    // Artists come from the dedicated /Artists endpoint: `/Items?SearchTerm=`
    // only matches folder-derived MusicArtist rows, so tag-only artists would
    // never appear. It takes parentId and resolves it to an ancestor filter,
    // but only a music library can contain any — asking elsewhere just buys
    // an empty response. Best-effort: a music-endpoint hiccup shouldn't sink
    // the leg's video siblings.
    final artistsFuture = library.kind == MediaKind.artist
        ? _safeFetchItemsArray('/Artists', {
            'userId': connection.userId,
            'searchTerm': query,
            'Limit': limit.toString(),
            'parentId': library.id,
            'EnableTotalRecordCount': 'false',
            ...jellyfinImageQueryParameters,
          }, abort: abort)
        : Future<List<Map<String, dynamic>>>.value(const []);

    final results = await Future.wait([...itemFutures, artistsFuture]);
    abort?.throwIfAborted();
    return [
      for (final item in _mapItems([for (final result in results) ...result]))
        item.copyWith(libraryId: library.id, libraryTitle: library.title),
    ];
  }

  /// Library views a scoped search pass works from: the last load's when warm
  /// (see [_loadedLibraryViews]), otherwise fetched under [abort].
  Future<List<MediaLibrary>> _searchLibraryViews({AbortController? abort}) async {
    var libraries = _loadedLibraryViews;
    if (libraries == null) {
      libraries = await _fetchLibraries(abort: abort);
      // `??=`, not `=`: an explicit library load that started later can finish
      // first, and this older response must not clobber its newer views.
      _loadedLibraryViews ??= libraries;
    }
    abort?.throwIfAborted();
    return libraries;
  }

  /// `/Persons` lists people with no title this user can see and ignores
  /// `parentId`, so every candidate is confirmed against the same `/Items`
  /// query [fetchPersonMediaPage] runs. Hidden libraries can only be honoured
  /// there: the check is scoped to each library that stays visible.
  @override
  Future<List<MediaPerson>> searchPeople(
    String query, {
    int limit = defaultPeopleSearchLimit,
    AbortController? abort,
    Set<String> excludedLibraryIds = const {},
  }) async {
    // Null = one unscoped check per person, which is exact whenever no
    // library that can hold a filmography title is hidden.
    List<MediaLibrary>? checkedLibraries;
    if (excludedLibraryIds.isNotEmpty) {
      final titleLibraries = [
        for (final library in await _searchLibraryViews(abort: abort))
          // Music and photo libraries never hold a Movie or Series.
          if (library.kind != MediaKind.artist && library.kind != MediaKind.photo) library,
      ];
      final visible = [
        for (final library in titleLibraries)
          if (!excludedLibraryIds.contains(library.id)) library,
      ];
      if (visible.isEmpty) return const [];
      if (visible.length < titleLibraries.length) checkedLibraries = visible;
    }

    // Emby's `/Persons` takes 20+ s on a large server, past the search
    // deadline; its `/Items` index answers the same query in milliseconds
    // (see [MediaBrowserDialect.searchesPeopleThroughItems]).
    final viaItems = dialect.searchesPeopleThroughItems;
    final rows = await _fetchItemsArray(viaItems ? '/Items' : '/Persons', {
      'userId': connection.userId,
      'SearchTerm': query,
      if (viaItems) ...{'IncludeItemTypes': 'Person', 'Recursive': 'true'},
      'PersonTypes': 'Actor,Director',
      'Limit': '$_peopleSearchCandidateLimit',
      'EnableImageTypes': 'Primary',
      'ImageTypeLimit': '1',
      'EnableUserData': 'false',
      'EnableTotalRecordCount': 'false',
    }, abort: abort);
    final ranked = rankPeopleSearchResults([for (final row in rows) ?_personFromJson(row)], query, limit: limit);

    const concurrency = 3;
    final found = <MediaPerson>[];
    for (var start = 0; start < ranked.length; start += concurrency) {
      abort?.throwIfAborted();
      final batch = ranked.skip(start).take(concurrency).toList(growable: false);
      final hasMedia = await Future.wait([
        for (final person in batch) _personHasVisibleMedia(person.id, libraries: checkedLibraries, abort: abort),
      ]);
      for (var index = 0; index < batch.length; index++) {
        if (hasMedia[index]) found.add(batch[index]);
      }
    }
    return found;
  }

  MediaPerson? _personFromJson(Map<String, dynamic> json) {
    final id = json['Id'];
    final name = json['Name'];
    if (id is! String || id.isEmpty || name is! String || name.trim().isEmpty) return null;
    final imageTags = json['ImageTags'];
    final primaryTag = imageTags is Map<String, dynamic> ? imageTags['Primary'] : null;
    return MediaPerson(
      id: id,
      name: name,
      // No tagless fallback: a person without a primary image 404s there.
      thumbPath: primaryTag is String && primaryTag.isNotEmpty
          ? _absolutizeImagePath('/Items/${_segment(id)}/Images/Primary?tag=${Uri.encodeComponent(primaryTag)}')
          : null,
      backend: backend,
      serverId: serverId,
      serverName: serverName,
    );
  }

  /// Whether [personId] has a filmography title in any of [libraries], or
  /// anywhere this user can see when [libraries] is null. Libraries are asked
  /// in turn and the first hit ends the walk.
  Future<bool> _personHasVisibleMedia(
    String personId, {
    required List<MediaLibrary>? libraries,
    AbortController? abort,
  }) async {
    if (libraries == null) return _personHasMedia(personId, abort: abort);
    for (final library in libraries) {
      if (await _personHasMedia(personId, parentId: library.id, abort: abort)) return true;
    }
    return false;
  }

  Future<bool> _personHasMedia(String personId, {String? parentId, AbortController? abort}) async {
    final items = await _fetchItemsArray('/Items', {
      'userId': connection.userId,
      'PersonIds': personId,
      'IncludeItemTypes': _personMediaItemTypes,
      'Recursive': 'true',
      'ParentId': ?parentId,
      'Limit': '1',
      'CollapseBoxSetItems': 'false',
      'EnableTotalRecordCount': 'false',
      'EnableImages': 'false',
      'EnableUserData': 'false',
    }, abort: abort);
    return items.isNotEmpty;
  }

  @override
  Future<LibraryPage<MediaItem>> fetchPersonMediaPage(
    String personId, {
    int? start,
    int? size,
    AbortController? abort,
  }) async {
    final offset = start ?? 0;
    final pageSize = size ?? _pagedListPageSize;
    final response = await _http.get(
      '/Items',
      queryParameters: {
        'userId': connection.userId,
        'PersonIds': personId,
        'IncludeItemTypes': _personMediaItemTypes,
        'Recursive': 'true',
        'StartIndex': offset.toString(),
        'Limit': pageSize.toString(),
        'Fields': _browseFields,
        'SortBy': 'PremiereDate,ProductionYear,SortName',
        'SortOrder': 'Descending,Descending,Ascending',
        'CollapseBoxSetItems': 'false',
        ...jellyfinImageQueryParameters,
      },
      abort: abort,
    );
    throwIfHttpError(response);
    return _pagedItems(response.data, offset: offset, requestedSize: pageSize, map: _mapItems);
  }

  /// Not cached: [fetchItem] is the single writer of this endpoint's cache
  /// row, and a person carries none of its detail fields.
  @override
  Future<MediaPersonDetails> fetchPersonDetails(String personId, {AbortController? abort}) async {
    if (isOfflineMode) return MediaPersonDetails.empty;
    final response = await _http.get(
      '/Users/${_segment(connection.userId)}/Items/${_segment(personId)}',
      queryParameters: {'Fields': 'Overview,ProductionLocations'},
      abort: abort,
    );
    throwIfHttpError(response);
    final data = response.data;
    return data is Map<String, dynamic> ? JellyfinMappers.personDetails(data) : MediaPersonDetails.empty;
  }
}
