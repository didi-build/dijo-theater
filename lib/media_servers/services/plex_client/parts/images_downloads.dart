part of '../../plex_client.dart';

/// Thumbnail and image URLs, and resolving downloads.
mixin _PlexImageDownloadMethods on _PlexClientInternals {
  String getThumbnailUrl(String? thumbPath) {
    if (thumbPath == null || thumbPath.isEmpty) return '';
    return _http.buildUri(thumbPath).toString().withPlexToken(config.token);
  }

  /// `minSize`/`upscale` are how Plex's photo transcoder picks the scale
  /// factor. `minSize=1` scales until the *smaller* axis reaches the request
  /// (cover) and `minSize=0` fits the *larger* axis inside the box instead,
  /// which is what `BoxFit.contain` artwork wants. Neither crops or distorts.
  ///
  /// `upscale=0` caps the scale factor at 1.0: a request larger than the
  /// source returns the native image instead of a server-side enlargement.
  /// Covers deliberately never upscale — the client renders `BoxFit.cover`
  /// and the fit-policy decode bounds never enlarge either, so a server
  /// upscale is pure transcoder CPU and transfer bytes for zero rendered
  /// detail (verified against PMS 1.43: 1920×1080 art requested at 3840×2160
  /// upscaled costs ~2.5× the transcode time and bytes; downscale results are
  /// byte-identical either way). It also stops PMS flagging every request
  /// `upscaled: 1` in its logs, which reads as constant re-transcoding (#1975).
  List<String> _transcodeSizeParams({int? width, int? height, required bool cover}) => [
    if (width != null) 'width=$width',
    if (height != null) 'height=$height',
    'minSize=${cover ? 1 : 0}',
    'upscale=0',
  ];

  @override
  String thumbnailUrl(String? path, {int? width, int? height, bool cover = true}) {
    if (path == null || path.isEmpty) return '';
    // No sizing requested, or already-processed/external URL — passthrough.
    if (width == null && height == null) return getThumbnailUrl(path);
    if (path.startsWith('http://') || path.startsWith('https://')) {
      // External URLs route through [externalImageUrl] for proxying.
      // Direct callers without sizing get the raw URL.
      return getThumbnailUrl(path);
    }
    final token = config.token;
    if (token == null) return getThumbnailUrl(path);
    final encoded = Uri.encodeComponent(path.withPlexToken(token));
    final parts = <String>[
      ..._transcodeSizeParams(width: width, height: height, cover: cover),
      'url=$encoded',
      'X-Plex-Token=$token',
    ];
    return '${config.baseUrl}/photo/:/transcode?${parts.join('&')}';
  }

  @override
  String externalImageUrl(String url, {int? width, int? height, bool cover = true}) {
    final token = config.token;
    if (token == null || (width == null && height == null)) return url;
    final encoded = Uri.encodeComponent(url);
    final parts = <String>[
      ..._transcodeSizeParams(width: width, height: height, cover: cover),
      'url=$encoded',
      'X-Plex-Token=$token',
    ];
    return '${config.baseUrl}/photo/:/transcode?${parts.join('&')}';
  }

  @override
  Future<ExternalPlaybackTarget?> resolveExternalPlayback(
    MediaItem item, {
    int mediaIndex = 0,
    String? mediaSourceId,
    Duration? position,
  }) async {
    final playbackData = await getVideoPlaybackData(item.id, mediaIndex: mediaIndex, position: position);
    if (!playbackData.hasValidVideoUrl) return null;
    return ExternalPlaybackTarget(
      url: playbackData.videoUrl!,
      subtitles: [for (final sidecar in _buildExternalSubtitles(playbackData.mediaInfo)) sidecar.track],
      partTimeline: playbackData.mediaInfo?.partTimeline,
    );
  }

  @override
  Future<DownloadResolution> resolveDownload(MediaItem item, {int mediaIndex = 0, String? mediaSourceId}) async {
    final playbackData = await getVideoPlaybackData(
      item.id,
      mediaIndex: mediaIndex,
      selectedMediaSourceId: mediaSourceId,
    );
    final mediaInfo = playbackData.mediaInfo;
    final requestedSourceId = mediaSourceId?.trim();
    if (requestedSourceId != null && requestedSourceId.isNotEmpty && mediaInfo?.mediaSourceId != requestedSourceId) {
      throw StateError('Requested Plex download source is no longer available');
    }
    // A stacked version downloads every file; one that is gone leaves the
    // copy unplayable past it, so the download fails instead of finishing
    // short.
    final timeline = mediaInfo?.partTimeline;
    if (timeline != null && timeline.currentIndex != 0) {
      throw StateError('Part 1 of the Plex download source is unavailable');
    }
    final additionalParts = <DownloadPartResolution>[];
    if (timeline != null) {
      for (var index = 1; index < timeline.parts.length; index++) {
        final partData = await getVideoPlaybackData(
          item.id,
          mediaIndex: playbackData.selectedMediaIndex,
          selectedMediaSourceId: mediaInfo?.mediaSourceId,
          position: timeline.parts[index].start,
        );
        final partUrl = partData.videoUrl;
        if (partUrl == null || partData.mediaInfo?.partTimeline?.currentIndex != index) {
          throw StateError('Part ${index + 1} of the Plex download source is unavailable');
        }
        additionalParts.add(
          DownloadPartResolution(url: partUrl, externalSubtitles: _downloadSubtitleSpecs(partData.mediaInfo)),
        );
      }
    }
    return DownloadResolution(
      videoUrl: playbackData.videoUrl,
      mediaSourceId: mediaInfo?.mediaSourceId,
      externalSubtitles: _downloadSubtitleSpecs(mediaInfo),
      additionalParts: additionalParts,
    );
  }

  List<DownloadSubtitleSpec> _downloadSubtitleSpecs(MediaSourceInfo? mediaInfo) {
    if (mediaInfo == null) return const [];
    final subtitles = <DownloadSubtitleSpec>[];
    for (final subtitle in mediaInfo.subtitleTracks) {
      if (!subtitle.isExternal || subtitle.key == null) continue;
      final url = buildExternalSubtitleUrl(subtitle);
      if (url == null) continue;
      subtitles.add(
        DownloadSubtitleSpec(
          id: subtitle.id,
          url: url,
          codec: subtitle.codec,
          language: subtitle.language,
          languageCode: subtitle.languageCode,
          forced: subtitle.forced,
          displayTitle: subtitle.displayTitle,
        ),
      );
    }
    return subtitles;
  }

  /// Plex metadata rows already carry `librarySectionID`/`librarySectionTitle`,
  /// so there is nothing to resolve.
  @override
  Future<MediaItem> stampLibrary(MediaItem item) => Future.value(item);

  @override
  List<DownloadArtworkSpec> resolveDownloadArtwork(MediaItem item) {
    return buildArtworkSpecs(item, getThumbnailUrl);
  }
}
