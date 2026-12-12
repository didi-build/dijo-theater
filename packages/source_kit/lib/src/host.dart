import 'package:http/http.dart' as http;

import 'models.dart';

/// What a source provider needs from the app it runs in. The app installs one with
/// [installSourceHost] before any source is asked.
abstract interface class SourceHost {
  /// The app's HTTP client (its DNS fallback, proxy and certificate settings applied).
  http.Client get client;

  /// TMDB's v3 API at [path] ('/movie/5') with [query], asked with the app's TMDB key.
  Future<http.Response> tmdbGet(String path, {Map<String, String> query, Duration timeout});

  /// A source's own subtitle file for one of its links, as the player lists it. [rawLang] as the
  /// source gives it.
  SubtitleTrack streamSubtitle(int n, String provider, String rawLang, String url, {String format, Map<String, String> headers});

  /// '1080p', '4K'… for a picture [width] by [height].
  String qualityLabel(int width, int height);
}

SourceHost? _host;

/// The app this runs in. Throws when none was installed.
SourceHost get sourceHost => _host ?? (throw StateError('No SourceHost installed: call installSourceHost first'));

void installSourceHost(SourceHost host) => _host = host;
