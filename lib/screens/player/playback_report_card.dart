/// The report card for the video playing: what it is, how it went (first frame, stops to load,
/// failures, a hand-over between engines), and what the player says of its picture and sound.
/// Shown in Stream info, and the newest is kept for Settings (data/playback/playback_report.dart).
///
/// The page says what happened; this keeps the record, its clock, and reads the player's stats.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../data/app_settings.dart';
import '../../data/playback/playback_report.dart';
import '../../mpv/mpv.dart' as pz;

class PlaybackReportCard {
  /// The report for the video playing; null before the first one opens.
  final report = ValueNotifier<PlaybackReport?>(null);
  final _clock = Stopwatch(); // since this video was opened
  bool _frameShown = false; // its first frame has shown
  bool _closed = false; // the page has gone: what was kept as it closed is the last word

  /// Milliseconds since this video was opened.
  int get elapsedMs => _clock.elapsedMilliseconds;

  /// This video's first frame has shown (a stop to load after it counts as one).
  bool get frameShown => _frameShown;

  /// A new report, [r], for a video being opened now.
  void begin(PlaybackReport r) {
    _clock
      ..reset()
      ..start();
    _frameShown = false;
    report.value = r;
    unawaited(PlaybackReport.keep(r));
    unawaited(PlaybackReport.device().then((caps) => edit((r) => r.withDevice(caps))));
  }

  /// Changes the report, and keeps the new one.
  void edit(PlaybackReport Function(PlaybackReport r) change) {
    final r = report.value;
    if (r == null || _closed) return;
    final next = change(r);
    if (identical(next, r)) return;
    report.value = next;
    unawaited(PlaybackReport.keep(next));
  }

  /// A first frame showed. True when it was this video's first (a seek shows one too).
  bool firstFrame() {
    if (_frameShown || report.value == null) return false;
    _frameShown = true;
    edit((r) => r.withFirstFrame(elapsedMs));
    return true;
  }

  /// Another engine took the video over: its first frame is still to come.
  void engineChanged() => _frameShown = false;

  /// The page has gone: the report is kept as closed, and nothing changes it after.
  void close() {
    if (report.value case final r?) unawaited(PlaybackReport.keep(r.closed(elapsedMs)));
    _closed = true;
  }

  /// mpv's own names for what the report shows, where the engine has no stats call (a desktop).
  static const _properties = [
    'video-codec', 'video-params/w', 'video-params/h', 'video-params/gamma', 'video-bitrate', 'container-fps', 'hwdec-current',
    'audio-codec-name', 'audio-params/samplerate', 'audio-params/hr-channels', 'audio-params/format', 'audio-out-params/hr-channels',
    'current-tracks/audio/codec-profile',
    'current-tracks/audio/demux-channel-count', 'current-tracks/audio/demux-samplerate',
  ];

  /// Reads [player] again for the report: the picture and the sound as the engine has them
  /// ([media3]: Media3's own stats; [tv]: a TV's player), the sound settings, and whatever
  /// [also] adds from the page (the audio track and subtitle in use).
  Future<void> refresh(pz.Player player, {required bool media3, required bool tv, PlaybackReport Function(PlaybackReport r)? also}) async {
    if (report.value == null) return;
    Map<String, Object?> facts;
    try {
      facts = await player.getStats();
      if (!media3 && facts['video-params/w'] == null && player.mpvCore && player.playerType != 'exoplayer') {
        facts = {
          for (final name in _properties) name: await player.getProperty(name),
          'dvSourceProfile': int.tryParse(await player.getProperty('current-tracks/video/dolby-vision-profile') ?? ''),
        };
      }
    } catch (_) {
      facts = const {};
    }
    edit((r) {
      r = tv ? r.withTv(facts) : (media3 ? r.withMedia3(facts) : r.withMpv(facts));
      r = r.withSoundSettings(
        passthrough: AppSettings.audioPassthrough.value,
        decodeForced: AppSettings.volumeLevelling.value || AppSettings.audioChannels.value == 'stereo',
      );
      return also == null ? r : also(r);
    });
  }
}
