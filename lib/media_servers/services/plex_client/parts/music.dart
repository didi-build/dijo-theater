part of '../../plex_client.dart';

/// An artist's albums and discography, an album's tracks, instant mixes and lyrics.
mixin _PlexMusicMethods on _PlexClientInternals {
  /// Plex's artist `/children` response only contains the primary album
  /// bucket. Filter album rows in the artist's music section to include every
  /// release format Plex associates with the artist.
  @override
  Future<List<MediaItem>> fetchArtistAlbums(MediaItem artist) async {
    final embeddedSectionId = artist.libraryId;
    final sectionId = embeddedSectionId != null && embeddedSectionId.isNotEmpty
        ? embeddedSectionId
        : (await _getMetadataWithImages(artist.id)).metadata?.librarySectionID?.toString();
    if (sectionId == null || sectionId.isEmpty) {
      throw StateError('Plex artist ${artist.id} is missing a library section ID');
    }

    // Preserve the existing artist-list cache identity so offline fallback
    // and item invalidation continue to cover the complete discography.
    final cacheKey = '/library/metadata/${artist.id}/children';
    final metadata = await fetchWithCacheFallback<List<PlexMetadataDto>>(
      cacheKey: cacheKey,
      networkCall: () => _getAllPagesResponse(
        '/library/sections/$sectionId/all',
        queryParameters: {'type': PlexMetadataType.album, 'artist.id': artist.id, 'sort': 'album.year:desc'},
      ),
      parseCache: (cachedData) => _parseMetadataListFromCachedResponse(cachedData),
      parseResponse: (response) => _extractMetadataList(response),
    );
    return (metadata ?? const <PlexMetadataDto>[]).map((item) => PlexMappers.mediaItem(item)).toList();
  }

  /// Grouped discography for [artist]: albums, singles & EPs, live, and
  /// compilations. Plex listing rows never carry `Format`/`Subformat` tags
  /// (even with `resolveTags=1`), so the album list is followed by one
  /// batched `/library/metadata/{ids}` detail request, whose rows do include
  /// them; each album is then classified individually. A failed tag fetch
  /// degrades to the flat albums list rather than sinking the screen.
  @override
  Future<List<ArtistDiscographyGroup>> fetchArtistDiscography(MediaItem artist) async {
    final albums = await fetchArtistAlbums(artist);
    // With one album at most, grouping is invisible (a single section renders
    // as the flat grid), so the tag lookup is pure overhead.
    if (albums.length <= 1) {
      return [if (albums.isNotEmpty) ArtistDiscographyGroup(kind: DiscographyGroupKind.albums, items: albums)];
    }

    final Map<String, DiscographyGroupKind> kinds;
    try {
      kinds = await _fetchDiscographyKinds(artist.id, [for (final album in albums) album.id]);
    } catch (e) {
      appLogger.w('Discography tag fetch failed for artist ${artist.id}, degrading to a flat albums list', error: e);
      return [ArtistDiscographyGroup(kind: DiscographyGroupKind.albums, items: albums)];
    }
    return buildArtistDiscographyGroups(albums, (album) => kinds[album.id] ?? DiscographyGroupKind.albums);
  }

  /// Ids per batched `/library/metadata/{ids}` request. Plex ids are short,
  /// so 100 keeps the URL well under proxy limits.
  static const _discographyTagChunkSize = 100;

  /// Fetches `Format`/`Subformat` tags for [albumIds] via batched by-id
  /// metadata requests and classifies each album. Explicit container bounds
  /// defeat any server-side default page cap; a missing row simply leaves
  /// that album in the default section.
  Future<Map<String, DiscographyGroupKind>> _fetchDiscographyKinds(String artistId, List<String> albumIds) async {
    final chunks = [
      for (var i = 0; i < albumIds.length; i += _discographyTagChunkSize)
        albumIds.sublist(
          i,
          i + _discographyTagChunkSize > albumIds.length ? albumIds.length : i + _discographyTagChunkSize,
        ),
    ];
    final results = await Future.wait([
      for (final (index, chunk) in chunks.indexed)
        fetchWithCacheFallback<List<PlexMetadataDto>>(
          cacheKey: '/library/metadata/$artistId/discography-tags/$index',
          networkCall: () => _http.get(
            '/library/metadata/${chunk.join(',')}',
            queryParameters: {'X-Plex-Container-Start': 0, 'X-Plex-Container-Size': chunk.length},
          ),
          parseCache: (cachedData) => _parseMetadataListFromCachedResponse(cachedData),
          parseResponse: (response) => _extractMetadataList(response),
        ),
    ]);
    return {
      for (final metadata in results)
        for (final dto in metadata ?? const <PlexMetadataDto>[]) dto.ratingKey: PlexMappers.discographyKind(dto),
    };
  }

  @override
  Future<List<MediaItem>> fetchAlbumTracks(String albumId) => fetchChildren(albumId);

  /// Plex "instant mix": a station play queue seeded from [itemId]. The
  /// station uri's trailing `?type=10` (track results) is part of the
  /// station path and rides inside the encoded uri value. Consumed as a
  /// plain track list — music playback is queue-managed client-side.
  /// Failures propagate (matching the Jellyfin implementation) so callers
  /// can tell a failed mix from a genuinely empty one.
  @override
  Future<List<MediaItem>> fetchInstantMix(String itemId, {int limit = 100}) async {
    final stationUri = '${await buildMetadataUri(itemId)}/station/${const Uuid().v4()}?type=${PlexMetadataType.track}';
    final queue = await createPlayQueue(uri: stationUri, type: 'audio');
    final tracks = queue.items ?? const <MediaItem>[];
    return tracks.length > limit ? tracks.sublist(0, limit) : tracks;
  }

  /// Plex lyrics: sidecar `.lrc`/`.txt` files surface as track Part streams
  /// with `streamType 4`. Plex normalizes the selected stream to a structured
  /// `Lyrics > Line > Span` response at `/library/streams/{id}?format=xml`.
  /// Returns `null` when the track has no lyric stream (or it can't be
  /// fetched) — lyrics are decorative, so errors degrade to "none" rather
  /// than failing the caller.
  @override
  Future<Lyrics?> fetchLyrics(MediaItem track) async {
    try {
      var metadataJson = await _fetchRawMetadataJsonCacheFirst(track.id);
      var streamKey = _findLyricStreamKey(metadataJson);
      if (streamKey == null && !_hasStreamMetadata(metadataJson) && !isOfflineMode) {
        final response = await _getWithFailover(
          '/library/metadata/${track.id}',
          queryParameters: {'checkFiles': 1, 'includeStreams': 1},
        );
        metadataJson = _getFirstMetadataJson(response);
        streamKey = _findLyricStreamKey(metadataJson);
      }
      if (streamKey == null) return null;
      final response = await _getWithFailover(
        streamKey,
        queryParameters: {'format': 'xml'},
        headers: const {'Accept': 'application/xml'},
      );
      return parsePlexLyricsResponse(response.data);
    } catch (e, stackTrace) {
      appLogger.w('Failed to fetch lyrics for ${track.id}', error: e, stackTrace: stackTrace);
      return null;
    }
  }

  /// Find the `/library/streams/{id}` key of [metadataJson]'s lyric stream
  /// ([PlexStreamType.lyrics]), preferring `lrc` (synced) over other
  /// formats (`txt`).
  String? _findLyricStreamKey(Map<String, dynamic>? metadataJson) {
    String? fallbackKey;
    for (final media in flexibleList(metadataJson?['Media']) ?? const <dynamic>[]) {
      if (media is! Map) continue;
      for (final part in flexibleList(media['Part']) ?? const <dynamic>[]) {
        if (part is! Map) continue;
        for (final stream in flexibleList(part['Stream']) ?? const <dynamic>[]) {
          if (stream is! Map) continue;
          if (flexibleInt(stream['streamType']) != PlexStreamType.lyrics) {
            continue;
          }
          final key = stream['key']?.toString();
          if (key == null || key.isEmpty) continue;
          final format = (stream['format'] ?? stream['codec'])?.toString().toLowerCase();
          if (format == 'lrc') return key;
          fallbackKey ??= key;
        }
      }
    }
    return fallbackKey;
  }

  bool _hasStreamMetadata(Map<String, dynamic>? metadataJson) {
    for (final media in flexibleList(metadataJson?['Media']) ?? const <dynamic>[]) {
      if (media is! Map) continue;
      for (final part in flexibleList(media['Part']) ?? const <dynamic>[]) {
        if (part is Map && part.containsKey('Stream')) return true;
      }
    }
    return false;
  }
}
