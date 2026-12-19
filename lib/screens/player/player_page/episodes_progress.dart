part of '../player_page.dart';

/// Up next, skipping intros and credits, the next and previous episode, saving progress and what Discord shows.
extension _PlayerEpisodesProgress on _PlayerPageState {
  /// Finds the next episode ahead of time; the card itself waits for the end of this one.
  void _scheduleUpNext() {
    _nextInfo = null;
    _crossNext = null;
    _nextLabel = null;
    _upNextDismissed = false;
    _endDismissed = false;
    _atEnd = false;
    final store = _store, ep = _ep;
    final id = ++_nextId;
    if (store != null && ep != null) {
      store.after(ep).then((next) {
        // (the watch order's answer, when there is one, wins)
        if (mounted && _nextId == id && _nextInfo == null && next != null && !next.upcoming) _nextInfo = next;
      }, onError: (Object _) {});
    }
    _scheduleInOrder(id, ep);
  }

  /// For a show with films or specials (or one of its films), with Autoplay next on Next in
  /// watch order (Settings › Playback): what comes next in the story, an OVA, a special, a film
  /// or the next episode. A film (or, from a film, an episode) plays in a player of its own, in
  /// place of this one. The card names it ("UP NEXT · FILM", "Ash Road").
  void _scheduleInOrder(int id, PlayerEpisode? ep) {
    if (widget.server != null || widget.anime != null || widget.party || widget.mini || widget.media.isAddon || widget.media.anime) return;
    final Media show;
    final EpisodeStore store;
    Media? film;
    if (widget.media.isTv) {
      if (ep == null || _store == null) return;
      show = widget.media;
      store = _store;
    } else {
      final s = ShowExtras.showOf(widget.media);
      if (s == null) return;
      show = s;
      film = widget.media;
      store = EpisodeStore(s);
    }
    nextInWatchOrder(show, store, season: ep?.season, number: ep?.number, film: film).then((u) {
      if (!mounted || _nextId != id || u == null) return;
      if (u.film case final f?) {
        _crossNext = (media: f, episode: null);
        _nextLabel = 'UP NEXT  ·  FILM';
        _nextInfo = EpisodeInfo(0, 0, f.title, f.overview, null, null, null);
        return;
      }
      final e = u.episode!;
      if (film != null) _crossNext = (media: show, episode: e);
      _nextLabel = e.season == 0 ? 'UP NEXT  ·  ${ShowExtra.specialKind(e.name).label.toUpperCase()}' : null;
      _nextInfo = e;
    }, onError: (Object _) {});
  }

  /// The card shows for the last stretch of the episode, where the credits usually roll:
  /// 4% of its length, kept between 30 and 90 seconds. Seeking back before that hides it.
  /// Which skippable part is playing. Show credits hand over to the up-next card instead.
  void _checkSegment(Duration p) {
    final d = _duration.value;
    if (d <= Duration.zero) return;
    Segment? now;
    for (final s in _segments) {
      if (_segDismissed.contains(s) || !s.covers(p, d) || !skipOffered(s.kind)) continue;
      if (s.kind == SegmentKind.credits && widget.media.isTv && _nextInfo != null) continue;
      now = s;
      break;
    }
    if (now != _segNow && mounted) _set(() => _segNow = now);
    // Skip automatically (Account > Playback): the ticked parts go by with no press, but for
    // credits that run to a film's very end, which would close the player.
    if (now != null && AppSettings.autoSkip.value && !_follower) {
      final end = now.end;
      final closes = end == null || end >= d - const Duration(seconds: 2);
      if (!closes) {
        _skipSegment();
        if (mounted) showToast(context, Text('Skipped ${now.kind.name}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.fast_forward_rounded);
      }
    }
  }

  void _skipSegment() {
    final s = _segNow;
    if (s == null) return;
    _set(() {
      _segDismissed.add(s);
      _segNow = null;
    });
    final end = s.end;
    if (end == null || end >= _duration.value - const Duration(seconds: 2)) {
      // credits that run to the very end: the film is done
      if (s.kind == SegmentKind.credits && !widget.media.isTv && !widget.embedded) _leave();
      return;
    }
    _seek(end);
  }

  /// The next episode is offered in two places. Over the credits, as their skip button, unless
  /// that button is off (Account > Playback > Skip buttons): then the credits play with nothing
  /// over them. And at the end: with Auto next episode on, the card counts down over the
  /// episode's last seconds (Account's Countdown, "Before the end", Didi 2026-12-17) and plays
  /// the next one as this one ends.
  void _checkUpNext(Duration p) {
    if (_follower) return; // the host moves everyone on
    final next = _nextInfo, d = _duration.value;
    if (next == null || d <= Duration.zero || _seekTarget != null) return;
    final ended = _atEnd || p >= d - (_autoNext ? upNextWait : const Duration(seconds: 1));
    // TheIntroDB's credits start when it has one; otherwise the last 4% (30-90s)
    final credits = _segments.where((s) => s.kind == SegmentKind.credits && s.start > d * .5).lastOrNull;
    final lead = Duration(milliseconds: (d.inMilliseconds * .04).round().clamp(30000, 90000));
    final inCredits = skipOffered(SegmentKind.credits) && (credits != null ? p >= credits.start : p >= d - lead);
    final show = ended && _autoNext ? !_endDismissed : inCredits && !_upNextDismissed;
    if (!ended && !inCredits) {
      // back before the credits: offered again when they come round
      _upNextDismissed = false;
      _endDismissed = false;
    }
    final card = show ? next : null;
    final atEnd = show && ended && _autoNext;
    if (!identical(card, _upNext) || atEnd != _upNextAtEnd) {
      _set(() {
        _upNext = card;
        _upNextAtEnd = atEnd;
      });
    }
  }

  /// Switches to episode [e]. [next]: it was asked for with the Next button or the Up next
  /// card, which is when "Autoplay the best source" chooses the source; an episode picked in
  /// the list stays with the source you have.
  void _goTo(EpisodeInfo e, {bool next = false}) {
    if (_follower) return _hostOnly();
    final cross = _crossNext;
    if (cross != null && identical(e, _nextInfo)) return _crossTo(cross.media, cross.episode);
    _saveProgress();
    _switch('Loading ${episodeLabel(e.season, e.number)}', () {
      _ep = e.toPlayer();
      _upNext = null;
      _episodes = false;
      _subOffset = 0;
    });
    _scheduleUpNext();
    _poke();
    _nextPressed = next;
    _loadAndPlay();
    _partyReport(position: Duration.zero);
  }

  /// Next in watch order is a film, or (from a film) an episode: this player gives way to one
  /// for it.
  void _crossTo(Media media, EpisodeInfo? episode) {
    _saveProgress();
    final root = Navigator.of(context, rootNavigator: true).context;
    _set(() => _upNext = null);
    _leave();
    openPlayer(root, media, episode: episode?.toPlayer());
  }

  Future<void> _playNext() async {
    if (_follower) return _hostOnly();
    if (widget.anime != null && _store == null) return _animeNext();
    final store = _store, ep = _ep;
    if (store == null || ep == null) return;
    final next = await store.after(ep).catchError((Object _) => null);
    if (!mounted) return;
    if (next == null || next.upcoming) {
      showToast(context, const Text("That's the latest episode", style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.check_rounded);
    } else {
      _goTo(next, next: true);
    }
  }

  /// The episode before this one (Previous episode, P): from a season's first episode, the last
  /// of the season before.
  Future<void> _playPrevious() async {
    if (_follower) return _hostOnly();
    final store = _store, ep = _ep;
    if (store == null || ep == null) return;
    final prev = await store.before(ep).catchError((Object _) => null);
    if (!mounted) return;
    if (prev == null) {
      showToast(context, const Text("That's the first episode", style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.first_page_rounded);
    } else {
      _goTo(prev);
    }
  }

  /// For the home page's Continue watching row.
  /// Simkl follows what's playing here: start, pause and stop, as they happen.
  void _track({bool? playing}) {
    if (widget.server != null) return; // your server keeps track itself
    final d = _duration.value;
    if (!_started || d <= Duration.zero) return;
    final ep = _ep;
    TrackerHub.playback(
      this,
      MediaRef.playing(widget.media, anime: widget.anime?.anime, season: ep?.season, episode: ep?.number),
      playing: playing ?? _playing,
      position: _position.value,
      duration: d,
    );
  }

  /// Your Discord status, on a computer: what's on, which episode, where, and whether it's
  /// paused (data/discord). Told on play and pause, a landed seek, and with every save.
  void _discord() {
    if (!DiscordStatus.here || !mounted || !_started) return;
    final m = widget.media, ep = _ep, server = widget.server != null;
    // (your own server's pictures and pages are its own: only TMDB's are shown for them)
    final tmdbPoster = !(m.posterPath ?? 'http').startsWith('http');
    DiscordStatus.video.show(
      this,
      NowWatching(
        title: m.title,
        year: m.year,
        image: server && !tmdbPoster ? null : discordImage(m.poster('w500')),
        link: server || !m.tmdbKnown && !m.anime ? null : m.tmdbUrl,
        show: m.isTv && ep != null,
        anime: m.anime || widget.anime != null,
        // AniList's 18+ mark; an anime played without its details only when adult titles were never allowed
        adult: widget.anime?.anime.isAdult ?? (m.anime && AppSettings.animeAdult.value),
        season: ep?.season,
        episode: ep?.number,
        episodeName: ep?.name,
        position: _position.value,
        duration: _duration.value,
        paused: !_playing,
        watchParty: widget.party,
        at: DateTime.now(),
      ),
    );
  }

  void _saveProgress() {
    _discord();
    if (!_started || _sources.isEmpty) return;
    final d = _duration.value;
    if (d <= Duration.zero) return;
    final server = widget.server;
    if (server != null) {
      server.progress(_position.value, d, paused: !_playing);
      _savedAt = DateTime.now();
      return;
    }
    final ep = _ep;
    final m = widget.media;
    WatchProgress.record(
      widget.media,
      position: _position.value,
      duration: d,
      season: ep?.season,
      episode: ep?.number,
      episodeName: ep?.name,
      subtitle: _subMemo,
      subDelay: _subMemo == null ? 0 : _subOffset,
      server: _films ? _playingLink?.partyKey : null,
    );
    _savedAt = DateTime.now();
    // an anime episode (or film) watched to VyseTV's "finished" point: AniList
    // hear about it
    final anime = widget.anime;
    final n = ep?.number ?? (anime?.anime.isMovie == true ? 1 : null);
    if (anime != null && n != null && _position.value.inMilliseconds >= d.inMilliseconds * WatchProgress.finishedAt) {
      TrackerHub.animeEpisodeFinished(anime.anime, n);
    }
    _track();
    if (widget.anime != null) {
      // not a TMDB title: Party shows its name and episode, no TMDB poster
      PartyPresence.watching(title: m.title, tv: m.isTv, episode: ep?.number);
      return;
    }
    // "Watching …" in Party (only changes reach the server)
    PartyPresence.watching(title: m.title, tv: m.isTv, season: ep?.season, episode: ep?.number, poster: m.posterPath, tmdbId: m.id);
  }
}
