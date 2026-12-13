/// Turns a torrent picked from your addons into a stream the player can open: through your
/// debrid service (an HTTPS link it makes), or peer to peer through this device's torrent
/// engine (served on 127.0.0.1). Each answers with the stream, or with why it couldn't, in
/// words for the middle of the screen.
library;

import 'dart:async';

import 'addons.dart';
import 'debrid/debrid.dart';
import 'sources.dart';
import 'torrents.dart';

/// How opening a stream ended.
sealed class AddonOpen {
  const AddonOpen();
}

class AddonOpened extends AddonOpen {
  const AddonOpened(this.source);
  final StreamSource source;
}

class AddonOpenFailed extends AddonOpen {
  const AddonOpenFailed(this.message);
  final String message;
}

StreamSource _local(AddonStream st, String url) => StreamSource(url: url, server: st.addon.name, quality: st.quality, referrer: '', userAgent: '', hls: false);

/// [st] through your debrid service, which fetches the torrent and hands back an HTTPS link.
/// [season] is null for anime (its episodes are counted on their own).
Future<AddonOpen> openViaDebrid(AddonStream st, {int? season, int? episode, String? episodeTitle}) async {
  try {
    final f = await Debrid.resolve(st, season: season, episode: episode, episodeTitle: episodeTitle);
    unawaited(Torrents.forgetPrepared());
    return AddonOpened(_local(st, f.downloadUrl));
  } catch (e) {
    final why = '$e'.replaceFirst(RegExp(r'^\w*Exception[^:]*:\s*'), '').trim();
    return AddonOpenFailed("${Debrid.name} couldn't get this one${why.isEmpty || why.length > 140 ? '' : ': $why'}. Try another source.");
  }
}

/// [st] peer to peer: this device's engine fetches it and the player streams it from
/// 127.0.0.1. The season and episode are for a source that names no file (the built-in one):
/// the episode's file is then found by name. [season] is null for anime, as with debrid.
Future<AddonOpen> openPeerToPeer(AddonStream st, {int? season, int? episode, String? episodeTitle}) async {
  try {
    final url = await Torrents.open(
      st.infoHash!,
      fileIdx: st.fileIdx,
      filename: st.filename,
      trackers: st.trackers,
      title: st.release,
      season: season,
      episode: episode,
      episodeTitle: episodeTitle,
    );
    unawaited(Torrents.forgetPrepared()); // ones only pointed at on the sources list go
    return AddonOpened(_local(st, url));
  } catch (e) {
    return AddonOpenFailed(e is EpisodeNotInTorrent
        ? "This torrent doesn't have that episode. Try another source."
        : 'No peers for this torrent right now. Try another source.');
  }
}
