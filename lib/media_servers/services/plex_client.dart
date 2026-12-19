import 'dart:async';
import '../utils/isolate_helper.dart';
import '../utils/json_utils.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../media/chapter_marker_classifier.dart';
import '../media/artist_discography.dart';
import '../media/download_resolution.dart';
import '../media/episode_collection.dart';
import '../media/library_filter_result.dart';
import '../media/library_genre.dart';
import '../media/library_first_character.dart';
import '../media/library_query.dart';
import '../media/live_tv_support.dart';
import '../media/lyrics.dart';
import '../media/media_backend.dart';
import '../media/media_hub.dart';
import '../media/media_item.dart';
import '../media/media_kind.dart';
import '../media/media_library.dart';
import '../media/media_person.dart';
import '../media/media_playlist.dart';
import '../media/ids.dart';
import '../media/media_server_client.dart';
import '../media/playback_report_metadata.dart';
import '../media/server_capabilities.dart';
import '../media/library_change_event.dart';
import 'library_events/plex_library_event_socket.dart';
import '../utils/external_ids.dart';
import 'bif_thumbnail_service.dart';
import 'file_info_parser.dart';
import 'download_artwork_helpers.dart';
import 'settings_service.dart';
import 'library_query_translator.dart';
import 'scrub_preview_source.dart';
import '../utils/media_server_http_client.dart';
import '../utils/url_utils.dart';
import '../media/media_server_exceptions.dart';
import '../models/livetv_capture_buffer.dart';
import '../models/livetv_channel.dart';
import '../models/livetv_dvr.dart';
import '../models/livetv_hub_result.dart';
import '../models/livetv_program.dart';
import '../models/media_grab_operation.dart';
import '../models/media_subscription.dart';
import '../models/plex/plex_activity.dart';
import '../models/plex/plex_config.dart';
import '../models/plex/plex_metadata_preferences.dart';
import '../models/plex/play_queue_response.dart';
import '../media/media_file_info.dart';
import '../media/media_filter.dart';
import '../media/media_source_info.dart';
import '../media/media_version.dart';
import '../models/plex/plex_subtitle_search_result.dart';
import '../models/plex/plex_match_result.dart';
import '../utils/codec_utils.dart';
import '../utils/content_utils.dart';
import '../media/media_sort.dart';
import '../models/audio_quality_preset.dart';
import '../models/plex/plex_video_playback_data.dart';
import '../models/transcode_quality_preset.dart';
import '../utils/device_identity.dart';
import '../utils/failover_http_client.dart';
import '../../core/logs/app_logger.dart';
import '../utils/media_server_retry.dart';
import '../utils/future_extensions.dart';
import '../utils/media_server_timeouts.dart';
import '../utils/active_client_scope.dart';
import '../utils/log_redaction_manager.dart';
import '../utils/plex_cache_parser.dart';
import '../utils/plex_library_section_utils.dart';
import '../utils/plex_url_helper.dart';
import '../utils/session_identifier.dart' as session_id;
import '../support/strings.dart';
import '../support/mpv.dart';
import 'api_cache.dart';
import 'plex_api_cache.dart';
import 'plex_constants.dart';
import 'plex_lyrics_parser.dart';
import 'plex_mappers.dart';
import 'plex_playback_mapper.dart';
import 'playback_initialization_types.dart';
import 'subtitle_preference.dart';
import 'track_selection_service.dart';
import 'video_decode_capabilities.dart';

part 'plex_client/parts/live_tv.dart';
part 'plex_client/parts/playlists.dart';
part 'plex_client/parts/collections.dart';
part 'plex_client/parts/play_queues.dart';
part 'plex_client/parts/metadata_edit.dart';
part 'plex_client/parts/server_admin.dart';
part 'plex_client/parts/browse.dart';
part 'plex_client/parts/hubs_filters.dart';
part 'plex_client/parts/playback.dart';
part 'plex_client/parts/transcode.dart';
part 'plex_client/parts/watch_state.dart';
part 'plex_client/parts/music.dart';
part 'plex_client/parts/external_ids.dart';
part 'plex_client/parts/images_downloads.dart';

const _plexVideoTranscodeBaseEndpoint = '/video/:/transcode/universal';
const _plexVideoHlsStartEndpoint = '$_plexVideoTranscodeBaseEndpoint/start.m3u8';
const _plexVideoHlsProtocol = 'hls';

/// VOD transcode target: HLS with fragmented-MP4 segments, offering
/// [VideoDecodeCapabilities.transcodeVideoCodecs] in their ranked order — the
/// same list the MediaBrowser device profile sends.
///
/// Every non-Original VOD request pins `directStream=0`. An Original one
/// transcodes only when the source codec was refused, and is therefore absent
/// here, or when the server refused the file itself (HTTP 500). That second
/// case keeps `directStream=1`, so the list doubles as copy targets: PMS 1.43
/// copies a listed source codec into this target when its limits admit the
/// source bitrate (measured on a LAN session with a 4K HEVC source), and
/// encodes to one of them otherwise.
///
/// HEVC must not be offered in an mpegts target: a Plex Pass server with HEVC
/// encoding enabled obliges, and its hardware HEVC encode → TS segmenter path
/// emits parameter sets mpv rejects ("PPS changed between slices", issue
/// #1859). Apple's HLS spec likewise requires fMP4 for HEVC.
/// fMP4 decisions and segment output were verified against PMS 1.22 through
/// 1.43; servers older than 1.22 fail the decision request itself regardless
/// of container, so no version gate. PMS 1.43 has no AV1 encoder and answers
/// an AV1-led list with the same encode it picked before AV1 was offered.
String _plexHlsVodVideoTranscodeTarget() =>
    'add-transcode-target(type=videoProfile&context=streaming'
    '&protocol=hls&container=mp4'
    '&videoCodec=${VideoDecodeCapabilities.transcodeVideoCodecs.map((codec) => codec.id).join('%2C')}'
    '&audioCodec=aac%2Cac3%2Ceac3%2Cmp3)';

/// Fallback VOD target for a server whose decision does not honour the fMP4
/// container: H.264-only MPEG-TS, the combination Plex's own legacy clients
/// request. HEVC stays out — in a TS target it is reachable only as the
/// broken encode output described on [_plexHlsVodVideoTranscodeTarget].
const _plexHlsVodTsVideoTranscodeTarget =
    'add-transcode-target(type=videoProfile&context=streaming'
    '&protocol=hls&container=mpegts&videoCodec=h264'
    '&audioCodec=aac%2Cac3%2Ceac3%2Cmp3)';

/// Live TV target for Original quality: MPEG-TS with the broadcast codecs.
/// Those sessions are copy-dominant (TS→TS remux — hevc/mpeg2video here are
/// copy targets, and HEVC *copy* into TS is verified clean), so this
/// deliberately does not follow the VOD target to fMP4, and keeps H.264 ahead
/// of HEVC rather than the ranked order. Residual risk accepted: a Plex Pass
/// server electing to HEVC-*encode* an Original live channel would hit the
/// same TS bug. A capped live preset also asks for `directStream=1` but
/// carries a bitrate ceiling the server may have to encode down to, so it
/// uses [_plexHlsVodTsVideoTranscodeTarget] instead, where HEVC is not on the
/// encode menu. HEVC drops out when the device does not accept it, so a
/// channel broadcast in HEVC is then encoded to H.264.
String _plexHlsLiveVideoTranscodeTarget() =>
    'add-transcode-target(type=videoProfile&context=streaming'
    '&protocol=hls&container=mpegts'
    '&videoCodec=h264${VideoDecodeCapabilities.accepts(RankedVideoCodec.hevc) ? '%2Chevc' : ''}%2Cmpeg2video'
    '&audioCodec=aac%2Cac3%2Ceac3%2Cmp3)';

const _plexHlsSubtitleTranscodeTarget =
    'add-transcode-target(type=subtitleProfile&context=streaming'
    '&protocol=hls&container=webvtt&subtitleCodec=webvtt)';

/// Containers the VOD decision must echo back before a start path is handed
/// to the player (see `requiredContainer` on [_runTranscodeDecision]).
const _plexHlsVodContainer = 'mp4';
const _plexHlsVodTsContainer = 'mpegts';

String _buildPlexHlsClientProfileExtra({required String videoTranscodeTarget, int? maxVideoBitrateKbps}) {
  final clauses = <String>['add-settings(DirectPlayStreamSelection=true)'];
  if (maxVideoBitrateKbps != null) {
    clauses.add(
      'add-limitation(scope=videoCodec&scopeName=*&type=upperBound'
      '&name=video.bitrate&value=$maxVideoBitrateKbps&replace=true)',
    );
  }
  clauses
    ..add(videoTranscodeTarget)
    ..add(_plexHlsSubtitleTranscodeTarget);
  return clauses.join('+');
}

/// Result of a paginated library content fetch
class _LibraryContentResult {
  final List<PlexMetadataDto> items;
  final int totalSize;
  const _LibraryContentResult({required this.items, required this.totalSize});
}

/// Process hub response in an isolate.
/// Top-level function so it can be passed to [Isolate.run].
List<PlexHubDto> _processHubResponse(
  Map<String, dynamic> decoded,
  ServerId serverId,
  String? serverName, {
  int? librarySectionID,
  String? librarySectionTitle,
  bool Function(PlexMetadataDto)? filter,
}) {
  final container = decoded['MediaContainer'] as Map<String, dynamic>?;
  if (container == null || container['Hub'] == null) return [];

  final containerSectionID = _librarySectionIdFromJson(container) ?? librarySectionID;
  final containerSectionTitle = _librarySectionTitleFromJson(container) ?? librarySectionTitle;
  final itemFilter = filter ?? (PlexMetadataDto item) => ContentTypes.videoTypes.contains(item.type?.toLowerCase());
  final hubs = <PlexHubDto>[];
  for (final hubJson in container['Hub'] as List) {
    try {
      final hubMap = hubJson as Map<String, dynamic>;
      final hubSectionID = _librarySectionIdFromJson(hubMap) ?? containerSectionID;
      final hubSectionTitle = _librarySectionTitleFromJson(hubMap) ?? containerSectionTitle;
      final hub = _plexHubWithLibrarySection(
        PlexHubDto.fromJson(hubMap, serverId: ServerId(serverId), serverName: serverName),
        librarySectionID: hubSectionID,
        librarySectionTitle: hubSectionTitle,
      );
      if (hub.items.isEmpty) continue;

      final filteredItems = hub.items.where(itemFilter).toList();

      if (filteredItems.isNotEmpty) {
        hubs.add(
          PlexHubDto(
            hubKey: hub.hubKey,
            title: hub.title,
            type: hub.type,
            hubIdentifier: hub.hubIdentifier,
            size: hub.size,
            more: hub.more,
            items: filteredItems,
            serverId: serverId,
            serverName: serverName,
          ),
        );
      }
    } catch (_) {
      // Skip hubs that fail to parse
    }
  }
  return hubs;
}

/// Library-hub item filter. Music-section hubs carry artist/album/track items —
/// the default video-only filter would empty them out.
bool _videoOrMusicHubItem(PlexMetadataDto item) {
  final type = item.type?.toLowerCase();
  return ContentTypes.videoTypes.contains(type) || ContentTypes.musicTypes.contains(type);
}

/// Related-hub item filter: related rows include collection entries alongside
/// the usual video items.
bool _videoOrCollectionHubItem(PlexMetadataDto item) {
  final type = item.type?.toLowerCase();
  return ContentTypes.videoTypes.contains(type) || type == ContentTypes.collection;
}

int? _librarySectionIdFromJson(Map<String, dynamic>? json) => plexLibrarySectionIdFromJson(json);

int? _librarySectionIdFromString(String? sectionId) => plexLibrarySectionIdFromString(sectionId);

String? _librarySectionTitleFromJson(Map<String, dynamic>? json) => plexLibrarySectionTitleFromJson(json);

PlexMetadataDto _plexMetadataWithLibrarySection(
  PlexMetadataDto metadata, {
  int? librarySectionID,
  String? librarySectionTitle,
}) {
  final nextSectionID = metadata.librarySectionID ?? librarySectionID;
  final nextSectionTitle = metadata.librarySectionTitle ?? librarySectionTitle;
  if (nextSectionID == metadata.librarySectionID && nextSectionTitle == metadata.librarySectionTitle) {
    return metadata;
  }
  return metadata.copyWith(librarySectionID: nextSectionID, librarySectionTitle: nextSectionTitle);
}

PlexHubDto _plexHubWithLibrarySection(PlexHubDto hub, {int? librarySectionID, String? librarySectionTitle}) {
  if (librarySectionID == null && librarySectionTitle == null) return hub;
  return PlexHubDto(
    hubKey: hub.hubKey,
    title: hub.title,
    type: hub.type,
    hubIdentifier: hub.hubIdentifier,
    size: hub.size,
    more: hub.more,
    items: hub.items
        .map(
          (item) => _plexMetadataWithLibrarySection(
            item,
            librarySectionID: librarySectionID,
            librarySectionTitle: librarySectionTitle,
          ),
        )
        .toList(),
    serverId: hub.serverId,
    serverName: hub.serverName,
  );
}

// PlexStreamType moved to plex_constants.dart to break a would-be circular
// import once plex_mappers.dart started referencing the same names.

/// Result of testing a connection, including success status and latency
class ConnectionTestResult {
  final bool success;
  final int latencyMs;
  final String? error;

  /// `transcoderVideo` from the `/` MediaContainer, captured on successful
  /// probes so the connection race doubles as a capability probe. `null`
  /// when the probe didn't succeed or the field was absent.
  final bool? transcoderVideo;

  ConnectionTestResult({required this.success, required this.latencyMs, this.error, this.transcoderVideo});
}

bool? _parsePlexTranscoderVideoCapability(Object? value) {
  return switch (value) {
    final bool b => b,
    final int n when n == 1 => true,
    final int n when n == 0 => false,
    final String s when s.trim().toLowerCase() == 'true' || s.trim() == '1' => true,
    final String s when s.trim().toLowerCase() == 'false' || s.trim() == '0' => false,
    _ => null,
  };
}

bool _shouldFallbackPlexItemLookup(Object error) => error is MediaServerHttpException && error.isTransient;

/// One live-TV EPG provider advertised by `/media/providers`: the string
/// identifier (e.g. `tv.plex.providers.epg.cloud:2`), its grid endpoint, and
/// the numeric provider id that provider-scoped DVR routes (such as the
/// subscription mapping endpoint) are mounted under.
typedef PlexEpgProvider = ({String identifier, String gridEndpoint, String? id});

class _PlexMediaProviderState {
  const _PlexMediaProviderState({
    required this.libraries,
    required this.epg,
    this.homeHubKey,
    this.promotedHubKey,
    this.continueWatchingHubKey,
  });

  static const empty = _PlexMediaProviderState(libraries: [], epg: []);

  final List<PlexLibraryDto> libraries;
  final List<PlexEpgProvider> epg;
  final String? homeHubKey;
  final String? promotedHubKey;
  final String? continueWatchingHubKey;
}

/// Canonical declarations of the [PlexClient] internals that the `part`
/// mixins below call into.
///
/// Every part mixin is `on _PlexClientInternals`, so each shared member is
/// declared exactly once here instead of being re-declared (and drifting)
/// per file. Members used by a single part stay declared in that part.
mixin _PlexClientInternals on MediaServerCacheMixin {
  FailoverHttpClient get _http;

  Future<MediaServerResponse> _getWithFailover(
    String path, {
    Map<String, dynamic>? queryParameters,
    // ignore: unused_element_parameter
    Map<String, String>? headers,
    // ignore: unused_element_parameter
    Duration? timeout,
    AbortController? abort,
    bool allowEndpointFailover = true,
  });

  Future<MediaServerResponse> _postWithFailover(String path, {Map<String, dynamic>? queryParameters});

  Map<String, dynamic>? _getMediaContainer(MediaServerResponse response);

  Map<String, dynamic> _buildPaginationParams(int? start, int? size);

  PlexMetadataDto _createTaggedMetadataWithLibrary(
    Map<String, dynamic> json, {
    int? librarySectionID,
    String? librarySectionTitle,
  });

  Future<_LibraryContentResult> _fetchPaginatedList(
    String path, {
    int? start,
    int? size,
    AbortController? abort,
    int? librarySectionID,
    String? librarySectionTitle,
    Map<String, dynamic>? queryParameters,
  });

  Future<bool> _wrapBoolApiCall(Future<MediaServerResponse> Function() apiCall, String errorMessage);

  Future<List<T>> _wrapListApiCall<T>(
    Future<MediaServerResponse> Function() apiCall,
    List<T> Function(MediaServerResponse response) parseResponse,
    String errorMessage,
  );

  Future<String> buildMetadataUri(String ratingKey);

  // Shared by more than one part: declared here, implemented in [PlexClient] or one of its parts.
  List<PlaybackSubtitleSidecar> _buildExternalSubtitles(MediaSourceInfo? mediaInfo);
  ({ServerId cacheScope, Map<String, String> headers}) _captureCacheFirstRequestContext();
  List<T> _extractDirectoryList<T>(MediaServerResponse response, T Function(Map<String, dynamic>) fromJson);
  _LibraryContentResult _extractLibraryContentResult(
    MediaServerResponse response, {
    int? librarySectionID,
    // ignore: unused_element_parameter
    String? librarySectionTitle,
    int? start,
    int? requestedSize,
  });
  List<PlexLibraryDto> _extractLibraryList(MediaServerResponse response);
  List<PlexMetadataDto> _extractMetadataList(MediaServerResponse response);
  Future<List<PlexMetadataDto>> _fetchAllPages(
    Future<_LibraryContentResult> Function(int start, int size, AbortController? abort) fetchPage, {
    // ignore: unused_element_parameter
    AbortController? abort,
    int pageSize = _plexFetchAllPageSize,
  });
  Future<Map<String, dynamic>?> _fetchRawMetadataJsonCacheFirst(
    String ratingKey, [
    // ignore: unused_element_parameter
    ({ServerId cacheScope, Map<String, String> headers})? context,
  ]);
  Future<MediaServerResponse> _getAllPagesResponse(
    String path, {
    Map<String, dynamic>? queryParameters,
    // ignore: unused_element_parameter
    AbortController? abort,
  });
  Map<String, dynamic>? _getFirstMetadataJson(MediaServerResponse response);
  List<Map<String, dynamic>> _getMetadataJsonList(MediaServerResponse response);
  Future<({PlexMetadataDto? metadata, PlexMetadataDto? onDeckEpisode})> _getMetadataWithImages(
    String ratingKey, {
    // ignore: unused_element_parameter
    bool includeOnDeck = false,
    // ignore: unused_element_parameter
    bool Function(Object error)? shouldFallback,
  });
  List<PlexMetadataDto> _parseMetadataListFromCachedResponse(Map<String, dynamic> cached);
  MediaSubtitleTrack? _selectedInternalSubtitleForHls(MediaSubtitleTrack? track);
  PlexMetadataDto _tagMetadataWithLibrary(
    PlexMetadataDto metadata, {
    int? librarySectionID,
    String? librarySectionTitle,
  });
  String? buildExternalSubtitleUrl(MediaSubtitleTrack track);
  Future<({String? startPath, TranscodeDecisionOutcome outcome})> buildMusicTranscodeStartPath({
    required String ratingKey,
    required int mediaIndex,
    int partIndex = 0,
    required AudioQualityPreset preset,
    required String sessionIdentifier,
    required String transcodeSessionId,
  });
  Future<({String? startPath, TranscodeDecisionOutcome outcome})> buildTranscodeStartPath({
    required String ratingKey,
    required int mediaIndex,
    int partIndex = 0,
    required TranscodeQualityPreset preset,
    required String sessionIdentifier,
    required String transcodeSessionId,
    int? audioStreamId,
    MediaSubtitleTrack? selectedSubtitleTrack,
    int? partId,
    bool withholdDirectPlay = false,
  });
  Future<PlayQueueResponse> createPlayQueue({
    String? uri,
    int? playlistID,
    required String type,
    String? key,
    int shuffle = 0,
    int repeat = 0,
    int continuous = 0,
    String? librarySectionID,
    String? librarySectionTitle,
  });
  Future<PlexVideoPlaybackData> getVideoPlaybackData(
    String ratingKey, {
    int mediaIndex = 0,
    String? selectedMediaSourceId,
    String? preferredVersionSignature,
    Duration? position,
    bool forceRefresh = false,
  });
  Future<bool> selectStreams(int partId, {int? audioStreamID, int? subtitleStreamID});
  int get watchedThresholdPercent;
  PlexConfig get config;
  PlexProfileScopeId get profileScopeId;
  set _serverPrefs(Map<String, dynamic> value);
  bool? get _serverTranscoderCached;
  set _serverTranscoderCached(bool? value);
  Future<bool>? get _serverTranscoderPending;
  set _serverTranscoderPending(Future<bool>? value);
  List<PlexLibraryDto> get _providerLibraries;
  String? get _providerHomeHubKey;
  String? get _providerPromotedHubKey;
  String? get _providerContinueWatchingHubKey;
}

/// How many items a page asks for when every page is fetched ([PlexClient._fetchAllPages]).
const int _plexFetchAllPageSize = 200;

/// A Plex Media Server: the connection (failover between its endpoints), the
/// shared request and parsing helpers, and what it can do. Everything else is
/// in `plex_client/parts/`, one mixin per area:
///
/// - `browse.dart`: libraries, items, children, search, Continue Watching
/// - `hubs_filters.dart`: hubs, folders, filters and sorts
/// - `playback.dart`: playback data and initialization, streams, subtitles
/// - `transcode.dart`: the transcoder, its paths, parameters and decisions
/// - `watch_state.dart`: watched, progress, ratings, playback reports
/// - `music.dart`, `playlists.dart`, `collections.dart`, `play_queues.dart`
/// - `external_ids.dart`: IMDb/TMDB/TVDB ids, and finding items by them
/// - `metadata_edit.dart`, `server_admin.dart`, `images_downloads.dart`
/// - `live_tv.dart`: Live TV and DVR
///
/// A member one part calls but another implements is declared once in
/// [_PlexClientInternals].
class PlexClient
    with
        MediaServerCacheMixin,
        _PlexClientInternals,
        _PlexLiveTvClientMethods,
        _PlexPlaylistMethods,
        _PlexCollectionMethods,
        _PlexPlayQueueMethods,
        _PlexMetadataEditMethods,
        _PlexServerAdminMethods,
        _PlexBrowseMethods,
        _PlexHubFilterMethods,
        _PlexPlaybackMethods,
        _PlexTranscodeMethods,
        _PlexWatchStateMethods,
        _PlexMusicMethods,
        _PlexExternalIdMethods,
        _PlexImageDownloadMethods
    implements MediaServerClient, ScopedMediaServerClient, GracefullyCloseable {
  @override
  PlexConfig config;

  @override
  late final FailoverHttpClient _http;
  final Future<void> Function(String newBaseUrl)? _onEndpointChanged;
  final VoidCallback? _onAllEndpointsExhausted;

  /// Test seam for [_validateFailoverCandidate]'s ephemeral probe client,
  /// mirroring [JellyfinClient.forTesting]'s `endpointProbeHttpClientFactory`.
  /// Each validation constructs (and closes) its own client, so this is a
  /// factory rather than a shared instance.
  final http.Client Function()? _endpointProbeHttpClientFactory;

  /// Server identifier - all PlexMetadataDto items created by this client are tagged with this
  @override
  final ServerId serverId;
  @override
  PlexProfileScopeId profileScopeId;

  /// [PlexAccountConnection.id] of the plex.tv account this client is bound
  /// under, set by the owner (upstream's MultiServerManager). Scopes the account-level
  /// Live TV favorites store ([favoriteStoreKey]).
  @override
  String? plexAccountId;

  /// plex.tv token of the [plexAccountId] account, set alongside it.
  /// Plex's cloud Discover service ([fetchPersonDetails]) takes only plex.tv
  /// credentials: it rejects a Home or shared user's server [config] token.
  @override
  String? plexAccountToken;

  Object _authenticationSessionId = Object();

  @override
  Object get authenticationSessionId => _authenticationSessionId;

  @override
  String get scopedServerId => profileScopeId;

  /// Server name - all PlexMetadataDto items created by this client are tagged with this
  @override
  final String? serverName;

  /// API response cache for offline support
  @override
  final PlexApiCache _cache = PlexApiCache.instance;

  /// Expose the cache through the [MediaServerClient] interface so the shared
  /// `fetchWithCacheFallback` / `fetchWithCacheFirst` helpers route through
  /// the Plex-specific cache substrate.
  @override
  ApiCache get cache => _cache;

  /// Snapshot the profile identity used by a cache-first request before its
  /// cache lookup can yield. [PlexConfig] is immutable, and [headers] returns a
  /// fresh map, so both the token/client headers and cache namespace stay bound
  /// to the same profile even if [applyProfileUpdate] runs on a cache miss.
  @override
  ({ServerId cacheScope, Map<String, String> headers}) _captureCacheFirstRequestContext() {
    final requestConfig = config;
    return (cacheScope: profileScopeId.cacheServerId, headers: Map<String, String>.unmodifiable(requestConfig.headers));
  }

  /// Whether to operate in offline mode (use cache only)
  bool _offlineMode = false;

  /// Cached result of [serverSupportsVideoTranscoding]. `null` = not yet fetched.
  @override
  bool? _serverTranscoderCached;

  /// In-flight probe for [serverSupportsVideoTranscoding], used to dedupe
  /// concurrent callers (e.g. the post-connect warm-up racing the first
  /// playback).
  @override
  Future<bool>? _serverTranscoderPending;

  /// Libraries parsed from /media/providers (includes individually shared items)
  @override
  List<PlexLibraryDto> _providerLibraries = const [];

  /// Home hub endpoint advertised by /media/providers (usually /hubs).
  @override
  String? _providerHomeHubKey;

  /// Promoted home hub endpoint advertised by /media/providers (usually /hubs/promoted).
  @override
  String? _providerPromotedHubKey;

  /// Dedicated Continue Watching hub endpoint advertised by /media/providers.
  @override
  String? _providerContinueWatchingHubKey;

  /// EPG providers parsed from /media/providers
  @override
  List<PlexEpgProvider> _providerEpg = const [];
  int _profileUpdateGeneration = 0;

  /// Server-level preferences fetched from /:/prefs
  Map<String, dynamic> _serverPrefs = {};

  /// Get all fetched server preferences
  Map<String, dynamic> get serverPrefs => Map.unmodifiable(_serverPrefs);

  /// Get the server's watched threshold percentage (default 90)
  @override
  int get watchedThresholdPercent {
    final value = _serverPrefs['LibraryVideoPlayedThreshold'];
    if (value is int) return value;
    if (value is String) return int.tryParse(value) ?? 90;
    return 90;
  }

  /// Set offline mode - when true, only cached responses are returned
  @override
  void setOfflineMode(bool offline) {
    _offlineMode = offline;
  }

  /// Get current offline mode state
  @override
  bool get isOfflineMode => _offlineMode;

  /// Create a fully initialized PlexClient.
  /// Fetches /media/providers to discover libraries (including individually shared items) and EPG providers.
  static Future<PlexClient> create(
    PlexConfig config, {
    required ServerId serverId,
    required PlexProfileScopeId profileScopeId,
    String? serverName,
    List<String>? prioritizedEndpoints,
    Future<void> Function(String newBaseUrl)? onEndpointChanged,
    VoidCallback? onAllEndpointsExhausted,
    bool? seedTranscoderVideoSupport,
    http.Client? httpClient,
  }) async {
    final client = PlexClient._(
      config,
      serverId: ServerId(serverId),
      profileScopeId: profileScopeId,
      serverName: serverName,
      prioritizedEndpoints: prioritizedEndpoints,
      onEndpointChanged: onEndpointChanged,
      onAllEndpointsExhausted: onAllEndpointsExhausted,
      httpClient: httpClient,
    );
    if (seedTranscoderVideoSupport != null) {
      client._serverTranscoderCached = seedTranscoderVideoSupport;
    }
    await client._initMediaProviders();
    // If the connection race didn't seed the capability, warm the cache in
    // the background so the first playback doesn't pay the probe cost on its
    // hot path.
    if (seedTranscoderVideoSupport == null) {
      unawaited(client.serverSupportsVideoTranscoding());
    }
    return client;
  }

  PlexClient._(
    this.config, {
    required this.serverId,
    required this.profileScopeId,
    this.serverName,
    List<String>? prioritizedEndpoints,
    // VyseTV: named the long way (the webOS build's Dart has no private named parameters)
    Future<void> Function(String newBaseUrl)? onEndpointChanged,
    VoidCallback? onAllEndpointsExhausted,
    http.Client? httpClient,
    http.Client Function()? endpointProbeHttpClientFactory,
  }) : _onEndpointChanged = onEndpointChanged,
       _onAllEndpointsExhausted = onAllEndpointsExhausted,
       _endpointProbeHttpClientFactory = endpointProbeHttpClientFactory {
    LogRedactionManager.registerServer(config.baseUrl, config.token);

    _http = FailoverHttpClient(
      baseUrl: config.baseUrl,
      defaultHeaders: config.headers,
      connectTimeout: MediaServerTimeouts.connect,
      receiveTimeout: MediaServerTimeouts.receive,
      client: httpClient,
      logLabel: 'Plex',
      prioritizedEndpoints: prioritizedEndpoints ?? const [],
      onEndpointSwitch: (newBaseUrl, {required persist}) => _handleEndpointSwitch(newBaseUrl, persist: persist),
      onAllEndpointsExhausted: _onAllEndpointsExhausted,
      validateCandidate: _validateFailoverCandidate,
    );
  }

  /// Test-only factory that injects an [http.Client] so URL-builder tests can
  /// capture the request URI without spinning up a real Plex server. Mirrors
  /// [JellyfinClient.forTesting]. Skips the [_initMediaProviders] step from
  /// [create] — tests that need libraries should mock the `/media/providers`
  /// response themselves.
  @visibleForTesting
  static PlexClient forTesting({
    required PlexConfig config,
    required ServerId serverId,
    required PlexProfileScopeId profileScopeId,
    String? serverName,
    required http.Client httpClient,
    List<String>? prioritizedEndpoints,
    http.Client Function()? endpointProbeHttpClientFactory,
    VoidCallback? onAllEndpointsExhausted,
    List<PlexEpgProvider> epgProviders = const [],
    String? homeHubKey,
    String? promotedHubKey,
    String? continueWatchingHubKey,
  }) {
    final client = PlexClient._(
      config,
      serverId: ServerId(serverId),
      profileScopeId: profileScopeId,
      serverName: serverName,
      httpClient: httpClient,
      prioritizedEndpoints: prioritizedEndpoints,
      endpointProbeHttpClientFactory: endpointProbeHttpClientFactory,
      onAllEndpointsExhausted: onAllEndpointsExhausted,
    );
    client._providerLibraries = const [];
    client._providerEpg = epgProviders;
    client._providerHomeHubKey = homeHubKey;
    client._providerPromotedHubKey = promotedHubKey;
    client._providerContinueWatchingHubKey = continueWatchingHubKey;
    return client;
  }

  @override
  void close() {
    _http.close();
  }

  @override
  Future<void> closeGracefully({Duration drainTimeout = const Duration(seconds: 2)}) {
    return _http.closeGracefully(drainTimeout: drainTimeout);
  }

  /// Execute a GET request with endpoint failover (see [FailoverHttpClient]
  /// for the shared semantics) and Plex's status-code policy: non-2xx
  /// responses throw so callers don't blindly cast error bodies.
  /// Optional hub surfaces disable endpoint failover so a slow row does not
  /// move the whole client away from an otherwise working endpoint.
  @override
  Future<MediaServerResponse> _getWithFailover(
    String path, {
    Map<String, dynamic>? queryParameters,
    Map<String, String>? headers,
    Duration? timeout,
    AbortController? abort,
    bool allowEndpointFailover = true,
  }) async {
    final response = await _http.get(
      path,
      queryParameters: queryParameters,
      headers: headers,
      timeout: timeout,
      abort: abort,
      allowEndpointFailover: allowEndpointFailover,
    );
    throwIfHttpError(response);
    return response;
  }

  /// POST twin of [_getWithFailover] for the rare replay-safe mutation (see
  /// [FailoverHttpClient]'s class doc): the same endpoint failover and non-2xx
  /// throw policy, opted into per call site because replaying most POSTs
  /// risks double-application.
  @override
  Future<MediaServerResponse> _postWithFailover(String path, {Map<String, dynamic>? queryParameters}) async {
    final response = await _http.post(path, queryParameters: queryParameters, allowEndpointFailover: true);
    throwIfHttpError(response);
    return response;
  }

  /// Fetch /media/providers and parse libraries + EPG providers from the response.
  /// This discovers individually shared items that don't appear in /library/sections.
  Future<_PlexMediaProviderState> _fetchMediaProviders({Map<String, String>? headers}) async {
    final response = await _getWithFailover('/media/providers', headers: headers);
    final container = _getMediaContainer(response);
    if (container == null) return _PlexMediaProviderState.empty;

    final providers = container['MediaProvider'] as List?;
    if (providers == null) return _PlexMediaProviderState.empty;

    final libraries = <PlexLibraryDto>[];
    final epg = <PlexEpgProvider>[];
    String? homeHubKey;
    String? promotedHubKey;
    String? continueWatchingHubKey;

    for (final provider in providers) {
      if (provider is! Map) continue;
      final identifier = provider['identifier'] as String?;
      if (identifier == null) continue;

      final features = provider['Feature'] as List?;
      if (features == null) continue;

      // Library provider — extract directories as libraries
      if (identifier == 'com.plexapp.plugins.library') {
        for (final feature in features) {
          if (feature is! Map) continue;

          if (feature['type'] == 'promoted') {
            promotedHubKey ??= feature['key'] as String?;
          }

          if (feature['type'] == 'continuewatching') {
            continueWatchingHubKey ??= feature['key'] as String?;
          }

          if (feature['type'] != 'content') continue;

          final directories = feature['Directory'] as List?;
          if (directories == null) continue;

          for (final dir in directories) {
            try {
              if (dir is! Map<String, dynamic>) continue;

              // Skip entries without id (Home hub) and playlists
              final id = dir['id']?.toString();
              if (id == null) {
                homeHubKey ??= dir['hubKey'] as String?;
                continue;
              }
              if (dir['type'] == 'playlist') continue;

              final isNumericId = int.tryParse(id) != null;
              final isSharedLibrary = !isNumericId && dir['key']?.toString().startsWith('/library/shared') == true;

              // Skip non-numeric IDs unless it's a shared library
              if (!isNumericId && !isSharedLibrary) continue;

              // Set key = id so downstream code gets a plain section ID (e.g. "1" or "shared")
              final json = Map<String, dynamic>.from(dir);
              json['key'] = id;

              libraries.add(
                PlexLibraryDto.fromJson(
                  json,
                ).copyWith(serverId: serverId, serverName: serverName, isShared: isSharedLibrary),
              );
            } catch (e) {
              appLogger.w('Failed to parse media provider directory entry', error: e);
            }
          }
        }
      }

      // EPG provider — extract grid endpoints
      final protocols = provider['protocols'] as String?;
      if (protocols != null && protocols.contains('livetv')) {
        for (final feature in features) {
          if (feature is! Map) continue;
          if (feature['type'] == 'grid') {
            final gridEndpoint = feature['key'] as String?;
            if (gridEndpoint != null) {
              final providerId = provider['id']?.toString();
              epg.add((identifier: identifier, gridEndpoint: gridEndpoint, id: providerId));
              appLogger.d('Discovered EPG provider: $identifier (id: $providerId, grid: $gridEndpoint)');
            }
          }
        }
      }
    }

    return _PlexMediaProviderState(
      libraries: libraries,
      epg: epg,
      homeHubKey: homeHubKey,
      promotedHubKey: promotedHubKey,
      continueWatchingHubKey: continueWatchingHubKey,
    );
  }

  void _commitMediaProviders(_PlexMediaProviderState providers) {
    _providerLibraries = providers.libraries;
    _providerEpg = providers.epg;
    _providerHomeHubKey = providers.homeHubKey;
    _providerPromotedHubKey = providers.promotedHubKey;
    _providerContinueWatchingHubKey = providers.continueWatchingHubKey;
    appLogger.d('Media providers: ${providers.libraries.length} libraries, ${providers.epg.length} EPG provider(s)');
  }

  Future<void> _initMediaProviders() async {
    try {
      _commitMediaProviders(await _fetchMediaProviders());
    } catch (e) {
      appLogger.w('Failed to fetch /media/providers, will fall back to /library/sections', error: e);
      _commitMediaProviders(_PlexMediaProviderState.empty);
    }
  }

  /// Update endpoint priority list and optionally hop to the new best endpoint.
  Future<void> updateEndpointPreferences(List<String> prioritizedEndpoints, {bool switchToFirst = false}) async {
    if (_http.endpoints.isEmpty || prioritizedEndpoints.isEmpty) {
      return;
    }

    final targetBaseUrl = switchToFirst ? prioritizedEndpoints.first : config.baseUrl;
    _http.resetEndpoints(prioritizedEndpoints, currentBaseUrl: targetBaseUrl);

    if (switchToFirst && targetBaseUrl != config.baseUrl) {
      await _handleEndpointSwitch(targetBaseUrl);
    }
  }

  /// Test connection to a specific URL with token and measure latency
  static Future<ConnectionTestResult> testConnectionWithLatency(
    String baseUrl,
    String token, {
    Duration timeout = const Duration(seconds: 5),
    String? clientIdentifier,
  }) async {
    // Memoized after the first call — resolve outside the latency window.
    final identity = await DeviceIdentityService.resolve();
    final stopwatch = Stopwatch()..start();
    MediaServerHttpClient? client;

    try {
      client = MediaServerHttpClient(baseUrl: baseUrl, connectTimeout: timeout);

      final headers = <String, String>{'X-Plex-Token': token};
      if (clientIdentifier != null) {
        headers['X-Plex-Client-Identifier'] = clientIdentifier;
        headers['X-Plex-Product'] = 'VyseTV';
        headers['X-Plex-Device-Name'] = sanitizeHeaderValue(identity.deviceName) ?? 'VyseTV';
      }

      final response = await client.get('/', headers: headers, timeout: timeout);

      stopwatch.stop();
      final success = response.statusCode == 200;

      bool? transcoderVideo;
      if (success && response.data is Map && response.data['MediaContainer'] is Map) {
        transcoderVideo = _parsePlexTranscoderVideoCapability(
          (response.data['MediaContainer'] as Map)['transcoderVideo'],
        );
      }

      return ConnectionTestResult(
        success: success,
        latencyMs: stopwatch.elapsedMilliseconds,
        error: success ? null : 'HTTP ${response.statusCode}',
        transcoderVideo: transcoderVideo,
      );
    } on MediaServerHttpException catch (e) {
      stopwatch.stop();
      final label = switch (e.type) {
        MediaServerHttpErrorType.connectionTimeout => 'Connection timeout',
        MediaServerHttpErrorType.receiveTimeout => 'Receive timeout',
        MediaServerHttpErrorType.connectionError => 'Connection error',
        _ => e.type.name,
      };
      final message = e.message.trim();
      var error = message.isEmpty ? label : '$label: $message';
      if (e.statusCode != null) {
        error += ' (HTTP ${e.statusCode})';
      }
      return ConnectionTestResult(success: false, latencyMs: stopwatch.elapsedMilliseconds, error: error);
    } catch (e) {
      stopwatch.stop();
      return ConnectionTestResult(success: false, latencyMs: stopwatch.elapsedMilliseconds, error: e.toString());
    } finally {
      client?.close();
    }
  }

  /// Test connection multiple times and return average latency
  static Future<ConnectionTestResult> testConnectionWithAverageLatency(
    String baseUrl,
    String token, {
    int attempts = 3,
    Duration timeout = const Duration(seconds: 5),
    String? clientIdentifier,
  }) async {
    final results = <ConnectionTestResult>[];

    for (int i = 0; i < attempts; i++) {
      final result = await testConnectionWithLatency(
        baseUrl,
        token,
        timeout: timeout,
        clientIdentifier: clientIdentifier,
      );

      // If any attempt fails, return failed result immediately
      if (!result.success) {
        return ConnectionTestResult(success: false, latencyMs: result.latencyMs);
      }

      results.add(result);
    }

    // Calculate average latency from successful attempts
    final avgLatency = results.fold<int>(0, (sum, result) => sum + result.latencyMs) ~/ results.length;

    return ConnectionTestResult(success: true, latencyMs: avgLatency);
  }

  @override
  Map<String, dynamic>? _getMediaContainer(MediaServerResponse response) {
    if (response.data is Map && response.data.containsKey('MediaContainer')) {
      return response.data['MediaContainer'];
    }
    return null;
  }

  PlexMetadataDto _tagMetadata(PlexMetadataDto metadata) =>
      metadata.copyWith(serverId: serverId, serverName: serverName);

  @override
  PlexMetadataDto _tagMetadataWithLibrary(
    PlexMetadataDto metadata, {
    int? librarySectionID,
    String? librarySectionTitle,
  }) {
    return _plexMetadataWithLibrarySection(
      _tagMetadata(metadata),
      librarySectionID: librarySectionID,
      librarySectionTitle: librarySectionTitle,
    );
  }

  @override
  PlexMetadataDto _createTaggedMetadata(Map<String, dynamic> json) => _tagMetadata(PlexMetadataDto.fromJson(json));

  @override
  PlexMetadataDto _createTaggedMetadataWithLibrary(
    Map<String, dynamic> json, {
    int? librarySectionID,
    String? librarySectionTitle,
  }) {
    return _tagMetadataWithLibrary(
      PlexMetadataDto.fromJson(json),
      librarySectionID: _librarySectionIdFromJson(json) ?? librarySectionID,
      librarySectionTitle: _librarySectionTitleFromJson(json) ?? librarySectionTitle,
    );
  }

  @override
  List<PlexMetadataDto> _extractMetadataList(MediaServerResponse response) => _extractMetadataListWithLibrary(response);

  List<PlexMetadataDto> _extractMetadataListWithLibrary(
    MediaServerResponse response, {
    int? librarySectionID,
    String? librarySectionTitle,
  }) {
    final container = _getMediaContainer(response);
    if (container != null && container['Metadata'] != null) {
      final containerSectionID = _librarySectionIdFromJson(container) ?? librarySectionID;
      final containerSectionTitle = _librarySectionTitleFromJson(container) ?? librarySectionTitle;
      return (container['Metadata'] as List)
          .map(
            (json) => _createTaggedMetadataWithLibrary(
              json as Map<String, dynamic>,
              librarySectionID: containerSectionID,
              librarySectionTitle: containerSectionTitle,
            ),
          )
          .toList();
    }
    return [];
  }

  @override
  Map<String, dynamic>? _getFirstMetadataJson(MediaServerResponse response) {
    final container = _getMediaContainer(response);
    if (container != null && container['Metadata'] != null && (container['Metadata'] as List).isNotEmpty) {
      return container['Metadata'][0] as Map<String, dynamic>;
    }
    return null;
  }

  /// Every raw `Metadata` entry of a container, for callers that must inspect
  /// each sibling rather than assume the first is the only one (the
  /// external-id reverse lookup: `/library/all` is server-wide, so one movie
  /// held by two libraries answers with two entries).
  @override
  List<Map<String, dynamic>> _getMetadataJsonList(MediaServerResponse response) {
    final metadata = _getMediaContainer(response)?['Metadata'];
    if (metadata is! List) return const [];
    return metadata.whereType<Map<String, dynamic>>().toList();
  }

  @override
  List<T> _extractDirectoryList<T>(MediaServerResponse response, T Function(Map<String, dynamic>) fromJson) {
    final container = _getMediaContainer(response);
    if (container != null && container['Directory'] != null) {
      return (container['Directory'] as List).map((json) => fromJson(json as Map<String, dynamic>)).toList();
    }
    return [];
  }

  @override
  List<PlexLibraryDto> _extractLibraryList(MediaServerResponse response) {
    final container = _getMediaContainer(response);
    if (container != null && container['Directory'] != null) {
      return (container['Directory'] as List)
          .map(
            (json) => PlexLibraryDto.fromJson(
              json as Map<String, dynamic>,
            ).copyWith(serverId: serverId, serverName: serverName),
          )
          .toList();
    }
    return [];
  }

  List<PlexPlaylistDto> _extractPlaylistList(MediaServerResponse response) {
    final container = _getMediaContainer(response);
    if (container != null && container['Metadata'] != null) {
      return (container['Metadata'] as List)
          .map(
            (json) => PlexPlaylistDto.fromJson(
              json as Map<String, dynamic>,
            ).copyWith(serverId: serverId, serverName: serverName),
          )
          .toList();
    }
    return [];
  }

  int? _responseHeaderInt(MediaServerResponse response, String name) {
    final lowerName = name.toLowerCase();
    for (final entry in response.headers.entries) {
      if (entry.key.toLowerCase() == lowerName) return flexibleInt(entry.value);
    }
    return null;
  }

  int _responseTotalSize(MediaServerResponse response, {required int itemCount, int? start, int? requestedSize}) {
    final headerTotal = _responseHeaderInt(response, 'X-Plex-Container-Total-Size');
    if (headerTotal != null) return headerTotal;

    final container = _getMediaContainer(response);
    final bodyTotal = flexibleInt(container?['totalSize']);
    if (bodyTotal != null) return bodyTotal;

    final offset = start ?? flexibleInt(container?['offset']) ?? 0;
    if (start == null && requestedSize == null) {
      return flexibleInt(container?['size']) ?? itemCount;
    }

    return fallbackPageTotal(offset: offset, itemCount: itemCount, requestedSize: requestedSize);
  }

  @override
  ({List<PlexPlaylistDto> items, int totalSize}) _extractPlaylistListResult(
    MediaServerResponse response, {
    int? start,
    int? size,
  }) {
    final items = _extractPlaylistList(response);
    return (
      items: items,
      totalSize: _responseTotalSize(response, itemCount: items.length, start: start, requestedSize: size),
    );
  }

  @visibleForTesting
  Future<Map<String, dynamic>> getServerIdentity() async {
    final response = await _getWithFailover('/identity');
    return response.data;
  }

  /// Check if the server connection is healthy (reachable AND authenticated).
  ///
  /// Hits the root `/` MediaContainer (auth-required) rather than `/identity`
  /// (an unauthenticated discovery endpoint). With `/identity`, a server with
  /// a revoked or expired token would still report healthy, only to 401 on
  /// the very next real call. Mirrors Jellyfin's `/Users/Me` choice.
  ///
  /// Distinguishes 401 (token revoked / wrong user) as [HealthStatus.authError]
  /// and 403 (the server refuses this account) as [HealthStatus.accessDenied]
  /// from generic transport failures, so the manager can route them to their
  /// own banners instead of generic "server offline" UI.
  @override
  Future<HealthStatus> checkHealth() async {
    try {
      // A dead pooled socket after an Apple TV sleep times out silently; the
      // in-place retry keeps that from flipping a reachable server offline.
      final response = await _http.get('/', timeout: MediaServerTimeouts.plexProbe, retryTimeoutInPlace: true);
      throwIfHttpError(response);
      return response.statusCode == 200 ? HealthStatus.online : HealthStatus.offline;
    } on MediaServerHttpException catch (e) {
      return switch (e.statusCode) {
        401 => HealthStatus.authError,
        403 => HealthStatus.accessDenied,
        _ => HealthStatus.offline,
      };
    } catch (_) {
      return HealthStatus.offline;
    }
  }

  @override
  Map<String, dynamic> _buildPaginationParams(int? start, int? size) {
    final params = <String, dynamic>{};
    if (start != null) params['X-Plex-Container-Start'] = start;
    if (size != null) params['X-Plex-Container-Size'] = size;
    return params;
  }

  @override
  _LibraryContentResult _extractLibraryContentResult(
    MediaServerResponse response, {
    int? librarySectionID,
    String? librarySectionTitle,
    int? start,
    int? requestedSize,
  }) {
    final items = _extractMetadataListWithLibrary(
      response,
      librarySectionID: librarySectionID,
      librarySectionTitle: librarySectionTitle,
    );
    final totalSize = _responseTotalSize(response, itemCount: items.length, start: start, requestedSize: requestedSize);
    return _LibraryContentResult(items: items, totalSize: totalSize);
  }

  @override
  Future<_LibraryContentResult> _fetchPaginatedList(
    String path, {
    int? start,
    int? size,
    AbortController? abort,
    int? librarySectionID,
    String? librarySectionTitle,
    Map<String, dynamic>? queryParameters,
  }) async {
    final response = await _getWithFailover(
      path,
      queryParameters: {...?queryParameters, ..._buildPaginationParams(start, size)},
      abort: abort,
    );
    return _extractLibraryContentResult(
      response,
      librarySectionID: librarySectionID,
      librarySectionTitle: librarySectionTitle,
      start: start,
      requestedSize: size,
    );
  }

  @override
  List<PlexMetadataDto> _parseMetadataListFromCachedResponse(Map<String, dynamic> cached) {
    final container = cached['MediaContainer'] is Map<String, dynamic>
        ? cached['MediaContainer'] as Map<String, dynamic>
        : null;
    final containerSectionID = _librarySectionIdFromJson(container);
    final containerSectionTitle = _librarySectionTitleFromJson(container);
    final metadataList = PlexCacheParser.extractMetadataList(cached);
    if (metadataList != null) {
      return metadataList
          .map(
            (json) => _createTaggedMetadataWithLibrary(
              json as Map<String, dynamic>,
              librarySectionID: containerSectionID,
              librarySectionTitle: containerSectionTitle,
            ),
          )
          .toList();
    }
    return [];
  }

  /// Get the server's machine identifier
  @override
  Future<String?> getMachineIdentifier() async {
    try {
      final response = await _getWithFailover('/');
      final container = _getMediaContainer(response);
      if (container == null) return null;
      return container['machineIdentifier'] as String?;
    } catch (e) {
      appLogger.e('Failed to get machine identifier', error: e);
      return null;
    }
  }

  /// Build a proper metadata URI for adding to playlists
  /// Returns URI in format: server://{machineId}/com.plexapp.plugins.library/library/metadata/{ratingKey}
  @override
  Future<String> buildMetadataUri(String ratingKey) async {
    final machineId = config.machineIdentifier ?? await getMachineIdentifier();
    if (machineId == null) {
      throw Exception('Could not get server machine identifier');
    }
    return 'server://$machineId/com.plexapp.plugins.library/library/metadata/$ratingKey';
  }

  /// Build a play-queue server URI from a library path: a folder key like
  /// `/library/sections/1/folder?parent=123`, or a whole section's
  /// `/library/sections/1/all`.
  Future<String> buildFolderUri(String folderKey) async {
    final machineId = config.machineIdentifier ?? await getMachineIdentifier();
    if (machineId == null) {
      throw Exception('Could not get server machine identifier');
    }
    return 'server://$machineId/com.plexapp.plugins.library$folderKey';
  }

  /// Wraps an API call that returns a boolean success status.
  ///
  /// Contract (matches the rest of the [MediaServerClient] surface):
  ///   - HTTP 2xx → returns `true`.
  ///   - HTTP 4xx/5xx → throws [MediaServerHttpException] (via
  ///     [throwIfHttpError]) so callers can show a real error rather than a
  ///     silent "success: false".
  ///   - Network/IO failure → exception bubbles unchanged.
  ///   - Non-2xx success that the server reports without an error code is
  ///     vanishingly rare for these endpoints; we still return `false` so
  ///     callers don't celebrate a non-200 silently.
  @override
  Future<bool> _wrapBoolApiCall(Future<MediaServerResponse> Function() apiCall, String errorMessage) async {
    try {
      final response = await apiCall();
      throwIfHttpError(response);
      return response.statusCode == 200;
    } catch (e, st) {
      appLogger.e(errorMessage, error: e, stackTrace: st);
      rethrow;
    }
  }

  /// Wraps an API call that returns a list.
  ///
  /// Contract (matches [_wrapBoolApiCall]):
  ///   - HTTP 2xx → returns the parsed list.
  ///   - HTTP 4xx/5xx → throws [MediaServerHttpException] (via
  ///     [throwIfHttpError]) so callers can show a real error rather than a
  ///     silent empty list.
  ///   - Network/IO/parse failure → exception bubbles unchanged.
  @override
  Future<List<T>> _wrapListApiCall<T>(
    Future<MediaServerResponse> Function() apiCall,
    List<T> Function(MediaServerResponse response) parseResponse,
    String errorMessage,
  ) async {
    try {
      final response = await apiCall();
      throwIfHttpError(response);
      return parseResponse(response);
    } catch (e, st) {
      appLogger.e(errorMessage, error: e, stackTrace: st);
      rethrow;
    }
  }

  /// Page size used when walking all pages of a paginated endpoint.

  /// Iterate every page of a paginated endpoint and concatenate the results.
  /// Adapts Plex's [_LibraryContentResult] onto the shared [drainPages] drain,
  /// so it stops as soon as [_LibraryContentResult.totalSize] is reached or a
  /// page returns no items. Errors propagate.
  @override
  Future<List<PlexMetadataDto>> _fetchAllPages(
    Future<_LibraryContentResult> Function(int start, int size, AbortController? abort) fetchPage, {
    // ignore: unused_element_parameter
    AbortController? abort,
    int pageSize = _plexFetchAllPageSize,
  }) {
    return drainPages<PlexMetadataDto>((start, size) async {
      final page = await fetchPage(start, size, abort);
      return LibraryPage(items: page.items, totalCount: page.totalSize, offset: start);
    }, pageSize: pageSize);
  }

  /// Walk every page of [path] and return a single synthesized response whose
  /// `MediaContainer.Metadata` concatenates all pages. Lets a caller (and its
  /// cache layer) treat a large, server-paginated collection as one complete
  /// response while each network request stays small. Raw-response analog of
  /// [_fetchAllPages]; errors propagate.
  @override
  Future<MediaServerResponse> _getAllPagesResponse(
    String path, {
    Map<String, dynamic>? queryParameters,
    AbortController? abort,
  }) async {
    MediaServerResponse? firstResponse;
    Map<String, dynamic>? firstContainer;
    final allMetadata = <dynamic>[];
    var start = 0;
    while (true) {
      final response = await _getWithFailover(
        path,
        queryParameters: {...?queryParameters, ..._buildPaginationParams(start, _plexFetchAllPageSize)},
        abort: abort,
      );
      final container = _getMediaContainer(response);
      final metadata = container?['Metadata'];
      final pageItems = metadata is List ? metadata : const [];
      firstResponse ??= response;
      firstContainer ??= container;
      allMetadata.addAll(pageItems);
      final total = _responseTotalSize(
        response,
        itemCount: pageItems.length,
        start: start,
        requestedSize: _plexFetchAllPageSize,
      );
      start += pageItems.length;
      if (pageItems.isEmpty || start >= total) break;
    }
    return MediaServerResponse(
      statusCode: firstResponse.statusCode,
      data: {
        'MediaContainer': {
          ...?firstContainer,
          'Metadata': allMetadata,
          'size': allMetadata.length,
          'totalSize': allMetadata.length,
        },
      },
      headers: firstResponse.headers,
      requestUri: firstResponse.requestUri,
    );
  }

  /// Generate 24-char random alphanumeric string. Backend-neutral helper —
  /// prefer importing `utils/session_identifier.dart` directly. This thin
  /// forwarder stays for callers that already had a `PlexClient.` reference;
  /// remove it once they migrate.
  static String generateSessionIdentifier() => session_id.generateSessionIdentifier();

  /// Coerce String values to num for fields that json_serializable expects as num.
  /// Plex tune responses use XML-to-JSON conversion where all values are strings.
  static void _coerceNumericFields(Map<String, dynamic> json) {
    const numericKeys = [
      'duration',
      'year',
      'addedAt',
      'updatedAt',
      'lastViewedAt',
      'parentIndex',
      'index',
      'viewOffset',
      'viewCount',
      'leafCount',
      'viewedLeafCount',
      'childCount',
      'rating',
      'audienceRating',
      'userRating',
      'ratingCount',
      'skipCount',
      'lastRatedAt',
    ];
    for (final key in numericKeys) {
      final val = json[key];
      if (val is String) {
        json[key] = num.tryParse(val);
      }
    }
  }

  /// The persist branch is deliberately outside the changed-guard: the
  /// failover client's two-phase protocol applies the switch with
  /// `persist: false` first, then re-calls with `persist: true` after the
  /// retry succeeds — by which point the URL is already current.
  Future<void> _handleEndpointSwitch(String newBaseUrl, {bool persist = true}) async {
    LogRedactionManager.registerServerUrl(newBaseUrl);
    if (config.baseUrl != newBaseUrl) {
      appLogger.i('Applying Plex endpoint switch');
      _http.baseUrl = newBaseUrl;
      config = config.copyWith(baseUrl: newBaseUrl);
    }

    if (persist && _onEndpointChanged != null) {
      await _onEndpointChanged(newBaseUrl);
    }
  }

  /// Trust gate for endpoint failover: before the cascade may switch to a
  /// fallback candidate, it must answer the unauthenticated `/identity` probe
  /// quickly *and* identify as this client's server.
  ///
  /// plex.tv advertises every interface of the server host as a connection
  /// candidate, including addresses only that host can reach (e.g. its Docker
  /// bridge gateway) — whether such an address works is a property of the
  /// session, not the address, so it can only be probed, not filtered. Without
  /// this gate one transient error on a healthy endpoint parked the live base
  /// URL on a dead candidate for a full connect timeout (log bbr90).
  ///
  /// The probe is deliberately unauthenticated — the token must not be sent to
  /// an endpoint whose identity is unconfirmed — and uses the discovery race's
  /// budget: every viable candidate already answered within it at discovery
  /// time. Cancellations propagate to abort the cascade; other probe failures
  /// propagate and reject the candidate ([FailoverHttpClient] semantics).
  Future<bool> _validateFailoverCandidate(String candidateBaseUrl, AbortController? abort) async {
    LogRedactionManager.registerServerUrl(candidateBaseUrl);
    final probe = MediaServerHttpClient(
      client: _endpointProbeHttpClientFactory?.call(),
      baseUrl: candidateBaseUrl,
      defaultHeaders: const {'Accept': 'application/json'},
      connectTimeout: MediaServerTimeouts.connectionRace,
    );
    try {
      final response = await probe.get('/identity', timeout: MediaServerTimeouts.connectionRace, abort: abort);
      if (response.statusCode != 200) return false;
      return _getMediaContainer(response)?['machineIdentifier']?.toString() == serverId;
    } finally {
      probe.close();
    }
  }

  /// Validate and apply a Plex Home identity in place. The candidate token is
  /// first checked against the authenticated root endpoint, whose
  /// `machineIdentifier` must still identify this client’s server. Provider
  /// discovery is optional: a failed discovery commits empty provider state so
  /// data scoped to the previous profile cannot leak into the new one. Token
  /// headers, cache scope, and provider state are committed together, and a
  /// newer overlapping update invalidates an older completion.
  Future<bool> applyProfileUpdate({required String newToken, required PlexProfileScopeId newProfileScopeId}) async {
    final generation = ++_profileUpdateGeneration;
    final candidateHeaders = Map<String, String>.unmodifiable(config.copyWith(token: newToken).headers);
    try {
      final identityResponse = await _getWithFailover(
        '/',
        headers: candidateHeaders,
        timeout: MediaServerTimeouts.plexProbe,
      );
      final machineIdentifier = _getMediaContainer(identityResponse)?['machineIdentifier']?.toString();
      if (machineIdentifier != serverId) {
        throw MediaServerUrlException(
          'Plex profile token resolved to an unexpected server identity',
          display: t.profiles.tokenIdentityMismatch,
        );
      }
      if (generation != _profileUpdateGeneration) return false;

      var providers = _PlexMediaProviderState.empty;
      try {
        providers = await _fetchMediaProviders(headers: candidateHeaders);
      } catch (e) {
        appLogger.w('Profile provider discovery failed; clearing profile-scoped provider state', error: e);
      }
      if (generation != _profileUpdateGeneration) return false;

      final authenticationChanged = config.token != newToken || profileScopeId != newProfileScopeId;
      config = config.copyWith(token: newToken);
      profileScopeId = newProfileScopeId;
      _http.defaultHeaders = Map.of(config.headers);
      LogRedactionManager.registerToken(newToken);
      _commitMediaProviders(providers);
      if (authenticationChanged) _authenticationSessionId = Object();
      return true;
    } catch (_) {
      if (generation != _profileUpdateGeneration) return false;
      rethrow;
    }
  }

  /// Apply the app locale to future Plex API requests. PMS localizes standard
  /// server-provided labels (hubs, generic seasons, etc.) from these headers.
  void applyLanguageUpdate(String languageCode) {
    if (config.languageCode == languageCode) return;
    config = config.copyWith(languageCode: languageCode);
    _http.defaultHeaders = Map.of(config.headers);
  }

  // ── What this server is and can do (MediaServerClient) ──
  // The backend-neutral fetches (fetchItem, fetchLibraries, …) wrap the
  // Plex-typed methods and live in the parts with them.

  @override
  MediaBackend get backend => MediaBackend.plex;

  @override
  ServerCapabilities get capabilities => ServerCapabilities.plex.copyWith(
    // Per-server probe: not every Plex install ships with a working
    // transcoder (depends on Plex Pass + sufficient hardware). The
    // cached value defaults to `true` until [serverSupportsVideoTranscoding]
    // resolves — kicked off as a background probe at the end of
    // [PlexClient.create] so the first quality-picker tap reflects
    // reality on warm clients.
    videoTranscoding: serverSupportsVideoTranscodingCached,
  );

  /// Realtime library-change push (`/:/websockets/notifications`). Reads the
  /// base URL and token live so endpoint failover lands on the channel's next
  /// reconnect. [LibraryEventService] owns the returned channel's lifecycle.
  @override
  LibraryEventChannel? createLibraryEventChannel() {
    return PlexLibraryEventSocket(serverId: serverId, baseUrl: () => _http.baseUrl, token: () => config.token);
  }

  @override
  double get watchedThreshold => watchedThresholdPercent / 100.0;

  /// A single `/:/timeline?state=stopped` does not mark watched: PMS only acts
  /// on a threshold crossing it observes inside one session — a report below
  /// `LibraryVideoPlayedThreshold` followed by one at or above it. Verified
  /// against PMS 1.43: consecutive above-threshold reports mark nothing (it
  /// won't even store an above-threshold `viewOffset`), and a resume point left
  /// by an earlier session does not arm a new one.
  ///
  /// So paths with no observable crossing — queued offline replay, external
  /// players, same-file siblings — still need the explicit `markWatched`
  /// (`/:/scrobble`). In-player sessions that did produce a crossing must not
  /// send it: PMS has already recorded the watch, and the extra call inflates
  /// `viewCount` and (before PMS 1.40) adds a second Play History row (#1740).
  @override
  bool get marksWatchedOnPlaybackStopped => false;

  @override
  Map<String, String> get streamHeaders => Map.unmodifiable(config.headers);

}
