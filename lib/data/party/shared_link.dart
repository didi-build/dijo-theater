/// The stream a watch party's host shares with the room, so every guest plays the very same
/// file (their debrid link, their source's stream): how it is written into the room's state,
/// and read back on a guest's device.
///
/// Both ends are here so they always agree.
library;

import 'dart:convert';

import '../sources/sources.dart';

class SharedLink {
  SharedLink._();

  /// The room's state has a size cap: a link bigger than this (in JSON) isn't shared.
  static const maxLength = 3000;

  /// Guests look for their own stream: the host's only exists on the host's machine (a torrent
  /// engine, a media server), or the host found none.
  static const Map<String, dynamic> own = {'own': true};

  /// [s] for the room, or [own] when guests can't play it: not an http(s) link, one on the
  /// host's own machine, or too big for the room's state even without its other qualities.
  static Map<String, dynamic> encode(StreamSource s) {
    final host = Uri.tryParse(s.url)?.host ?? '';
    if (!s.url.startsWith('http') || host.isEmpty || host == 'localhost' || host == '127.0.0.1' || host == '::1') return own;
    final l = <String, dynamic>{
      'url': s.url,
      'server': s.server,
      'quality': s.quality,
      'hls': s.hls,
      if (s.headers.isNotEmpty) 'headers': s.headers,
      if (s.referrer.isNotEmpty) 'referrer': s.referrer,
      if (s.userAgent.isNotEmpty) 'userAgent': s.userAgent,
      'audio': ?s.audio,
      if (s.qualities.isNotEmpty) 'qualities': [for (final q in s.qualities.take(4)) {'label': q.label, 'url': q.url}],
    };
    // the other qualities go first
    if (jsonEncode(l).length > maxLength) l.remove('qualities');
    return jsonEncode(l).length > maxLength ? own : l;
  }

  /// The host's stream from the room's link [m]; null when there is none to play ([own], or
  /// nothing usable in it).
  static StreamSource? decode(Map<String, dynamic>? m) {
    final url = m?['url'];
    if (m == null || url is! String || url.isEmpty) return null;
    final headers = <String, String>{
      if (m['headers'] is Map) for (final e in (m['headers'] as Map).entries) '${e.key}': '${e.value}',
    };
    return StreamSource(
      url: url,
      server: '${m['server'] ?? 'Host'}',
      quality: '${m['quality'] ?? ''}',
      referrer: '${m['referrer'] ?? ''}',
      userAgent: '${m['userAgent'] ?? ''}',
      headers: headers,
      hls: m['hls'] != false,
      audio: m['audio'] is String ? m['audio'] as String : null,
      qualities: [
        if (m['qualities'] is List)
          for (final q in m['qualities'] as List)
            if (q is Map && q['url'] is String) (label: '${q['label'] ?? ''}', url: q['url'] as String),
      ],
    );
  }
}
