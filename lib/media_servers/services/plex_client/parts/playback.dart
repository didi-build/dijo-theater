part of '../../plex_client.dart';

/// What a video plays with: playback data and initialization, stream selection, subtitles, playback extras and scrub previews.
mixin _PlexPlaybackMethods on _PlexClientInternals {
  /// Select specific audio and subtitle streams for playback
  /// This updates which streams are "selected" in the media metadata
  /// Uses the part ID from media info for accurate stream selection
  @override
  Future<bool> selectStreams(int partId, {int? audioStreamID, int? subtitleStreamID}) async {
    final queryParams = <String, dynamic>{};
    if (audioStreamID != null) {
      queryParams['audioStreamID'] = audioStreamID;
    }
    if (subtitleStreamID != null) {
      queryParams['subtitleStreamID'] = subtitleStreamID;
    }
    // If no streams to select, return early
    if (queryParams.isEmpty) {
      return true;
    }
    queryParams['allParts'] = 1;
    // Use PUT request on /library/parts/{partId}
    return _wrapBoolApiCall(
      () => _http.put('/library/parts/$partId', queryParameters: queryParams),
      'Failed to select streams',
    );
  }

  /// Search for subtitles from external providers (e.g. OpenSubtitles) via the Plex server.
  /// [language] is an ISO 639-1 two-letter code (e.g. "en", "es").
  Future<List<PlexSubtitleSearchResult>> searchSubtitles(
    String ratingKey, {
    required String language,
    String? title,
    int hearingImpaired = 0,
    int forced = 0,
  }) async {
    return _wrapListApiCall<PlexSubtitleSearchResult>(
      () => _http.get(
        '/library/metadata/$ratingKey/subtitles',
        queryParameters: {
          'language': language,
          if (title != null && title.isNotEmpty) 'title': title,
          'hearingImpaired': hearingImpaired,
          'forced': forced,
        },
      ),
      (response) {
        final container = _getMediaContainer(response);
        final streams = container?['Stream'] as List? ?? [];
        return streams.map((s) => PlexSubtitleSearchResult.fromJson(s as Map<String, dynamic>)).toList();
      },
      'Failed to search subtitles',
    );
  }

  /// Download a subtitle from an external provider and add it to the media item.
  /// The server downloads the file asynchronously; the new stream appears after a short delay.
  Future<bool> downloadSubtitle(
    String ratingKey, {
    required String key,
    required String codec,
    required String language,
    required bool hearingImpaired,
    required bool forced,
    required String providerTitle,
  }) async {
    return _wrapBoolApiCall(
      () => _http.put(
        '/library/metadata/$ratingKey/subtitles',
        queryParameters: {
          'key': key,
          'codec': codec,
          'language': language,
          'hearingImpaired': hearingImpaired ? 1 : 0,
          'forced': forced ? 1 : 0,
          'providerTitle': providerTitle,
        },
      ),
      'Failed to download subtitle',
    );
  }

  /// Download the full BIF (Base Index Frames) file for a given part, failing
  /// once the body exceeds [maxBytes] instead of buffering it.
  /// Returns null when the server answers with an empty body.
  Future<Uint8List?> downloadBifFile(int partId, {required int maxBytes}) async {
    final bytes = await _http.getBytes(
      '${_http.baseUrl}/library/parts/$partId/indexes/sd',
      timeout: const Duration(seconds: 30),
      maxBytes: maxBytes,
    );
    return bytes.isEmpty ? null : bytes;
  }

  /// Chapters and markers for [ratingKey], from the shared
  /// `/library/metadata/{id}` cache row.
  ///
  /// Cache-first is safe here because of an ordering contract, not because
  /// markers are static: in the normal online player flow
  /// [getPlaybackInitialization] runs [getVideoPlaybackData] — a
  /// network-first read of this same cache key with a superset of the query
  /// params — before the controls mount and load extras, so the row this
  /// serves was refreshed seconds earlier. Offline, and when that read fell
  /// back to cache, the row is as old as the cache; a caller that needs the
  /// current server state (e.g. after a PMS intro-detection pass finished)
  /// must pass [forceRefresh].
  ///
  /// The network call here deliberately stays lean (no `checkFiles` /
  /// `includeStreams`) and runs only on a cache miss or [forceRefresh], so it
  /// rarely overwrites the shared row with a payload thin enough to force the
  /// re-fetch in [_fetchFileInfo].
  Future<PlaybackExtras> getPlaybackExtras(
    String ratingKey, {
    String? introPattern,
    String? creditsPattern,
    bool forceChapterFallback = false,
    bool forceRefresh = false,
  }) async {
    try {
      final requestContext = _captureCacheFirstRequestContext();
      final cacheKey = '/library/metadata/$ratingKey';
      Future<MediaServerResponse> networkCall() => _http.get(
        cacheKey,
        queryParameters: {'includeChapters': 1, 'includeMarkers': 1},
        headers: requestContext.headers,
      );
      Map<String, dynamic>? parseCache(dynamic cached) => cached as Map<String, dynamic>?;
      Map<String, dynamic>? parseResponse(MediaServerResponse response) => response.data as Map<String, dynamic>?;
      final data = forceRefresh
          ? await fetchWithCacheFallback<Map<String, dynamic>>(
              cacheKey: cacheKey,
              networkCall: networkCall,
              parseCache: parseCache,
              parseResponse: parseResponse,
            )
          : await fetchWithCacheFirst<Map<String, dynamic>>(
              cacheScope: requestContext.cacheScope,
              cacheKey: cacheKey,
              networkCall: networkCall,
              parseCache: parseCache,
              parseResponse: parseResponse,
            );
      final metadataJson = _getFirstMetadataJsonFromData(data);
      final extras = await _parsePlaybackExtrasFromMetadataJson(
        metadataJson,
        introPattern: introPattern,
        creditsPattern: creditsPattern,
        forceChapterFallback: forceChapterFallback,
      );
      // Movies carry `enableCreditsMarkerGeneration` on the row already in
      // hand; episodes resolve the grandparent show through the same shared
      // `/library/metadata/{id}` cache row the detail screen populates, so the
      // lookup normally costs no network round trip.
      return await plexApplyCreditsDetectionPreference(
        extras,
        metadataJson,
        loadMetadataJson: (ratingKey) => _fetchSharedMetadataRow(ratingKey, requestContext: requestContext),
      );
    } catch (e) {
      appLogger.w('Failed to get playback extras', error: e);
      return PlaybackExtras(chapters: [], markers: []);
    }
  }

  /// The first Metadata JSON of the shared `/library/metadata/{id}` cache row,
  /// cache-first. A miss fetches with the same query shape as
  /// [_getMetadataWithImages] so the written row matches what the detail
  /// screen would cache.
  Future<Map<String, dynamic>?> _fetchSharedMetadataRow(
    String ratingKey, {
    required ({ServerId cacheScope, Map<String, String> headers}) requestContext,
  }) async {
    final cacheKey = '/library/metadata/$ratingKey';
    final data = await fetchWithCacheFirst<Map<String, dynamic>>(
      cacheScope: requestContext.cacheScope,
      cacheKey: cacheKey,
      networkCall: () => _http.get(
        cacheKey,
        queryParameters: {'includeChapters': 1, 'includeMarkers': 1, 'checkFiles': 1, 'includeStreams': 1},
        headers: requestContext.headers,
      ),
      parseCache: (cached) => cached as Map<String, dynamic>?,
      parseResponse: (response) => response.data as Map<String, dynamic>?,
    );
    return _getFirstMetadataJsonFromData(data);
  }

  Future<PlaybackExtras> _parsePlaybackExtrasFromMetadataJson(
    Map<String, dynamic>? metadataJson, {
    String? introPattern,
    String? creditsPattern,
    bool forceChapterFallback = false,
  }) async => plexPlaybackExtrasFromCacheJson(
    metadataJson,
    classifier: await ChapterMarkerClassifier.bundled,
    introPattern: introPattern,
    creditsPattern: creditsPattern,
    forceChapterFallback: forceChapterFallback,
  );

  /// Parse video playback data from raw metadata JSON (no network call).
  /// Used by [getVideoPlaybackData] to avoid redundant fetches when the
  /// response is already available.
  PlexVideoPlaybackData parseVideoPlaybackDataFromJson(
    Map<String, dynamic>? metadataJson, {
    int mediaIndex = 0,
    String? selectedMediaSourceId,
    String? preferredVersionSignature,
    Duration? position,
  }) {
    return parsePlexVideoPlaybackDataFromJson(
      metadataJson,
      baseUrl: config.baseUrl,
      token: config.token,
      mediaIndex: mediaIndex,
      selectedMediaSourceId: selectedMediaSourceId,
      preferredVersionSignature: preferredVersionSignature,
      position: position,
      onVersionFallback: (requested, fallback) {
        appLogger.w('Version $requested inaccessible/missing — falling back to version $fallback');
      },
    );
  }

  static const _invalidPlaybackMetadataMessage = 'Malformed Plex playback metadata';

  Map<String, dynamic>? _validatedPlaybackMetadataJson(Map<String, dynamic>? data) {
    if (data == null) return null;
    final container = data['MediaContainer'];
    if (container is! Map<String, dynamic>) {
      throw const FormatException(_invalidPlaybackMetadataMessage);
    }

    final metadata = _playbackMapCollection(container['Metadata'], allowSingleton: false);
    if (metadata.isEmpty) return null;
    final selectedMetadata = metadata.first;
    final media = _playbackMapCollection(selectedMetadata['Media']);
    for (final mediaEntry in media) {
      _playbackMapCollection(mediaEntry['Part']);
    }
    return selectedMetadata;
  }

  List<Map<String, dynamic>> _playbackMapCollection(Object? value, {bool allowSingleton = true}) {
    if (value == null) return const [];
    if (allowSingleton && value is Map<String, dynamic>) return [value];
    if (value is List) {
      if (value.isEmpty) return const [];
      final maps = value.whereType<Map<String, dynamic>>().toList(growable: false);
      if (maps.isNotEmpty) return maps;
    }
    throw const FormatException(_invalidPlaybackMetadataMessage);
  }

  /// Get consolidated video playback data in one cache-aware API call.
  /// Request/decode failures throw. Only a valid absent metadata/media/part
  /// shape returns an aggregate without a playable URL.
  ///
  /// [forceRefresh] skips the fresh-cache fast path so server-side stream
  /// changes become observable. Required by pollers (the OpenSubtitles
  /// download flow watches for a new external stream to appear): without it,
  /// each successful network fetch re-stamps the shared cache row, so every
  /// later poll inside the freshness window is served the stale snapshot.
  ///
  /// [position] (item time) picks the file of a version stacked across
  /// several files; see [MediaPartTimeline].
  @override
  Future<PlexVideoPlaybackData> getVideoPlaybackData(
    String ratingKey, {
    int mediaIndex = 0,
    String? selectedMediaSourceId,
    String? preferredVersionSignature,
    Duration? position,
    bool forceRefresh = false,
  }) async {
    // Fresh-cache-first: the detail screen writes a strict superset of this
    // query shape (includeChapters+includeMarkers+includeOnDeck+checkFiles+
    // includeStreams, [_getMetadataWithImages] with OnDeck) under the same key
    // seconds before a typical play tap, so a fresh stream-rich row makes the
    // network round trip redundant on the tap-to-first-frame path. Any miss,
    // staleness, thin row (getPlaybackExtras' lean fetch overwrites the shared
    // row without includeStreams/checkFiles), or shape failure falls through
    // to the network-first fetch below unchanged.
    if (!forceRefresh) {
      final freshRow = await cache.getIfFresh(
        ServerId(cacheServerId),
        '/library/metadata/$ratingKey',
        maxAge: playbackMetadataCacheFreshness,
      );
      if (freshRow != null) {
        try {
          final cachedMetadataJson = _validatedPlaybackMetadataJson(freshRow);
          if (cachedMetadataJson != null && _plexMetadataHasStreamDetail(cachedMetadataJson)) {
            return parseVideoPlaybackDataFromJson(
              cachedMetadataJson,
              mediaIndex: mediaIndex,
              selectedMediaSourceId: selectedMediaSourceId,
              preferredVersionSignature: preferredVersionSignature,
              position: position,
            );
          }
        } on FormatException {
          // Malformed cached row: the network fetch below overwrites it.
        }
      }
    }
    final data = await fetchWithCacheFallback<Map<String, dynamic>>(
      cacheKey: '/library/metadata/$ratingKey',
      // checkFiles=1 populates Part.accessible/exists so we can skip
      // deleted-but-still-indexed versions before play.
      networkCall: () => _http.get(
        '/library/metadata/$ratingKey',
        queryParameters: {'includeMarkers': 1, 'includeChapters': 1, 'checkFiles': 1, 'includeStreams': 1},
      ),
      parseCache: (cached) => cached as Map<String, dynamic>?,
      parseResponse: (response) => response.data as Map<String, dynamic>?,
    );
    final metadataJson = _validatedPlaybackMetadataJson(data);
    return parseVideoPlaybackDataFromJson(
      metadataJson,
      mediaIndex: mediaIndex,
      selectedMediaSourceId: selectedMediaSourceId,
      preferredVersionSignature: preferredVersionSignature,
      position: position,
    );
  }

  /// Get file information for a media item.
  ///
  /// Uses cache for offline mode support and network fallback. Wires the
  /// neutral [MediaServerClient.getFileInfo] override below.
  @override
  Future<MediaFileInfo?> getFileInfo(MediaItem item) => _fetchFileInfo(item.id);

  Future<MediaFileInfo?> _fetchFileInfo(String ratingKey) async {
    try {
      // One snapshot for both reads: the cache lookup yields before the
      // refetch decision, and `applyProfileUpdate` may land in between.
      // Sampling the live profile for the second read would cross identities.
      final requestContext = _captureCacheFirstRequestContext();
      var metadataJson = await _fetchRawMetadataJsonCacheFirst(ratingKey, requestContext);
      // The `/library/metadata/{id}` cache row is shared, and lighter writers
      // (getPlaybackExtras) fill it from a request without `includeStreams` /
      // `checkFiles`. Serving that row here would render a file-info sheet
      // with no stream table and no presence flags, so re-fetch the full
      // shape once. Offline, or when the refetch fails, the partial row is
      // still better than nothing.
      if (!_plexMetadataHasStreamDetail(metadataJson) && !isOfflineMode) {
        metadataJson = await _refetchRawMetadataJson(ratingKey, requestContext) ?? metadataJson;
      }
      return parsePlexFileInfoFromJson(metadataJson);
    } catch (e) {
      appLogger.e('Failed to get file info: $e');
      return null;
    }
  }

  /// Whether a `/library/metadata` row was fetched with the file-info query
  /// shape.
  ///
  /// Checks for the *keys* `includeStreams=1` and `checkFiles=1` add, on every
  /// part: a fully probed part may legitimately report `Stream: []`, and one
  /// populated sibling must not make a lean multi-part row look complete. A
  /// row with no media at all needs no refetch — there is nothing to probe.
  static bool _plexMetadataHasStreamDetail(Map<String, dynamic>? metadataJson) {
    for (final media in flexibleMapList(metadataJson?['Media'])) {
      for (final part in flexibleMapList(media['Part'])) {
        if (!part.containsKey('Stream') || !part.containsKey('exists') || !part.containsKey('accessible')) {
          return false;
        }
      }
    }
    return true;
  }

  /// Network-first re-read of the full metadata shape, refreshing the shared
  /// cache row so the next reader gets the complete payload too. Runs under
  /// the caller's [requestContext] so the token that goes out and the cache
  /// namespace that comes back belong to the same profile.
  Future<Map<String, dynamic>?> _refetchRawMetadataJson(
    String ratingKey,
    ({ServerId cacheScope, Map<String, String> headers}) requestContext,
  ) async {
    final data = await fetchWithCacheFallback<Map<String, dynamic>>(
      cacheScope: requestContext.cacheScope,
      cacheKey: '/library/metadata/$ratingKey',
      networkCall: () => _http.get(
        '/library/metadata/$ratingKey',
        queryParameters: {'includeChapters': 1, 'includeMarkers': 1, 'checkFiles': 1, 'includeStreams': 1},
        headers: requestContext.headers,
      ),
      parseCache: (cached) => cached as Map<String, dynamic>?,
      parseResponse: (response) => response.data as Map<String, dynamic>?,
    );
    return _getFirstMetadataJsonFromData(data);
  }

  /// Cache-first raw metadata JSON for [ratingKey]. Serves the shared
  /// `/library/metadata/{id}` cache row when a detail/playback flow already
  /// warmed it (the common case — no extra round-trip); on a miss it fetches
  /// with the full playback query params so the row it caches stays complete
  /// for the cache-only readers ([fetchPlaybackExtrasFromCacheOnly],
  /// [fetchCachedMediaSourceInfo]).
  @override
  Future<Map<String, dynamic>?> _fetchRawMetadataJsonCacheFirst(
    String ratingKey, [
    ({ServerId cacheScope, Map<String, String> headers})? context,
  ]) async {
    final requestContext = context ?? _captureCacheFirstRequestContext();
    final data = await fetchWithCacheFirst<Map<String, dynamic>>(
      cacheScope: requestContext.cacheScope,
      cacheKey: '/library/metadata/$ratingKey',
      networkCall: () => _http.get(
        '/library/metadata/$ratingKey',
        queryParameters: {'includeChapters': 1, 'includeMarkers': 1, 'checkFiles': 1, 'includeStreams': 1},
        headers: requestContext.headers,
      ),
      parseCache: (cached) => cached as Map<String, dynamic>?,
      parseResponse: (response) => response.data as Map<String, dynamic>?,
    );
    return _getFirstMetadataJsonFromData(data);
  }

  /// Plex playback resolution. Reuses [getVideoPlaybackData] for metadata,
  /// then either runs the transcode-decision flow or returns the direct-play
  /// URL. Transcoded video stays subtitle-free; every Plex subtitle remains
  /// independently selectable through the returned sidecar catalog.
  @override
  Future<PlaybackInitializationResult> getPlaybackInitialization(PlaybackInitializationOptions options) async {
    try {
      final data = await getVideoPlaybackData(
        options.metadata.id,
        mediaIndex: options.selectedMediaIndex,
        selectedMediaSourceId: options.selectedMediaSourceId,
        preferredVersionSignature: options.preferredVersionSignature,
        position: options.startPosition,
      );

      if (!data.hasValidVideoUrl) {
        throw PlaybackException(t.messages.fileInfoNotAvailable, reason: PlaybackFailureReason.noPlayableSource);
      }
      final carriedAudioTrack = options.selectedAudioStreamId == null ? options.preferredAudioTrack : null;
      final carriedAudioStreamId = carriedAudioTrack == null || data.mediaInfo == null
          ? null
          : findSourceAudioTrackForIntent(carriedAudioTrack, data.mediaInfo!.audioTracks)?.id;

      // Tracks consult the music preset — [qualityPreset] is video-shaped
      // (resolution/videoQuality) and is ignored for audio.
      final isTrack = options.metadata.kind == MediaKind.track;
      final audioPreset = options.audioQualityPreset ?? AudioQualityPreset.original;
      final sourceCodecRefused = !isTrack && _sourceCodecRefused(data);
      final wantTranscode = isTrack
          ? !audioPreset.isOriginal
          : sourceCodecRefused || options.forceTranscode || _presetNeedsTranscode(options.qualityPreset, data);
      if (wantTranscode && options.sessionIdentifier != null && options.transcodeSessionId != null) {
        if (isTrack) {
          final result = await buildMusicTranscodeStartPath(
            ratingKey: options.metadata.id,
            mediaIndex: data.selectedMediaIndex,
            partIndex: data.selectedPartIndex,
            preset: audioPreset,
            sessionIdentifier: options.sessionIdentifier!,
            transcodeSessionId: options.transcodeSessionId!,
          );

          if (result.outcome == TranscodeDecisionOutcome.transcodeOk && result.startPath != null) {
            final transcodeUrl = '${config.baseUrl}${result.startPath}'.withPlexToken(config.token);
            return PlaybackInitializationResult(
              availableVersions: data.availableVersions,
              videoUrl: transcodeUrl,
              mediaInfo: data.mediaInfo,
              isOffline: false,
              isTranscoding: true,
              playMethod: 'Transcode',
              playSessionId: options.sessionIdentifier,
              selectedMediaIndex: data.selectedMediaIndex,
            );
          }

          return _transcodeFallbackResult(data, result.outcome, options);
        }

        final resolvedAudioId = carriedAudioTrack == null
            ? _resolveAudioStreamId(options.selectedAudioStreamId, data.mediaInfo)
            : carriedAudioStreamId;
        final requestedSubtitleTrack = _resolveTranscodeSubtitleTrack(data.mediaInfo, options.preferredSubtitleTrack);
        final result = await buildTranscodeStartPath(
          ratingKey: options.metadata.id,
          mediaIndex: data.selectedMediaIndex,
          partIndex: data.selectedPartIndex,
          preset: options.qualityPreset,
          sessionIdentifier: options.sessionIdentifier!,
          transcodeSessionId: options.transcodeSessionId!,
          audioStreamId: resolvedAudioId,
          selectedSubtitleTrack: requestedSubtitleTrack,
          partId: data.mediaInfo?.partId,
          withholdDirectPlay: sourceCodecRefused || options.forceTranscode,
        );

        // A transcode that cannot carry the requested caption is not the outcome we asked for. The
        // burn path refuses codecs like `dvb_teletext`, so the decision went out as
        // `subtitles=none`; accepting the stream anyway left the row selected with nothing drawing
        // it and no sidecar to fall back on. Falling through reports the refusal and direct play
        // delivers it, which is what the burn-refusal fallback below already does.
        final burnUndeliverable =
            _requestsSubtitleBurn(requestedSubtitleTrack) &&
            _selectedInternalSubtitleForHls(requestedSubtitleTrack) == null;
        if (!burnUndeliverable && result.outcome == TranscodeDecisionOutcome.transcodeOk && result.startPath != null) {
          final transcodeUrl = '${config.baseUrl}${result.startPath}'.withPlexToken(config.token);
          final subtitleSidecars = _buildTranscodeSidecarSubtitles(data.mediaInfo);
          return PlaybackInitializationResult(
            availableVersions: data.availableVersions,
            videoUrl: transcodeUrl,
            mediaInfo: data.mediaInfo,
            subtitleSidecars: subtitleSidecars,
            isOffline: false,
            isTranscoding: true,
            activeAudioStreamId: resolvedAudioId,
            playMethod: 'Transcode',
            playSessionId: options.sessionIdentifier,
            selectedMediaIndex: data.selectedMediaIndex,
          );
        }

        if (options.forceTranscode) throw _forcedTranscodeUnavailable(result.outcome);
        return _transcodeFallbackResult(data, result.outcome, options, activeAudioStreamId: carriedAudioStreamId);
      }
      if (options.forceTranscode && !isTrack) throw _forcedTranscodeUnavailable(null);

      return PlaybackInitializationResult(
        availableVersions: data.availableVersions,
        videoUrl: _trackStreamUrl(data.videoUrl, options),
        mediaInfo: data.mediaInfo,
        subtitleSidecars: _buildExternalSubtitles(data.mediaInfo),
        isOffline: false,
        activeAudioStreamId: carriedAudioStreamId,
        playMethod: 'DirectPlay',
        playSessionId: options.sessionIdentifier,
        selectedMediaIndex: data.selectedMediaIndex,
      );
    } catch (error, stackTrace) {
      if (error is PlaybackException) rethrow;
      Error.throwWithStackTrace(classifyPlaybackFailure(error), stackTrace);
    }
  }

  /// Whether [preset] asks for anything the selected version does not already
  /// deliver. A preset is a ceiling, so a version that fits under it is served
  /// by the file itself and playback direct plays instead of paying for an
  /// encode that can only cost more (issue #2152). Turning
  /// [SettingsService.directPlayCoveredQuality] off disables that shortcut, so
  /// a non-original preset always transcodes for users who deliberately want
  /// the server's encode over the source (issue #2193).
  ///
  /// The comparison cannot be left to the server: PMS answers `directPlay=1`
  /// with "Direct play OK" whatever bitrate cap the request carries (measured
  /// on 1.43 with a 65 Mbps 4K source under a 10 Mbps cap), so asking its MDE
  /// to arbitrate would cap nothing at all. Plex Web decides it client-side
  /// too, folding the preset's bitrate into its own direct-play profile.
  bool _presetNeedsTranscode(TranscodeQualityPreset preset, PlexVideoPlaybackData data) {
    if (preset.isOriginal) return false;
    final settings = SettingsService.instanceOrNull;
    if (settings != null && !settings.read(SettingsService.directPlayCoveredQuality)) return true;
    final version = _selectedVersion(data);
    if (!preset.coversSource(bitrateKbps: version?.bitrate, heightPx: version?.resolutionHeight)) return true;
    appLogger.i(
      'Preset ${preset.name} covers the source (${version?.bitrate} kbps, '
      '${version?.resolutionHeight}p); playing the file directly',
    );
    return false;
  }

  /// Whether the user refused the selected version's video codec (#2443). A
  /// refused codec is transcoded at every preset, Original included: this
  /// device cannot decode it in real time, so playing the file is not an
  /// option. Only an explicit refusal gates Plex direct play; a device the
  /// hardware probe reports without a decoder still direct-plays, as it
  /// always has on Plex.
  bool _sourceCodecRefused(PlexVideoPlaybackData data) {
    final codec = RankedVideoCodec.fromServerCodec(_selectedVersion(data)?.videoCodec);
    if (codec == null || !VideoDecodeCapabilities.isRefusedByUser(codec)) return false;
    appLogger.i('Source codec ${codec.id} is refused in settings; transcoding');
    return true;
  }

  MediaVersion? _selectedVersion(PlexVideoPlaybackData data) =>
      data.selectedMediaIndex < data.availableVersions.length ? data.availableVersions[data.selectedMediaIndex] : null;

  /// A forced transcode ([PlaybackInitializationOptions.forceTranscode]) the
  /// server would not start. The direct-play URL is not an answer here: the
  /// server already refused that file, so opening it again could only fail the
  /// same way.
  PlaybackException _forcedTranscodeUnavailable(TranscodeDecisionOutcome? outcome) {
    appLogger.w(
      'Forced transcode unavailable (${outcome?.name ?? 'no transcode session'}); not falling back to the file',
    );
    return PlaybackException(t.messages.serverLimitBody, reason: PlaybackFailureReason.noPlayableSource);
  }

  /// Direct-play result for a transcode decision that fell back (failed or
  /// said direct-play only), surfacing the reason so the UI can notify the
  /// user. Shared by the video and music branches of
  /// [getPlaybackInitialization].
  PlaybackInitializationResult _transcodeFallbackResult(
    PlexVideoPlaybackData data,
    TranscodeDecisionOutcome outcome,
    PlaybackInitializationOptions options, {
    int? activeAudioStreamId,
  }) {
    final fallbackReason = outcome == TranscodeDecisionOutcome.directPlayOnly
        ? TranscodeFallbackReason.directPlayOnly
        : TranscodeFallbackReason.decisionFailed;
    appLogger.w('Transcode decision fell back to direct play: ${fallbackReason.name}');
    return PlaybackInitializationResult(
      availableVersions: data.availableVersions,
      videoUrl: _trackStreamUrl(data.videoUrl, options),
      mediaInfo: data.mediaInfo,
      subtitleSidecars: _buildExternalSubtitles(data.mediaInfo),
      isOffline: false,
      isTranscoding: false,
      fallbackReason: fallbackReason,
      activeAudioStreamId: activeAudioStreamId,
      playMethod: 'DirectPlay',
      playSessionId: options.sessionIdentifier,
      selectedMediaIndex: data.selectedMediaIndex,
    );
  }

  /// [url] with the playback session in its query when it streams a track,
  /// as the music transcode start URL already carries it. Track streams do
  /// not get the `X-Plex-Session-Identifier` header (see
  /// PlaybackSourceResolver): gapless playback opens the next track with the
  /// playing track's headers, so the header would name the wrong session.
  String? _trackStreamUrl(String? url, PlaybackInitializationOptions options) {
    final sessionIdentifier = options.sessionIdentifier;
    if (url == null || sessionIdentifier == null || options.metadata.kind != MediaKind.track) return url;
    final separator = url.contains('?') ? '&' : '?';
    return '$url${separator}X-Plex-Session-Identifier=${Uri.encodeQueryComponent(sessionIdentifier)}';
  }

  /// Pick the audio stream ID to send to the transcoder. Preference order:
  /// explicit [explicit] → audio track with `selected == true` → first → null.
  int? _resolveAudioStreamId(int? explicit, MediaSourceInfo? info) {
    if (explicit != null) return explicit;
    if (info == null) return null;
    final tracks = info.audioTracks;
    if (tracks.isEmpty) return null;
    for (final track in tracks) {
      if (track.selected) return track.id;
    }
    return tracks.first.id;
  }

  MediaSubtitleTrack? _selectedSubtitleTrack(MediaSourceInfo? info) {
    if (info == null) return null;
    for (final track in info.subtitleTracks) {
      if (track.selected) return track;
    }
    return null;
  }

  /// Pick the subtitle stream the transcode should carry. An explicit
  /// [preferred] wins; otherwise the server's own selection stands.
  MediaSubtitleTrack? _resolveTranscodeSubtitleTrack(MediaSourceInfo? info, SubtitlePreference? preferred) {
    if (info == null) return null;
    switch (preferred) {
      case null:
        return _selectedSubtitleTrack(info);
      case SubtitleOffPreference():
        return null;
      case SubtitleIntentPreference(:final intent):
        return findSourceTrackForIntent(intent, info.subtitleTracks) ?? _selectedSubtitleTrack(info);
      case SubtitleTrackPreference(:final track):
        const sourcePrefix = 'source:';
        MediaSubtitleTrack? matched;
        if (track.id.startsWith(sourcePrefix)) {
          final sourceId = int.tryParse(track.id.substring(sourcePrefix.length));
          if (sourceId != null) {
            for (final row in info.subtitleTracks) {
              if (row.id == sourceId) {
                matched = row;
                break;
              }
            }
          }
        }
        matched ??= findPlexTrackForMpvSubtitle(track, info.subtitleTracks);
        return matched ?? _selectedSubtitleTrack(info);
    }
  }

  @visibleForTesting
  MediaSubtitleTrack? resolveTranscodeSubtitleTrackForTesting(MediaSourceInfo? info, SubtitlePreference? preferred) {
    return _resolveTranscodeSubtitleTrack(info, preferred);
  }

  /// The embedded stream a transcode must burn in, or null when there is
  /// nothing to burn. A track carrying a `key` is a real external subtitle
  /// file the client fetches directly, so it stays a sidecar instead.
  @override
  MediaSubtitleTrack? _selectedInternalSubtitleForHls(MediaSubtitleTrack? track) {
    if (track == null) return null;
    if (track.key != null && track.key!.isNotEmpty) return null;
    return CodecUtils.isTranscodableSubtitleCodec(track.codec) ? track : null;
  }

  /// Whether [track] is a row a transcode would have to burn, whatever its codec.
  ///
  /// [_selectedInternalSubtitleForHls] answers the narrower question of what can
  /// actually be burned; a row it rejects still cannot survive a transcode, so the
  /// two must not be confused where the decision is about what was *asked* for.
  bool _requestsSubtitleBurn(MediaSubtitleTrack? track) => track != null && (track.key == null || track.key!.isEmpty);

  /// Build the absolute URL for an external subtitle track on this Plex
  /// server. Returns `null` for tracks that aren't external (no `/library/
  /// streams/{id}` key) or when the server has no auth token.
  ///
  /// Used by the in-player OpenSubtitles polling flow which needs the URL
  /// after the new track shows up in the metadata response.
  @override
  String? buildExternalSubtitleUrl(MediaSubtitleTrack track) {
    if (!track.isExternal || track.key == null || track.key!.isEmpty) {
      return null;
    }
    final token = config.token;
    if (token == null) return null;
    final ext = CodecUtils.getSubtitleExtension(track.codec);
    return '${config.baseUrl}${track.key}.$ext?encoding=utf-8&X-Plex-Token=$token';
  }

  /// Raw sidecar URL for real sidecar subtitle streams. Plex returns 501 for
  /// `/library/streams/{id}.{ext}` when the stream is embedded, so a Plex
  /// `Stream.key` is required here.
  String? _buildSidecarSubtitleUrl(MediaSubtitleTrack track) {
    if (track.key == null || track.key!.isEmpty) return null;
    final ext = CodecUtils.getSubtitleExtension(track.codec);
    final url = '${config.baseUrl}${track.key}.$ext?encoding=utf-8';
    final token = config.token;
    return token == null ? url : '$url&X-Plex-Token=$token';
  }

  SubtitleTrack _subtitleTrackFromMediaTrack(MediaSubtitleTrack track, String url) {
    return SubtitleTrack(
      id: 'external:$url',
      title: track.displayTitle ?? track.title ?? track.language ?? t.videoControls.subtitleTrack(n: track.id),
      language: track.languageCode,
      codec: track.codec,
      isDefault: track.selected,
      isForced: track.forced,
      isExternal: true,
      uri: url,
    );
  }

  /// Build the subtitle sidecars for Plex transcode playback.
  ///
  /// Only real external subtitle files belong here: they are small, have a
  /// direct stream URL, and cost nothing to fetch. Embedded streams are burned
  /// into the picture by the transcoder, so handing the client the original
  /// media container to demux would mean range-reading the whole source over
  /// HTTP alongside the transcode it was meant to avoid.
  List<PlaybackSubtitleSidecar> _buildTranscodeSidecarSubtitles(MediaSourceInfo? mediaInfo) {
    if (mediaInfo == null) return const [];

    final tracks = <PlaybackSubtitleSidecar>[];
    for (final sub in mediaInfo.subtitleTracks) {
      try {
        final directUrl = _buildSidecarSubtitleUrl(sub);
        if (directUrl == null) continue;
        tracks.add(
          PlaybackSubtitleSidecar(
            sourceStreamId: sub.id,
            track: _subtitleTrackFromMediaTrack(sub, directUrl),
            preload: true,
          ),
        );
      } catch (e) {
        appLogger.w('Failed to build sidecar subtitle for stream ${sub.id}', error: e);
      }
    }
    return tracks;
  }

  @visibleForTesting
  List<PlaybackSubtitleSidecar> buildTranscodeSidecarSubtitlesForTesting(MediaSourceInfo? mediaInfo) {
    return _buildTranscodeSidecarSubtitles(mediaInfo);
  }

  @override
  List<PlaybackSubtitleSidecar> _buildExternalSubtitles(MediaSourceInfo? mediaInfo) {
    final externalSubtitles = <PlaybackSubtitleSidecar>[];

    if (mediaInfo == null) {
      return externalSubtitles;
    }

    final externalTracks = mediaInfo.subtitleTracks.where((MediaSubtitleTrack track) => track.isExternal).toList();

    if (externalTracks.isNotEmpty) {
      appLogger.d('Found ${externalTracks.length} external subtitle track(s)');
    }

    for (final plexTrack in externalTracks) {
      try {
        final url = buildExternalSubtitleUrl(plexTrack);
        if (url == null) {
          appLogger.w('Could not build URL for external subtitle ${plexTrack.id}');
          continue;
        }

        externalSubtitles.add(
          PlaybackSubtitleSidecar(
            sourceStreamId: plexTrack.id,
            // Every row here is a real external file: preload it with the
            // media so the non-selected tracks stay selectable as secondary
            // subtitles without a reopen (#1860).
            preload: true,
            track: SubtitleTrack.uri(
              url,
              title:
                  plexTrack.displayTitle ??
                  plexTrack.title ??
                  plexTrack.language ??
                  t.videoControls.subtitleTrack(n: plexTrack.id),
              language: plexTrack.languageCode,
              codec: plexTrack.codec,
              isDefault: plexTrack.selected,
              isForced: plexTrack.forced,
            ),
          ),
        );
      } catch (e) {
        appLogger.w('Failed to add external subtitle track ${plexTrack.id}', error: e);
      }
    }

    return externalSubtitles;
  }

  @override
  Future<PlaybackExtras> fetchPlaybackExtras(
    String itemId, {
    String? introPattern,
    String? creditsPattern,
    bool forceChapterFallback = false,
    bool forceRefresh = false,
  }) => getPlaybackExtras(
    itemId,
    introPattern: introPattern,
    creditsPattern: creditsPattern,
    forceChapterFallback: forceChapterFallback,
    forceRefresh: forceRefresh,
  );

  @override
  Future<PlaybackExtras?> fetchPlaybackExtrasFromCacheOnly(
    String itemId, {
    String? introPattern,
    String? creditsPattern,
    bool forceChapterFallback = false,
  }) async {
    final cached = await cache.get(profileScopeId.cacheServerId, '/library/metadata/$itemId');
    if (cached == null) return null;
    final metadataJson = _getFirstMetadataJsonFromData(cached);
    if (metadataJson == null) return null;
    return _parsePlaybackExtrasFromMetadataJson(
      metadataJson,
      introPattern: introPattern,
      creditsPattern: creditsPattern,
      forceChapterFallback: forceChapterFallback,
    );
  }

  @override
  Future<MediaSourceInfo?> fetchCachedMediaSourceInfo(
    String itemId, {
    int mediaIndex = 0,
    String? mediaSourceId,
    String? preferredVersionSignature,
  }) async {
    final cached = await cache.get(profileScopeId.cacheServerId, '/library/metadata/$itemId');
    if (cached == null) return null;
    final metadataJson = _getFirstMetadataJsonFromData(cached);
    if (metadataJson == null) return null;
    return plexMediaSourceInfoFromCacheJson(
      metadataJson,
      mediaIndex: mediaIndex,
      mediaSourceId: mediaSourceId,
      preferredVersionSignature: preferredVersionSignature,
    );
  }

  @override
  Future<ScrubPreviewSource?> createScrubPreviewSource({
    required MediaItem item,
    required MediaSourceInfo mediaSource,
  }) async {
    if (!capabilities.scrubThumbnails) return null;
    // A stacked version previews every file: the seek bar spans the item.
    final timeline = mediaSource.partTimeline;
    if (timeline != null) {
      final sources = await Future.wait([
        for (final part in timeline.parts)
          _loadBifPreview(int.tryParse(part.partId), aspectRatio: mediaSource.videoAspectRatio),
      ]);
      if (sources.every((source) => source == null)) return null;
      return StackedScrubPreviewSource(timeline: timeline, sources: sources);
    }
    return _loadBifPreview(mediaSource.partId, aspectRatio: mediaSource.videoAspectRatio);
  }

  Future<ScrubPreviewSource?> _loadBifPreview(int? partId, {double? aspectRatio}) async {
    if (partId == null) return null;
    final service = BifThumbnailService();
    try {
      await service.load((maxBytes) => downloadBifFile(partId, maxBytes: maxBytes), aspectRatio: aspectRatio);
      return service;
    } catch (e, st) {
      appLogger.w('BIF thumbnail load failed for part $partId', error: e, stackTrace: st);
      service.dispose();
      return null;
    }
  }

  Map<String, dynamic>? _getFirstMetadataJsonFromData(Map<String, dynamic>? data) =>
      PlexCacheParser.extractFirstMetadata(data);
}
