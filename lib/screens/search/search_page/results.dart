part of '../search_page.dart';

// The results: the top title, the rows of films, shows, people and studios, and the skeleton and empty states.

class _Results extends StatefulWidget {
  const _Results({super.key, required this.query, required this.onPick});
  final String query;
  final ValueChanged<String> onPick;

  @override
  State<_Results> createState() => _ResultsState();
}

typedef _Found = (List<Media>, List<Media>, List<Person>, List<Studio>, List<(String, List<Media>)>);

class _ResultsState extends State<_Results> {
  late Future<_Found> _all = _load();

  /// TMDB's films, shows, people and studios (while TMDB is on), with what your addons' catalogs
  /// found merged in: their films and shows into TMDB's rows, other kinds (anime, channels…) in
  /// rows of their own. A title both found comes once, as TMDB's.
  Future<_Found> _load() async {
    final feed = HomeFeed.instance;
    final q = widget.query;
    final tmdb = Addons.tmdbOn
        ? (
            feed.searchMedia(q, tv: false),
            feed.searchMedia(q, tv: true),
            feed.searchPeople(q),
            // A studio lookup failing shouldn't sink the whole search.
            feed.searchStudios(q).catchError((Object _) => <Studio>[]),
          ).wait
        : null;
    final addons = MetaAddons.searchable ? MetaAddons.search(q) : Future.value(const <(String, Media)>[]);
    var (movies, shows, people, studios) = (const <Media>[], const <Media>[], const <Person>[], const <Studio>[]);
    Object? failed;
    if (tmdb != null) {
      try {
        (movies, shows, people, studios) = await tmdb;
      } catch (e) {
        failed = e;
      }
    }
    final found = await addons;
    if (failed != null && found.isEmpty) throw failed;
    if (found.isEmpty) return (movies, shows, people, studios, const <(String, List<Media>)>[]);

    final merged = mergeSearchResults(movies, shows, found, labelOf: MetaAddons.typeLabel);
    return (merged.movies, merged.shows, people, studios, merged.others);
  }

  Media? _topResult(List<Media> movies, List<Media> shows, [List<Media> others = const []]) =>
      topSearchResult(widget.query, movies, shows, others);

  @override
  Widget build(BuildContext context) {
    final ff = Layout.of(context);
    final phone = ff == FormFactor.phone;
    final inset = Layout.inset(context);
    final right = phone ? 16.0 : 40.0;
    // (the TV look: TV M3's cards, their titles under them)
    final tv = tvLook;
    final posterW = tv ? 124.0 : switch (ff) {
      FormFactor.phone => 112.0,
      FormFactor.tablet => 132.0,
      FormFactor.desktop => (MediaQuery.sizeOf(context).width * .1).clamp(140.0, 184.0),
    };

    return FutureBuilder<_Found>(
      future: _all,
      builder: (context, snap) {
        if (snap.hasError) {
          return _Empty(
            icon: Icons.wifi_off_rounded,
            title: "Couldn't reach TMDB",
            body: 'Check your connection and try again.',
            action: ('Retry', () => setState(() { _all = _load(); })),
          );
        }
        if (!snap.hasData) return _ResultsSkeleton(posterW: posterW);

        // TMDB off, and none of your addons takes a search
        if (!Addons.tmdbOn && !MetaAddons.searchable) {
          return const _Empty(
            icon: Icons.extension_outlined,
            title: 'Nothing to search',
            body: 'TMDB is off and none of your metadata addons can search. Turn one on in Settings > Addons.',
          );
        }
        final (movies, shows, rawPeople, studios, others) = snap.data!;
        // TMDB lists every name-match; lead with recognisable faces.
        final people = [...rawPeople]..sort((a, b) {
            final photo = (b.photo != null ? 1 : 0) - (a.photo != null ? 1 : 0);
            return photo != 0 ? photo : b.popularity.compareTo(a.popularity);
          });
        if (movies.isEmpty && shows.isEmpty && people.isEmpty && studios.isEmpty && others.isEmpty) {
          return _Empty(
            icon: Icons.search_off_rounded,
            title: 'No results for "${widget.query}"',
            body: 'Check the spelling, or try a shorter title.',
          );
        }

        final top = _topResult(movies, shows, [for (final o in others) ...o.$2]);
        List<Media> withPosters(List<Media> l) => l.where((m) => m.posterPath != null && m != top).toList();
        final q = widget.query;

        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (top != null)
            Padding(
              padding: EdgeInsets.fromLTRB(inset, 0, right, phone ? 26 : 36),
              child: FadeSlideIn(offset: 16, child: _TopResult(media: top)),
            ),
          if (withPosters(movies).isNotEmpty)
            Shelf<Media>(
              key: ValueKey('movies/$q'),
              title: 'Movies',
              load: () async => withPosters(movies),
              itemWidth: posterW,
              itemHeight: posterW * 1.5 + (tv ? TvCard.textHeight(context) : 38),
              itemBuilder: (_, m, _) => _TitledPoster(media: m, heroTag: 'search/movies/${m.key}'),
            ),
          if (withPosters(shows).isNotEmpty)
            Shelf<Media>(
              key: ValueKey('shows/$q'),
              title: 'TV Shows',
              load: () async => withPosters(shows),
              itemWidth: posterW,
              itemHeight: posterW * 1.5 + (tv ? TvCard.textHeight(context) : 38),
              itemBuilder: (_, m, _) => _TitledPoster(media: m, heroTag: 'search/shows/${m.key}'),
            ),
          // what your addons found that is neither a film nor a show: anime, channels…
          for (final (kind, list) in others)
            if (withPosters(list).isNotEmpty)
              Shelf<Media>(
                key: ValueKey('$kind/$q'),
                title: kind,
                load: () async => withPosters(list),
                itemWidth: posterW,
                itemHeight: posterW * 1.5 + 38,
                itemBuilder: (_, m, _) => _TitledPoster(media: m, heroTag: 'search/$kind/${m.key}'),
              ),
          if (people.isNotEmpty)
            Shelf<Person>(
              key: ValueKey('people/$q'),
              title: 'People',
              load: () async => people,
              itemWidth: tv ? 124 : 108,
              itemHeight: tv ? 124 * 1.5 + TvCard.textHeight(context, subtitle: true) : 150,
              spacing: tv ? tvRowGap : 8,
              itemBuilder: (_, p, _) => _PersonTile(person: p, onPick: widget.onPick),
            ),
          if (studios.isNotEmpty)
            Shelf<Studio>(
              key: ValueKey('studios/$q'),
              title: 'Studios & Networks',
              load: () async => studios,
              itemWidth: phone ? 150 : 180,
              itemHeight: (phone ? 150 : 180) * .56 + 40,
              itemBuilder: (_, s, _) => StudioTile(studio: s),
            ),
        ]);
      },
    );
  }
}

/// Spotlight card for the best match: backdrop, poster, meta, overview and actions.
class _TopResult extends StatelessWidget {
  const _TopResult({required this.media});
  final Media media;

  @override
  Widget build(BuildContext context) {
    final phone = Layout.isPhone(context);
    final tag = 'search/top/${media.key}';
    return Pressable(
      onTap: () => openDetails(context, media, heroTag: tag),
      builder: (context, hovered, pressed) => AnimatedScale(
        scale: pressed ? .99 : 1,
        duration: const Duration(milliseconds: 140),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          height: phone ? 258 : 260,
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: hovered ? VyseColors.ink.withValues(alpha: .7) : VyseColors.ink.withValues(alpha: .07), width: hovered ? 2 : 1),
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: VyseColors.surface,
            // (the TV look: nothing blurred to draw at rest)
            boxShadow: tvLook ? null : [BoxShadow(color: Colors.black.withValues(alpha: .4), blurRadius: 30, offset: const Offset(0, 14))],
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(fit: StackFit.expand, children: [
            AnimatedScale(
              scale: hovered ? 1.04 : 1,
              duration: const Duration(milliseconds: 700),
              curve: Curves.easeOutCubic,
              child: LayoutBuilder(
                builder: (context, c) => CachedNetworkImage(
                  imageUrl: media.backdrop()!,
                  fit: BoxFit.cover,
                  alignment: const Alignment(.5, -.3),
                  memCacheWidth: NetImage.decodeWidthFor(context, coverWidth(c, 16 / 9), most: 3840),
                  fadeInDuration: const Duration(milliseconds: 400),
                  placeholder: (_, _) => ColoredBox(color: VyseColors.surface),
                ),
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [VyseColors.bg.withValues(alpha: 0.95), VyseColors.bg.withValues(alpha: .7), VyseColors.bg.withValues(alpha: .08)],
                  stops: [0, .45, 1],
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.all(phone ? 16 : 24),
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                if (!phone && media.poster() != null) ...[
                  Hero(
                    tag: tag,
                    child: Container(
                      width: 140,
                      height: 210,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(9),
                        boxShadow: tvLook ? null : [BoxShadow(color: Colors.black.withValues(alpha: .5), blurRadius: 20, offset: const Offset(0, 8))],
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: CachedNetworkImage(imageUrl: media.poster()!, fit: BoxFit.cover, memCacheWidth: NetImage.note(media.poster()!, decodeWidth(context, 140))),
                    ),
                  ),
                  const SizedBox(width: 24),
                ],
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.end, children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(color: VyseColors.accent, borderRadius: BorderRadius.circular(4)),
                      child: Text('TOP RESULT',
                          style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900, color: VyseColors.onAccent, letterSpacing: .4)),
                    ),
                    const SizedBox(height: 10),
                    PageTitle(media.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: phone ? 22 : 30, fontWeight: FontWeight.w800, letterSpacing: -.8, height: 1.08)),
                    const SizedBox(height: 8),
                    Row(children: [
                      const Icon(Icons.star_rounded, size: 15, color: VyseColors.star),
                      const SizedBox(width: 3),
                      Text(media.rating.toStringAsFixed(1),
                          style: const TextStyle(color: VyseColors.star, fontWeight: FontWeight.w700, fontSize: 13)),
                      const SizedBox(width: 10),
                      Text([media.year ?? '', media.kind].where((s) => s.isNotEmpty).join('  ·  '),
                          style: TextStyle(color: VyseColors.textDim, fontSize: 13)),
                    ]),
                    if (!phone) ...[
                      const SizedBox(height: 10),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 560),
                        child: Text(media.overview,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: VyseColors.textDim, fontSize: 13.5, height: 1.55)),
                      ),
                    ],
                    SizedBox(height: tvLook ? 16 : 14),
                    // one row to a D-pad, entered on Play: Down from the search box lands there
                    // whichever button happens to sit under the middle of the box
                    // (they wrap on a narrow phone rather than run off the card)
                    DpadRail(child: Wrap(spacing: tvLook ? 12 : 8, runSpacing: 8, children: [
                      _MiniPill(
                        icon: Icons.play_arrow_rounded,
                        label: 'Play',
                        primary: true,
                        railEntry: true,
                        onTap: () => openPlayer(context, media, episode: media.isTv ? const PlayerEpisode(season: 1, number: 1) : null),
                      ),
                      _MiniPill(
                        icon: Icons.info_outline_rounded,
                        label: 'Details',
                        onTap: () => openDetails(context, media, heroTag: tag),
                      ),
                      ValueListenableBuilder<Set<String>>(
                        valueListenable: MyList.saved,
                        builder: (context, saved, _) {
                          final on = saved.contains(media.key);
                          return _MiniPill(
                            icon: on ? Icons.check_rounded : Icons.add_rounded,
                            label: on ? 'In My List' : 'My List',
                            onTap: () => TrackerHub.myListToggle(media),
                          );
                        },
                      ),
                    ])),
                  ]),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _MiniPill extends StatelessWidget {
  const _MiniPill({required this.icon, required this.label, required this.onTap, this.primary = false, this.railEntry = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool primary;

  /// Where a D-pad enters the row of buttons.
  final bool railEntry;

  // VyseTV's own look (Settings > Appearance > Style); Material 3's, or the TV look's, in _m3
  @override
  Widget build(BuildContext context) => classicLook ? _vyse(context) : _m3(context);

  Widget _m3(BuildContext context) => tvLook
      ? primary
          ? TvButton(icon: icon, label: label, onTap: onTap, railEntry: railEntry, minWidth: 96)
          : TvButton.outlined(icon: icon, label: label, onTap: onTap, railEntry: railEntry)
      : M3Button(icon: icon, label: label, onTap: onTap, railEntry: railEntry, kind: primary ? M3Kind.filled : M3Kind.tonal);

  Widget _vyse(BuildContext context) => Pressable(
        onTap: onTap,
        builder: (context, hovered, pressed) {
          final fg = primary ? VyseColors.onPill : VyseColors.text;
          return AnimatedScale(
            scale: pressed ? .94 : 1,
            duration: const Duration(milliseconds: 120),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: 13),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                color: primary
                    ? VyseColors.pill(hovered)
                    : VyseColors.ink.withValues(alpha: hovered ? .2 : .1),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 17, color: fg),
                const SizedBox(width: 5),
                Text(label, style: TextStyle(color: fg, fontWeight: FontWeight.w600, fontSize: 12.5)),
              ]),
            ),
          );
        },
      );
}

/// Poster with its title and year underneath (search results need the names visible).
class _TitledPoster extends StatelessWidget {
  const _TitledPoster({required this.media, required this.heroTag});
  final Media media;
  final String heroTag;

  @override
  Widget build(BuildContext context) => tvLook
      // (the TV look: the card's own title, under it)
      ? PosterCard(media: media, heroTag: heroTag)
      : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: PosterCard(media: media, heroTag: heroTag)),
        const SizedBox(height: 7),
        Text(media.title,
            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
        const SizedBox(height: 1),
        Row(children: [
          Text(media.year ?? '—', style: TextStyle(fontSize: 11, color: VyseColors.textFaint)),
          const Spacer(),
          if (media.rating > 0) ...[
            const Icon(Icons.star_rounded, size: 11, color: VyseColors.star),
            const SizedBox(width: 2),
            Text(media.rating.toStringAsFixed(1), style: TextStyle(fontSize: 11, color: VyseColors.textFaint)),
          ],
        ]),
      ]);
}

class _PersonTile extends StatelessWidget {
  const _PersonTile({required this.person, required this.onPick});
  final Person person;
  final ValueChanged<String> onPick;

  String get _tag => 'search/person/${person.id}';

  // VyseTV's own look (Settings > Appearance > Style); Material 3's, or the TV look's, in _m3
  @override
  Widget build(BuildContext context) => classicLook ? _vyse(context) : _m3(context);

  Widget _m3(BuildContext context) => tvLook
      // (the TV look: TV M3's card, as for a title's cast)
      ? TvCard(
          onTap: () => openPerson(context, id: person.id, name: person.name, profilePath: person.profilePath, heroTag: _tag),
          aspectRatio: 2 / 3,
          title: person.name,
          subtitle: person.knownFor.isNotEmpty ? person.knownFor.first : person.department,
          image: person.photo == null
              ? Center(child: Icon(Icons.person_rounded, color: VyseColors.textFaint, size: 36))
              : Hero(
                  tag: _tag,
                  child: CachedNetworkImage(
                    imageUrl: person.photo!,
                    fit: BoxFit.cover,
                    alignment: Alignment.topCenter,
                    memCacheWidth: (124 * MediaQuery.devicePixelRatioOf(context)).round(),
                    fadeInDuration: Duration.zero,
                    placeholder: (_, _) => const SizedBox(),
                  ),
                ),
        )
      : Pressable(
        onTap: () => openPerson(context, id: person.id, name: person.name, profilePath: person.profilePath, heroTag: _tag),
        tooltip: person.knownFor.isEmpty ? null : 'Known for ${person.knownFor.take(3).join(', ')}',
        builder: (context, hovered, pressed) => Column(children: [
          AnimatedScale(
            scale: pressed ? .95 : (hovered ? 1.05 : 1),
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: VyseColors.surfaceHi,
                border: Border.all(color: hovered ? Colors.white : VyseColors.ink.withValues(alpha: .06), width: hovered ? 2 : 1),
              ),
              clipBehavior: Clip.antiAlias,
              child: person.photo == null
                  ? Icon(Icons.person_rounded, color: VyseColors.textFaint, size: 36)
                  : Hero(
                      tag: _tag,
                      child: CachedNetworkImage(
                        imageUrl: person.photo!,
                        fit: BoxFit.cover,
                        memCacheWidth: NetImage.note(person.photo!, decodeWidth(context, 88)),
                        placeholder: (_, _) => const SizedBox(),
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 9),
          Text(person.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: hovered ? VyseColors.text : VyseColors.textSoft)),
          const SizedBox(height: 2),
          Text(
            person.knownFor.isNotEmpty ? person.knownFor.first : person.department,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 10.5, color: VyseColors.textFaint),
          ),
        ]),
      );

  Widget _vyse(BuildContext context) => Pressable(
        onTap: () => openPerson(context, id: person.id, name: person.name, profilePath: person.profilePath, heroTag: _tag),
        tooltip: person.knownFor.isEmpty ? null : 'Known for ${person.knownFor.take(3).join(', ')}',
        builder: (context, hovered, pressed) => Column(children: [
          AnimatedScale(
            scale: pressed ? .95 : (hovered ? 1.05 : 1),
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 88,
              height: 88,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: VyseColors.surfaceHi,
                border: Border.all(color: hovered ? Colors.white : VyseColors.ink.withValues(alpha: .06), width: hovered ? 2 : 1),
              ),
              clipBehavior: Clip.antiAlias,
              child: person.photo == null
                  ? Icon(Icons.person_rounded, color: VyseColors.textFaint, size: 36)
                  : Hero(
                      tag: _tag,
                      child: CachedNetworkImage(
                        imageUrl: person.photo!,
                        fit: BoxFit.cover,
                        memCacheWidth: NetImage.note(person.photo!, decodeWidth(context, 88)),
                        placeholder: (_, _) => const SizedBox(),
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 9),
          Text(person.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: hovered ? VyseColors.text : const Color(0xFFDADCE6))),
          const SizedBox(height: 2),
          Text(
            person.knownFor.isNotEmpty ? person.knownFor.first : person.department,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 10.5, color: VyseColors.textFaint),
          ),
        ]),
      );
}

class _ResultsSkeleton extends StatelessWidget {
  const _ResultsSkeleton({required this.posterW});
  final double posterW;

  @override
  Widget build(BuildContext context) {
    final inset = Layout.inset(context);
    final phone = Layout.isPhone(context);
    return Padding(
      padding: EdgeInsets.only(left: inset, right: phone ? 16 : 40),
      child: Shimmer(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SkeletonBox(width: double.infinity, height: phone ? 258 : 260, radius: 16),
          const SizedBox(height: 36),
          const SkeletonBox(width: 90, height: 14, radius: 4),
          const SizedBox(height: 14),
          SizedBox(
            height: posterW * 1.5,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: 8,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (_, _) => SkeletonBox(width: posterW, height: posterW * 1.5, radius: 7),
            ),
          ),
        ]),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.icon, required this.title, required this.body, this.action});
  final IconData icon;
  final String title;
  final String body;
  final (String, VoidCallback)? action;

  @override
  Widget build(BuildContext context) => FadeSlideIn(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 60, horizontal: 24),
          child: Center(
            child: Column(children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(shape: BoxShape.circle, color: VyseColors.ink.withValues(alpha: .05)),
                child: Icon(icon, size: 28, color: VyseColors.textDim),
              ),
              const SizedBox(height: 16),
              Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text(body, textAlign: TextAlign.center, style: TextStyle(color: VyseColors.textDim, fontSize: 13)),
              if (action != null) ...[
                const SizedBox(height: 16),
                TextButton(onPressed: action!.$2, child: Text(action!.$1)),
              ],
            ]),
          ),
        ),
      );
}
