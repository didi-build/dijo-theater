/// The arithmetic behind the player's picture and sound settings: brightness, lip-sync, the
/// channel limit and zoom, as numbers and words. The page sends them to the player; nothing here
/// touches it, so each can be tested on its own.
library;

import 'dart:math' as math;

import '../../mpv/mpv.dart' as pz;

/// The picture's brightness in percent as it may be set: 50% to 200%, 100 as it comes.
int pictureBrightness(int setting) => setting.clamp(50, 200);

/// [current] after a press of [ or ] (by -10 or 10), or \ (by 0: back to as it comes).
int steppedBrightness(int current, int by) => by == 0 ? 100 : (current + by).clamp(50, 200);

/// What the player says after a brightness press. Without mpv the picture can only be dimmed
/// (a shade over it), so brighter is said to need mpv.
String brightnessNote(int percent, {required bool mpv}) => percent == 100
    ? 'Brightness: as it comes'
    : (!mpv && percent > 100 ? 'Brighter needs the mpv player (Settings > Playback)' : 'Brightness $percent%');

/// How mpv draws [percent] on the GPU: mostly gamma, so black bars stay black, and a little
/// brightness when dimming.
({int gamma, int brightness}) mpvBrightness(int percent) => (
  gamma: ((percent - 100) * .5).round().clamp(-50, 50),
  brightness: percent < 100 ? ((percent - 100) * .2).round() : 0,
);

/// Settings > Playback's channel choice as the player takes it.
pz.AudioChannelLimit channelLimitOf(String setting) => switch (setting) {
  'surround51' => pz.AudioChannelLimit.surround51,
  'stereo' => pz.AudioChannelLimit.stereo,
  _ => pz.AudioChannelLimit.original,
};

/// The lip-sync delay after a nudge of [by] milliseconds: within five seconds either way.
int nudgedAudioDelay(int ms, int by) => (ms + by).clamp(-5000, 5000);

/// The lip-sync delay as the Audio menu says it.
String audioDelayLabel(int ms) {
  if (ms == 0) return 'In sync';
  return '${ms > 0 ? '+' : '−'}${(ms.abs() / 1000).toStringAsFixed(2)} s';
}

/// The picture's zoom in percent as it may be set: 50% to 200%.
int clampedZoom(int percent) => percent.clamp(50, 200);

/// [percent] as mpv's `video-zoom`, which is log2 (0 as it comes, 1 twice the size).
String mpvVideoZoom(int percent) => (math.log(percent / 100) / math.ln2).toStringAsFixed(4);
