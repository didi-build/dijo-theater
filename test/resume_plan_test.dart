// Where a film or episode starts when the player opens it, and which subtitle and timing come
// back with it (lib/data/playback/resume_plan.dart).
import 'package:flutter_test/flutter_test.dart';
import 'package:vyse_tv/data/catalog/tmdb.dart' show Media;
import 'package:vyse_tv/data/playback/resume_plan.dart';
import 'package:vyse_tv/data/playback/watch_progress.dart';

const _show = Media(id: 1, title: 'Show', isTv: true);
const _french = {'lang': 'fr', 'url': 'https://subs.test/fr.srt'};

WatchEntry left({int at = 600, int of = 2400, int? season = 1, int? episode = 2, Map<String, dynamic>? subtitle, double subDelay = 0}) => WatchEntry(
  media: _show,
  position: Duration(seconds: at),
  duration: Duration(seconds: of),
  updated: DateTime(2026),
  season: season,
  episode: episode,
  subtitle: subtitle,
  subDelay: subDelay,
);

void main() {
  group('where it starts', () {
    test('where you left this episode', () {
      expect(planResume(saved: left(), season: 1, episode: 2).resumeAt, const Duration(seconds: 600));
    });

    test('from the beginning once you had finished it', () {
      expect(planResume(saved: left(at: 2350), season: 1, episode: 2).resumeAt, isNull);
    });

    test('from the beginning for another episode than the one you left', () {
      expect(planResume(saved: left(), season: 1, episode: 3).resumeAt, isNull);
    });

    test('a spot asked for (a source switched mid-video) comes first', () {
      expect(planResume(saved: left(), season: 1, episode: 2, override: const Duration(seconds: 42)).resumeAt, const Duration(seconds: 42));
    });

    test("a party guest starts where the room is, once it is past the first seconds", () {
      expect(planResume(saved: left(), season: 1, episode: 2, follower: true, roomAt: 1234.5).resumeAt, const Duration(milliseconds: 1234500));
      expect(planResume(follower: true, roomAt: 3).resumeAt, isNull);
    });

    test("the room's spot is only a guest's", () {
      expect(planResume(saved: left(), season: 1, episode: 2, roomAt: 1234).resumeAt, const Duration(seconds: 600));
    });
  });

  group('the subtitle that comes back', () {
    test('the one you had for this episode, with its delay', () {
      final p = planResume(saved: left(subtitle: _french, subDelay: 1.5), season: 1, episode: 2);
      expect(p.subtitle, _french);
      expect(p.subDelay, 1.5);
      expect(p.delayIsAuto, isFalse);
    });

    test('a delay the automatic sync set says so: it may be timed again', () {
      final p = planResume(saved: left(subtitle: {..._french, 'autoSync': true}, subDelay: -2), season: 1, episode: 2);
      expect(p.subDelay, -2);
      expect(p.delayIsAuto, isTrue);
    });

    test('subtitles turned off come back off, and the delay is left alone', () {
      final p = planResume(saved: left(subtitle: {'off': true}, subDelay: 3), season: 1, episode: 2);
      expect(p.subtitle, {'off': true});
      expect(p.subDelay, isNull);
    });

    test('none for another episode, nor for a party guest (the host\'s comes instead)', () {
      expect(planResume(saved: left(subtitle: _french), season: 1, episode: 3).subtitle, isNull);
      expect(planResume(saved: left(subtitle: _french), season: 1, episode: 2, follower: true).subtitle, isNull);
    });
  });

  test('a film: no season or episode on either side', () {
    expect(planResume(saved: left(season: null, episode: null)).resumeAt, const Duration(seconds: 600));
  });
}
