/// The film and TV scrapers ported from the Vyla SDK (`src/sources/*.js`) that passed VyseTV's
/// checks: each found a stream for a real title, played it through the relay (or straight, for
/// files) and kept playing after a seek far into it. Each keeps its JS logic: requests, headers,
/// decoding and extraction.
library;

import 'package:source_kit/source_kit.dart';

import 'febbox.dart';
import 'febbox_account.dart' show FebBoxAccount;
import 'sites/anime123.dart';
import 'sites/anizone.dart';
import 'sites/anv.dart';
import 'sites/bikiniflix.dart';
import 'sites/braflix.dart';
import 'sites/castle.dart';
import 'sites/cinebros.dart';
import 'sites/cinejoy.dart';
import 'sites/cinemaarmy.dart';
import 'sites/cinemaos.dart';
import 'sites/cinesrc.dart';
import 'sites/cinezo.dart';
import 'sites/cno.dart';
import 'sites/cyneva.dart';
import 'sites/filmpalast.dart';
import 'sites/fireflix.dart';
import 'sites/four_k_hdhub.dart';
import 'sites/four_movies.dart';
import 'sites/framextv.dart';
import 'sites/fsonline.dart';
import 'sites/fusionmovies.dart';
import 'sites/hdhub.dart';
import 'sites/hexa.dart';
import 'sites/hicine.dart';
import 'sites/insertunit.dart';
import 'sites/iqsmart.dart';
import 'sites/lmscript.dart';
import 'sites/lookmovie.dart';
import 'sites/mapple.dart';
import 'sites/meowtv.dart';
import 'sites/moflix.dart';
import 'sites/movenerds.dart';
import 'sites/moviebox.dart';
import 'sites/netmirror.dart';
import 'sites/netplayz.dart';
import 'sites/play4u.dart';
import 'sites/purstream.dart';
import 'sites/reeflix.dart';
import 'sites/rivestream.dart';
import 'sites/rivo.dart';
import 'sites/s111477.dart';
import 'sites/shegu.dart';
import 'sites/streamlyfun.dart';
import 'sites/streamrip.dart';
import 'sites/subsl.dart';
import 'sites/tattooin.dart';
import 'sites/three_eyed_raven.dart';
import 'sites/thugtv.dart';
import 'sites/torrentio.dart';
import 'sites/trendimovies.dart';
import 'sites/vegamovies.dart';
import 'sites/vidbolt.dart';
import 'sites/vidcore.dart';
import 'sites/vidlink.dart';
import 'sites/vidlux.dart';
import 'sites/vidly.dart';
import 'sites/vidqueen.dart';
import 'sites/vidrock.dart';
import 'sites/vidspark.dart';
import 'sites/vidvault.dart';
import 'sites/vidy.dart';
import 'sites/vidzee.dart';
import 'sites/vixsrc.dart';
import 'sites/watchout.dart';
import 'sites/willow.dart';
import 'sites/xpass.dart';
import 'sites/yastream.dart';

/// Every ported source that passed, in the default order (after Movy), each under the
/// site's own name. The first five are the user's own order: Cinejoy (right under Movy), CNO,
/// VidUp, 111477, VidLink.
const portedSources = [
  FilmSource(id: 'cinejoy', name: 'Cinejoy', note: 'Films and shows, up to 4K', scraper: cinejoy), // cinejoy.js
  FilmSource(id: 'cno', name: 'CNO', note: 'Films and shows, up to 4K', scraper: cno), // cno.js
  FilmSource(id: 'vidup', name: 'VidUp', note: 'Films and shows, up to 4K', scraper: vidup), // vidup.js
  FilmSource(id: '111477', name: '111477', note: 'Films and shows, as very large files (often 4K remuxes)', scraper: s111477), // 111477.js
  FilmSource(id: 'vidlink', name: 'VidLink', note: 'Films and shows, as video files up to 4K', scraper: vidlink), // vidlink.js
  FilmSource(id: 'vidbolt', name: 'VidBolt', note: 'Films and shows', scraper: vidbolt), // vidbolt.js
  FilmSource(id: 'rivestream', name: 'RiveStream', note: 'Films and shows, with many mirrors', scraper: rivestream), // rivestream.js
  FilmSource(id: '3eyedraven', name: '3EyedRaven', note: 'Films and shows, 1080p', scraper: threeEyedRaven), // 3eyedraven.js
  FilmSource(id: 'vidlux', name: 'VidLux', note: 'Films and shows', scraper: vidlux), // vidlux.js
  FilmSource(id: 'vidly', name: 'Vidly', note: 'Films and shows', scraper: vidly), // vidly.js
  FilmSource(id: 'purstream', name: 'PurStream', note: 'Films and shows', scraper: purstream), // purstream.js
  FilmSource(id: 'fsonline', name: 'FSOnline', note: 'Films and shows', scraper: fsonline), // fsonline.js
  FilmSource(id: 'castle', name: 'Castle', note: 'Films and shows, 1080p', scraper: castle), // castle.js
  FilmSource(id: 'netplayz', name: 'NetPlayz', note: 'Films and shows, 720p', scraper: netplayz), // netplayz.js
  FilmSource(id: 'meowtv', name: 'MeowTV', note: 'Films and shows', scraper: meowtv), // meowtv.js
  FilmSource(id: 'cinemaarmy', name: 'CinemaArmy', note: 'Films and shows, 1080p', scraper: cinemaarmy), // cinemaarmy.js
  FilmSource(id: 'vidzee', name: 'VidZee', note: 'Films and shows', scraper: vidzee), // vidzee.js
  FilmSource(id: 'yastream', name: 'YaStream', note: 'Films and shows', scraper: yastream), // yastream.js
  FilmSource(id: 'lookmovie', name: 'LookMovie', note: 'Films and shows, 480p', scraper: lookmovie), // lookmovie.js
  FilmSource(id: 'vidcore', name: 'VidCore', note: 'Films and shows, up to 4K', scraper: vidcore), // vidcore.js
  FilmSource(id: 'cinebros', name: 'CineBros', note: 'Films and shows, up to 4K', scraper: cinebros), // cinebros.js
  FilmSource(id: 'thugtv', name: 'ThugTV', note: 'Films and shows, 720p', scraper: thugtv), // thugtv.js
  FilmSource(id: 'framextv', name: 'FrameXTV', note: 'Films and shows, English audio', scraper: framextv), // framextv.js
  FilmSource(id: 'lmscript', name: 'LMScript', note: 'Films, up to 1080p', scraper: lmscript, filmsOnly: true), // lmscript.js
  FilmSource(id: 'vidqueen', name: 'VidQueen', note: 'Films, as video files', scraper: vidqueen, filmsOnly: true), // vidqueen.js
  FilmSource(id: 'watchout', name: 'WatchOut', note: 'Shows, 720p', scraper: watchout, showsOnly: true), // watchout.js
  FilmSource(id: 'vidspark', name: 'VidSpark', note: 'Shows, 1080p', scraper: vidspark, showsOnly: true), // vidspark.js
  FilmSource(id: 'willow', name: 'Willow', note: 'Films and shows, as video files', scraper: willow), // willow.js
  FilmSource(id: 'trendimovies', name: 'TrendiMovies', note: 'Films and shows, as 1080p video files', scraper: trendimovies), // trendimovies.js
  FilmSource(id: 'vidvault', name: 'VidVault', note: 'Films and shows, as 1080p video files', scraper: vidvault), // vidvault.js
  FilmSource(id: 'torrentio', name: 'Torrentio', note: 'Films and shows, as video files (streamed, not peer-to-peer)', scraper: torrentio), // torrentio.js
  FilmSource(id: 'braflix', name: 'BraFlix', note: 'Films and shows, as video files', scraper: braflix), // braflix.js
  FilmSource(id: 'moviebox', name: 'MovieBox', note: 'Films and shows, as video files (often 360p first)', scraper: moviebox), // moviebox.js
  FilmSource(id: 'vixsrc', name: 'VixSrc', note: 'Films and shows, Italian audio first', scraper: vixsrc), // vixsrc.js
  FilmSource(id: 'anizone', name: 'AniZone', note: 'Anime only: titles TMDB lists as Japanese animation', scraper: anizone), // anizone.js
  FilmSource(id: 'anv', name: 'ANV', note: 'Anime only: titles TMDB lists as Japanese animation', scraper: anv), // anv.js
  FilmSource(id: '123anime', name: '123Anime', note: 'Anime only: titles TMDB lists as Japanese animation', scraper: anime123), // 123anime.js
  FilmSource(id: 'hexa', name: 'Hexa', note: 'Films and shows', scraper: hexa), // hexa.js
  FilmSource(id: 'cinesrc', name: 'CineSrc', note: 'Films and shows', scraper: cinesrc), // cinesrc.js
  FilmSource(id: 'mapple', name: 'Mapple', note: 'Films and shows, from 6 servers', scraper: mapple), // mapple.js
  // (added 2 Dec 2026, from the providers engine behind the Oscar server's downloads:
  // providers_engine.dart and its sites; the ones in another language go last)
  FilmSource(id: 'streamrip', name: 'StreamRip', note: 'Films and shows, as very large files (often 4K remuxes, several languages)', scraper: streamrip),
  FilmSource(id: 'rivo', name: 'Rivo', note: 'Films and shows, from 4 servers, with subtitles', scraper: rivo),
  FilmSource(id: 'vidrock', name: 'VidRock', note: 'Films and shows', scraper: vidrock),
  FilmSource(id: 'movenerds', name: 'MoveNerds', note: 'Films and shows', scraper: movenerds),
  FilmSource(id: 'iqsmart', name: 'IQSmart', note: 'Films and shows, with subtitles', scraper: iqsmart),
  FilmSource(id: 'fireflix', name: 'Fireflix', note: 'Films and shows', scraper: fireflix),
  FilmSource(id: 'netmirror', name: 'NetMirror', note: 'Films and shows, as video files up to 1080p', scraper: netmirror),
  FilmSource(id: 'shegu', name: 'Shegu', note: 'Films and shows, as video files up to 1080p', scraper: shegu),
  FilmSource(id: 'moflix', name: 'MoFlix', note: 'Films and shows, German audio', scraper: moflix),
  FilmSource(id: 'filmpalast', name: 'FilmPalast', note: 'Films and shows, German audio', scraper: filmpalast),
  FilmSource(id: 'insertunit', name: 'InsertUnit', note: 'Films and shows, Russian audio', scraper: insertunit),
  // (added from the Vyla SDK, Dec 2026: 17 ported sources)
  FilmSource(id: 'bikiniflix', name: 'BikiniFlix', note: 'Films and shows', scraper: bikiniflix),
  FilmSource(id: '4movies', name: '4Movies', note: 'Films and shows', scraper: fourMovies),
  FilmSource(id: 'hdhub', name: 'HDHub', note: 'Films and shows, as video files', scraper: hdhub),
  FilmSource(id: 'cinezo', name: 'Cinezo', note: 'Films and shows', scraper: cinezo),
  FilmSource(id: 'cyneva', name: 'Cyneva', note: 'Films and shows', scraper: cyneva),
  FilmSource(id: 'streamlyfun', name: 'StreamlyFun', note: 'Films and shows', scraper: streamlyFun),
  FilmSource(id: 'reeflix', name: 'ReeFlix', note: 'Films and shows', scraper: reeflix),
  FilmSource(id: 'play4u', name: 'Play4u', note: 'Films and shows', scraper: play4u),
  FilmSource(id: 'cinemaos', name: 'CinemaOS', note: 'Films and shows, with many servers', scraper: cinemaOS),
  FilmSource(id: 'vidy', name: 'Vidy', note: 'Films and shows', scraper: vidy),
  FilmSource(id: 'xpass', name: 'XPass', note: 'Films and shows', scraper: xpass),
  FilmSource(id: 'fusionmovies', name: 'FusionMovies', note: 'Films and shows', scraper: fusionMovies),
  FilmSource(id: 'hicine', name: 'Hicine', note: 'Films and shows, as video files', scraper: hicine),
  FilmSource(id: '4khdhub', name: '4KHDHub', note: 'Films and shows, as video files up to 4K', scraper: fourKHDHub),
  FilmSource(id: 'vegamovies', name: 'Vegamovies', note: 'Films and shows, as video files up to 4K', scraper: vegamovies),
  FilmSource(id: 'subsl', name: 'SubSL', note: 'Films and shows, as video files', scraper: subSL),
  FilmSource(id: 'tattooin', name: 'Tattooin', note: 'Films and shows, Russian audio, as video files', scraper: tattooin),
  // (not from the SDK: it plays from your own FebBox account, and is only asked once its token
  // is on this device; Settings then switches it on and puts it first)
  FilmSource(id: 'febbox', name: 'FebBox', note: 'Films and shows from your own FebBox account, up to 4K', scraper: febbox, ready: febboxReady, account: FebBoxAccount()), // febbox.js
];
