// Account > About > Developer mode (Didi 2026-12-17): a small dark panel at the top left, over
// every screen, with what the app runs with now. It never takes focus or a press, and reads
// again once a second (drawn only when a line changed, so a page at rest stays at rest).
import 'dart:async';
import 'dart:io' show ProcessInfo;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../data/app_settings.dart';
import '../data/catalog/tmdb.dart';
import '../data/net.dart';
import '../data/playback/playback_report.dart';
import '../data/playback/player_engine.dart';
import '../data/sources/film_sources/film_sources.dart';
import '../data/sources/film_sources/source_settings.dart';
import '../data/updates/updater.dart';

/// [child] with the panel over it while Developer mode is on.
class DevPanel extends StatelessWidget {
  const DevPanel({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: AppSettings.devMode,
    // (always the same Stack round the app, so switching it never builds the app again)
    builder: (context, on, app) => Stack(
      fit: StackFit.expand,
      alignment: Alignment.topLeft,
      children: [app!, if (on) const Positioned(top: 12, left: 12, child: IgnorePointer(child: ExcludeFocus(child: _Panel())))],
    ),
    child: child,
  );
}

class _Panel extends StatefulWidget {
  const _Panel();

  @override
  State<_Panel> createState() => _PanelState();
}

class _PanelState extends State<_Panel> {
  Timer? _tick;
  List<(String, String)> _lines = const [];
  final _frames = <FrameTiming>[];

  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addTimingsCallback(_onFrames);
    _lines = devPanelLines(_frameStats());
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      final lines = devPanelLines(_frameStats());
      _frames.clear();
      if (mounted && !listEquals(lines, _lines)) setState(() => _lines = lines);
    });
  }

  void _onFrames(List<FrameTiming> timings) => _frames.addAll(timings);

  /// The last second's frames: the average time one took, and how many there were.
  ({double ms, int fps})? _frameStats() {
    if (_frames.isEmpty) return null;
    final total = _frames.fold<int>(0, (sum, f) => sum + f.totalSpan.inMicroseconds);
    return (ms: total / _frames.length / 1000, fps: _frames.length);
  }

  @override
  void dispose() {
    _tick?.cancel();
    SchedulerBinding.instance.removeTimingsCallback(_onFrames);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const label = TextStyle(color: Color(0xA6FFFFFF), fontSize: 11, height: 1.45, fontWeight: FontWeight.w600, decoration: TextDecoration.none);
    const value = TextStyle(color: Color(0xFFFFFFFF), fontSize: 11, height: 1.45, fontWeight: FontWeight.w600, decoration: TextDecoration.none);
    return Container(
      constraints: const BoxConstraints(maxWidth: 360),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(color: const Color(0xD91A0A04), borderRadius: BorderRadius.circular(10)),
      child: Table(
        defaultColumnWidth: const IntrinsicColumnWidth(),
        columnWidths: const {1: FlexColumnWidth()},
        children: [
          for (final (k, v) in _lines)
            TableRow(children: [
              Padding(padding: const EdgeInsets.only(right: 12), child: Text(k, style: label)),
              Text(v, style: value, maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
        ],
      ),
    );
  }
}

/// The panel's lines, label and value, as they are now. [frames]: the last second's.
@visibleForTesting
List<(String, String)> devPanelLines(({double ms, int fps})? frames) {
  final report = PlaybackReport.last.value;
  final video = report?.stream.where((s) => s.title == 'Video').firstOrNull?.facts ?? const [];
  String fact(String name) => video.where((f) => f.label == name).firstOrNull?.value ?? '';
  final playing = [fact('Resolution'), fact('Bitrate')].where((s) => s.isNotEmpty).join(' · ');
  final firstFrame = report?.firstFrameMs;
  final dnsOn = AppSettings.dns.value.isNotEmpty;
  final service = EncryptedDns.label(dnsOn ? AppSettings.dns.value : AppSettings.dnsService.value);
  final rss = kIsWeb ? null : ProcessInfo.currentRss;
  final version = Updater.instance.current;
  return [
    ('TMDB', Tmdb.lastStatus.isEmpty ? 'not asked yet' : Tmdb.lastStatus),
    ('Sources', 'on ${activeFilmSources().length} of ${filmSources.length}'),
    ('Last source', report == null ? 'none yet' : [report.source, if (firstFrame != null) 'started in ${(firstFrame / 1000).toStringAsFixed(1)} s'].join(' · ')),
    ('Playing', playing.isEmpty ? '–' : playing),
    ('Engine', '${report?.engineLine ?? (PlayerEngine.current == PlayerEngine.mpv ? 'mpv' : 'Media3')} · ${PlayerEngine.decodingLabel(PlayerEngine.videoDecoding)} decoding'),
    ('DNS', '${dnsOn ? 'Always on' : 'Auto'} · $service · ${EncryptedDns.fallbackCount} fallback${EncryptedDns.fallbackCount == 1 ? '' : 's'}'),
    ('Frames', frames == null ? 'at rest' : '${frames.ms.toStringAsFixed(1)} ms · ${frames.fps} fps'),
    if (rss != null) ('Memory', '${(rss / (1 << 20)).round()} MB'),
    ('Build', version.isEmpty ? '–' : version),
  ];
}
