import 'package:http/http.dart' as http;
import 'package:source_kit/source_kit.dart';

import '../../catalog/tmdb_key.dart';
import '../../net.dart';
import '../../playback/stream_proxy.dart' as proxy;
import '../../subtitles/subtitles.dart' as subs;

/// What source providers get from the app (source_kit's [SourceHost]): its HTTP client, its
/// TMDB key, and the player's subtitle and quality names. Installed as the app starts.
class AppSourceHost implements SourceHost {
  const AppSourceHost();

  @override
  http.Client get client => netClient;

  @override
  Future<http.Response> tmdbGet(String path, {Map<String, String> query = const {}, Duration timeout = const Duration(seconds: 15)}) =>
      TmdbKey.get(path, query: query, timeout: timeout);

  @override
  SubtitleTrack streamSubtitle(int n, String provider, String rawLang, String url, {String format = 'vtt', Map<String, String> headers = const {}}) =>
      subs.streamSubtitle(n, provider, rawLang, url, format: format, headers: headers);

  @override
  String qualityLabel(int width, int height) => proxy.qualityLabel(width, height);
}
