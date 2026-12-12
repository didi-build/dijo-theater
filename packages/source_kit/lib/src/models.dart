/// The values that pass between the app and a source provider.
library;

/// What to look up: a film, or one episode of a show, by TMDB id.
class FilmQuery {
  const FilmQuery({required this.tmdbId, required this.isTv, this.season, this.episode});
  final int tmdbId;
  final bool isTv;
  final int? season;
  final int? episode;
  String get id => '$tmdbId';

  /// The SDK's `s && e` test: an episode was asked for.
  bool get hasEpisode => isTv && season != null && episode != null;
}

/// One stream a scraper found (the SDK's `allUrls` entries).
class FoundStream {
  // ignore: prefer_initializing_formals
  const FoundStream({
    required this.url,
    this.server = 'Server',
    this.quality = 'Auto',
    String? type,
    this.headers = const {},
    this.label,
    this.audio,
    this.qualities = const [],
    this.subtitles = const [],
  }) : _type = type;
  final String url;

  /// Subtitle files the server gives with this stream, made for it (a Cinejoy server's captions).
  final List<SubtitleTrack> subtitles;

  /// The same stream in every size its server lists (this one among them), best first, when the
  /// server lists more than one. [url] is the one that plays unless another is picked.
  final List<({String label, String url})> qualities;

  /// The language this link's sound is in, in the source's own words ('Hindi', 'English sub'),
  /// when the source says. Null when it doesn't: usually the original, or one stream with
  /// several languages inside it (those show up as audio tracks once it plays).
  final String? audio;
  final String server;
  final String? label;
  final String quality;
  final String? _type;
  final Map<String, String> headers;

  /// 'hls', 'dash' or 'mp4', as formatStreamResult guesses it when the scraper doesn't say.
  /// Scrapers also hand back the API's own words for it ('m3u8', 'mkv'…): those fold into these three.
  String get type {
    final t = (_type ?? '').toLowerCase();
    if (t == 'hls' || t == 'm3u8') return 'hls';
    if (t == 'dash' || t == 'mpd') return 'dash';
    if (t.isNotEmpty) return 'mp4';
    return url.contains('.m3u8') ? 'hls' : (url.contains('.mpd') ? 'dash' : 'mp4');
  }

  @override
  String toString() => '[$type] $server ($quality) $url ${headers.isEmpty ? '' : headers}';
}

/// A playable stream. [referrer] and [userAgent] go to mpv's own options; [headers] go to
/// mpv's http-header-fields.
class StreamSource {
  const StreamSource({
    required this.url,
    required this.server,
    required this.quality,
    required this.referrer,
    required this.userAgent,
    this.headers = const {},
    this.hls = true,
    this.audio,
    this.qualities = const [],
    this.playsUrlFirst = false,
    this.subtitles = const [],
  });

  /// Subtitle files made for this very stream, which its source gives with it (a Cinejoy
  /// server's captions): listed first while it plays.
  final List<SubtitleTrack> subtitles;

  /// The master playlist when the server has one (its qualities are read from it), otherwise
  /// the best single stream.
  final String url;

  /// Separate streams per quality, for servers without a master playlist. Best first.
  final List<({String label, String url})> qualities;

  /// Of [qualities], [url] is the one to start on (a film source's link: the size its source
  /// picked). Otherwise the player starts on 1080p when there is one.
  final bool playsUrlFirst;

  /// The source's or server's own name, as the menus show it.
  final String server;

  /// Set when the server carries dubbed audio.
  final String? audio;
  final String quality;
  final String referrer;
  final String userAgent;
  final Map<String, String> headers;
  final bool hls;
}

class SubtitleTrack {
  const SubtitleTrack({
    required this.id,
    required this.provider,
    required this.lang,
    required this.language,
    required this.release,
    required this.url,
    this.format = 'srt',
    this.translated = false,
    this.headers = const {},
  });
  final String id;
  final String provider;
  final String lang;
  final String language;

  /// The file's release name, when the provider gives one.
  final String release;
  final String url;
  final String format;

  /// Machine translated on demand (SubtitleCat), not a real file in this language.
  final bool translated;

  /// What the file's host wants asked with it (a Cinejoy server's captions: its Referer and
  /// Origin; without them they answer 404). Empty for most.
  final Map<String, String> headers;

  bool get hearingImpaired => RegExp(r'\b(sdh|hi|cc|hearing)\b', caseSensitive: false).hasMatch(release);
}

class TmdbMeta {
  const TmdbMeta({
    this.title = '',
    this.originalTitle = '',
    this.titles = const [],
    this.year,
    this.releaseDate = '',
    this.imdbId,
    this.isAnime = false,
    this.runtime = 0,
    this.seasons = const [],
  });
  final String title, originalTitle, releaseDate;
  final List<String> titles;
  final int? year;
  final String? imdbId;
  final bool isAnime;
  final int runtime;
  final List<dynamic> seasons;
}
