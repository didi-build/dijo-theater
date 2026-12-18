/// Settings → Playback: how videos play, the network, torrents and autoplay.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/compat.dart' show reorderTo;
import '../../../core/layout.dart';
import '../../../core/platform/tizen_tv.dart';
import '../../../core/theme.dart';
import '../../../data/app_settings.dart';
import '../../../data/net.dart' show EncryptedDns;
import '../../../data/playback/intro_db.dart' show SegmentKind;
import '../../../data/playback/playback_report.dart';
import '../../../data/playback/player_engine.dart';
import '../../../data/sources/addons.dart';
import '../../../data/sources/torrents.dart';
import '../../../data/subtitles/subtitle_style.dart';
import '../../../widgets/common.dart';
import '../../player/player_info.dart' show showReportCard;
import '../recent_playbacks.dart';
import 'appearance_tab.dart';
import 'settings_kit.dart';

/// Settings → Playback, as parts opened one at a time.
class PlaybackTab extends StatelessWidget {
  const PlaybackTab({super.key});

  static const _qualities = ['auto', 'best', '2160', '1080', '720', '480'];

  static String _quality(String q) => switch (q) {
    'best' => 'Best there is',
    '2160' => '4K',
    'auto' => 'Automatic',
    _ => '${q}p',
  };

  @override
  Widget build(BuildContext context) => SettingsParts(
    tab: 'Playback',
    parts: [
      SettingsPart('Player', 'The engine, streaming mode, picture-in-picture and brightness', Icons.play_circle_outline_rounded, (context) => SettingsSection(
        title: 'Player',
        children: [
          if (PlayerEngine.offered) const _EngineRow(),
          if (AutoPipRow.offered) const AutoPipRow(),
          // (a Samsung TV: what it can't play as it is goes through the converter in the app)
          if (TizenTv.isTv)
            SettingsRow(
              title: 'Convert films for the TV',
              subtitle: "Film files play the way this TV plays best. Sound it can't play (DTS, TrueHD) becomes Dolby Digital. "
                  'Off: files go to the TV as they are',
              trailing: SettingsToggle(AppSettings.tvConverter),
            ),
          SettingsRow(
            title: 'Streaming mode',
            subtitle: "On: videos play right away from VyseTV's servers. Off: pick a source from your addons first",
            trailing: SettingsToggle(AppSettings.streamingMode),
          ),
          SettingsRow(
            title: 'Autoplay the best source',
            subtitle: 'With streaming mode off: the Next episode button plays the best match from your addons. '
                'Nothing starts by itself, and opening a title still shows its sources first. '
                'What counts as best is yours to set: Autoplay order',
            trailing: SettingsToggle(AppSettings.autoplayBest),
          ),
          SettingsRow(
            title: 'P2P streaming',
            subtitle: 'Play torrent sources. You connect directly to other people, who can see your IP address',
            trailing: SettingsToggle(AppSettings.p2pStreaming),
          ),
          ValueListenableBuilder<int>(
            valueListenable: AppSettings.videoBrightness,
            builder: (context, b, _) => SettingsRow(
              title: 'Brightness',
              subtitle: b == 100
                  ? 'The picture as it comes. Brighter helps dark films, dimmer helps at night. On this device'
                  : 'The picture at $b%. Also in the player: [ dimmer, ] brighter, \\ as it comes',
              below: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SettingsSegmented<int>(setting: AppSettings.videoBrightness, options: const [70, 85, 100, 115, 130, 160, 200], label: (v) => '$v%'),
              ),
            ),
          ),
          const _RecentPlaybacksRow(),
        ],
      )),
      SettingsPart('Quality and sound', 'The quality a video starts in, and its language', Icons.high_quality_outlined, (context) => SettingsSection(
        title: 'Quality and sound',
        children: [
          ValueListenableBuilder<String>(
            valueListenable: AppSettings.preferredQuality,
            builder: (context, q, _) => SettingsRow(
              title: 'Preferred quality',
              subtitle: switch (q) {
                'auto' => 'Each source starts where it plays best (most on 1080p). The player\'s Quality menu changes it',
                'best' => 'The highest a source has, 4K when there is one',
                _ => '${_quality(q)} when a source has it, or the nearest below',
              },
              trailing: SettingsDropdown<String>(setting: AppSettings.preferredQuality, options: _qualities, label: _quality),
            ),
          ),
          SettingsRow(
            title: 'Audio language',
            subtitle: "The sound a video starts in when it has several. If it doesn't have that language, its own default plays",
            trailing: SettingsDropdown<String>(
              setting: AppSettings.audioLanguage,
              options: const ['', ...subtitleLanguages],
              label: (l) => l.isEmpty ? "The video's own" : l,
            ),
          ),
        ],
      )),
      SettingsPart('Episodes', 'Next episode, its countdown, skip buttons and seeking', Icons.video_library_outlined, (context) => SettingsSection(
        title: 'Episodes',
        children: [
          SettingsRow(title: 'Auto next episode', subtitle: 'Play the next episode when one ends', trailing: SettingsToggle(AppSettings.autoNext)),
          ValueListenableBuilder<int>(
            valueListenable: AppSettings.autoNextSeconds,
            builder: (context, s, _) => SettingsRow(
              title: 'Next episode countdown',
              subtitle: 'The next episode starts ${s}s after the card comes up',
              below: SettingsSegmented<int>(setting: AppSettings.autoNextSeconds, options: const [5, 10, 15, 30, 60], label: (v) => '${v}s'),
            ),
          ),
          ValueListenableBuilder(
            valueListenable: AppSettings.seekSeconds,
            builder: (context, s, _) => SettingsRow(
              title: 'Seek amount',
              subtitle: '${s}s per skip (← → in the player)',
              below: SettingsSegmented<int>(setting: AppSettings.seekSeconds, options: const [5, 10, 15, 30], label: (v) => '${v}s'),
            ),
          ),
          const _SkipButtons(),
        ],
      )),
      SettingsPart('Autoplay order', 'What counts as the best source for the Next episode button', Icons.format_list_numbered_rounded, (context) => const _AutoplayOrder()),
      SettingsPart('Controllers', 'Xbox, PlayStation and other game controllers', Icons.sports_esports_outlined, (context) => const ControllersSection()),
      if (Torrents.supported) SettingsPart('Torrents', 'The torrent engine and its limits', Icons.swap_vert_rounded, (context) => const _TorrentSection()),
      SettingsPart('Network', 'Encrypted DNS', Icons.lan_outlined, (context) => const _NetworkSection()),
    ],
  );
}

/// Settings → Playback → Network: Encrypted DNS (EncryptedDns, data/net.dart), for this device.
/// A preset applies at once; Custom asks for its server's address first, unless one was saved.
class _NetworkSection extends StatelessWidget {
  const _NetworkSection();

  Future<void> _pick(BuildContext context, String choice) async {
    if (choice != EncryptedDns.custom || EncryptedDns.parseAddress(AppSettings.dnsUrl.value) != null) {
      AppSettings.dns.set(choice);
      return;
    }
    await _ask(context);
  }

  Future<void> _ask(BuildContext context) async {
    final saved = await showDialog<bool>(context: context, builder: (_) => const DnsAddressDialog());
    if (saved != true || !context.mounted) return;
    showToast(context, const Text('Names are looked up with your server now', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: Icons.check_circle_rounded);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([AppSettings.dns, AppSettings.dnsUrl]),
    builder: (context, _) {
      final choice = EncryptedDns.choice;
      return SettingsSection(
        title: 'Network',
        children: [
          SettingsRow(
            title: 'Encrypted DNS',
            subtitle: "Look up the sites VyseTV uses over HTTPS with the service you pick, instead of your network's DNS. "
                "It gets past DNS blocks and keeps the lookups private. Off: your network's DNS",
            below: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal, // five options don't fit a phone's width
                  child: SettingsChoice<String>(
                    value: choice,
                    options: EncryptedDns.choices,
                    label: (c) => c == EncryptedDns.custom ? 'Custom…' : EncryptedDns.label(c),
                    onChanged: (c) => _pick(context, c),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  EncryptedDns.coverage(media3: PlayerEngine.isMedia3, tvPlayer: LinuxTv.isTv),
                  style: TextStyle(fontSize: 12.5, color: VyseColors.textFaint, height: 1.4),
                ),
              ],
            ),
          ),
          if (choice == EncryptedDns.custom)
            SettingsRow(
              title: 'Your server',
              subtitle: EncryptedDns.server?.toString() ?? "No address saved, so your network's DNS is used",
              trailing: SettingsButton(label: 'Change', icon: Icons.edit_outlined, onTap: () => _ask(context)),
            ),
        ],
      );
    },
  );
}

/// The box a DNS-over-HTTPS server's address is typed into. "Check and save" asks it for a name
/// first: an address that doesn't answer stays in the box with the reason under it, and nothing
/// is saved.
class DnsAddressDialog extends StatefulWidget {
  const DnsAddressDialog({super.key});

  @override
  State<DnsAddressDialog> createState() => DnsAddressDialogState();
}

class DnsAddressDialogState extends State<DnsAddressDialog> {
  final _address = TextEditingController(text: AppSettings.dnsUrl.value);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    final text = _address.text.trim();
    if (_busy || text.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final problem = await EncryptedDns.chooseCustom(text);
    if (!mounted) return;
    if (problem == null) return Navigator.pop(context, true);
    setState(() {
      _busy = false;
      _error = problem;
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: VyseColors.panel,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    title: const Text('DNS over HTTPS address', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "Your DNS service's DNS-over-HTTPS address. An IP address alone becomes https://<that address>/dns-query.",
            style: TextStyle(color: VyseColors.textDim, height: 1.35),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _address,
            autofocus: true,
            enabled: !_busy,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType: TextInputType.url,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _check(),
            cursorColor: VyseColors.accent,
            style: const TextStyle(fontSize: 14),
            decoration: InputDecoration(
              hintText: 'https://dns.example.com/dns-query',
              hintStyle: TextStyle(color: VyseColors.textFaint, fontSize: 14),
              errorText: _error,
              errorMaxLines: 3,
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Cancel')),
      TextButton(
        onPressed: _busy || _address.text.trim().isEmpty ? null : _check,
        child: Text(_busy ? 'Checking…' : 'Check and save', style: const TextStyle(fontWeight: FontWeight.w700)),
      ),
    ],
  );
}

/// Settings → Playback → Torrents: how the torrent engine runs on this device (memory, what
/// loads before playing, connections, uploading) and the trackers added to every torrent.
class _TorrentSection extends StatelessWidget {
  const _TorrentSection();

  static String _size(int mb) => mb >= 1024 ? '${mb ~/ 1024} GB' : '$mb MB';

  Future<void> _editTrackers(BuildContext context) async {
    final c = TextEditingController(text: Torrents.yourTrackers.join('\n'));
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: VyseColors.panel,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Your trackers', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        content: SizedBox(
          width: 460,
          child: TextField(
            controller: c,
            autofocus: true,
            minLines: 4,
            maxLines: 8,
            keyboardType: TextInputType.multiline,
            style: const TextStyle(fontSize: 13.5, height: 1.4),
            decoration: const InputDecoration(hintText: 'One per line, like udp://tracker.example.org:1337/announce'),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Save')),
        ],
      ),
    );
    c.dispose();
    if (text == null) return;
    final list = Torrents.trackersIn(text);
    AppSettings.torrentTrackers.set(list.join('\n'));
    final words = text.split(RegExp(r'[\s,]+')).where((w) => w.isNotEmpty).toSet();
    final bad = words.length - list.length;
    if (!context.mounted) return;
    final saved = list.isEmpty ? 'No trackers of your own' : '${list.length} ${list.length == 1 ? 'tracker' : 'trackers'} saved';
    showToast(
      context,
      Text(bad > 0 ? '$saved. Left out $bad that ${bad == 1 ? "isn't a tracker" : "aren't trackers"}' : saved, style: const TextStyle(fontSize: 13)),
      icon: bad > 0 ? Icons.info_outline_rounded : Icons.check_circle_rounded,
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([AppSettings.torrentMemory, AppSettings.torrentPreload, AppSettings.torrentConnections, AppSettings.torrentTrackers]),
    builder: (context, _) {
      final yours = Torrents.yourTrackers.length;
      return SettingsSection(
        title: 'Torrents',
        subtitle: 'For torrent sources, with P2P streaming on. Changes apply from the next torrent you play',
        children: [
          SettingsRow(
            title: 'Memory',
            subtitle: 'How much of the video is kept ready. More plays smoother; too much can close VyseTV on a device with little memory',
            below: SettingsChoice<int>(value: Torrents.memory, options: Torrents.memoryChoices, label: _size, onChanged: AppSettings.torrentMemory.set),
          ),
          SettingsRow(
            title: 'Load before playing',
            subtitle: 'More takes longer to start, with fewer stops early on',
            below: SettingsChoice<int>(value: Torrents.preload, options: Torrents.preloadChoices, label: _size, onChanged: AppSettings.torrentPreload.set),
          ),
          SettingsRow(
            title: 'Connections',
            subtitle: 'Peers per torrent at once. Fewer can help a slow router',
            below: SettingsChoice<int>(value: Torrents.connections, options: Torrents.connectionChoices, label: (v) => '$v', onChanged: AppSettings.torrentConnections.set),
          ),
          SettingsRow(title: 'Upload while watching', subtitle: 'Peers send more to those who share. Off: download only', trailing: SettingsToggle(AppSettings.torrentUpload)),
          SettingsRow(title: 'Public trackers', subtitle: 'Add well-known public trackers to every torrent, to find more peers', trailing: SettingsToggle(AppSettings.publicTrackers)),
          SettingsRow(
            title: 'Your trackers',
            subtitle: yours == 0 ? 'Trackers of your own, added to every torrent' : '$yours added to every torrent',
            trailing: SettingsButton(label: yours == 0 ? 'Add' : 'Edit', icon: yours == 0 ? Icons.add_rounded : Icons.edit_outlined, onTap: () => _editTrackers(context)),
          ),
        ],
      );
    },
  );
}

/// Settings → Playback → Player engine (Android TV): Media3 or mpv, from the next video on.
class _EngineRow extends StatelessWidget {
  const _EngineRow();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: PlayerEngine.changes,
    builder: (context, _) => Column(
      children: [
        SettingsRow(
          title: 'Player engine',
          subtitle: PlayerEngine.isMedia3
              ? "Media3 is Android's own player. "
                    'Upscaling, ambient lighting, the 5.1 limit and some subtitle styling need mpv. Applies from the next video'
              : 'mpv has upscaling, ambient lighting, the 5.1 limit and every subtitle style. Applies from the next video',
          below: SettingsChoice<String>(
            value: PlayerEngine.current,
            options: const [PlayerEngine.media3, PlayerEngine.mpv],
            label: (v) => v == PlayerEngine.media3 ? 'Media3' : 'mpv',
            onChanged: PlayerEngine.choose,
          ),
        ),
        // (only Media3 hands a video over)
        if (PlayerEngine.isMedia3)
          SettingsRow(
            title: "Switch to mpv when Media3 can't play",
            subtitle: 'mpv carries on from the same spot. Off: the video is said not to play, and you pick another source',
            trailing: SettingsToggle(AppSettings.mpvHandOver),
          ),
        if (PlayerEngine.isMedia3)
          ValueListenableBuilder<String>(
            valueListenable: AppSettings.videoDecoding,
            builder: (context, _, _) => SettingsRow(
              title: 'Video decoding',
              subtitle: '${PlayerEngine.decodingNote(PlayerEngine.videoDecoding)}. Applies from the next video',
              below: SettingsChoice<String>(
                value: PlayerEngine.videoDecoding,
                options: PlayerEngine.decodings,
                label: PlayerEngine.decodingLabel,
                onChanged: PlayerEngine.chooseVideoDecoding,
              ),
            ),
          ),
      ],
    ),
  );
}

/// Settings → Playback → Recent playbacks: the report cards of the last few videos opened,
/// kept after the player has closed, so one that never started can still be photographed and
/// reported after another has been tried (the player's own Stream info shows the same while it
/// is open).
class _RecentPlaybacksRow extends StatefulWidget {
  const _RecentPlaybacksRow();

  @override
  State<_RecentPlaybacksRow> createState() => _RecentPlaybacksRowState();
}

class _RecentPlaybacksRowState extends State<_RecentPlaybacksRow> {
  @override
  void initState() {
    super.initState();
    PlaybackReport.load();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: PlaybackReport.recent,
    builder: (context, reports, _) => SettingsRow(
      title: 'Recent playbacks',
      subtitle: reports.isEmpty
          ? 'Nothing played yet. The last ${PlaybackReport.keepCount} videos you open are kept here, each with a report card to photograph when one will not play'
          : 'The last ${PlaybackReport.keepCount} videos you opened. Pick one for its report card, and take a photo of it when you report a problem',
      below: reports.isEmpty ? null : RecentPlaybackList(reports: reports, onOpen: (r) => showReportCard(context, r)),
    ),
  );
}

/// Settings → Playback → Skip buttons: which of Skip intro, recap, preview and credits the
/// player offers. Each is on or off by itself; a part whose button is off just plays.
class _SkipButtons extends StatelessWidget {
  const _SkipButtons();

  static const _names = {
    SegmentKind.intro: 'Intro',
    SegmentKind.recap: 'Recap',
    SegmentKind.preview: 'Preview',
    SegmentKind.credits: 'Credits',
  };

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
    valueListenable: AppSettings.skipButtonsOff,
    builder: (context, value, _) {
      final off = value.split(',').where((s) => s.isNotEmpty).toSet();
      void flip(SegmentKind k) {
        final next = {...off};
        if (!next.remove(k.name)) next.add(k.name);
        AppSettings.skipButtonsOff.set([for (final x in SegmentKind.values) if (next.contains(x.name)) x.name].join(','));
      }

      return SettingsRow(
        title: 'Skip buttons',
        subtitle: 'Which ones the player offers. A part you turn off just plays',
        below: Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(color: VyseColors.ink.withValues(alpha: .05), borderRadius: BorderRadius.circular(10)),
          child: Wrap(spacing: 2, runSpacing: 2, children: [
            for (final k in SegmentKind.values)
              Pressable(
                tooltip: '${off.contains(k.name) ? 'Offer' : 'Stop offering'} ${k.action}',
                onTap: () => flip(k),
                builder: (context, hovered, _) {
                  final on = !off.contains(k.name);
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(7),
                      color: on ? VyseColors.ink.withValues(alpha: .16) : VyseColors.ink.withValues(alpha: hovered ? .06 : 0),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(on ? Icons.check_rounded : Icons.close_rounded, size: 15, color: on ? VyseColors.accent : VyseColors.textFaint),
                      const SizedBox(width: 6),
                      Text(_names[k]!, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: on ? VyseColors.text : VyseColors.textDim)),
                    ]),
                  );
                },
              ),
          ]),
        ),
      );
    },
  );
}

/// Settings → Playback: your own order for "Autoplay the best source". Each step says what a
/// source has to be (a quality, a sound format, its channels; any of them left open), and the
/// first step your addons have something for is what plays.
class _AutoplayOrder extends StatelessWidget {
  const _AutoplayOrder();

  static const _example = [
    AutoplayStep(quality: '4K'),
    AutoplayStep(quality: '1080p', audio: 'Atmos', channels: '7.1'),
    AutoplayStep(quality: '1080p', audio: 'Dolby Digital', channels: '7.1'),
    AutoplayStep(quality: '1080p', channels: '5.1'),
    AutoplayStep(quality: '1080p'),
  ];

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([AppSettings.autoplayOrder, AppSettings.autoplayRest]),
    builder: (context, _) {
      final steps = AutoplayOrder.steps;
      void move(int from, int to) {
        final next = [...steps];
        next.insert(to, next.removeAt(from));
        AutoplayOrder.save(next);
      }

      return SettingsSection(
        title: 'Autoplay order',
        subtitle: 'What "Autoplay the best source" goes for, from the top down: the first step your addons have a source for plays, '
            "and if that one doesn't play, the next one down does. Leave a box on Any to take whatever it is. "
            'Dolby Digital also takes Dolby Digital+, and DTS takes DTS-HD.',
        children: [
          if (steps.isNotEmpty)
            ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              itemCount: steps.length,
              // ignore: deprecated_member_use
              onReorder: reorderTo(move),
              proxyDecorator: (child, _, _) => Material(
                color: Colors.transparent,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xFF151826),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: VyseColors.accent.withValues(alpha: .35)),
                    boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 18, offset: Offset(0, 6))],
                  ),
                  child: child,
                ),
              ),
              itemBuilder: (context, i) => _StepRow(
                key: ValueKey('$i ${steps[i].label}'),
                step: steps[i],
                index: i,
                count: steps.length,
                onChange: (s) => AutoplayOrder.save([...steps]..[i] = s),
                onMove: (d) => move(i, i + d),
                onRemove: () => AutoplayOrder.save([...steps]..removeAt(i)),
              ),
            ),
          SettingsRow(
            title: steps.isEmpty ? 'No steps yet' : 'Another step',
            subtitle: steps.isEmpty ? 'Autoplay decides by itself: 4K first, then the best sound' : 'It goes at the bottom: set it, then move it to where it belongs',
            trailing: SettingsButton(label: 'Add a step', icon: Icons.add_rounded, primary: steps.isEmpty, onTap: () => AutoplayOrder.save([...steps, const AutoplayStep()])),
          ),
          if (steps.isEmpty)
            SettingsRow(
              title: 'Start from an example',
              subtitle: '4K, then 1080p with Atmos 7.1, then with Dolby Digital 7.1, then with 5.1, then any 1080p',
              trailing: SettingsButton(label: 'Use it', icon: Icons.auto_awesome_rounded, onTap: () => AutoplayOrder.save(_example)),
            )
          else ...[
            SettingsRow(
              title: 'When no step has a source',
              subtitle: 'On: play the best of what there is. Off: open the sources list to pick from',
              trailing: SettingsToggle(AppSettings.autoplayRest),
            ),
            SettingsRow(
              title: 'Clear the order',
              subtitle: 'Back to deciding by itself',
              trailing: SettingsButton(label: 'Clear', icon: Icons.restart_alt_rounded, onTap: () => AutoplayOrder.save(const [])),
            ),
          ],
        ],
      );
    },
  );
}

class _StepRow extends StatelessWidget {
  const _StepRow({super.key, required this.step, required this.index, required this.count, required this.onChange, required this.onMove, required this.onRemove});
  final AutoplayStep step;
  final int index;
  final int count;
  final ValueChanged<AutoplayStep> onChange;
  final ValueChanged<int> onMove;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final s = step;
    final phone = Layout.isPhone(context);
    final handle = ReorderableDragStartListener(
      index: index,
      child: MouseRegion(
        cursor: SystemMouseCursors.grab,
        child: Padding(
          padding: EdgeInsets.only(right: 10),
          child: Icon(Icons.drag_indicator_rounded, size: 20, color: VyseColors.textFaint),
        ),
      ),
    );
    final badge = Container(
      width: 34,
      height: 34,
      alignment: Alignment.center,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(9), color: VyseColors.accent.withValues(alpha: .16)),
      child: Text('${index + 1}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: VyseColors.accent)),
    );
    final picks = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _StepPick(
          any: 'Any quality',
          value: s.quality,
          options: AutoplayStep.qualities,
          onPick: (v) => onChange(AutoplayStep(quality: v, audio: s.audio, channels: s.channels)),
        ),
        _StepPick(
          any: 'Any sound',
          value: s.audio,
          options: AutoplayStep.audios,
          label: (a) => a == 'Atmos' ? 'Dolby Atmos' : a,
          onPick: (v) => onChange(AutoplayStep(quality: s.quality, audio: v, channels: s.channels)),
        ),
        _StepPick(
          any: 'Any channels',
          value: s.channels,
          options: AutoplayStep.layouts,
          label: (c) => c == '2.0' ? 'Stereo' : c,
          onPick: (v) => onChange(AutoplayStep(quality: s.quality, audio: s.audio, channels: v)),
        ),
      ],
    );
    final controls = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SettingsIconAction(icon: Icons.arrow_upward_rounded, tooltip: 'Try it sooner', onTap: index == 0 ? null : () => onMove(-1)),
        SettingsIconAction(icon: Icons.arrow_downward_rounded, tooltip: 'Try it later', onTap: index == count - 1 ? null : () => onMove(1)),
        const SizedBox(width: 4),
        SettingsIconAction(icon: Icons.close_rounded, tooltip: 'Remove this step', danger: true, onTap: onRemove),
      ],
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (index > 0) Divider(height: 1, thickness: 1, color: VyseColors.stroke),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: phone
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [handle, badge, const SizedBox(width: 14), Expanded(child: picks)]),
                    const SizedBox(height: 8),
                    Align(alignment: Alignment.centerRight, child: controls),
                  ],
                )
              : Row(children: [handle, badge, const SizedBox(width: 16), Expanded(child: picks), const SizedBox(width: 16), controls]),
        ),
      ],
    );
  }
}

/// One part of a step: a menu of what it can ask for, with "Any" on top.
class _StepPick extends StatelessWidget {
  const _StepPick({required this.any, required this.value, required this.options, required this.onPick, this.label});
  final String any;
  final String? value;
  final List<String> options;
  final ValueChanged<String?> onPick;
  final String Function(String)? label;

  String _name(String o) => label?.call(o) ?? o;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    tooltip: '',
    color: VyseColors.surfaceHi,
    initialValue: value ?? '',
    onSelected: (v) => onPick(v.isEmpty ? null : v),
    itemBuilder: (_) => [
      PopupMenuItem(value: '', height: 38, child: Text(any)),
      for (final o in options) PopupMenuItem(value: o, height: 38, child: Text(_name(o))),
    ],
    child: Container(
      padding: const EdgeInsets.fromLTRB(14, 9, 8, 9),
      decoration: BoxDecoration(
        color: value == null ? VyseColors.ink.withValues(alpha: .06) : VyseColors.accent.withValues(alpha: .16),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value == null ? any : _name(value!),
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: value == null ? VyseColors.textDim : VyseColors.text),
          ),
          const SizedBox(width: 4),
          Icon(Icons.expand_more_rounded, size: 18, color: VyseColors.textDim),
        ],
      ),
    ),
  );
}
