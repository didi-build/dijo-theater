part of 'account_tv.dart';

// The Account screen's pages, as locked (design/settings-locked-spec.md, Didi 2026-12-17).
// "Your settings" (Playback, Subtitles) are the profile's own; "App" (Behavior, Sources, About)
// are this TV's, shared by everyone on it.

// ───────────────────────── Playback ─────────────────────────

/// "What matters most": the start quality (AppSettings.preferredQuality).
const _qualities = ['best', 'auto', '720'];

String _qualityName(String q) => switch (q) {
      'best' => 'Picture',
      '720' => 'Smooth',
      _ => 'Balanced',
    };

String _qualityNote(String q) => switch (q) {
      'best' => 'The sharpest picture, even if it takes longer to start',
      '720' => 'Starts fast and never stops, even if the picture is softer',
      _ => 'Picks the best picture that plays without stopping',
    };

/// The skip buttons the page offers (Preview keeps its own setting, untouched here).
const _skipParts = [SegmentKind.intro, SegmentKind.recap, SegmentKind.credits];

String _skipName(SegmentKind k) => switch (k) {
      SegmentKind.intro => 'Intro',
      SegmentKind.recap => 'Recap',
      SegmentKind.credits => 'Credits',
      _ => k.name,
    };

/// The DNS services (EncryptedDns, data/net.dart).
const _dnsServices = [EncryptedDns.cloudflare, EncryptedDns.google, EncryptedDns.quad9];

String get _dnsMode => AppSettings.dns.value.isEmpty ? 'Auto' : 'Always on';

String get _engineName => switch (AppSettings.playerEngine.value) {
      PlayerEngine.media3 => 'Media3',
      PlayerEngine.mpv => 'mpv',
      _ => 'Auto',
    };

class _PlaybackPage extends StatelessWidget {
  const _PlaybackPage({required this.open, required this.networkRow, required this.engineRow});

  /// Opens Network or Player engine (on this page, in its place).
  final ValueChanged<_Page> open;

  /// The rows that open them, for Back to land on.
  final FocusNode networkRow, engineRow;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([
          AppSettings.preferredQuality,
          AppSettings.audioLanguage,
          AppSettings.skipButtonsOff,
          AppSettings.autoSkip,
          AppSettings.seekSeconds,
          AppSettings.videoBrightness,
          AppSettings.autoNext,
          AppSettings.autoNextSeconds,
          AppSettings.nextInWatchOrder,
          AppSettings.dns,
          AppSettings.playerEngine,
        ]),
        builder: (context, _) {
          final q = _qualities.contains(AppSettings.preferredQuality.value) ? AppSettings.preferredQuality.value : 'auto';
          final off = AppSettings.skipButtonsOff.value.split(',').where((s) => s.isNotEmpty).toSet();
          final anySkip = _skipParts.any((k) => !off.contains(k.name));
          void flip(SegmentKind k) {
            final next = {...off};
            if (!next.remove(k.name)) next.add(k.name);
            AppSettings.skipButtonsOff.set([for (final x in SegmentKind.values) if (next.contains(x.name)) x.name].join(','));
          }

          final audio = AppSettings.audioLanguage.value;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8 * lockedU(context), children: [
            const _Section('Quality and sound'),
            _Row(
              title: 'What matters most',
              subtitle: _qualityNote(q),
              trailing: _Options<String>(values: _qualities, picked: (v) => v == q, label: _qualityName, onPick: AppSettings.preferredQuality.set),
            ),
            _Row(
              title: 'Audio language',
              subtitle: 'Plays in this language when the film has it, otherwise its own',
              trailing: _More(audio.isEmpty ? 'Its own' : audio),
              onTap: () async {
                final v = await _pickFrom<String>(context, title: 'Audio language', values: const ['', ...subtitleLanguages], current: audio, label: (l) => l.isEmpty ? "The film's own" : l);
                if (v != null) AppSettings.audioLanguage.set(v);
              },
            ),
            const _Section('In the player'),
            _Pair(
              flex: 1.9,
              hidden: !anySkip,
              _Row(
                title: 'Skip buttons',
                subtitle: 'Parts that get a Skip button',
                trailing: DpadRail(
                  child: Row(mainAxisSize: MainAxisSize.min, spacing: 6 * lockedU(context), children: [
                    for (final k in _skipParts) _Pill(label: _skipName(k), on: !off.contains(k.name), onTap: () => flip(k)),
                  ]),
                ),
              ),
              _SwitchRow(title: 'Skip automatically', subtitle: 'No press needed', value: AppSettings.autoSkip.value, onChanged: AppSettings.autoSkip.set),
            ),
            _Row(
              title: 'Seek amount',
              subtitle: 'Each press of ← or →',
              trailing: _Options<int>(values: const [10, 15, 30], picked: (v) => v == AppSettings.seekSeconds.value, label: (v) => '${v}s', onPick: AppSettings.seekSeconds.set),
            ),
            _Row(
              title: 'Brightness',
              subtitle: '100% is the video as it is',
              trailing: _Options<int>(values: const [85, 100, 115, 130], picked: (v) => v == AppSettings.videoBrightness.value, label: (v) => '$v%', onPick: AppSettings.videoBrightness.set),
            ),
            const _Section('TV shows'),
            _Pair(
              flex: 1.15,
              hidden: !AppSettings.autoNext.value,
              _SwitchRow(
                title: 'Auto next episode',
                subtitle: AppSettings.autoNext.value ? 'Near the end, a countdown plays the next one' : 'A Next episode card shows over the credits',
                value: AppSettings.autoNext.value,
                onChanged: AppSettings.autoNext.set,
              ),
              _Row(
                title: 'Countdown',
                subtitle: 'Before the end',
                trailing: _Options<int>(values: const [5, 10, 15], picked: (v) => v == AppSettings.autoNextSeconds.value, label: (v) => '${v}s', onPick: AppSettings.autoNextSeconds.set),
              ),
            ),
            // (only with Auto next episode on: else a gap, nothing moves, as Countdown)
            Visibility(
              visible: AppSettings.autoNext.value,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: _Row(
                title: 'Autoplay next',
                badge: 'NEW',
                subtitle: 'For shows with films or specials',
                trailing: _Options<bool>(
                  values: const [false, true],
                  picked: (v) => v == AppSettings.nextInWatchOrder.value,
                  label: (v) => v ? 'Next in watch order' : 'Next episode',
                  onPick: AppSettings.nextInWatchOrder.set,
                ),
              ),
            ),
            const _Section('Advanced'),
            _Pair(
              _Row(title: 'Network', subtitle: 'Encrypted DNS', focusNode: networkRow, trailing: _More(_dnsMode), onTap: () => open(_Page.network)),
              _Row(title: 'Player engine', subtitle: 'Video decoding', focusNode: engineRow, trailing: _More(_engineName), onTap: () => open(_Page.engine)),
            ),
          ]);
        },
      );
}

/// Playback > Network: Encrypted DNS.
class _NetworkPage extends StatelessWidget {
  const _NetworkPage();

  Future<void> _custom(BuildContext context) async {
    final saved = await showDialog<bool>(context: context, builder: (_) => const DnsAddressDialog());
    if (saved == true) _setService(EncryptedDns.custom);
  }

  /// The service: in force now with Always on; with Auto, what lookups fall back to.
  static void _setService(String s) {
    AppSettings.dnsService.set(s);
    if (AppSettings.dns.value.isNotEmpty) AppSettings.dns.set(s);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([AppSettings.dns, AppSettings.dnsService, AppSettings.dnsUrl]),
        builder: (context, _) {
          final always = AppSettings.dns.value.isNotEmpty;
          final service = AppSettings.dnsService.value;
          final custom = EncryptedDns.parseAddress(AppSettings.dnsUrl.value);
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8 * lockedU(context), children: [
            const _Note('When sources won’t load on one internet connection, the app can look up sites through a private, encrypted service, so the provider can’t block them.'),
            _Row(
              title: 'Encrypted DNS',
              subtitle: always ? 'Every lookup goes through the service below. A little slower to connect' : 'Your network first. If it blocks a site, the app switches to the service below',
              trailing: _Options<bool>(
                values: const [false, true],
                picked: (v) => v == always,
                label: (v) => v ? 'Always on' : 'Auto',
                onPick: (v) => AppSettings.dns.set(v ? service : ''),
              ),
            ),
            _Row(
              title: 'Service',
              subtitle: 'Who answers the lookups',
              trailing: _Options<String>(values: _dnsServices, picked: (v) => v == service, label: (v) => EncryptedDns.label(v).split(' ').first, onPick: _setService),
            ),
            _Row(
              title: 'Custom DNS address',
              subtitle: 'Another DNS-over-HTTPS service, if you use one',
              trailing: _More(service == EncryptedDns.custom && custom != null ? custom.host : 'None'),
              onTap: () => _custom(context),
            ),
          ]);
        },
      );
}

/// Playback > Player engine.
class _EnginePage extends StatelessWidget {
  const _EnginePage();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([AppSettings.playerEngine, AppSettings.mpvHandOver, AppSettings.videoDecoding]),
        builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8 * lockedU(context), children: [
          const _Note('Which built-in player runs the video, and what to try when a video won’t play. Most people never need to change these.'),
          _Row(
            title: 'Engine',
            subtitle: 'Which player runs the video',
            trailing: _Options<String>(
              values: const ['', PlayerEngine.media3, PlayerEngine.mpv],
              picked: (v) => v == (const [PlayerEngine.media3, PlayerEngine.mpv].contains(AppSettings.playerEngine.value) ? AppSettings.playerEngine.value : ''),
              label: (v) => switch (v) {
                PlayerEngine.media3 => 'Media3',
                PlayerEngine.mpv => 'mpv',
                _ => 'Auto',
              },
              onPick: AppSettings.playerEngine.set,
            ),
          ),
          _settingSwitch(AppSettings.mpvHandOver, 'Fall back to mpv', 'When a video won’t play, mpv carries on from the same spot'),
          _Row(
            title: 'Video decoding',
            subtitle: 'Applies from the next video',
            trailing: _Options<String>(
              values: PlayerEngine.decodings,
              picked: (v) => v == PlayerEngine.videoDecoding,
              label: PlayerEngine.decodingLabel,
              onPick: PlayerEngine.chooseVideoDecoding,
            ),
          ),
        ]),
      );
}

// ───────────────────────── Subtitles ─────────────────────────

void _setSubtitleMode(String m) {
  AppSettings.subtitleMode.set(m);
  AppSettings.autoSubtitles.set(m != 'off');
}

/// The caption sizes, small to large (on a TV; a phone's are smaller).
List<int> get _captionSizes => PlatformDetector.isTV() ? const [36, 44, 56] : const [22, 28, 36];

/// The caption fonts: the bundled sans (''), a serif and a mono that every Android has.
const _captionFonts = ['', 'Noto Serif', 'Droid Sans Mono'];
const _captionFontPreview = {'': null, 'Noto Serif': 'serif', 'Droid Sans Mono': 'monospace'};
const _captionColors = [0xFFFFFFFF, 0xFFFFE14A];
const _captionBoxes = [0, 50, 100];

/// The live preview above the page: the caption as the player draws it now.
class _CaptionPreview extends StatelessWidget {
  const _CaptionPreview();

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return ListenableBuilder(
      listenable: Listenable.merge(SubtitleStyle.settings),
      builder: (context, _) {
        final size = AppSettings.subtitleSize.value / 44 * 22;
        final box = AppSettings.subtitleBackground.value;
        final outline = AppSettings.subtitleOutline.value > 0;
        final top = AppSettings.subtitleTop.value;
        final font = AppSettings.subtitleFont.value;
        final caption = Container(
          padding: EdgeInsets.symmetric(horizontal: 8 * u, vertical: 2 * u),
          decoration: box == 0 ? null : BoxDecoration(color: Colors.black.withValues(alpha: box / 100), borderRadius: BorderRadius.circular(4 * u)),
          child: Text(
            'I never said that. You said that.',
            style: TextStyle(
              fontFamily: _captionFontPreview[font] ?? brandTitleFont,
              fontSize: size * u,
              fontWeight: AppSettings.subtitleBold.value ? FontWeight.w800 : FontWeight.w600,
              height: 1.3,
              color: Color(AppSettings.subtitleColor.value),
              shadows: outline ? [for (var i = 0; i < 2; i++) Shadow(color: Colors.black, blurRadius: 3 * u)] : null,
            ),
          ),
        );
        return Container(
          height: 150 * u,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16 * u),
            gradient: const LinearGradient(begin: Alignment(-.6, -1), end: Alignment(.6, 1), colors: [Color(0xFF3A2A4A), Color(0xFF1B1424), Color(0xFF4A2416)], stops: [0, .55, 1]),
            boxShadow: [BoxShadow(color: sunsetInk.withValues(alpha: .25), blurRadius: 24 * u, offset: Offset(0, 10 * u))],
          ),
          alignment: top ? Alignment.topCenter : Alignment.bottomCenter,
          padding: EdgeInsets.symmetric(vertical: 16 * u),
          child: caption,
        );
      },
    );
  }
}

class _SubtitlesPage extends StatelessWidget {
  const _SubtitlesPage();

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return ListenableBuilder(
      listenable: Listenable.merge([AppSettings.subtitleMode, AppSettings.autoSubtitles, AppSettings.subtitleLanguage, AppSettings.autoSyncSubtitles, ...SubtitleStyle.settings]),
      builder: (context, _) {
        final mode = subtitleMode;
        final sizes = _captionSizes;
        int nearest(List<int> l, int v) => l.reduce((a, b) => (a - v).abs() <= (b - v).abs() ? a : b);
        final size = nearest(sizes, AppSettings.subtitleSize.value);
        final box = nearest(_captionBoxes, AppSettings.subtitleBackground.value);
        final font = _captionFonts.contains(AppSettings.subtitleFont.value) ? AppSettings.subtitleFont.value : null;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8 * u, children: [
          const _Section('Subtitle behavior'),
          _Row(
            title: 'Subtitles by default',
            subtitle: switch (mode) {
              'off' => 'Off until you turn them on in the player',
              'pick' => 'Always in the language you pick, when the film has it',
              _ => 'In the audio’s language. They follow if you switch the audio',
            },
            trailing: _Options<String>(
              values: const ['off', 'audio', 'pick'],
              picked: (v) => v == mode,
              label: (v) => switch (v) {
                'off' => 'Off',
                'audio' => 'Match audio',
                _ => 'Pick a language',
              },
              onPick: _setSubtitleMode,
            ),
          ),
          if (mode == 'pick')
            _Row(
              title: 'Subtitle language',
              subtitle: 'Used when a film has it. Otherwise subtitles stay off',
              trailing: _More(AppSettings.subtitleLanguage.value),
              onTap: () async {
                final v = await _pickFrom<String>(context, title: 'Subtitle language', values: subtitleLanguages, current: AppSettings.subtitleLanguage.value, label: (l) => l);
                if (v != null) AppSettings.subtitleLanguage.set(v);
              },
            ),
          _settingSwitch(AppSettings.autoSyncSubtitles, 'Sync automatically', 'Lines up subtitles that come early or late'),
          const _Section('Caption style'),
          IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8 * u, children: [
              Expanded(
                flex: 3,
                child: _CaptionTile<int>(
                  title: 'Size',
                  values: sizes,
                  picked: (v) => v == size,
                  onPick: AppSettings.subtitleSize.set,
                  picture: (v, u) => _aa(u, size: const [12.0, 16.0, 21.0][sizes.indexOf(v)]),
                ),
              ),
              Expanded(
                flex: 3,
                child: _CaptionTile<String>(
                  title: 'Font',
                  values: _captionFonts,
                  picked: (v) => v == font,
                  onPick: AppSettings.subtitleFont.set,
                  picture: (v, u) => _aa(u, family: _captionFontPreview[v]),
                ),
              ),
              Expanded(
                flex: 2,
                child: _CaptionTile<int>(
                  title: 'Colour',
                  values: _captionColors,
                  picked: (v) => v == AppSettings.subtitleColor.value,
                  onPick: AppSettings.subtitleColor.set,
                  picture: (v, u) => _aa(u, color: Color(v)),
                ),
              ),
            ]),
          ),
          IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8 * u, children: [
              Expanded(
                flex: 3,
                child: _CaptionTile<int>(
                  title: 'Background box',
                  values: _captionBoxes,
                  picked: (v) => v == box,
                  onPick: (v) {
                    AppSettings.subtitleBackground.set(v);
                    AppSettings.subtitleBackColor.set(0xFF000000);
                  },
                  picture: (v, u) => _aa(u, box: v == 0 ? null : Colors.black.withValues(alpha: v / 100), outline: v == 0),
                ),
              ),
              Expanded(
                flex: 2,
                child: _CaptionTile<bool>(
                  title: 'Position',
                  values: const [false, true],
                  picked: (v) => v == AppSettings.subtitleTop.value,
                  onPick: AppSettings.subtitleTop.set,
                  picture: (v, u) => _PositionPicture(top: v),
                ),
              ),
              Expanded(
                flex: 1,
                child: _CaptionTile<bool>(
                  title: 'Bold',
                  values: const [true],
                  picked: (_) => AppSettings.subtitleBold.value,
                  onPick: (_) => AppSettings.subtitleBold.set(!AppSettings.subtitleBold.value),
                  picture: (v, u) => _aa(u, weight: FontWeight.w800),
                ),
              ),
              Expanded(
                flex: 1,
                child: _CaptionTile<bool>(
                  title: 'Outline',
                  values: const [true],
                  picked: (_) => AppSettings.subtitleOutline.value > 0,
                  onPick: (_) => AppSettings.subtitleOutline.set(AppSettings.subtitleOutline.value > 0 ? 0 : AppSettings.subtitleOutline.fallback),
                  picture: (v, u) => _aa(u),
                ),
              ),
            ]),
          ),
          Align(alignment: Alignment.centerRight, child: _Button(label: 'Reset caption style', bare: true, onTap: SubtitleStyle.resetCaption)),
        ]);
      },
    );
  }
}

/// Position's picture: a caption line at the bottom or the top of a little frame.
class _PositionPicture extends StatelessWidget {
  const _PositionPicture({required this.top});
  final bool top;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return Container(
      margin: EdgeInsets.all(7 * u),
      decoration: BoxDecoration(border: Border.all(color: Colors.white.withValues(alpha: .35), width: u), borderRadius: BorderRadius.circular(5 * u)),
      alignment: top ? Alignment.topCenter : Alignment.bottomCenter,
      padding: EdgeInsets.symmetric(vertical: 5 * u),
      child: Container(width: 46 * u, height: 3 * u, decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(2 * u))),
    );
  }
}

// ───────────────────────── Behavior ─────────────────────────

class _BehaviorPage extends StatelessWidget {
  const _BehaviorPage();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([AppSettings.unreleased, AppSettings.contentWarning, Profiles.ask, Gamepad.instance.connected, AppSettings.gamepad]),
        builder: (context, _) {
          final pad = Gamepad.instance.connected.value;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8 * lockedU(context), children: [
            const _Section('What shows'),
            _SwitchRow(
              title: 'Unreleased titles',
              subtitle: 'Show films that aren’t out yet',
              value: AppSettings.unreleased.value == 'show',
              onChanged: (on) => AppSettings.unreleased.set(on ? 'show' : 'browse'),
            ),
            _settingSwitch(AppSettings.contentWarning, 'Content warning', 'A short note before mature titles play'),
            const _Section('When Dijo opens'),
            _SwitchRow(title: 'Ask who’s watching', subtitle: 'Show the profile picker every time', value: Profiles.ask.value, onChanged: Profiles.setAsk),
            const _Section('Controllers'),
            _Row(
              title: 'Game controllers',
              subtitle: 'Use a gamepad as a remote',
              trailing: _More(!AppSettings.gamepad.value ? 'Off' : (pad == null ? 'None connected' : '1 connected')),
              onTap: () => showDialog<void>(context: context, builder: (_) => const Dialog(child: SingleChildScrollView(child: ControllersSection()))),
            ),
          ]);
        },
      );
}

// ───────────────────────── Sources ─────────────────────────

class _SourcesPage extends StatelessWidget {
  const _SourcesPage();

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return ListenableBuilder(
      listenable: Listenable.merge([AppSettings.sourceOrder, AppSettings.sourcesOff]),
      builder: (context, _) {
        final list = orderedFilmSources();
        final onCount = list.where(filmSourceOn).length;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8 * u, children: [
          Padding(
            padding: EdgeInsets.only(bottom: 4 * u),
            child: Row(children: [
              Expanded(
                child: Text('Built-in sources, shared by everyone on this TV. Play tries them in this order.',
                    style: _jakarta(14, FontWeight.w600, u, color: sunsetInk.withValues(alpha: .65), height: 1.4)),
              ),
              SizedBox(width: 16 * u),
              _Button(label: 'Turn all on', bare: true, onTap: () => AppSettings.sourcesOff.set('')),
            ]),
          ),
          for (var r = 0; r < list.length; r += 3)
            Row(spacing: 8 * u, children: [
              for (var c = r; c < r + 3; c++)
                Expanded(
                  child: c < list.length
                      ? _SourceTile(
                          number: c + 1,
                          source: list[c],
                          // (the last one on stays on: with none, nothing would play)
                          locked: onCount == 1 && filmSourceOn(list[c]),
                        )
                      : const SizedBox(),
                ),
            ]),
        ]);
      },
    );
  }
}

class _SourceTile extends StatelessWidget {
  const _SourceTile({required this.number, required this.source, required this.locked});
  final int number;
  final FilmSource source;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    final on = filmSourceOn(source);
    final ink = sunsetInk.withValues(alpha: on ? 1 : .6);
    return Pressable(
      reveal: true,
      focusGlow: false,
      focusColor: Colors.transparent,
      focusRadius: 14 * u,
      tooltip: source.name,
      onTap: () {
        if (filmSourceReady(source) && !locked) setFilmSourceOn(source, !on);
      },
      builder: (context, focused, _) => AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: 54 * u,
        padding: EdgeInsets.symmetric(horizontal: 12 * u),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14 * u),
          color: Colors.white.withValues(alpha: focused ? 1 : (on ? .45 : .27)),
          boxShadow: focused ? lockedGlow(u) : const [],
        ),
        child: Row(spacing: 10 * u, children: [
          Container(
            width: 26 * u,
            height: 26 * u,
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, color: sunsetInk.withValues(alpha: .1)),
            child: Text('$number', style: _jakarta(12, FontWeight.w800, u, color: ink)),
          ),
          Expanded(child: Text(source.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _jakarta(16, FontWeight.w800, u, color: ink))),
          _Switch(on, small: true),
        ]),
      ),
    );
  }
}

// ───────────────────────── About ─────────────────────────

/// The settings Reset my settings puts back: Playback and Subtitles, this profile's.
List<Setting<Object?>> get _mySettings => [
      AppSettings.preferredQuality,
      AppSettings.audioLanguage,
      AppSettings.skipButtonsOff,
      AppSettings.autoSkip,
      AppSettings.seekSeconds,
      AppSettings.videoBrightness,
      AppSettings.autoNext,
      AppSettings.autoNextSeconds,
      AppSettings.nextInWatchOrder,
      AppSettings.subtitleMode,
      AppSettings.autoSubtitles,
      AppSettings.subtitleLanguage,
      AppSettings.autoSyncSubtitles,
      AppSettings.subtitleSize,
      AppSettings.subtitleFont,
      AppSettings.subtitleColor,
      AppSettings.subtitleBackground,
      AppSettings.subtitleBackColor,
      AppSettings.subtitleTop,
      AppSettings.subtitleBold,
      AppSettings.subtitleOutline,
    ];

/// The settings Reset app settings puts back: Behavior, Sources and About, this TV's.
List<Setting<Object?>> get _appSettings => [
      AppSettings.unreleased,
      AppSettings.contentWarning,
      AppSettings.gamepad,
      AppSettings.sourceOrder,
      AppSettings.sourcesOff,
      AppSettings.updateAuto,
      AppSettings.devMode,
      AppSettings.dns,
      AppSettings.dnsService,
      AppSettings.dnsUrl,
      AppSettings.playerEngine,
      AppSettings.mpvHandOver,
      AppSettings.videoDecoding,
    ];

void _reset(List<Setting<Object?>> settings) {
  for (final s in settings) {
    s.set(s.fallback);
  }
}

class _AboutPage extends StatelessWidget {
  const _AboutPage({required this.onCopy});
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final u = lockedU(context);
    return ListenableBuilder(
      listenable: Listenable.merge([Updater.instance, AppSettings.updateAuto, AppSettings.devMode]),
      builder: (context, _) {
        final up = Updater.instance;
        final newer = up.newer;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8 * u, children: [
          const _Section('Dijo Theater'),
          _Pair(
            _Row(
              title: 'Version ${up.current.isEmpty ? '…' : up.current}',
              subtitle: switch (up.stage) {
                UpdateStage.checking => 'Checking…',
                UpdateStage.failed => up.error ?? 'Couldn’t check for updates',
                _ when newer != null => 'Version ${newer.version} is ready',
                UpdateStage.upToDate => 'You’re on the newest version',
                _ => 'Not checked yet',
              },
              trailing: _Button(
                label: newer != null ? 'Update' : 'Check now',
                onTap: () async {
                  if (up.busy) return;
                  if (up.newer == null) await up.check();
                  if (up.newer != null && context.mounted) await showUpdateDialog(context);
                },
              ),
            ),
            _settingSwitch(AppSettings.updateAuto, 'Check automatically', 'When Dijo opens'),
          ),
          _settingSwitch(AppSettings.devMode, 'Developer mode', 'Shows a floating panel with live stats on every screen'),
          const _Section('Danger zone'),
          _Pair(
            _Row(title: 'Copy my settings', subtitle: 'Onto another profile', trailing: _Button(label: 'Copy to…', onTap: onCopy)),
            _ResetRow(title: 'Reset my settings', subtitle: 'Back to how they came', done: 'Done. Your settings are back to how they came', onReset: () => _reset(_mySettings)),
          ),
          _ResetRow(
            title: 'Reset app settings',
            subtitle: 'Behavior, Sources and About, for everyone on this TV',
            done: 'Done. App settings are back to how they came',
            onReset: () {
              _reset(_appSettings);
              Profiles.setAsk(true);
            },
          ),
        ]);
      },
    );
  }
}

/// A reset that takes three presses: "Click 2 more times" (red), "Click 1 more time" (the
/// button turns ember), then it's done.
class _ResetRow extends StatefulWidget {
  const _ResetRow({required this.title, required this.subtitle, required this.done, required this.onReset});
  final String title, subtitle, done;
  final VoidCallback onReset;

  @override
  State<_ResetRow> createState() => _ResetRowState();
}

class _ResetRowState extends State<_ResetRow> {
  int _presses = 0;

  void _press() {
    if (_presses >= 3) return;
    setState(() => _presses++);
    if (_presses == 3) widget.onReset();
  }

  @override
  Widget build(BuildContext context) => _Row(
        title: widget.title,
        subtitle: switch (_presses) {
          1 => 'Click 2 more times to reset',
          2 => 'Click 1 more time to reset',
          3 => widget.done,
          _ => widget.subtitle,
        },
        alert: _presses == 1,
        trailing: _Button(label: _presses == 3 ? 'Done' : 'Reset', strong: _presses == 2, onTap: _press),
      );
}
