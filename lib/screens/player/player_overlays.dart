/// What the player draws over the picture: the backdrop while it loads, the spinner, the badges
/// (skipping, fast-forward), the phone's transport buttons, the swipe readout, the unlock button,
/// and the party and voice controls.
library;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/layout.dart';
import '../../core/theme.dart';
import '../../data/app_settings.dart';
import '../../data/catalog/tmdb.dart' hide Video;
import '../../data/party/voice.dart';
import '../../data/playback/intro_db.dart';
import '../../widgets/common.dart';
import '../../widgets/hero_carousel.dart' show screenDecodeWidth;
import 'volume_slider.dart';

class PlayerBackdrop extends StatelessWidget {
  const PlayerBackdrop({super.key, required this.media});
  final Media media;

  @override
  Widget build(BuildContext context) {
    final url = media.backdrop(Layout.isPhone(context) ? 'w1280' : 'original');
    return Stack(fit: StackFit.expand, children: [
      if (url != null)
        CachedNetworkImage(
          imageUrl: url,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.low,
          memCacheWidth: screenDecodeWidth(context),
          fadeInDuration: const Duration(milliseconds: 500),
          placeholder: (_, _) => media.backdrop() == null
              ? const ColoredBox(color: Colors.black)
              : Image(image: ResizeImage(CachedNetworkImageProvider(media.backdrop()!), width: screenDecodeWidth(context)), fit: BoxFit.cover),
          errorWidget: (_, _, _) => const ColoredBox(color: Colors.black),
        ),
      ColoredBox(color: Colors.black.withValues(alpha: .55)),
      const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x99000000), Color(0x00000000), Color(0x00000000), Color(0xCC000000)],
            stops: [0, .2, .65, 1],
          ),
        ),
      ),
    ]);
  }
}

/// What taps on a side of the picture skipped, at that side.
class PlayerSkipBadge extends StatelessWidget {
  const PlayerSkipBadge({super.key, required this.forward, required this.seconds});
  final bool forward;
  final int seconds;

  @override
  Widget build(BuildContext context) {
    final icon = Icon(forward ? Icons.fast_forward_rounded : Icons.fast_rewind_rounded, size: 22, color: Colors.white);
    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: .55), borderRadius: BorderRadius.circular(28)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (!forward) ...[icon, const SizedBox(width: 6)],
          Text(
            '${forward ? '+' : '−'}${seconds}s',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Colors.white, fontFeatures: [FontFeature.tabularFigures()]),
          ),
          if (forward) ...[const SizedBox(width: 6), icon],
        ]),
      ),
    );
  }
}

/// Shown while the picture is held down: playing at 2x.
class PlayerFastBadge extends StatelessWidget {
  const PlayerFastBadge({super.key});

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(color: Colors.black.withValues(alpha: .55), borderRadius: BorderRadius.circular(18)),
      child: const Row(mainAxisSize: MainAxisSize.min, children: [
        Text('2x', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Colors.white)),
        SizedBox(width: 4),
        Icon(Icons.fast_forward_rounded, size: 18, color: Colors.white),
      ]),
    ),
  );
}

class PlayerSpinner extends StatelessWidget {
  const PlayerSpinner({super.key, this.note});
  final String? note;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      SizedBox.square(
        dimension: 46,
        child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white, strokeCap: StrokeCap.round),
      ),
      AnimatedSize(
        duration: const Duration(milliseconds: 200),
        child: note == null
            ? const SizedBox(width: 0)
            : Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(note!, style: const TextStyle(fontSize: 13, color: VyseDark.textDim)),
              ),
      ),
    ]),
  );
}

/// Why the video is not playing, where the spinner was: what happened, why, and what to do.
class PlaybackProblem extends StatelessWidget {
  const PlaybackProblem({super.key, required this.title, required this.why, required this.hint});
  final String title;
  final String why;
  final String hint;

  static String _sentence(String s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: LayoutBuilder(
      builder: (context, box) {
        // A watch party's tile is too small for the three lines: there, what happened and why.
        if (box.maxHeight < 260 || box.maxWidth < 300) {
          return Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              why.isEmpty ? title : '$title: $why',
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12.5, height: 1.3, fontWeight: FontWeight.w600, color: Colors.white),
            ),
          );
        }
        return ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.error_outline_rounded, size: 34, color: Colors.white),
              const SizedBox(height: 12),
              Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: Colors.white)),
              for (final line in [why, hint])
                if (line.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(_sentence(line), textAlign: TextAlign.center, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, height: 1.35, color: VyseDark.textDim)),
                  ),
            ]),
          ),
        );
      },
    ),
  );
}

class PlayerPhoneTransport extends StatelessWidget {
  const PlayerPhoneTransport({super.key, required this.paused, required this.buffering, required this.note, required this.onPause, required this.onSeek, required this.position});
  final bool paused;
  final bool buffering;
  final String? note;
  final VoidCallback onPause;
  final ValueChanged<Duration> onSeek;
  final ValueListenable<Duration> position;

  @override
  Widget build(BuildContext context) {
    final seek = AppSettings.seekSeconds.value;
    final (back, fwd) = switch (seek) {
      5 => (Icons.replay_5_rounded, Icons.forward_5_rounded),
      10 => (Icons.replay_10_rounded, Icons.forward_10_rounded),
      30 => (Icons.replay_30_rounded, Icons.forward_30_rounded),
      _ => (Icons.fast_rewind_rounded, Icons.fast_forward_rounded), // no numbered icon for 15
    };
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Row(mainAxisSize: MainAxisSize.min, children: [
        PlayerIconButton(icon: back, tooltip: 'Back ${seek}s', size: 30, onTap: () => onSeek(position.value - Duration(seconds: seek))),
        const SizedBox(width: 36),
        Pressable(
          onTap: onPause,
          autofocus: true, // with a D-pad, the controls start here when they come up
          builder: (context, _, pressed) => AnimatedScale(
            scale: pressed ? .92 : 1,
            duration: const Duration(milliseconds: 120),
            // buffering: the spinner takes the button's place (it still pauses), not a ring
            // squeezed round its corners
            child: SizedBox.square(
              dimension: 72,
              child: Center(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 160),
                  child: buffering && !paused
                      ? const SizedBox.square(
                          key: ValueKey('wait'),
                          dimension: 46,
                          child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white, strokeCap: StrokeCap.round),
                        )
                      : Container(
                          key: const ValueKey('button'),
                          width: 62,
                          height: 62,
                          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                          child: Icon(paused ? Icons.play_arrow_rounded : Icons.pause_rounded, size: 36, color: Colors.black),
                        ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 36),
        PlayerIconButton(icon: fwd, tooltip: 'Forward ${seek}s', size: 30, onTap: () => onSeek(position.value + Duration(seconds: seek))),
      ]),
      if (note != null) ...[
        const SizedBox(height: 14),
        // (a short note sits as it did; a long one, why a link did not play, wraps in the middle)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Text(note!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5, color: VyseDark.textDim)),
        ),
      ],
    ]);
  }
}

class PlayerIconButton extends StatelessWidget {
  const PlayerIconButton({super.key, required this.icon, required this.tooltip, required this.onTap, this.size = 24});
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) => Pressable(
    tooltip: tooltip,
    onTap: onTap,
    builder: (context, hovered, pressed) => AnimatedScale(
      scale: pressed ? .88 : (hovered ? 1.12 : 1),
      duration: const Duration(milliseconds: 130),
      child: SizedBox.square(
        dimension: size + 20,
        child: Icon(icon, size: size, color: hovered ? Colors.white : const Color(0xFFE8E9F0)),
      ),
    ),
  );
}

/// "Skip intro" and friends: a glass pill with a thin line showing how far through the part
/// playback is.
class PlayerSkipButton extends StatelessWidget {
  const PlayerSkipButton({super.key, required this.segment, required this.position, required this.duration, required this.compact, required this.onTap});
  final Segment segment;
  final ValueListenable<Duration> position;
  final ValueListenable<Duration> duration;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    builder: (context, hovered, pressed) => AnimatedScale(
      scale: pressed ? .95 : (hovered ? 1.03 : 1),
      duration: const Duration(milliseconds: 140),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(compact ? 22 : 26),
        child: Container(
          decoration: BoxDecoration(
            color: hovered ? const Color(0xF51A1C26) : const Color(0xE6101118),
            border: Border.all(color: Colors.white.withValues(alpha: hovered ? .28 : .14)),
            borderRadius: BorderRadius.circular(compact ? 22 : 26),
          ),
          child: Stack(children: [
            Padding(
              padding: EdgeInsets.fromLTRB(compact ? 16 : 20, compact ? 10 : 13, compact ? 14 : 18, compact ? 10 : 13),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(
                  segment.kind.action,
                  style: TextStyle(fontSize: compact ? 13.5 : 15, fontWeight: FontWeight.w800, letterSpacing: -.1),
                ),
                const SizedBox(width: 8),
                Icon(Icons.fast_forward_rounded, size: compact ? 18 : 20, color: VyseColors.accent),
              ]),
            ),
            // progress through the part
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: ValueListenableBuilder<Duration>(
                valueListenable: position,
                builder: (context, p, _) {
                  final end = segment.end ?? duration.value;
                  final span = (end - segment.start).inMilliseconds;
                  final f = span <= 0 ? 0.0 : ((p - segment.start).inMilliseconds / span).clamp(0.0, 1.0);
                  return Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: f,
                      child: Container(height: 2.5, color: VyseColors.accent.withValues(alpha: .85)),
                    ),
                  );
                },
              ),
            ),
          ]),
        ),
      ),
    ),
  );
}

class PlayerUnlockButton extends StatelessWidget {
  const PlayerUnlockButton({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    tooltip: 'Unlock',
    onTap: onTap,
    builder: (context, _, pressed) => AnimatedScale(
      scale: pressed ? .92 : 1,
      duration: const Duration(milliseconds: 120),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 18, 12),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: .6), borderRadius: BorderRadius.circular(28)),
        child: const Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.lock_rounded, size: 22),
          SizedBox(width: 8),
          Text('Tap to unlock', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
        ]),
      ),
    ),
  );
}

/// The level while a swipe changes volume or brightness. The volume's bar runs to [maxVolume],
/// marked at 100%; above it (the boost) the bar's end and the number wear the accent.
class PlayerSwipeHud extends StatelessWidget {
  const PlayerSwipeHud({super.key, required this.brightness, required this.value, this.maxVolume = fullVolume});
  final bool brightness;

  /// Brightness: 0 to 1. Volume: 0 to [maxVolume], in percent.
  final double value;
  final double maxVolume;

  @override
  Widget build(BuildContext context) {
    final percent = brightness ? value * 100 : value;
    final boosted = !brightness && volumeBoosted(percent);
    final icon = brightness
        ? (value < .35 ? Icons.brightness_low_rounded : (value < .7 ? Icons.brightness_medium_rounded : Icons.brightness_high_rounded))
        : (value == 0 ? Icons.volume_off_rounded : (value < 50 ? Icons.volume_down_rounded : Icons.volume_up_rounded));
    final boost = !brightness && maxVolume > fullVolume;
    return Container(
      width: 200,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(color: Colors.black.withValues(alpha: .62), borderRadius: BorderRadius.circular(24)),
      child: Row(children: [
        Icon(icon, size: 20, color: boosted ? VyseColors.accent : null),
        const SizedBox(width: 12),
        Expanded(
          child: LevelBar(
            value: brightness ? value : value / maxVolume,
            mark: boost ? fullVolume / maxVolume : null,
          ),
        ),
        const SizedBox(width: 12),
        // as wide as "100%" at any text size, so the number never drops to a second line
        Stack(alignment: Alignment.centerRight, children: [
          const Opacity(opacity: 0, child: Text('100%', softWrap: false, style: _number)),
          Text(
            '${percent.round()}%',
            softWrap: false,
            semanticsLabel: brightness ? 'Brightness ${percent.round()}%' : 'Volume ${percent.round()}%',
            style: boosted ? _number.copyWith(color: VyseColors.accent) : _number,
          ),
        ]),
      ]),
    );
  }

  static const _number = TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()]);
}

/// "Watch party" over the video: who's in charge.
class PlayerPartyPill extends StatelessWidget {
  const PlayerPartyPill({super.key, required this.host, this.control = false, this.waitingFor = const []});
  final bool host;
  final bool control; // may play and pause for everyone
  final List<String> waitingFor; // people still loading

  @override
  Widget build(BuildContext context) {
    final n = waitingFor.length;
    return Glass(
      solid: true, // over the video: a blur can't see the player's native video surface
      radius: 20,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(n > 0 ? Icons.hourglass_top_rounded : Icons.groups_rounded, size: 16, color: VyseColors.accent),
          const SizedBox(width: 8),
          Text(
            n > 0
                ? 'Waiting for ${n == 1 ? waitingFor.first : '${waitingFor.first} and ${n - 1} more'} to load…'
                : host
                ? "Watch party · you're the host"
                : control
                ? 'Watch party · you can play and pause for everyone'
                : 'Watch party · the host controls playback',
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

/// Mute and deafen for the room's voice call, without leaving the video.
class PlayerVoiceButtons extends StatelessWidget {
  const PlayerVoiceButtons({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([Voice.state, Voice.micOn, Voice.noMic, Voice.deafened, Voice.pushToTalk, Voice.talking]),
    builder: (context, _) {
      if (Voice.state.value != VoiceState.on) return const SizedBox.shrink();
      final deaf = Voice.deafened.value;
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // (a device with no microphone listens only: no mic button)
          if (Voice.noMic.value)
            const SizedBox.shrink()
          else if (Voice.pushToTalk.value)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Icon(
                Voice.talking.value ? Icons.mic_rounded : Icons.mic_none_rounded,
                size: 22,
                color: Voice.talking.value ? const Color(0xFF3DDC97) : VyseDark.textDim,
              ),
            )
          else
            PlayerIconButton(
              icon: Voice.micOn.value && !deaf ? Icons.mic_rounded : Icons.mic_off_rounded,
              tooltip: Voice.micOn.value && !deaf ? 'Mute' : 'Unmute',
              onTap: Voice.toggleMic,
            ),
          PlayerIconButton(icon: deaf ? Icons.headset_off_rounded : Icons.headset_rounded, tooltip: deaf ? 'Undeafen' : 'Deafen', onTap: Voice.toggleDeafen),
          const SizedBox(width: 6),
        ],
      );
    },
  );
}
