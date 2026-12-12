/// The film and TV sources built into the app: Movy, the scrapers ported from the Vyla SDK and
/// from a providers engine, and FebBox (with your own account).
///
/// Every one of them is site-specific: its addresses, keys and request shapes follow the site's,
/// and break when the site changes. The app knows them only as source_kit [FilmSource]s.
library;

import 'package:source_kit/source_kit.dart';

import 'src/movy.dart';
import 'src/scrapers.dart';

/// Movy: servers of its own, each asked when it is tried.
final movySource = FilmSource(
  id: 'movy',
  name: 'Movy',
  note: '17 servers, some in other languages',
  servers: movyServers,
  lookup: (q) => MovySession(tmdbId: q.tmdbId, isTv: q.isTv, season: q.season, episode: q.episode),
);

/// Every source, in the default order: Movy first.
final List<FilmSource> builtinSources = [movySource, ...portedSources];
