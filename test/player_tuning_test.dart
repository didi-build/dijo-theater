// The arithmetic behind the player's picture and sound settings (lib/screens/player/player_tuning.dart).
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/mpv/mpv.dart' as pz;
import 'package:vyse_tv/screens/player/player_tuning.dart';

void main() {
  group('brightness', () {
    test('is kept between 50% and 200%', () {
      expect(pictureBrightness(20), 50);
      expect(pictureBrightness(130), 130);
      expect(pictureBrightness(400), 200);
    });

    test('steps by a press, stops at the ends, and \\ puts it back to 100', () {
      expect(steppedBrightness(100, 10), 110);
      expect(steppedBrightness(60, -10), 50);
      expect(steppedBrightness(50, -10), 50);
      expect(steppedBrightness(200, 10), 200);
      expect(steppedBrightness(150, 0), 100);
    });

    test('is said as the player can show it', () {
      expect(brightnessNote(100, mpv: true), 'Brightness: as it comes');
      expect(brightnessNote(120, mpv: true), 'Brightness 120%');
      expect(brightnessNote(80, mpv: false), 'Brightness 80%');
      expect(brightnessNote(120, mpv: false), 'Brighter needs the mpv player (Settings > Playback)');
    });

    test('mpv: gamma both ways, brightness only when dimming', () {
      expect(mpvBrightness(100), (gamma: 0, brightness: 0));
      expect(mpvBrightness(200), (gamma: 50, brightness: 0));
      expect(mpvBrightness(150), (gamma: 25, brightness: 0));
      expect(mpvBrightness(50), (gamma: -25, brightness: -10));
    });
  });

  group('sound', () {
    test('the channel setting, with anything unknown as the original', () {
      expect(channelLimitOf('surround51'), pz.AudioChannelLimit.surround51);
      expect(channelLimitOf('stereo'), pz.AudioChannelLimit.stereo);
      expect(channelLimitOf('original'), pz.AudioChannelLimit.original);
      expect(channelLimitOf('7.1?'), pz.AudioChannelLimit.original);
    });

    test('lip-sync nudges stay within five seconds', () {
      expect(nudgedAudioDelay(0, 50), 50);
      expect(nudgedAudioDelay(-4980, -50), -5000);
      expect(nudgedAudioDelay(5000, 50), 5000);
    });

    test('lip-sync is said in seconds, signed', () {
      expect(audioDelayLabel(0), 'In sync');
      expect(audioDelayLabel(50), '+0.05 s');
      expect(audioDelayLabel(-1250), '−1.25 s');
    });
  });

  group('zoom', () {
    test('is kept between 50% and 200%', () {
      expect(clampedZoom(10), 50);
      expect(clampedZoom(125), 125);
      expect(clampedZoom(300), 200);
    });

    test('mpv takes it as log2', () {
      expect(mpvVideoZoom(100), '0.0000');
      expect(mpvVideoZoom(200), '1.0000');
      expect(mpvVideoZoom(50), '-1.0000');
    });
  });
}
