/// The BikiniFlix (bikiniflix.js) scraper, ported from the Vyla SDK by upstream VyseTV (1.1.0, batch 2).
library;

import 'dart:async';

import 'package:source_kit/source_kit.dart';

Future<List<FoundStream>> bikiniflix(FilmQuery q) async {
  const base = 'https://media.bikiniflix.xyz';
  const headers = {'Referer': 'https://bikiniflix.gg/', 'Origin': 'https://bikiniflix.gg'};
  final path = q.hasEpisode
      ? 'source4/tv/${q.id}/${q.season}/${q.episode}'
      : 'source4/movie/${q.id}';
  try {
    final data = await fetchJson('$base/$path', headers: headers);
    final url = dig(data, ['url']) as String?;
    if (url == null || url.isEmpty) return const [];
    return [FoundStream(url: url, server: 'BikiniFlix', quality: 'Auto', type: url.contains('.m3u8') ? 'hls' : 'mp4', headers: headers)];
  } catch (_) {
    return const [];
  }
}
