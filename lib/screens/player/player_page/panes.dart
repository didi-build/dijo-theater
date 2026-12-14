part of '../player_page.dart';

/// The menus' contents (what build puts in the panel), and the small pieces of build it shares.
extension _PlayerPanes on _PlayerPageState {
  String _value(_Tab t) => switch (t) {
    _Tab.sources => _sources.isEmpty ? 'Loading…' : [_nowQuality, _sources[_source].server].where((x) => x.isNotEmpty).join(' · '),
    _Tab.quality => _variant != null ? _variants[_variant!].label : (_variants.length > 1 ? 'Auto' : _nowQuality),
    _Tab.audio => _audioNow == null ? '' : _audioName(_audioNow!),
    _Tab.subtitles => _subOffset == 0 ? _subtitle : '$_subtitle · ${_subOffset > 0 ? '+' : ''}${_subOffset}s',
    _Tab.speed => _speedLabel(_speed),
    _Tab.more => [
        if (!_notMpv && !pz.Upscaler.chosen(AppSettings.upscaler.value).isOff) pz.Upscaler.chosen(AppSettings.upscaler.value).label,
        if (_shape != PictureShape.fit) _shape.label,
        if (_zoom != 100) '$_zoom%',
        if (_sleepMinutes != null) 'Sleep',
      ].join(' · '),
    _Tab.info => _card.report.value?.title ?? '',
  };

  bool get _chromeUp => _chrome && !_sync && !_episodes && !_panelOverDock;

  Widget _fade(Widget child) => IgnorePointer(
    ignoring: !_chromeUp,
    // hidden controls take no taps, and no focus either
    child: ExcludeFocus(
      excluding: !_chromeUp,
      // quick to appear, slower to fade away
      child: AnimatedOpacity(
        opacity: _chromeUp ? 1 : 0,
        duration: Duration(milliseconds: _chromeUp ? 110 : 280),
        child: RepaintBoundary(child: child),
      ),
    ),
  );

  /// Films and shows: each source in the order it's asked, opening to its links.
  Widget _filmSourcesPane(FilmSession session) {
    SourceState? shown(FilmState s) => switch (s) {
      FilmState.untried => null,
      FilmState.trying => SourceState.loading,
      FilmState.ready => SourceState.ready,
      FilmState.dead => SourceState.dead,
    };
    return FilmSourcesPane(
      hostOrder: _hostOrder,
      sources: [
        for (final s in session.sources)
          MenuFilmSource(
            id: s.source.id,
            name: s.source.name,
            note: s.source.note,
            servers: s.hasServers,
            state: s.hasServers ? SourceState.ready : shown(s.state),
            links: [
              for (final l in s.links)
                MenuLink(
                  name: l.name,
                  quality: switch (l == _playingLink ? _nowQuality : l.quality) {
                    '' => null,
                    final q => q,
                  },
                  format: l.format,
                  audio: l.audio,
                  state: shown(l.state),
                  current: l == _playingLink,
                  unsupported: l.format == 'DASH' && !(_session?.dash ?? true),
                  onTap: () => _tapLink(l),
                ),
            ],
            onOpen: s.hasServers ? null : () => session.scrape(s),
          ),
      ],
    );
  }

  Widget _body(PanelFit fit) => _pane(_tab, fit);

  /// What [tab]'s menu holds.
  Widget _pane(_Tab tab, PanelFit fit) => switch (tab) {
    _Tab.sources when _films && _session != null => _filmSourcesPane(_session!),
    _Tab.sources => SourcesPane(
      now: _pick == null
          ? null
          : MenuNow(
              title: _value(_Tab.sources),
              leading: AddonLogo(addon: _pick!.stream.addon, size: 30),
              badges: _nowBadges.isEmpty ? null : BadgeRow(badges: _nowBadges, height: 14),
            ),
      onMore: _pick == null || widget.embedded
          ? null
          : () => _set(() {
              _panel = false;
              _sourcesOverlay = true;
            }),
      sources: [
        for (final s in _servers)
          () {
            final i = _sources.indexWhere((x) => x.server == s.name);
            final current = i >= 0 && i == _source && !_loadingSources;
            return MenuSource(
              name: s.name,
              note: s.note,
              quality: i < 0 ? null : switch (current ? _nowQuality : _sources[i].quality) { '' => null, final q => q },
              state: _stateOf(s.name) ?? _Srv.ready,
              current: current,
              onTap: () => current ? null : _pickNamed(s.name),
            );
          }(),
      ],
    ),
    _Tab.quality => QualityPane(
      auto: _variants.length > 1 && _hasAuto
          ? MenuQuality(
              label: 'Auto',
              detail: 'Highest this server has (${_variants.first.label})',
              selected: _variant == null,
              onTap: () => _pickQuality(null),
            )
          : null,
      only: _variants.length > 1
          ? null
          : MenuQuality(
              label: _nowQuality.isEmpty ? 'Loading…' : _nowQuality,
              detail: [
                if (_videoW > 0) '$_videoW×$_videoH',
                if (_sources.isNotEmpty) 'the only quality on ${_sources[_source].server}',
              ].join(' · '),
            ),
      items: [
        if (_variants.length > 1)
          for (var i = 0; i < _variants.length; i++)
            MenuQuality(
              label: _variants[i].label,
              detail: [
                if (_variants[i].width > 0) '${_variants[i].width}×${_variants[i].height}',
                if (_variants[i].bandwidth > 0 && _variants[i].width > 0) '${(_variants[i].bandwidth / 1e6).toStringAsFixed(1)} Mbps',
                if (_variants[i].decoderDoubt) "this TV's decoder may not play it",
              ].join(' · '),
              selected: _variant == i,
              onTap: () => _pickQuality(i),
            ),
      ],
    ),
    _Tab.audio => AudioPane(
      tracks: [
        for (final t in _audioTracks)
          MenuAudio(
            title: _audioName(t),
            detail: _audioInfo(t, single: _audioTracks.length == 1),
            current: t.id == _audioNow?.id,
            onTap: () {
              if (t.id == _audioNow?.id) return;
              _switch('Switching to ${_audioName(t)}', () {});
              _audioWanted = _audioName(t); // (and kept through reopens and the next episodes)
              _audioSetFor = _openSeq;
              _player.selectAudioTrack(t);
            },
          ),
      ],
      // the source that's playing, when its languages are links of their own
      links: _linkLanguages,
      linksCaption: 'ALSO ON ${(_playingLink?.source.name ?? '').toUpperCase()}',
      elsewhere: [
        // other languages live on their own servers
        for (final s in _servers)
          if (s.audio != null &&
              (_sources.isEmpty || _sources[_source].server != s.name) &&
              s.audio!.toLowerCase() != _playingLink?.audio?.toLowerCase() &&
              _servers.where((x) => x.audio == s.audio && _stateOf(x.name) != _Srv.dead).firstOrNull == s)
            MenuAudio(title: s.audio!, detail: 'Dubbed · switches to ${s.name}', onTap: () => _pickNamed(s.name)),
        // on an anime dub: back to the original
        if (widget.anime != null && _sources.isNotEmpty && _sources[_source].audio != null)
          for (final s in _servers.where((s) => s.audio == null && _stateOf(s.name) != _Srv.dead).take(1))
            MenuAudio(title: 'Japanese', detail: 'Original audio · switches to ${s.name}', onTap: () => _pickNamed(s.name)),
      ],
      // (none of it on an LG TV: the sound is the TV's own to decode or pass on, see _applySound)
      sound: _tvPlayer ? const [] : [
        MenuStepper(
          title: 'Audio sync',
          detail: 'Fixes lip-sync · + plays the sound later',
          label: audioDelayLabel(AppSettings.audioDelayMs.value),
          changed: AppSettings.audioDelayMs.value != 0,
          onMinus: () => _nudgeDelay(-50),
          onPlus: () => _nudgeDelay(50),
          onReset: () => AppSettings.audioDelayMs.set(0),
        ),
        MenuChoice<String>(
          title: 'Channels',
          detail: 'Stereo folds surround down for headphones and TV speakers',
          // (Media3 has no 5.1 limit: it plays that choice as Original)
          value: _media3 && AppSettings.audioChannels.value == 'surround51' ? 'original' : AppSettings.audioChannels.value,
          options: [const ('original', 'Original'), if (!_media3) const ('surround51', '5.1'), const ('stereo', 'Stereo')],
          onChanged: AppSettings.audioChannels.set,
        ),
        MenuToggle(
          title: 'Volume levelling',
          detail: 'Evens out quiet talk and loud action',
          value: AppSettings.volumeLevelling.value,
          onChanged: AppSettings.volumeLevelling.set,
        ),
        if (!Platform.isIOS)
          MenuToggle(
            title: 'Passthrough',
            detail: 'Sends Dolby and DTS, Atmos too, untouched to a TV or receiver that takes them · not with levelling, stereo or other speeds',
            value: AppSettings.audioPassthrough.value,
            onChanged: AppSettings.audioPassthrough.set,
          ),
      ],
    ),
    _Tab.subtitles => SubtitlesPane(
      fit: fit,
      offset: _subOffset,
      tracks: [..._builtIn, ..._subtitleTracks],
      loading: _subsLoading,
      active: _activeSubTrack,
      art: widget.media.backdrop('w780'),
      onTrack: (t) {
        if (_follower) _ownSubs = true; // anyone can pick their own; the host's stop applying
        _subsChosen = true;
        _setSubtitleTrack(t);
      },
      onSync: _openSync,
      autoSync: AppSettings.autoSyncSubtitles.value,
      autoSyncNote: _autoSyncNote,
      onAutoSync: AppSettings.autoSyncSubtitles.set,
    ),
    _Tab.speed => SpeedPane(
      speeds: [for (final s in _speeds) (s, _speedLabel(s))],
      more: [for (final s in _moreSpeeds) (s, _speedLabel(s))],
      value: _speed,
      position: _position,
      duration: _duration,
      onChanged: (s) {
        if (_follower) return _hostOnly();
        _set(() => _speed = s);
        _player.setRate(s);
        _partyReport();
      },
    ),
    _Tab.more => MorePane(
      sections: [
        ('PICTURE', [
          MenuChoice<PictureShape>(
            title: 'Aspect ratio',
            detail: 'Fill crops it to the screen, Stretch pulls it to it. 16:9, 4:3 and 21:9 last until the player closes',
            value: _shape,
            options: [for (final s in PictureShape.values) (s, s.label)],
            onChanged: _setShape,
          ),
          MenuStepper(
            title: 'Zoom',
            detail: 'Crop the black bars, or shrink the picture',
            label: '$_zoom%',
            changed: _zoom != 100,
            onMinus: () => _setZoom(_zoom - 5),
            onPlus: () => _setZoom(_zoom + 5),
            onReset: () => _setZoom(100),
          ),
          // (ambient lighting and upscaling are mpv shaders: not offered on a Media3 player or
          // an LG TV's)
          if (!_notMpv)
            MenuToggle(
              title: 'Ambient lighting',
              detail: 'Fills the black bars with a soft glow of the picture',
              value: AppSettings.ambientLight.value,
              onChanged: (on) {
                AppSettings.ambientLight.set(on);
                // (it glows in the black bars of a picture shown whole)
                if (on && _shape != PictureShape.fit) _setShape(PictureShape.fit);
              },
            ),
        ]),
        if (!_notMpv)
          ('UPSCALING', [
            // (on a TV only the ones its graphics chip runs smoothly: see Upscaler.offered)
            for (final u in pz.Upscaler.offered)
              MenuRow(title: u.label, detail: u.detail, selected: pz.Upscaler.chosen(AppSettings.upscaler.value).id == u.id, start: false, onTap: () => AppSettings.upscaler.set(u.id)),
          ]),
        if (!widget.party)
          ('SLEEP TIMER', [
            MenuChoice<int>(
              title: _sleepTitle,
              value: _sleepMinutes ?? 0,
              options: const [(0, 'Off'), (15, '15m'), (30, '30m'), (60, '1h'), (90, '1½h'), (-1, 'Episode')],
              onChanged: _setSleep,
            ),
          ]),
        ('DISPLAY', [
          // (an LG TV says it is Linux; its player and panel do HDR by themselves)
          if ((Platform.isWindows || Platform.isLinux) && !_tvPlayer)
            MenuToggle(
              title: 'HDR',
              detail: 'Real HDR on an HDR screen · off maps it to SDR',
              value: AppSettings.hdrOutput.value,
              onChanged: AppSettings.hdrOutput.set,
            ),
          if (Platform.isWindows || Platform.isAndroid)
            MenuToggle(
              title: 'Match refresh rate',
              detail: Platform.isWindows ? "Switches the screen to the video's frame rate in full screen" : "Switches the screen to the video's frame rate",
              value: AppSettings.matchRefreshRate.value,
              onChanged: (on) {
                AppSettings.matchRefreshRate.set(on);
                _set(() {});
                if (on) {
                  _displayTried = false;
                  unawaited(_maybeMatchDisplay());
                } else {
                  unawaited(_display.restore());
                }
              },
            ),
        ]),
        ('OPEN', [
          if (_pipOk) MenuRow(title: 'Picture-in-picture', detail: 'Keep watching in a small window', chevron: true, onTap: _enterPip),
          if (_canDownload)
            MenuRow(
              title: 'Download',
              detail: 'Saves it to this device · see Downloads',
              onTap: _download,
            ),
          if (_canCopyLink)
            MenuRow(
              title: 'Copy link',
              // (a portal's address has its sign-in in it: said here, before it is pasted somewhere)
              detail: _linkIsLocal
                  ? 'Plays on this device only, while VyseTV stays open'
                  : (widget.server is IptvPlayback ? "The stream address · it holds your portal's sign-in" : 'The stream address, to paste into another app'),
              onTap: _copyLink,
            ),
          // not in a watch party: another app would be handed the room's link
          if (!widget.party)
            for (final p in _externals)
              MenuRow(title: 'Open in ${p.name}', detail: 'From where you are · VyseTV pauses', chevron: true, onTap: () => _openExternal(p)),
        ]),
        ('THIS VIDEO', [
          MenuRow(
            title: 'Stream info',
            detail: 'What is playing, and a card for reporting a problem',
            chevron: true,
            start: false,
            onTap: () => _set(() => _tab = _Tab.info),
          ),
        ]),
      ],
    ),
    // (in the card it is reached from More, and goes back to it; a TV has a key for it)
    _Tab.info => InfoPane(report: _card.report, onRefresh: () => unawaited(_refreshReport()), onBack: tvMenus ? null : () => _set(() => _tab = _Tab.more)),
  };
}
