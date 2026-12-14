part of '../../jellyfin_client.dart';

const _HubRetryPolicy _continueWatchingRetry = (
  operation: 'Jellyfin continue watching',
  deadline: MediaServerTimeouts.homeHubDeadline,
);

/// How far back `/Shows/NextUp` looks for a series to resume, mirroring
/// Jellyfin web's `maxDaysForNextUp` default. Without it the server's
/// `GetNextUpSeriesKeys` scan is unbounded over every series the user has ever
/// played an episode of.
const _nextUpDateCutoffDays = 365;

String _nextUpDateCutoff() =>
    DateTime.now().toUtc().subtract(const Duration(days: _nextUpDateCutoffDays)).toIso8601String();

/// How many pending series [_attachSeriesLastPlayed] resolves at once. Each
/// lookup returns a single row, so the batch exists only to keep a long Next Up
/// shelf from opening one request per series at the same instant; measured
/// against a 12.0-rc3 server, 4 is where the wall time for 21 series stops
/// improving (0.65s at 3, 0.56s at both 4 and 6).
const _seriesLastPlayedConcurrency = 4;

/// Ceiling on how many series [_attachSeriesLastPlayed] dates in one call and
/// on how many series [_fetchRecentlyPlayedSeriesIds] returns — which also
/// bounds the Emby Next Up shelf, since [_stampEmbyNextUpRows] drops rows the
/// scan cannot vouch for. Sits just above `DiscoverProvider`'s 21-row
/// continue-watching probe so the home shelf is always fully dated, and caps
/// the uncapped `count: null` shelf, whose Next Up half is limited only by how
/// many series the user has started.
const _seriesLastPlayedLookupLimit = 24;

/// Per-phase budget for one [_fetchSeriesLastPlayed] lookup.
/// [MediaServerHttpClient] applies a per-call `timeout` to connect and receive
/// independently, so this bounds a single lookup at twice this value — the
/// shared [_seriesLastPlayedBudget] is what bounds the pass. A `ParentId`-scoped
/// `Limit=1` row answered in well under half a second even on the pathological
/// 12.0-rc3 sort, so reaching this means the endpoint is in trouble and the
/// shelf is better off unstamped than waiting on the 10s/120s shared defaults.
const _seriesLastPlayedRequestTimeout = Duration(seconds: 3);

/// Hard ceiling on one [_attachSeriesLastPlayed] pass. On expiry it aborts
/// whatever is in flight, so it bounds the whole pass regardless of how many
/// batches remain or which request phase a lookup is stuck in — the
/// per-request timeouts alone cannot, because each applies to the connect and
/// receive phases independently. Two orders of magnitude under the
/// 10s-connect/120s-receive defaults the single unscoped scan ran with, so a
/// stalled endpoint cannot make the scoped form slower than the query it
/// fixes.
const _seriesLastPlayedBudget = Duration(seconds: 4);

/// Ceiling on the one dedicated-resume-route window that feeds every Emby
/// playback shelf (see [_embyResumeWindowQuery]). The route cannot be
/// server-filtered to either shelf half, so previews slice the split halves
/// and the see-all surfaces page them in memory; this bounds that response.
/// The rows arrive recency-ordered — the genuinely in-progress items plus one
/// row per started series — so anything past a few hundred rows is old enough
/// that the Next Up cutoff would drop it anyway.
const _embyResumeWindowLimit = 300;

/// Continue Watching and Next Up: the resume and next-up queries, Emby's resume window, and the series last-played lookups that order the merged row.
mixin _JellyfinContinueWatchingMethods on _JellyfinClientInternals, _JellyfinBrowseMethods {
  @override
  Future<List<MediaItem>> fetchContinueWatching({int? count = 20, Set<String> excludedLibraryIds = const {}}) async {
    if (excludedLibraryIds.isEmpty) {
      final rows = await _continueWatchingRows(count: count);
      return _mergeContinueWatchingAndNextUp(resume: rows.resume, nextUp: rows.nextUp, limit: count);
    }

    // Resume and Next Up rows name no library, so the caller cannot drop a
    // hidden library's rows. As in [searchItems] (#1970), asking each visible
    // library on its own is the only way to leave one out, and it stamps every
    // row with the library it came from. Music is skipped: both queries are
    // video-only there.
    var libraries = _loadedLibraryViews;
    if (libraries == null) {
      libraries = await _fetchLibraries();
      _loadedLibraryViews ??= libraries;
    }
    final visible = [
      for (final library in libraries)
        if (!excludedLibraryIds.contains(library.id) && library.kind != MediaKind.artist) library,
    ];
    const concurrency = 3;
    final resume = <MediaItem>[];
    final nextUp = <MediaItem>[];
    for (var start = 0; start < visible.length; start += concurrency) {
      final batch = await Future.wait([
        for (final library in visible.skip(start).take(concurrency))
          _continueWatchingRows(count: count, library: library),
      ]);
      for (final rows in batch) {
        resume.addAll(rows.resume);
        nextUp.addAll(rows.nextUp);
      }
    }
    return _mergeContinueWatchingAndNextUp(resume: resume, nextUp: nextUp, limit: count);
  }

  /// The two Continue Watching halves, server-wide or scoped to [library]
  /// (whose rows are then stamped with it).
  Future<({List<MediaItem> resume, List<MediaItem> nextUp})> _continueWatchingRows({
    int? count,
    MediaLibrary? library,
  }) async {
    final parentId = library?.id;
    List<MediaItem> stamped(List<MediaItem> items) => library == null
        ? items
        : [for (final item in items) item.copyWith(libraryId: library.id, libraryTitle: library.title)];

    if (!dialect.resumeReturnsOnlyStartedItems) {
      // Emby: both shelf halves ride the one hide-aware window request — see
      // [_embyResumeWindowQuery].
      final split = _splitEmbyResumeRows(
        await _fetchItemsArray(
          paths.resumeItems,
          _embyResumeWindowQuery(parentId: parentId),
          retry: _continueWatchingRetry,
        ),
      );
      return (
        resume: stamped(_mapItems(split.resume)),
        nextUp: stamped(_mapItems(await _stampEmbyNextUpRows(split.nextUp, parentId: parentId))),
      );
    }

    final results = await Future.wait([
      _fetchItemsArray(
        paths.resumeItems,
        _resumeItemsQuery(limit: count, parentId: parentId),
        retry: _continueWatchingRetry,
      ),
      _safeFetchItemsArray(
        '/Shows/NextUp',
        _nextUpQuery(limit: count, parentId: parentId),
        retry: _continueWatchingRetry,
      ),
    ]);

    return (
      resume: stamped(_mapItems(results.first)),
      // `/Shows/NextUp` rows carry no series play date, so stamp them with one
      // before the recency merge.
      nextUp: stamped(await _attachSeriesLastPlayed(_mapItems(results[1]))),
    );
  }

  /// Jellyfin's `/Shows/NextUp` returns the *next* (unwatched) episode for each
  /// series, so those rows have no `LastPlayedDate` of their own and a Series DTO
  /// doesn't expose an aggregated one. To let the Continue Watching shelf
  /// interleave Next Up with resume items by recency, stamp each Next Up episode
  /// with its series' last-watched date, read from the most recently played
  /// episode of that series.
  ///
  /// One `ParentId`-scoped lookup per pending series, not a single server-wide
  /// DatePlayed scan. Jellyfin 12.0-rc3 builds that sort key by OR-ing an item's
  /// own progress with its alternate versions' (`ItemId == e.Id ||
  /// Item.PrimaryVersionId == e.Id`, jellyfin/jellyfin#17044), which no index can
  /// serve, so the user's entire UserData table is scanned per sorted row: an
  /// unscoped episode sort measured 5.8s on a 6k-episode rc3 library against
  /// 25ms on 10.10.7, pegging a core for its whole duration. That blew this
  /// call's request budget and starved every other client of the server (#1699).
  /// `ParentId` bounds the sort input to one series' episodes — 21 series resolve
  /// in ~0.6s against the same rc3 server. Upstream fixed the order mapper after
  /// rc3 (jellyfin/jellyfin#17422); scoping keeps the cost flat on servers that
  /// still carry the regression.
  ///
  /// At most [_seriesLastPlayedLookupLimit] series are enriched. `/Shows/NextUp`
  /// already returns series in last-played-descending order, so the cap keeps the
  /// rows whose dates decide the top of the shelf while bounding total work for
  /// an uncapped `count: null` shelf, which can carry far more series than the
  /// home preview. Rows past the cap keep a null date and degrade to their
  /// `addedAt` in the sort — the same degradation the previous 200-row lookback
  /// window applied to a series whose last play fell outside it.
  ///
  /// The batches are sequential and [MediaServerHttpClient] applies a per-call
  /// `timeout` to the connect and receive phases *separately*, so a per-request
  /// budget alone would still let a stalled endpoint hold this best-effort
  /// enrichment for batches × 2 × [_seriesLastPlayedRequestTimeout]. The whole
  /// pass therefore shares one [_seriesLastPlayedBudget] deadline that aborts
  /// in-flight lookups rather than merely gating the next batch: whatever phase a
  /// lookup is stuck in — silent connect, delayed headers, stalled body — the
  /// pass is done within the budget.
  Future<List<MediaItem>> _attachSeriesLastPlayed(List<MediaItem> nextUp) async {
    // Set literal over `nextUp` order: insertion-ordered, so `take` below keeps
    // the most recently played series.
    final pendingSeriesIds = <String>{
      for (final item in nextUp)
        if (item.kind == MediaKind.episode && item.lastViewedAt == null && item.grandparentId != null)
          item.grandparentId!,
    };
    if (pendingSeriesIds.isEmpty) return nextUp;

    final seriesIds = pendingSeriesIds.take(_seriesLastPlayedLookupLimit).toList(growable: false);
    final lastPlayedBySeries = <String, int>{};
    // A timer, not a Stopwatch: fake_async virtualises timers, and the deadline
    // has to fire *into* the in-flight batch, not just before the next one.
    final budgetAbort = AbortController();
    final deadline = Timer(_seriesLastPlayedBudget, budgetAbort.abort);
    try {
      for (var start = 0; start < seriesIds.length; start += _seriesLastPlayedConcurrency) {
        if (budgetAbort.isAborted) break;
        final batch = seriesIds.skip(start).take(_seriesLastPlayedConcurrency);
        final lookups = Future.wait(batch.map((id) => _fetchSeriesLastPlayed(id, budgetAbort)));
        // Aborting only asks the transport to stop, and not every client honours
        // `abortTrigger`. Racing the same deadline here makes the ceiling ours
        // rather than the transport's.
        final played = await Future.any([lookups, budgetAbort.trigger.then((_) => const <(String, int?)>[])]);
        // No-op once `lookups` has won; suppresses the loser's late completion.
        lookups.ignore();
        for (final (seriesId, playedAt) in played) {
          if (playedAt != null) lastPlayedBySeries[seriesId] = playedAt;
        }
      }
    } finally {
      deadline.cancel();
      // Releases any lookup still waiting on the trigger and tells the transport
      // to drop the socket instead of finishing a response nobody reads.
      budgetAbort.abort();
    }
    if (lastPlayedBySeries.isEmpty) return nextUp;

    return [
      for (final item in nextUp)
        if (item.lastViewedAt == null && lastPlayedBySeries[item.grandparentId] != null)
          item.copyWith(lastViewedAt: lastPlayedBySeries[item.grandparentId])
        else
          item,
    ];
  }

  /// Query for the one dedicated-resume-route window that feeds every Emby
  /// playback shelf.
  ///
  /// Emby's route conflates the two shelves upstream models separately: it returns
  /// the genuinely in-progress items *and* one zero-position next episode per
  /// started series, and no server-side filter separates them (measured on
  /// 4.9.5: `Filters=IsResumable` changes nothing). It is nevertheless the only
  /// listing that honours `HideFromResume` — `/Items?Filters=IsResumable` and
  /// `/Shows/NextUp?SeriesId=` keep returning hidden rows, and no public filter
  /// or `UserData` field exposes the flag — so reading anything else pins a
  /// removed row to the shelf forever (#2003). The response is split by
  /// [_splitEmbyResumeRows] instead: previews slice the halves and the see-all
  /// surfaces page them in memory.
  Map<String, String> _embyResumeWindowQuery({String? parentId}) =>
      _resumeItemsQuery(limit: _embyResumeWindowLimit, parentId: parentId);

  /// Resume-route query behind the Continue Watching shelf, hub preview and
  /// see-all page (and, via [_embyResumeWindowQuery], the Emby window).
  /// [start]/[totalCount] are the see-all paging extras; [videoOnly] adds the
  /// `MediaTypes` filter.
  Map<String, String> _resumeItemsQuery({
    int? limit,
    String? parentId,
    int? start,
    bool totalCount = false,
    bool videoOnly = true,
  }) => {
    'userId': connection.userId,
    'ParentId': ?parentId,
    'StartIndex': ?start?.toString(),
    'Limit': ?limit?.toString(),
    'Fields': _hubRowFields,
    if (videoOnly) 'MediaTypes': 'Video',
    'Recursive': 'true',
    'EnableTotalRecordCount': totalCount ? 'true' : 'false',
    ...jellyfinImageQueryParameters,
  };

  /// `/Shows/NextUp` query behind the Next Up shelf, hub preview and see-all
  /// page: resumable episodes are excluded (they belong to the resume shelf)
  /// and the server-side scan is bounded by [_nextUpDateCutoff].
  Map<String, String> _nextUpQuery({int? limit, String? parentId, int? start, bool totalCount = false}) => {
    'userId': connection.userId,
    'ParentId': ?parentId,
    'StartIndex': ?start?.toString(),
    'Limit': ?limit?.toString(),
    'Fields': _hubRowFields,
    'EnableResumable': 'false',
    'NextUpDateCutoff': _nextUpDateCutoff(),
    if (sendNextUpRewatching) 'EnableRewatching': 'true',
    'EnableTotalRecordCount': totalCount ? 'true' : 'false',
    ...jellyfinImageQueryParameters,
  };

  /// Split one Emby resume-route window into the two shelves it conflates:
  /// rows with progress are Continue Watching, zero-position episode rows are
  /// each started series' Next Up entry. Both halves keep the server's
  /// recency order.
  ({List<Map<String, dynamic>> resume, List<Map<String, dynamic>> nextUp}) _splitEmbyResumeRows(
    List<Map<String, dynamic>> rows,
  ) {
    final resume = <Map<String, dynamic>>[];
    final nextUp = <Map<String, dynamic>>[];
    for (final row in rows) {
      final userData = row['UserData'];
      final positionMs = jellyfinTicksToMs(userData is Map<String, dynamic> ? userData['PlaybackPositionTicks'] : null);
      if (positionMs != null && positionMs > 0) {
        resume.add(row);
      } else if (row['Type'] == 'Episode') {
        nextUp.add(row);
      }
    }
    return (resume: resume, nextUp: nextUp);
  }

  /// Stamp Emby's zero-position Next Up rows with their series' newest play
  /// date and apply the [_nextUpDateCutoff] window Jellyfin enforces
  /// server-side.
  ///
  /// A Next Up episode has never been played, so its own `UserData` carries no
  /// date and the shelf's recency sort would degrade to when the episode was
  /// added to the library. The dates come from one recently-played-episodes
  /// scan ([_fetchRecentlyPlayedSeriesIds]); a series the scan did not reach is
  /// dropped, which keeps the shelf bounded to the series the scan can vouch
  /// for — the same [_seriesLastPlayedLookupLimit] bound the shelf had when it
  /// was reconstructed from per-series `/Shows/NextUp` lookups. A failed scan
  /// therefore costs the Next Up half, never the resume half.
  Future<List<Map<String, dynamic>>> _stampEmbyNextUpRows(
    List<Map<String, dynamic>> rows, {
    String? parentId,
    AbortController? abort,
  }) async {
    if (rows.isEmpty) return rows;
    final recentSeries = _withinNextUpCutoff(
      await _fetchRecentlyPlayedSeriesIds(parentId: parentId, abort: abort),
      _nextUpDateCutoff(),
    );
    final lastPlayedBySeries = {for (final (seriesId, lastPlayed) in recentSeries) seriesId: lastPlayed};
    return [
      for (final row in rows)
        if (lastPlayedBySeries.containsKey(row['SeriesId']))
          if (lastPlayedBySeries[row['SeriesId']] case final lastPlayed?)
            {
              ...row,
              // Tolerant read: a dto whose `UserData` is absent or not an object
              // still gets a date rather than raising past the shelf's guards.
              'UserData': {
                ...?(row['UserData'] is Map<String, dynamic> ? row['UserData'] as Map<String, dynamic> : null),
                'LastPlayedDate': lastPlayed,
              },
            }
          else
            row,
    ];
  }

  /// Drop series whose newest play predates [cutoff], the window Jellyfin's own
  /// `/Shows/NextUp` applies through `NextUpDateCutoff`.
  ///
  /// Measured on Emby 4.9.5: nothing on the server applies the window — a
  /// `NextUpDateCutoff` of 2030 still returned the row that a 2019 cutoff did,
  /// while Jellyfin 10.11 returned nothing for a future cutoff. Without this the
  /// Next Up shelf would resurrect series the user abandoned years ago that
  /// Jellyfin hides.
  ///
  /// Filtered here rather than on the server because Emby has no played-date
  /// filter for this scan: `MinDatePlayed` and `MinDateLastPlayed` are both
  /// silently ignored (`TotalRecordCount` unchanged at 53 with a cutoff of 2030),
  /// while `MinDateLastSaved`, `MinDateCreated` and `MinPremiereDate` do filter
  /// but on unrelated dates. The scan's own cap therefore still counts rows
  /// outside the window; that only shortens an already best-effort shelf.
  ///
  /// A series the server gave no date for is kept: the date is missing only when
  /// the server withheld it, and an unfiltered row is a better failure than a
  /// silently empty shelf.
  List<(String, String?)> _withinNextUpCutoff(List<(String, String?)> series, String? cutoff) {
    final threshold = cutoff == null ? null : DateTime.tryParse(cutoff);
    if (threshold == null) return series;
    return [
      for (final entry in series)
        if (entry.$2 == null || !(DateTime.tryParse(entry.$2!)?.isBefore(threshold) ?? false)) entry,
    ];
  }

  /// Distinct series ids behind the user's most recently played episodes, newest
  /// first, capped at [_seriesLastPlayedLookupLimit], each paired with that
  /// series' newest play date.
  ///
  /// `Filters=IsPlayed` + `SortBy=DatePlayed` is the only library-wide recency
  /// signal Emby exposes for series: a series dto carries neither a usable
  /// `PlayCount` nor a `DatePlayed` sort key, so the episodes have to supply the
  /// order. Because the rows arrive newest-first, the first row naming a series
  /// *is* that series' newest play, so this one request yields both the cutoff
  /// input and the timestamp each of [_stampEmbyNextUpRows]'s rows needs — no
  /// per-series enrichment round trip.
  Future<List<(String, String?)>> _fetchRecentlyPlayedSeriesIds({String? parentId, AbortController? abort}) async {
    final rows = await _safeFetchItemsArray(
      '/Items',
      {
        'userId': connection.userId,
        'ParentId': ?parentId,
        'Recursive': 'true',
        'IncludeItemTypes': 'Episode',
        'Filters': 'IsPlayed',
        'SortBy': 'DatePlayed',
        'SortOrder': 'Descending',
        // Eight played episodes per shelf slot: enough that a few binged series
        // near the top do not starve the rest. A user who watched more than this
        // window inside a single series gets a shorter shelf, never a wrong one —
        // the series they were last watching still ranks first, which is the
        // ordering the shelf exists to show.
        'Limit': (_seriesLastPlayedLookupLimit * 8).toString(),
        'Fields': _withDialectRowFields('SeriesId'),
        'EnableImages': 'false',
        'EnableTotalRecordCount': 'false',
      },
      timeout: _seriesLastPlayedRequestTimeout,
      abort: abort,
      // Best-effort shelf: a timeout or 5xx here must not move the client's
      // active endpoint, which is what every other hub leg also avoids.
      //
      // This [timeout] bounds a single request phase, not the scan: like every
      // per-call timeout it applies to connect and receive independently, so a
      // stalled endpoint costs at most two phases before the Next Up half
      // degrades to empty.
      //
      // Deliberately *not* the hub retry policy: `_getItemsResponse` ignores
      // `timeout` on the retried path, which would leave this request bounded
      // only by the 15s home / 20s library hub deadline.
      allowEndpointFailover: false,
    );

    // Insertion-ordered map: preserves the server's recency ordering, and keeps
    // each series' first (newest) play date rather than a later, older one.
    final lastPlayedBySeries = <String, String?>{};
    for (final row in rows) {
      final seriesId = row['SeriesId'];
      if (seriesId is! String || seriesId.isEmpty || lastPlayedBySeries.containsKey(seriesId)) continue;
      final userData = row['UserData'];
      lastPlayedBySeries[seriesId] = userData is Map ? userData['LastPlayedDate'] as String? : null;
      if (lastPlayedBySeries.length >= _seriesLastPlayedLookupLimit) break;
    }
    return [for (final entry in lastPlayedBySeries.entries) (entry.key, entry.value)];
  }

  /// Newest `LastPlayedDate` across [seriesId]'s episodes, or null when the
  /// series has never been played — or when the lookup failed, in which case the
  /// row keeps a null date and degrades to its `addedAt` in the shelf sort.
  ///
  /// Deliberately no `Filters=IsPlayed`: Jellyfin's own NextUp ranks series by
  /// MAX(LastPlayedDate) across every episode, and an episode can carry a
  /// LastPlayedDate while Played==false (started but not finished, or later
  /// marked unwatched). Filtering to IsPlayed would leave those series un-dated.
  /// Null dates sort last under `Descending`, so the single row returned is the
  /// series' newest play whenever it has one. Endpoint failover stays off: a slow
  /// enrichment row must not move the whole client off a working endpoint.
  ///
  /// [budgetAbort] fires when the shared deadline expires. `_safeFetchItemsArray`
  /// rethrows cancellation so paged callers can tell "disrupted" from "empty";
  /// here disrupted *is* undated, which is the intended degradation, so it is
  /// swallowed with every other failure instead of sinking the shelf.
  Future<(String, int?)> _fetchSeriesLastPlayed(String seriesId, AbortController budgetAbort) async {
    try {
      final raw = await _safeFetchItemsArray(
        '/Items',
        {
          'userId': connection.userId,
          'ParentId': seriesId,
          'IncludeItemTypes': 'Episode',
          'Recursive': 'true',
          'SortBy': 'DatePlayed',
          'SortOrder': 'Descending',
          // Only `UserData.LastPlayedDate` is read off the row.
          'Fields': 'UserData',
          'Limit': '1',
          'EnableImages': 'false',
          'EnableTotalRecordCount': 'false',
        },
        abort: budgetAbort,
        timeout: _seriesLastPlayedRequestTimeout,
        allowEndpointFailover: false,
      );
      return (seriesId, _mapItems(raw).firstOrNull?.lastViewedAt);
    } on MediaServerHttpException {
      return (seriesId, null);
    }
  }

  /// Merge Jellyfin's two continue-watching sources into one recency-ordered
  /// shelf. Resume items are deduped first so an in-progress episode wins over
  /// the same series' Next Up entry, then the combined list is ordered by
  /// [MediaItem.recencySortKey] (matching `DataAggregationService`) before the
  /// limit is applied — so a recent Next Up episode is never starved by a long
  /// run of older resume items.
  List<MediaItem> _mergeContinueWatchingAndNextUp({
    required List<MediaItem> resume,
    required List<MediaItem> nextUp,
    required int? limit,
  }) {
    if (limit != null && limit <= 0) return const [];

    final merged = <MediaItem>[];
    final seenIds = <String>{};
    final seenSeriesIds = <String>{};

    // Resume first: first-wins dedup makes an in-progress episode beat the same
    // series' Next Up entry.
    for (final item in [...resume, ...nextUp]) {
      if (!seenIds.add(item.id)) continue;
      final seriesId = item.kind == MediaKind.episode ? item.grandparentId : null;
      if (seriesId != null && !seenSeriesIds.add(seriesId)) continue;
      merged.add(item);
    }

    // Stable sort by recency: Dart's List.sort isn't stable, so break ties on the
    // insertion index to keep ordering deterministic across refreshes.
    final ordered = [for (var i = 0; i < merged.length; i++) (item: merged[i], index: i)];
    ordered.sort((a, b) {
      final byRecency = b.item.recencySortKey.compareTo(a.item.recencySortKey);
      return byRecency != 0 ? byRecency : a.index.compareTo(b.index);
    });
    final result = [for (final entry in ordered) entry.item];

    if (limit != null && result.length > limit) return result.sublist(0, limit);
    return result;
  }
}
