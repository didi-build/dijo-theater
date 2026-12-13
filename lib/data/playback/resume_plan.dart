/// Where a film or episode starts when the player opens it, and which subtitle and timing come
/// back with it. A party guest starts where the room is; anyone else where they left off,
/// unless they had finished it. Carrying on with the same film or episode, the subtitle you had
/// (and its delay) beats Settings; a guest takes the host's instead.
library;

import 'watch_progress.dart';

/// What [planResume] decided. [resumeAt]: null starts from the beginning. [subtitle]: the one
/// to put back (`{'off': true}`: none, chosen so). [subDelay]: its delay, null to leave the
/// delay as it is; [delayIsAuto]: the automatic sync set it, so it may be timed again.
typedef ResumePlan = ({Duration? resumeAt, Map<String, dynamic>? subtitle, double? subDelay, bool delayIsAuto});

/// The plan for episode [season]/[episode] (both null for a film). [saved]: where this title
/// was left. [override]: a spot asked for (a source switched mid-video). [follower]: a party
/// guest, with the room at [roomAt] seconds when it is on this same episode (null otherwise).
ResumePlan planResume({
  WatchEntry? saved,
  int? season,
  int? episode,
  Duration? override,
  bool follower = false,
  double? roomAt,
}) {
  if (follower && override == null && roomAt != null && roomAt > 5) override = Duration(milliseconds: (roomAt * 1000).round());
  final sameEp = saved != null && saved.season == season && saved.episode == episode;
  final resumeAt = override ?? (sameEp && saved.fraction < WatchProgress.finishedAt ? saved.position : null);
  final subtitle = sameEp && !follower ? saved.subtitle : null;
  if (subtitle == null || subtitle['off'] == true) return (resumeAt: resumeAt, subtitle: subtitle, subDelay: null, delayIsAuto: false);
  return (resumeAt: resumeAt, subtitle: subtitle, subDelay: saved!.subDelay, delayIsAuto: subtitle['autoSync'] == true);
}
