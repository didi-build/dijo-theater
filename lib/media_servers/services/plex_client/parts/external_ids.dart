part of '../../plex_client.dart';

/// An item's external ids (IMDb, TMDB, TVDB), and finding items by them.
mixin _PlexExternalIdMethods on _PlexClientInternals {
  /// Reads both guid shapes Plex can answer with. The `Guid` array only exists
  /// for items matched by the Plex Movie / Plex TV Series agents; a library
  /// still on a legacy agent (HAMA, `com.plexapp.agents.thetvdb`, ...) carries
  /// its ids in the scalar `guid` instead, so reading only the array left every
  /// tracker, watchlist and dedupe path blind to those libraries (#1788).
  ///
  /// The array wins per field; the scalar only fills what it left null.
  ///
  /// Only "no mapping" is empty — including a 404, the item having gone the
  /// way the MediaBrowser side's `fetchItem` reports it. Every other request
  /// failure propagates from [_getWithFailover] so callers can tell a server
  /// outage from an unmatched item.
  @override
  Future<ExternalIds> fetchExternalIds(String itemId) async {
    final MediaServerResponse response;
    try {
      response = await _getWithFailover('/library/metadata/$itemId', queryParameters: {'includeGuids': 1});
    } on MediaServerHttpException catch (e) {
      if (e.statusCode == 404) return const ExternalIds();
      rethrow;
    }
    final data = response.data;
    final container = data is Map ? data['MediaContainer'] : null;
    final metadata = container is Map ? container['Metadata'] : null;
    if (metadata is! List || metadata.isEmpty) return const ExternalIds();
    final first = metadata.first;
    if (first is! Map) return const ExternalIds();
    final guids = first['Guid'];
    final modern = guids is List ? ExternalIds.fromGuids(guids) : const ExternalIds();
    return modern.fillFrom(ExternalIds.fromLegacyPlexGuid(first['guid']));
  }

  /// Map id-verified candidates to items, dropping any sequel the server does
  /// not actually have that season of.
  ///
  /// Only an [ExternalSeasonRef.agreedSeason] is gated on. Which provider a
  /// library numbers its seasons by is a server-side setting no dataset can
  /// supply, and reading it costs two extra requests per lookup, so a
  /// disagreeing ref is left ungated rather than gated on a guess.
  ///
  /// Gating costs one request for every candidate together:
  /// `/library/all?type=3&show.id=<keys>&season.index=N` answers with the
  /// matching season of each show that has it (the media-query `,` is OR;
  /// verified on PMS 1.43), and a candidate is kept when its rating key is
  /// among the parents. A candidate without a rating key cannot be asked
  /// about and is kept.
  Future<List<MediaItem>> _gateExternalIdMatches(
    Iterable<Map<String, dynamic>> candidates, {
    required MediaKind kind,
    required ExternalSeasonRef? season,
  }) async {
    final entries = [
      for (final metadata in candidates)
        (
          ratingKey: metadata['ratingKey']?.toString(),
          item: PlexMappers.mediaItem(_createTaggedMetadataWithLibrary(metadata)),
        ),
    ];
    final seasonIndex = season?.agreedSeason;
    if (kind != MediaKind.show || seasonIndex == null || seasonIndex <= 1) {
      return [for (final entry in entries) entry.item];
    }

    final ratingKeys = [
      for (final entry in entries)
        if (entry.ratingKey case final key? when key.isNotEmpty) key,
    ];
    if (ratingKeys.isEmpty) return [for (final entry in entries) entry.item];
    final response = await _lookupRequest('/library/all', {
      'type': 3,
      'show.id': ratingKeys.join(','),
      'season.index': seasonIndex,
    }, operation: 'Plex season lookup');
    final withSeason = {
      for (final row in _getMetadataJsonList(response))
        if (row['parentRatingKey']?.toString() case final parent? when parent.isNotEmpty) parent,
    };
    return [
      for (final entry in entries)
        if (entry.ratingKey == null || entry.ratingKey!.isEmpty || withSeason.contains(entry.ratingKey)) entry.item,
    ];
  }

  /// Server-wide external-id reverse lookup, at most one exact request plus
  /// one search per title.
  ///
  /// The `guid=` filter on `/library/all` is a literal prefix match on the
  /// item's primary guid with `,` as OR (verified on PMS 1.43; Plex Web's own
  /// "available on your servers" is this exact request). One call therefore
  /// covers the resolved [plexGuid] and every legacy-agent form the external
  /// ids imply ([ExternalIds.legacyPlexGuidPrefixes]) — a library still on
  /// `com.plexapp.agents.thetvdb` or HAMA is reached by id, not by title.
  /// Only the modern `Guid` array is unfilterable, which is what the title
  /// searches are for.
  ///
  /// Titles go through `/hubs/search` — the full-text index behind Plex's own
  /// search — not `/library/all?title=`. That filter is an ordered
  /// word-prefix substring match with a leading bracket glued to its first
  /// word: `Oshi no Ko` never finds a library titled `[Oshi no Ko]`, `Timer`
  /// never finds `Part-Timer!` (#2098). The index also covers
  /// `originalTitle`, so a known original title can reach copies filed under
  /// another display language. Both endpoints are
  /// server-wide: a movie held by a 4K and an HD library answers as two rows,
  /// each with its own `librarySectionID`, and every id-verified row is kept
  /// (#1754).
  ///
  /// Every request runs concurrently, and id verification is the only gate
  /// on every row, guid page included — a prefix filter can over-match, and a
  /// title that hit does not make its sibling redundant. The exact guid is
  /// itself an id: a row whose primary guid is [plexGuid] verifies without
  /// external ids, which is how a bare Plex Discover row resolves.
  ///
  /// Requests run under [MediaServerTimeouts.libraryLookup] with endpoint
  /// failover off: a large library answering slowly is not a dead endpoint,
  /// and the caller reports a server that timed out as unchecked, not as
  /// lacking the title.
  @override
  Future<List<MediaItem>?> findByExternalIds(
    ExternalIds ids, {
    required MediaKind kind,
    List<String> titles = const [],
    int? year,
    String? plexGuid,
    ExternalSeasonRef? season,
  }) async {
    final plexType = switch (kind) {
      MediaKind.movie => 1,
      MediaKind.show => 2,
      _ => null,
    };
    if (plexType == null) return null;
    final guids = [?plexGuid, ...ids.legacyPlexGuidPrefixes];
    // Title searches confirm candidates by external-id intersection, so
    // without external ids they cannot match anything — only the guid filter
    // can.
    final searchTitles = ids.hasAny ? titles : const <String>[];
    if (guids.isEmpty && searchTitles.isEmpty) return null;

    final pages = await Future.wait([
      if (guids.isNotEmpty) _lookupByGuids(guids, plexType: plexType),
      for (final title in searchTitles) _searchTitleForLookup(title, plexType: plexType),
    ]);

    // Rating-key keyed so the guid filter and the title searches contribute a
    // copy they agree on once. Kept in three buckets because the result order
    // is exact-guid hits, then modern `Guid` matches, then legacy-agent ones.
    final exact = <String, Map<String, dynamic>>{};
    final modern = <String, Map<String, dynamic>>{};
    final legacy = <String, Map<String, dynamic>>{};

    void collect(Map<String, Map<String, dynamic>> into, Map<String, dynamic> item) {
      final ratingKey = item['ratingKey']?.toString();
      if (ratingKey == null || ratingKey.isEmpty) return;
      into.putIfAbsent(ratingKey, () => item);
    }

    for (final page in pages) {
      for (final item in page) {
        final guid = item['Guid'];
        if (plexGuid != null && item['guid'] == plexGuid) {
          collect(exact, item);
        } else if (guid is List && ids.intersects(ExternalIds.fromGuids(guid))) {
          collect(modern, item);
        } else if (ids.intersects(ExternalIds.fromLegacyPlexGuid(item['guid']))) {
          collect(legacy, item);
        }
      }
    }

    final ordered = <String, Map<String, dynamic>>{...exact};
    for (final bucket in [modern, legacy]) {
      for (final entry in bucket.entries) {
        ordered.putIfAbsent(entry.key, () => entry.value);
      }
    }
    if (ordered.isEmpty) return const [];
    return _gateExternalIdMatches(ordered.values, kind: kind, season: season);
  }

  /// One reverse-lookup request under the lookup deadline; see
  /// [findByExternalIds] for why failover is off.
  Future<MediaServerResponse> _lookupRequest(
    String path,
    Map<String, dynamic> queryParameters, {
    required String operation,
  }) => retryTransientMediaServerCall(
    operation: operation,
    deadline: MediaServerTimeouts.libraryLookup,
    call: (timeout, abort) => _getWithFailover(
      path,
      queryParameters: queryParameters,
      timeout: timeout,
      abort: abort,
      allowEndpointFailover: false,
    ),
  );

  Future<List<Map<String, dynamic>>> _lookupByGuids(List<String> guids, {required int plexType}) async {
    final response = await _lookupRequest('/library/all', {
      'guid': guids.join(','),
      'type': plexType,
      'includeGuids': 1,
    }, operation: 'Plex guid lookup');
    return _getMetadataJsonList(response);
  }

  /// Movie or show rows for [title] from the search index. `searchTypes=tv`
  /// also answers an episode hub, so rows are taken from the hub of the
  /// requested type only.
  Future<List<Map<String, dynamic>>> _searchTitleForLookup(String title, {required int plexType}) async {
    final isMovie = plexType == 1;
    final response = await _lookupRequest('/hubs/search', {
      'query': title,
      'searchTypes': isMovie ? 'movies' : 'tv',
      'includeGuids': 1,
      'limit': 50,
    }, operation: 'Plex title lookup');
    final hubs = _getMediaContainer(response)?['Hub'];
    if (hubs is! List) return const [];
    final hubType = isMovie ? 'movie' : 'show';
    return [
      for (final hub in hubs)
        if (hub is Map && hub['type'] == hubType)
          for (final item in hub['Metadata'] as List? ?? const [])
            if (item is Map<String, dynamic>) item,
    ];
  }
}
