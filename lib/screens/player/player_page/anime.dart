part of '../player_page.dart';

/// Anime: its servers, the links they find, and the next episode.
extension _PlayerAnime on _PlayerPageState {
  /// The servers on offer: the anime ones for anime, the film ones otherwise.
  List<({String name, String? audio, String? note})> get _servers => widget.server != null
      ? [(name: widget.server!.label, audio: null, note: widget.server!.note)]
      : _pick != null
      ? [
          (
            name: _pick!.stream.addon.name,
            audio: null,
            note: [?_pick!.stream.source, ?_pick!.stream.hdr, ?_pick!.stream.sizeLabel, if (_pick!.stream.cached) 'cached'].join(' · '),
          ),
        ]
      : widget.anime != null
      ? [for (final s in animeServersFor(widget.anime!.anime)) (name: s.name, audio: s.audio, note: s.note)]
      // films: Movy's servers, for the dubbed-audio rows (the Sources menu has its own pane)
      : [
          for (final l in _session?.links ?? const <FilmLink>[])
            if (l.source.scraper == null && l.state != FilmState.dead) (name: l.name, audio: l.audio, note: null),
        ];

  bool get _films => widget.server == null && _pick == null && widget.anime == null;

  /// How far a server got, for the Sources list: an anime server's from this episode's session.
  _Srv? _stateOf(String server) => switch (_anime?.stateOf(server)) {
    FilmState.trying => _Srv.loading,
    FilmState.ready => _Srv.ready,
    FilmState.dead => _Srv.dead,
    _ => _serverState[server],
  };

  /// The other languages the source that's playing has, each on a link of its own (VidBolt can
  /// have twenty): one row per language, on the first of its links that hasn't failed. Movy's
  /// dubbed servers have their own rows.
  List<MenuAudio> get _linkLanguages {
    final now = _playingLink, session = _session;
    if (!_films || now == null || session == null || now.source.scraper == null) return const [];
    final seen = <String>{?now.audio?.toLowerCase()};
    return [
      for (final l in session.links)
        if (l.source == now.source && l != now && l.audio != null && l.state != FilmState.dead && seen.add(l.audio!.toLowerCase()))
          MenuAudio(
            title: audioLabel(l.audio!),
            detail: [l.name, if (l.quality.isNotEmpty) l.quality, ?l.format].join(' · '),
            onTap: () => _tapLink(l),
          ),
    ];
  }

  /// While the first link is being found: which source it's on.
  String? get _searchNote {
    final session = _session;
    if (!_loadingSources || !_films || session == null) return null;
    final list = session.sources;
    for (var i = 0; i < list.length; i++) {
      final s = list[i];
      final l = s.links.where((l) => l.state == FilmState.trying).firstOrNull;
      if (s.state == FilmState.trying || l != null) {
        return 'Trying ${s.hasServers && l != null ? l.name : s.source.name}  ·  ${i + 1} of ${list.length}';
      }
    }
    return null;
  }

  /// Anime: the anime servers in order, each with a 2.5 s head start, as for films (the order:
  /// [AnimeSession.order]). Subtitles and skip times come with whichever stream plays.
  Future<void> _loadAnime(int id) async {
    _fetchAddonSubs(id);
    final found = (await _anime!.firstHit(audio: AppSettings.animeAudio.value, stop: () => !mounted || id != _loadId || _userPicked))?.source;
    if (!mounted || id != _loadId || _userPicked) return;
    if (found == null) {
      _set(() {
        _loadingSources = false;
        _subsLoading = false;
        _error = 'No sources found';
      });
      return;
    }
    _set(() {
      _loadingSources = false;
      _source = _sources.indexOf(found);
    });
    await _playSource(found, at: _resumeAt);
    _useAnimeExtras(found, id);
  }

  /// An anime server answered: its stream joins the sources, and its subtitles the menu (a newly
  /// resolved source may carry subtitles the playing one doesn't).
  void _animeFound(AnimeStream found, int id) {
    if (!mounted || id != _loadId) return;
    _set(() => _sources.add(found.source));
    if (found.subtitles.isNotEmpty && _source >= 0 && _source < _sources.length) _useAnimeExtras(_sources[_source], id);
  }

  /// The skip times from the playing source, and subtitles aggregated from every resolved source
  /// (so you always get the full subtitle menu, whichever server is playing the video).
  void _useAnimeExtras(StreamSource src, int id) {
    final a = _anime;
    if (!mounted || id != _loadId || a == null) return;
    final s = a.streamOn(src.server); // null for a source picked from your addons
    if (s != null) _set(() => _segments = s.segments);
    a.sweepSubtitles(); // once per episode: their tracks join the menu without anyone opening them
    // (the sites' last: the servers' own are timed to the video playing; these fill in languages)
    _loadSubtitles(id, a.subtitlesFor(src.server, also: [..._addonSubs, ..._siteSubs]));
  }

  Future<void> _pickAnime(AnimeServer server) async {
    final anime = _anime;
    if (anime == null || anime.stateOf(server.name) == FilmState.trying) return;
    final id = _loadId;
    _userPicked = true;
    AppSettings.animeAudio.set(server.audio ?? ''); // the next episode starts in the same language
    final found = (await anime.resolve(server))?.source;
    if (!mounted || id != _loadId) return;
    if (found == null) {
      showToast(
        context,
        Text("${server.name} doesn't have this one", style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        icon: Icons.error_outline_rounded,
      );
      return;
    }
    final i = _sources.indexOf(found);
    if (_loadingSources) {
      _set(() {
        _loadingSources = false;
        _error = null;
        _source = i;
      });
      await _playSource(found, at: _resumeAt);
      _useAnimeExtras(found, id);
    } else {
      _pickSource(i);
    }
  }

  /// A server picked from the Sources list or a dubbed audio row, by name.
  void _pickNamed(String name) {
    if (widget.anime != null) {
      final s = animeServers.where((x) => x.name == name).firstOrNull;
      if (s != null) _pickAnime(s);
    } else {
      final l = _session?.links.where((x) => x.source.scraper == null && x.name == name).firstOrNull;
      if (l != null) _tapLink(l);
    }
  }

  /// The next anime episode, while there is one out.
  void _animeNext() {
    final t = widget.anime!, ep = _ep;
    final n = (ep?.number ?? 1) + 1;
    if (ep == null || (t.episodes != null && n > t.episodes!)) {
      showToast(context, const Text("That's the latest episode", style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.check_rounded);
      return;
    }
    _saveProgress();
    _switch('Loading E$n', () {
      _ep = PlayerEpisode(season: 0, number: n, name: t.names[n]);
      _upNext = null;
      _episodes = false;
      _subOffset = 0;
    });
    _poke();
    _nextPressed = true;
    _loadAndPlay();
    _partyReport(position: Duration.zero);
  }
}
