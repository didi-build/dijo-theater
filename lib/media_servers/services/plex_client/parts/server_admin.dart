part of '../../plex_client.dart';

/// Server activities, server and library preferences, and library maintenance (scan, refresh, analyze, empty trash).
mixin _PlexServerAdminMethods on _PlexClientInternals {
  /// Get running background tasks (thumbnail generation, credit detection, etc.)
  Future<List<PlexActivity>> getActivities({AbortController? abort}) async {
    try {
      final response = await _getWithFailover('/activities', abort: abort);
      final container = _getMediaContainer(response);
      if (container == null) return [];
      final activityList = container['Activity'] as List?;
      if (activityList == null) return [];
      final activities = <PlexActivity>[];
      for (final json in activityList) {
        if (json is! Map<String, dynamic>) continue;
        try {
          final activity = PlexActivity.fromJson(json);
          if (activity.uuid.isNotEmpty) activities.add(activity);
        } catch (e) {
          appLogger.d('Skipping malformed Plex activity', error: e);
        }
      }
      return activities;
    } on MediaServerHttpException catch (e) {
      if (e.isCancellation) rethrow;
      appLogger.e('Failed to get activities', error: e);
      return [];
    } catch (e) {
      appLogger.e('Failed to get activities', error: e);
      return [];
    }
  }

  /// Cancel a running background task by its UUID.
  Future<void> cancelActivity(String uuid) async {
    final response = await _http.delete('/activities/$uuid');
    throwIfHttpError(response);
  }

  /// Parse a Plex Settings response into a map of id --> value.
  Map<String, dynamic> _parseSettingsMap(dynamic response) {
    final container = _getMediaContainer(response);
    if (container == null) return {};
    final settings = container['Setting'];
    if (settings == null) return {};
    final list = settings is List ? settings : [settings];
    return {for (final s in list) s['id'] as String: s['value']};
  }

  /// Fetch all server-level preferences and store them in [serverPrefs].
  ///
  /// Non-blocking: intended to be called fire-and-forget on connect.
  Future<void> fetchServerPrefs() async {
    try {
      final response = await _getWithFailover('/:/prefs');
      _serverPrefs = _parseSettingsMap(response);
      // Mirror the watched threshold to settings: offline paths resolve it
      // synchronously with no client bound — see
      // OfflineWatchSyncService.getWatchedThreshold. Skipped when unchanged
      // (this runs on every connect).
      final settings = SettingsService.instanceOrNull;
      if (settings != null) {
        final pref = SettingsService.watchedThresholdPref(ServerId(serverId));
        if (settings.read(pref) != watchedThresholdPercent) {
          unawaited(settings.write(pref, watchedThresholdPercent));
        }
      }
    } catch (e) {
      appLogger.d('Failed to fetch server prefs: $e');
    }
  }

  /// Get preferences for a library section.
  ///
  /// Returns a map of setting id --> value for all settings in the library.
  Future<Map<String, dynamic>> getLibrarySectionPrefs(String sectionId) async {
    final response = await _getWithFailover('/library/sections/$sectionId/prefs');
    return _parseSettingsMap(response);
  }

  @override
  Future<void> scanLibrary(String sectionId) async {
    await _getWithFailover('/library/sections/$sectionId/refresh');
  }

  /// Refresh metadata for a library section
  @override
  Future<void> refreshLibraryMetadata(String sectionId) async {
    await _getWithFailover('/library/sections/$sectionId/refresh?force=1');
  }

  Future<void> emptyLibraryTrash(String sectionId) async {
    final response = await _http.put('/library/sections/$sectionId/emptyTrash');
    throwIfHttpError(response);
  }

  Future<void> analyzeLibrary(String sectionId) async {
    await _getWithFailover('/library/sections/$sectionId/analyze');
  }
}
