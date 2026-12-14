part of '../../plex_client.dart';

/// The server's transcoder: whether it has one, the transcode start paths and parameters, and its decisions.
mixin _PlexTranscodeMethods on _PlexClientInternals {
  /// Keep a paused transcode session alive. Timeline updates alone have not
  /// historically stopped PMS from reaping an idle transcoder, so Plex
  /// clients send this alongside every paused timeline (see OpenPHT's
  /// SendTranscoderPing). [transcodeSessionId] is the `session` param the
  /// transcode was started with. Best-effort: a failed ping must never
  /// disturb playback, so errors are logged and swallowed.
  Future<void> pingTranscodeSession(String transcodeSessionId) async {
    try {
      await _http.get('/video/:/transcode/universal/ping', queryParameters: {'session': transcodeSessionId});
    } catch (e) {
      appLogger.d('Transcode keepalive ping failed', error: e);
    }
  }

  /// Checks whether the server has video transcoding enabled.
  ///
  /// Reads `transcoderVideo` from the root MediaContainer. Result is cached
  /// for the lifetime of this [PlexClient]. Returns `true` on error (fail-open)
  /// — the transcode decision call itself will fail gracefully if transcoding
  /// really is unavailable.
  Future<bool> serverSupportsVideoTranscoding() {
    final cached = _serverTranscoderCached;
    if (cached != null) return Future.value(cached);
    return _serverTranscoderPending ??= _fetchTranscoderCapability();
  }

  /// Synchronous view of the probe — returns the cached value, or `true`
  /// (assume supported) if the post-connect warm-up hasn't landed yet. The
  /// transcode decision call has its own fallback path, so guessing wrong
  /// here just routes through that fallback instead of blocking playback.
  bool get serverSupportsVideoTranscodingCached => _serverTranscoderCached ?? true;

  Future<bool> _fetchTranscoderCapability() async {
    try {
      // Tight timeout: `/` returns a tiny MediaContainer — any responsive
      // server answers in well under a second. Inheriting the default 120 s
      // receive timeout would keep a hung server from ever resolving.
      final response = await _http.get('/', timeout: const Duration(seconds: 5));
      final container = _getMediaContainer(response);
      final value = container?['transcoderVideo'];
      final supported = _parsePlexTranscoderVideoCapability(value) ?? true;
      _serverTranscoderCached = supported;
      return supported;
    } catch (e) {
      appLogger.w('Failed to query server transcoder capability', error: e);
      _serverTranscoderCached = true;
      return true;
    }
  }

  /// Build an HLS VOD transcode stream URL (decision + start path).
  ///
  /// [selectedSubtitleTrack] is burned into the picture by the server, so
  /// switching to a different embedded track needs a new transcode session.
  /// Real external subtitle files are unaffected — they ride alongside as
  /// sidecars the client fetches directly.
  ///
  /// [transcodeSessionId] and [sessionIdentifier] should be reused across
  /// seeks + quality/version/audio switches within one playback so the
  /// server-side transcode session is preserved.
  ///
  /// [withholdDirectPlay] asks for a transcode even at Original quality, where
  /// the file itself must not be served: the user refused the source's codec
  /// (#2443), or the server already refused the file (HTTP 500).
  ///
  /// Deliberately no `offset` request parameter: the start URL always
  /// describes the full title and the player seeks in-band by requesting the
  /// segment at the resume position (`Media(start:)`). Pre-warming the
  /// transcoder at the resume point looked cheaper but never was — mpv's
  /// stream probing reads segment zero first, which is itself a Plex seek, so
  /// an offset start forced the transcoder through seek→0→seek within a
  /// couple of seconds. PMS can leave the segment response that races such a
  /// restart open without data or error, which the player waits out as
  /// endless buffering (#1859).
  @override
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
  }) async {
    try {
      await selectSubtitleStreamForBurn(partId: partId, track: selectedSubtitleTrack);
      Map<String, String> paramsFor({required bool useTsFallbackTarget}) => _buildTranscodeParams(
        ratingKey: ratingKey,
        mediaIndex: mediaIndex,
        partIndex: partIndex,
        preset: preset,
        sessionIdentifier: sessionIdentifier,
        transcodeSessionId: transcodeSessionId,
        audioStreamId: audioStreamId,
        selectedSubtitleTrack: selectedSubtitleTrack,
        useTsFallbackTarget: useTsFallbackTarget,
        withholdDirectPlay: withholdDirectPlay,
      );

      final primary = await _runTranscodeDecision(
        startEndpoint: _plexVideoHlsStartEndpoint,
        allParams: paramsFor(useTsFallbackTarget: false),
        isOriginal: preset.isOriginal,
        requiredContainer: _plexHlsVodContainer,
      );
      if (primary.containerHonored) {
        return (startPath: primary.startPath, outcome: primary.outcome);
      }

      // The decision succeeded but ignored the fMP4 target. Never hand the
      // player a container it did not negotiate — a mis-declared stream is
      // exactly the corruption mode of issue #1859 — so re-ask with the
      // TS/H.264 fallback profile before giving up.
      appLogger.i('Retrying transcode decision with the TS fallback profile');
      final fallback = await _runTranscodeDecision(
        startEndpoint: _plexVideoHlsStartEndpoint,
        allParams: paramsFor(useTsFallbackTarget: true),
        isOriginal: preset.isOriginal,
        requiredContainer: _plexHlsVodTsContainer,
      );
      if (fallback.containerHonored) {
        return (startPath: fallback.startPath, outcome: fallback.outcome);
      }
      appLogger.w('Transcode decision honoured neither requested container; falling back to direct play');
      return (startPath: null, outcome: TranscodeDecisionOutcome.failed);
    } catch (e, st) {
      appLogger.e('Failed to build transcode start path', error: e, stackTrace: st);
      return (startPath: null, outcome: TranscodeDecisionOutcome.failed);
    }
  }

  /// Point the part's server-side subtitle selection at [track] so an imminent
  /// `subtitles=burn` transcode burns *that* stream.
  ///
  /// The universal transcoder decides what to burn from the part's stored
  /// selection and ignores a `subtitleStreamID` passed alongside `subtitles`:
  /// asking a real PMS to burn a non-selected stream burned the selected one
  /// instead. Selection therefore has to happen first, on the part itself.
  ///
  /// A no-op unless a burnable embedded track is actually being requested —
  /// external subtitle files ride along as sidecars and must not disturb the
  /// server's selection, and nothing is burned when no track is chosen.
  ///
  /// Throws when a burn *is* wanted but the selection cannot be confirmed, so
  /// [buildTranscodeStartPath] reports `failed` and playback falls back to
  /// direct play. That is deliberately the better outcome: direct play lets the
  /// native player read the embedded track itself, whereas burning against an
  /// unconfirmed selection paints whatever the server had stored — a wrong
  /// language welded into the picture that the viewer cannot switch off.
  @visibleForTesting
  Future<void> selectSubtitleStreamForBurn({required int? partId, required MediaSubtitleTrack? track}) async {
    final burnTarget = _selectedInternalSubtitleForHls(track);
    if (burnTarget == null) return;
    if (partId == null) {
      throw StateError('Cannot burn subtitle stream ${burnTarget.id}: no part id to select it on');
    }
    if (!await selectStreams(partId, subtitleStreamID: burnTarget.id)) {
      throw StateError('Server refused to select subtitle stream ${burnTarget.id} on part $partId for burn-in');
    }
  }

  /// Build a music transcode stream URL (decision + start path).
  ///
  /// Mirrors [buildTranscodeStartPath] for audio tracks: the same
  /// decision → start handshake against `/music/:/transcode/universal`,
  /// with a bitrate-capped HTTP/MP3 target instead of segmented video HLS.
  @override
  Future<({String? startPath, TranscodeDecisionOutcome outcome})> buildMusicTranscodeStartPath({
    required String ratingKey,
    required int mediaIndex,
    int partIndex = 0,
    required AudioQualityPreset preset,
    required String sessionIdentifier,
    required String transcodeSessionId,
  }) async {
    try {
      final allParams = _buildMusicTranscodeParams(
        ratingKey: ratingKey,
        mediaIndex: mediaIndex,
        partIndex: partIndex,
        preset: preset,
        sessionIdentifier: sessionIdentifier,
        transcodeSessionId: transcodeSessionId,
      );
      final result = await _runTranscodeDecision(
        startEndpoint: _musicTranscodeStartEndpoint,
        allParams: allParams,
        isOriginal: preset.isOriginal,
      );
      return (startPath: result.startPath, outcome: result.outcome);
    } catch (e, st) {
      appLogger.e('Failed to build music transcode start path', error: e, stackTrace: st);
      return (startPath: null, outcome: TranscodeDecisionOutcome.failed);
    }
  }

  static const String _musicTranscodeStartEndpoint = '/music/:/transcode/universal/start.mp3';

  /// Shared decision plumbing for the video and music transcode flows: GET
  /// the sibling `decision` endpoint with the exact start params, parse the
  /// outcome via [_parseTranscodeDecisionOutcome], and hand back the start
  /// path (token stripped) on success. [startEndpoint] includes the container
  /// extension (`start.m3u8` / `start.mp3`).
  ///
  /// When [requiredContainer] is set and the decision converts, the selected
  /// media entry must echo that container back; `containerHonored: false`
  /// otherwise. PMS applies whatever transcode target the client profile
  /// names, so a mismatch means the server substituted a container the
  /// player never negotiated — the caller must not open that stream.
  Future<({String? startPath, TranscodeDecisionOutcome outcome, bool containerHonored})> _runTranscodeDecision({
    required String startEndpoint,
    required Map<String, String> allParams,
    required bool isOriginal,
    String? requiredContainer,
  }) async {
    final decisionEndpoint = '${startEndpoint.substring(0, startEndpoint.lastIndexOf('/'))}/decision';

    final decisionResponse = await _http.get(
      decisionEndpoint,
      queryParameters: allParams,
      headers: const {'Accept-Language': 'en', 'Accept': 'application/json'},
    );

    final decisionBody = decisionResponse.data?.toString() ?? '<empty>';
    appLogger.i(
      'Transcode decision [${decisionResponse.statusCode}] body: '
      '${decisionBody.length > 2000 ? '${decisionBody.substring(0, 2000)}…' : decisionBody}',
    );

    if (decisionResponse.statusCode != 200) {
      appLogger.w('Transcode decision returned ${decisionResponse.statusCode}');
      return (startPath: null, outcome: TranscodeDecisionOutcome.failed, containerHonored: true);
    }

    final outcome = _parseTranscodeDecisionOutcome(decisionResponse.data, isOriginal: isOriginal);
    if (outcome == TranscodeDecisionOutcome.failed) {
      return (startPath: null, outcome: outcome, containerHonored: true);
    }

    var containerHonored = true;
    if (requiredContainer != null && outcome == TranscodeDecisionOutcome.transcodeOk) {
      final selected = _decisionSelectedContainer(decisionResponse.data);
      containerHonored = selected == requiredContainer;
      if (!containerHonored) {
        appLogger.w('Transcode decision did not honour container=$requiredContainer (got ${selected ?? 'none'})');
      }
    }

    return (
      startPath: _buildTranscodeStartPathFromParams(allParams, endpoint: startEndpoint),
      outcome: outcome,
      containerHonored: containerHonored,
    );
  }

  /// Container of the selected media entry in a transcode decision body, or
  /// null when the decision carries no media selection.
  static String? _decisionSelectedContainer(dynamic data) {
    if (data is! Map) return null;
    final container = data['MediaContainer'];
    final metadata = container is Map ? container['Metadata'] : null;
    final media = metadata is List && metadata.isNotEmpty && metadata.first is Map
        ? (metadata.first as Map)['Media']
        : null;
    final selected = media is List && media.isNotEmpty && media.first is Map ? media.first as Map : null;
    return selected?['container']?.toString();
  }

  String _buildTranscodeStartPathFromParams(
    Map<String, String> params, {
    String endpoint = _plexVideoHlsStartEndpoint,
  }) {
    final startParams = Map<String, String>.from(params)..remove('X-Plex-Token');
    final startQuery = startParams.entries.map((e) => '${_plexEncode(e.key)}=${_plexEncode(e.value)}').join('&');
    return '$endpoint?$startQuery';
  }

  @visibleForTesting
  String buildTranscodeStartPathFromParamsForTesting(
    Map<String, String> params, {
    String endpoint = _plexVideoHlsStartEndpoint,
  }) {
    return _buildTranscodeStartPathFromParams(params, endpoint: endpoint);
  }

  Map<String, String> _buildTranscodeParams({
    required String ratingKey,
    required int mediaIndex,
    int partIndex = 0,
    required TranscodeQualityPreset preset,
    required String sessionIdentifier,
    required String transcodeSessionId,
    int? audioStreamId,
    MediaSubtitleTrack? selectedSubtitleTrack,
    bool useTsFallbackTarget = false,
    bool withholdDirectPlay = false,
  }) {
    final isOriginal = preset.isOriginal;
    final selectedInternalSubtitle = _selectedInternalSubtitleForHls(selectedSubtitleTrack);
    final clientProfileExtra = _buildPlexHlsClientProfileExtra(
      videoTranscodeTarget: useTsFallbackTarget ? _plexHlsVodTsVideoTranscodeTarget : _plexHlsVodVideoTranscodeTarget(),
      maxVideoBitrateKbps: !isOriginal ? preset.videoBitrateKbps : null,
    );

    return <String, String>{
      'hasMDE': '1',
      'path': '/library/metadata/$ratingKey',
      'mediaIndex': mediaIndex.toString(),
      'partIndex': partIndex.toString(),
      'protocol': _plexVideoHlsProtocol,
      'fastSeek': '1',
      // A burn is a re-encode, so it contradicts direct play. Asking for both
      // at once is rejected outright: measured against a real PMS,
      // `directPlay=1` with `subtitles=burn` answers HTTP 400 for text and
      // image subtitles alike, while `directPlay=0` answers
      // `decision=transcode` on the video stream and `decision=burn` on the
      // subtitle.
      //
      // A refused source codec contradicts it too: PMS 1.43 answers
      // `directPlay=1` with "Direct play OK" for an HEVC or AV1 source even
      // when the target omits that codec. With `directPlay=0` and
      // `directStream=1` it copies the audio and encodes the video to the
      // first target codec it can produce, at source resolution and 20 Mbps
      // when no preset caps it.
      //
      // So does a file the server refused (HTTP 500, typically its remote
      // bandwidth limit). Plex Web answers that by re-asking the decision
      // with direct play off and the viewer's quality unchanged ("[PDE]
      // Forcing transcode"), leaving the output to the server's own limits.
      'directPlay': selectedInternalSubtitle == null && isOriginal && !withholdDirectPlay ? '1' : '0',
      'directStream': isOriginal ? '1' : '0',
      'subtitleSize': '100',
      'audioBoost': '100',
      'location': 'lan',
      'addDebugOverlay': '0',
      'autoAdjustQuality': '0',
      // The preset's resolution/quality caps ride as plain query params — the
      // bitrate limitation clause alone leaves a 4K source at 2160p, starving
      // the encode and breaking the picker's "1080p" promise (issue #1859).
      // Both are honoured by the decision and start endpoints on a real PMS.
      // Null exactly for the original preset.
      if (preset.videoResolution != null) 'videoResolution': preset.videoResolution!,
      if (preset.videoQuality != null) 'videoQuality': preset.videoQuality!.toString(),
      'directStreamAudio': '1',
      'mediaBufferSize': '102400',
      'session': transcodeSessionId,
      // `subtitles` is the only subtitle knob this endpoint honours. Which
      // stream gets burned comes from the part's server-side selection, not
      // from here: measured against a real PMS, passing `subtitleStreamID` for
      // a non-selected stream burned the already-selected one instead and the
      // requested stream was absent from the decision entirely. See
      // [selectSubtitleStreamForBurn], which is why the burn targets the
      // caller's track at all.
      'subtitles': selectedInternalSubtitle != null ? 'burn' : 'none',
      if (audioStreamId != null) 'audioStreamID': audioStreamId.toString(),
      'Accept-Language': 'en',
      'X-Plex-Session-Identifier': sessionIdentifier,
      'X-Plex-Client-Profile-Extra': clientProfileExtra,
      'X-Plex-Incomplete-Segments': '1',
      'X-Plex-Features': 'external-media,indirect-media',
      'X-Plex-Model': 'standalone',
      'X-Plex-Language': 'en',
      'X-Plex-Client-Profile-Name': 'Generic',
      ..._transcodeClientParams(),
    };
  }

  @visibleForTesting
  Map<String, String> buildTranscodeParamsForTesting({
    required String ratingKey,
    required int mediaIndex,
    int partIndex = 0,
    required TranscodeQualityPreset preset,
    required String sessionIdentifier,
    required String transcodeSessionId,
    int? audioStreamId,
    MediaSubtitleTrack? selectedSubtitleTrack,
    bool useTsFallbackTarget = false,
  }) {
    return _buildTranscodeParams(
      ratingKey: ratingKey,
      mediaIndex: mediaIndex,
      partIndex: partIndex,
      preset: preset,
      sessionIdentifier: sessionIdentifier,
      transcodeSessionId: transcodeSessionId,
      audioStreamId: audioStreamId,
      selectedSubtitleTrack: selectedSubtitleTrack,
      useTsFallbackTarget: useTsFallbackTarget,
    );
  }

  Map<String, String> _buildMusicTranscodeParams({
    required String ratingKey,
    required int mediaIndex,
    int partIndex = 0,
    required AudioQualityPreset preset,
    required String sessionIdentifier,
    required String transcodeSessionId,
  }) {
    // The musicProfile transcode target is required: our `Generic` base
    // platform ships no targets, and without one the server rejects the
    // decision with code 4005. MP3 matches Plex Web's music transcode
    // container and plays everywhere.
    const clientProfileExtra =
        'add-transcode-target(type=musicProfile&context=streaming'
        '&protocol=http&container=mp3&audioCodec=mp3)';

    return <String, String>{
      'hasMDE': '1',
      'path': '/library/metadata/$ratingKey',
      'mediaIndex': mediaIndex.toString(),
      'partIndex': partIndex.toString(),
      'protocol': 'http',
      'directPlay': '0',
      'directStream': '0',
      if (preset.bitrateKbps != null) 'musicBitrate': preset.bitrateKbps.toString(),
      'session': transcodeSessionId,
      'X-Plex-Session-Identifier': sessionIdentifier,
      'X-Plex-Client-Profile-Extra': clientProfileExtra,
      ..._transcodeClientParams(),
    };
  }

  /// Client identity every transcode decision/start request carries, shared by
  /// the video and music parameter builders.
  Map<String, String> _transcodeClientParams() => <String, String>{
    'X-Plex-Product': config.product,
    'X-Plex-Version': config.version,
    'X-Plex-Client-Identifier': config.clientIdentifier,
    'X-Plex-Platform': _transcodePlatformName(),
    if (config.device != null) 'X-Plex-Device': config.device!,
    if (config.deviceName != null) 'X-Plex-Device-Name': config.deviceName!,
    if (config.token != null) 'X-Plex-Token': config.token!,
  };

  @visibleForTesting
  Map<String, String> buildMusicTranscodeParamsForTesting({
    required String ratingKey,
    required int mediaIndex,
    int partIndex = 0,
    required AudioQualityPreset preset,
    required String sessionIdentifier,
    required String transcodeSessionId,
  }) {
    return _buildMusicTranscodeParams(
      ratingKey: ratingKey,
      mediaIndex: mediaIndex,
      partIndex: partIndex,
      preset: preset,
      sessionIdentifier: sessionIdentifier,
      transcodeSessionId: transcodeSessionId,
    );
  }

  /// Platform name Plex Media Server accepts on the transcode decision
  /// endpoint for arbitrary clients. Our default "Flutter" returns HTTP 400,
  /// and the known-OS names (`MacOSX`, `Mac`, `Linux`) are also rejected.
  /// `Generic` is accepted and comes with no preset transcode targets — we
  /// build the profile ourselves via `X-Plex-Client-Profile-Extra` with
  /// `add-transcode-target`.
  static String _transcodePlatformName() => 'Generic';

  /// Strict percent-encoder matching Plex Web's URL encoder — escapes the
  /// extra characters `(`, `)`, `*`, `'`, `!` that Dart's [Uri.encodeComponent]
  /// leaves literal. Required for `X-Plex-Client-Profile-Extra` whose parens
  /// and asterisks must appear as `%28`, `%29`, `%2A` on the wire.
  static String _plexEncode(String value) {
    return Uri.encodeComponent(value)
        .replaceAll('(', '%28')
        .replaceAll(')', '%29')
        .replaceAll('*', '%2A')
        .replaceAll("'", '%27')
        .replaceAll('!', '%21');
  }

  /// Parse decision response for outcome. Any decision code >= 2000 = error
  /// (matching Plex Web's error detector).
  TranscodeDecisionOutcome _parseTranscodeDecisionOutcome(dynamic data, {required bool isOriginal}) {
    try {
      Map<String, dynamic>? container;
      if (data is Map && data['MediaContainer'] is Map) {
        container = Map<String, dynamic>.from(data['MediaContainer'] as Map);
      } else if (data is Map<String, dynamic>) {
        container = data;
      }
      if (container == null) return TranscodeDecisionOutcome.failed;

      final general = flexibleInt(container['generalDecisionCode']);
      final transcode = flexibleInt(container['transcodeDecisionCode']);
      final mde = flexibleInt(container['mdeDecisionCode']);

      bool isError(int? code) => code != null && code >= 2000;
      if (isError(general) || isError(transcode) || isError(mde)) {
        appLogger.w('Transcode decision error codes: general=$general transcode=$transcode mde=$mde');
        return TranscodeDecisionOutcome.failed;
      }

      if (isOriginal) return TranscodeDecisionOutcome.transcodeOk;

      if (transcode == 1000) return TranscodeDecisionOutcome.directPlayOnly;
      if (transcode == 1001) return TranscodeDecisionOutcome.transcodeOk;
      if (general == 1001) return TranscodeDecisionOutcome.transcodeOk;
      if (general == 1000) return TranscodeDecisionOutcome.directPlayOnly;

      return TranscodeDecisionOutcome.transcodeOk;
    } catch (e) {
      appLogger.w('Failed to parse transcode decision', error: e);
      return TranscodeDecisionOutcome.failed;
    }
  }
}
