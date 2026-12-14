part of '../../jellyfin_client.dart';

String _segment(String value) => Uri.encodeComponent(value);

/// Transport policy for a hub surface: one whole-request deadline, retries
/// only on immediate connection errors, no endpoint failover. See
/// `_getItemsResponse` and [retryTransientMediaServerCall].
typedef _HubRetryPolicy = ({String operation, Duration deadline});

List<Map<String, dynamic>> _itemsArray(Object? data) {
  if (data is Map<String, dynamic>) {
    final items = data['Items'];
    if (items is List) return items.whereType<Map<String, dynamic>>().toList();
  }
  if (data is List) return data.whereType<Map<String, dynamic>>().toList();
  return const [];
}

/// Builds a [LibraryPage] from an `/Items`-shaped response: the `Items` array
/// run through [map], plus the server's `TotalRecordCount` when it reports one.
/// Responses that omit it (or return a non-int) fall back to
/// [fallbackPageTotal], whose full-page sentinel keeps pagination enabled;
/// [singlePage] endpoints return everything at once, so a full page there means
/// the end of the list, not "there may be more".
LibraryPage<T> _pagedItems<T>(
  Object? data, {
  required int offset,
  required List<T> Function(List<Map<String, dynamic>>) map,
  int? requestedSize,
  bool singlePage = false,
}) {
  final rawItems = _itemsArray(data);
  final rawTotal = data is Map<String, dynamic> ? data['TotalRecordCount'] : null;
  final fallbackTotal = singlePage
      ? offset + rawItems.length
      : fallbackPageTotal(offset: offset, itemCount: rawItems.length, requestedSize: requestedSize);
  return LibraryPage<T>(items: map(rawItems), totalCount: rawTotal is int ? rawTotal : fallbackTotal, offset: offset);
}

/// Slim field set for grid/list browsing — what the card UI actually
/// renders (title, year, watched badge, episode count for series).
///
/// The real Jellyfin web client + Findroid skip explicit `Fields` for
/// list calls; we ask for the minimum extras needed to drive the
/// MediaItem mapper:
///  - `RecursiveItemCount`/`ChildCount` for series leaf count
///  - `OriginalTitle`/`SortName` for sort + alphabetised display
///  - `Overview` so list rows can show their description
///  - `DateCreated` so `addedAt` is populated — unlike year/rating, Jellyfin
///    gates it behind `ItemFields`, and recency ordering ("Date Added" sorts,
///    [MediaItem.recencySortKey]) degrades to `addedAt` for never-played rows
///
/// Heavier fields (`MediaSources`, `People`, `Genres`, `Tags`, `Studios`,
/// `Taglines`, `ProviderIds`, `Chapters`) stay in [_detailFields] — together
/// they added seconds to large-library pages on small home servers.
///
/// `UserData` and `PremiereDate` are deliberately absent: neither is a member
/// of Jellyfin's `ItemFields` enum, so the server's
/// `CommaDelimitedCollectionModelBinder` drops them element-by-element and
/// they never did anything. `UserData` is governed by `EnableUserData`
/// (default true) and `dto.PremiereDate` is set unconditionally.
const _baseBrowseFields = 'RecursiveItemCount,ChildCount,OriginalTitle,SortName,Overview,DateCreated';

/// Field set for the home / per-library hub rows (Recently Added, Continue
/// Watching, Next Up). Poster cards render artwork, title, year and the
/// watch badge; `Overview` feeds the mobile hero (`discover_screen`) and the
/// TV spotlight blurb, and `DateCreated` backs the `addedAt` recency keys
/// (hub see-all "Date Added" sorting, [MediaItem.recencySortKey]) — Jellyfin
/// withholds it unless named in `Fields`.
///
/// Crucially this drops `RecursiveItemCount`/`ChildCount`. `/Items/Latest`
/// groups a TV library by series, so those rows are Series FOLDER dtos and
/// each count field costs a per-row DB query server-side
/// (`Folder.GetRecursiveChildCount` / `Folder.GetChildCount`) — the same cost
/// already documented on [_folderBrowseFields] and [_musicAlbumRowFields],
/// which the home rows never got (#1784).
///
/// Watch state survives intact: Jellyfin computes `UserData.Played` from
/// `UnplayedItemCount` when `RecursiveItemCount` is absent
/// (`Folder.FillUserDataDtoValues`), and [MediaItem.unwatchedCount] falls back
/// to `UserData.UnplayedItemCount`. Only the season progress bar needs real
/// leaf totals, and seasons never appear on a hub row.
const _baseHubRowFields = 'Overview,DateCreated';

/// Existing episode-row requests can show Plex-style quality labels when the
/// response includes `MediaSources`. Keep this off broad library/search/latest
/// queries because it is the heaviest item field Jellyfin returns.
const _baseEpisodeRowFields = '$_baseBrowseFields,MediaSources';

/// `/Persons` candidates fetched per people search. The server orders them by
/// name, not relevance, so asking for only the caller's limit can cut off the
/// best match behind alphabetically earlier partial matches; ranking runs
/// client-side over this pool instead.
const _peopleSearchCandidateLimit = 100;

/// Folder-tree field set for MEDIA children. The tree renders
/// title/thumb/watch state plus default dto fields (year, runtime, ratings);
/// it deliberately skips `RecursiveItemCount`/`ChildCount` — per-item COUNT
/// queries the server runs for every folder/series row, which made large
/// folder listings very slow — and `Overview`, which the tree never shows.
/// Jellyfin web's folder view requests none of them either. The unwatched
/// badge survives via `UserData.UnplayedItemCount`
/// ([MediaItem.unwatchedCount] fallback).
const _baseFolderBrowseFields = 'UserData,PremiereDate,OriginalTitle,SortName';

/// Folder-tree field set for FILESYSTEM FOLDER children, which render only
/// their name. Queried with `EnableUserData=false`: user data on a folder dto
/// makes the server compute a recursive unplayed count per folder, by far the
/// dominant cost of folder browsing (see [_fetchFolderChildren]).
const _baseFolderRowFields = 'SortName';

/// Latest Albums hub row. `/Users/{id}/Items/Latest` on a music library
/// returns MusicAlbum FOLDER dtos, so [_browseFields] would trigger the same
/// per-folder recursive COUNT queries described on [_folderBrowseFields] —
/// with music libraries in the home fan-out that load helped peg small remote
/// servers (#1552). The album card renders artwork + title + album artist
/// (`AlbumArtist`/`AlbumArtists` are unconditional dto properties), so no
/// count fields are needed; queried with `EnableUserData=false` like the
/// filesystem folder rows. Trade-off: fully played albums lose the watched
/// checkmark on this row (Jellyfin web's latest-albums row shows no play
/// state either). `DateCreated` stays in the set despite the slimness goal:
/// it is a direct dto property (no COUNT query), and the Latest Albums
/// see-all sheet offers the "Date Added" sort, whose [MediaItem.recencySortKey]
/// degrades to null-comparing no-ops without it — the same gap #1552's
/// DateCreated work closed for catalog and hub rows.
const _baseMusicAlbumRowFields = 'PremiereDate,OriginalTitle,SortName,DateCreated';

/// Played-track hub rows (Recently Played / Most Played): Audio LEAF dtos.
/// Keeps `UserData` — a cheap direct lookup on leaves that drives the
/// play-state overlay — and drops the folder count fields (meaningless on
/// Audio) and `Overview` (never rendered on track cards).
const _baseMusicTrackRowFields = 'UserData,PremiereDate,OriginalTitle,SortName';

/// Even slimmer set used by [fetchClientSideEpisodeQueue]. Queue rows
/// only need title, thumbnail (`ImageTags['Primary']`), season/episode
/// index, watched state, and the air date that drives the watch order.
/// Title + indices come back without any `Fields` request; we ask for
/// `UserData` (watched indicator) and `PremiereDate` (air-date sort, so
/// Specials can interleave — see [sortEpisodesByWatchOrder]). Drops
/// `Overview` etc. so even a thousand-episode shounen show fits in one
/// response.
const _baseQueueFields = 'UserData,PremiereDate';

const _childrenPageSize = 500;

const _pagedListPageSize = 200;

const _episodeOrderQueryParameters = {
  'SortBy': 'ParentIndexNumber,IndexNumber,SortName',
  'SortOrder': 'Ascending,Ascending,Ascending',
};

/// Hides the placeholder (virtual) episodes a server synthesises for episodes
/// that have no file — missing and not-yet-aired alike (#2551). Recursive
/// `/Items` queries return them unless asked not to, and they carry a fresh
/// `DateCreated`, so they float to the top of date-sorted lists. `/Items` does
/// not accept the `IsVirtualUnaired` key the `/Shows/{id}/Episodes` calls use;
/// this is the filter Jellyfin Web's playback queries send.
const _excludeVirtualItemsQuery = {'ExcludeLocationTypes': 'Virtual'};

/// Aggregate/facet filter lookups are kept isolated from the paged Browse tab
/// so failures on very large libraries do not prevent the library from opening.
const _filtersTimeout = Duration(seconds: 8);

/// Full field set for the detail screen and the resume / next-up
/// pre-fetch paths. Mirrors what the Jellyfin web detail view requests.
const _detailFields =
    'Overview,Genres,People,Studios,ProductionLocations,Tags,Taglines,DateCreated,DateLastSaved,'
    'PremiereDate,RecursiveItemCount,ChildCount,UserData,MediaSources,OriginalTitle,SortName,'
    // Chapters: both dialects return them at the item level; playback plucks
    // `raw['Chapters']` and feeds the seek-bar tick UI.
    'Chapters,'
    // Trickplay: Jellyfin's per-resolution sprite-sheet manifest. Emby 4.9.5
    // tolerates this unknown field selection and never populates the field.
    'Trickplay,'
    // ProviderIds carries Tmdb/Imdb/Tvdb keys — required for Trakt + the
    // unified tracker coordinator to scrobble MediaBrowser items without an
    // extra round-trip.
    'ProviderIds';

/// What the browse parts share: the `/Items` request plumbing, the field sets
/// and query shapes above, the loaded library views and library stamping. Each
/// browse part is `on _JellyfinClientInternals, _JellyfinBrowseMethods`.
mixin _JellyfinBrowseMethods on _JellyfinClientInternals {
  // Shared endpoints and query shapes follow the official Jellyfin SDK so
  // Jellyfin requests remain unchanged. [MediaBrowserPaths] owns the measured
  // route differences: Emby 4.9.5 requires the older user-scoped spellings,
  // while the Jellyfin spellings remain unprefixed.

  /// Views as of the last load, reused by scoped search.
  ///
  /// Scoped search runs on every debounced keystroke and `/Views` sits
  /// serially in front of its per-library legs, so re-fetching it each pass is
  /// pure added latency. `LibrariesProvider` loads libraries before the content
  /// tabs refresh (main_screen `_primeOnlineServices` awaits `loadLibraries()`),
  /// so this is already warm by the time the user can type, and every later
  /// load replaces it — search can never be working from a staler library list
  /// than the one on screen. Dies with the client, like Plex's
  /// `_providerLibraries`.
  List<MediaLibrary>? _loadedLibraryViews;

  /// In-flight `/Views` request, shared by concurrent callers.
  ///
  /// At cold start `LibrariesProvider.loadLibraries()` and
  /// `DataAggregationService.getHubsFromAllServers` both ask for libraries at
  /// the same time, and the hub fan-out sits *serially* behind its copy. Two
  /// identical uncached round trips is a full RTT of pure cold-start latency on
  /// a remote server (#1784). Plex has never paid it — its library list comes
  /// from the `/media/providers` response cached at client creation.
  ///
  /// Single-flight only: once the request settles the next caller re-fetches,
  /// so a library added server-side still shows up on the next refresh.
  Future<List<MediaLibrary>>? _inFlightLibraries;

  /// [abort] tears the view fetch down with the pass that owns it — a
  /// superseded search must not leave `/Views` running.
  Future<List<MediaLibrary>> _fetchLibraries({AbortController? abort}) async {
    final response = await _http.get('/Users/${_segment(connection.userId)}/Views', abort: abort);
    abort?.throwIfAborted();
    throwIfHttpError(response);
    final items = _itemsArray(response.data);
    // Both MediaBrowser dialects surface collection (BoxSet) and playlist roots as
    // top-level views. We expose those as per-library tabs instead of
    // standalone library entries — matches the Plex shape and avoids
    // duplicating the same data in two navigation slots.
    return items
        .where((view) {
          final ct = (view['CollectionType'] as String?)?.toLowerCase();
          return ct != 'boxsets' && ct != 'playlists';
        })
        .map((view) => JellyfinMappers.library(view, serverId: serverId, serverName: serverName, dialect: dialect))
        .whereType<MediaLibrary>()
        .toList();
  }

  /// Best-effort library stamp for items found outside a library context
  /// (the search-based reverse lookup): `/Items/{id}/Ancestors` names the
  /// owning CollectionFolder. One extra request per match (memoized with the
  /// match by the session-level matcher cache); failures return the item
  /// unstamped.
  Future<MediaItem> _withLibraryFromAncestors(MediaItem item) => _stampAncestorLibrary(item, _libraryAncestor(item.id));

  /// Stamps library identity onto an item that lacks it (the download
  /// pipeline's enqueue path). Same ancestors lookup as
  /// [_withLibraryFromAncestors]; failures return the item unstamped.
  @override
  Future<MediaItem> stampLibrary(MediaItem item) => _withLibraryFromAncestors(item);

  /// Applies a settled [_libraryAncestor] lookup, or returns [item] unchanged
  /// when the lookup found nothing.
  Future<MediaItem> _stampAncestorLibrary(MediaItem item, Future<({String? id, String? title})?>? ancestor) async {
    final library = await ancestor;
    if (library == null) return item;
    return item.copyWith(libraryId: library.id, libraryTitle: library.title);
  }

  /// The owning CollectionFolder of one item, from `/Items/{id}/Ancestors` —
  /// the only place either dialect names an item's library. Best-effort:
  /// failures and libraryless items (e.g. playlist-only rows) yield null.
  Future<({String? id, String? title})?> _libraryAncestor(String itemId) async {
    try {
      final response = await _http.get(
        '/Items/${_segment(itemId)}/Ancestors',
        queryParameters: {'userId': connection.userId},
      );
      throwIfHttpError(response);
      final data = response.data;
      if (data is List) {
        for (final ancestor in data.whereType<Map<String, dynamic>>()) {
          if (ancestor['Type'] == 'CollectionFolder') {
            return (id: ancestor['Id'] as String?, title: ancestor['Name'] as String?);
          }
        }
      }
    } catch (e) {
      appLogger.d('Jellyfin ancestors lookup failed for $itemId', error: e);
    }
    return null;
  }

  /// GET [path], optionally under a hub-surface transport policy ([retry]):
  /// one whole-request deadline, retries only on immediate connection errors,
  /// and **no endpoint failover** — a slow hub row must not move the whole
  /// client off an otherwise working endpoint (same policy as Plex's three hub
  /// fetches; see [retryTransientMediaServerCall] / [FailoverHttpClient]).
  ///
  /// [timeout] and [allowEndpointFailover] configure the un-retried path only; a
  /// [retry] policy carries its own deadline and always disables failover.
  Future<MediaServerResponse> _getItemsResponse(
    String path,
    Map<String, dynamic> queryParameters,
    _HubRetryPolicy? retry, {
    AbortController? abort,
    Duration? timeout,
    bool allowEndpointFailover = true,
  }) {
    if (retry == null) {
      return _http.get(
        path,
        queryParameters: queryParameters,
        abort: abort,
        timeout: timeout,
        allowEndpointFailover: allowEndpointFailover,
      );
    }
    abort?.throwIfAborted();
    return retryTransientMediaServerCall(
      operation: retry.operation,
      deadline: retry.deadline,
      call: (timeout, attemptAbort) => _http.get(
        path,
        queryParameters: queryParameters,
        timeout: timeout,
        abort: attemptAbort,
        allowEndpointFailover: false,
      ),
    );
  }

  Future<List<Map<String, dynamic>>> _fetchItemsArray(
    String path,
    Map<String, dynamic> queryParameters, {
    _HubRetryPolicy? retry,
    AbortController? abort,
  }) async {
    final response = await _getItemsResponse(path, queryParameters, retry, abort: abort);
    abort?.throwIfAborted();
    throwIfHttpError(response);
    return _itemsArray(response.data);
  }

  @override
  Future<List<Map<String, dynamic>>> _safeFetchItemsArray(
    String path,
    Map<String, dynamic> queryParameters, {
    _HubRetryPolicy? retry,
    AbortController? abort,
    HubFetchDiagnostics? diagnostics,
    Duration? timeout,
    bool allowEndpointFailover = true,
  }) async {
    try {
      final response = await _getItemsResponse(
        path,
        queryParameters,
        retry,
        abort: abort,
        timeout: timeout,
        allowEndpointFailover: allowEndpointFailover,
      );
      abort?.throwIfAborted();
      throwIfHttpError(response);
      final data = response.data;
      if (data is List) {
        return data.whereType<Map<String, dynamic>>().toList();
      }
      return _itemsArray(data);
    } catch (e, st) {
      // A cancelled request says nothing about the endpoint's contents — let
      // it propagate so the caller classifies the fetch as disrupted, not
      // empty.
      if (e is MediaServerHttpException && e.isCancellation) rethrow;
      diagnostics?.recordFailure(e);
      appLogger.w('JellyfinClient: $path failed (treating as empty)', error: e, stackTrace: st);
      return const [];
    }
  }
}
