/// What plays when a stream picked from your addons doesn't: the next one lined up behind it.
///
/// Two queues. "Autoplay the best source" (Settings > Playback): the Next episode button plays
/// the best match by your autoplay order, and the next best ones wait behind it. A watch
/// party's guest: the host's plugin, run here, finds this device's links most like the host's,
/// and the next closest wait behind the first.
///
/// It only keeps the queues and decides; the player page plays what it hands out.
library;

import 'addons.dart';

class AddonFallback {
  /// How many of the next best are tried after the first, at most.
  static const bestTries = 4;

  /// How many of the next closest (a guest's, from the host's plugin) are tried, at most.
  static const closestTries = 3;

  bool _bestPicked = false; // what's playing was chosen for you (by Next), not picked by hand
  List<AddonPick> _bestRest = const []; // the next best ones, should it not play
  int _bestTried = 0;
  List<AddonPick> _closestRest = const []; // a party guest's: the host's plugin's next closest links here
  int _closestTried = 0;

  /// What's playing was chosen for you by Next, not picked by hand.
  bool get bestPicked => _bestPicked;

  /// [found], best first: the first plays, the rest wait behind it.
  void best(List<AddonPick> found) {
    _bestPicked = true;
    _bestRest = found.sublist(1);
    _bestTried = 0;
  }

  /// A stream picked by hand, or followed from the one before: nothing waits behind it.
  void picked() {
    _bestPicked = false;
    _bestRest = const [];
  }

  /// A guest's links from the host's plugin, closest first: the first plays, the rest wait.
  void closest(List<AddonPick> found) {
    _closestRest = found.isEmpty ? const [] : found.sublist(1);
    _closestTried = 0;
  }

  /// What plays next, now that the stream playing didn't, and the note to show while it
  /// loads; null when nothing is left to try. [follower]: a party guest, whose [fromPlugin]
  /// link (from the host's plugin) has its next closest. [autoplayBest]: the setting is on.
  ({AddonPick pick, String note})? next({required bool follower, required bool fromPlugin, required bool autoplayBest}) {
    if (follower && fromPlugin && _closestRest.isNotEmpty && _closestTried < closestTries) {
      _closestTried++;
      final pick = _closestRest.first;
      _closestRest = _closestRest.sublist(1);
      return (pick: pick, note: "That one didn't play. Trying the next closest…");
    }
    if (!_bestPicked || !autoplayBest || _bestRest.isEmpty || _bestTried >= bestTries) return null;
    _bestTried++;
    final pick = _bestRest.first;
    _bestRest = _bestRest.sublist(1);
    return (pick: pick, note: "That one didn't play. Trying the next best…");
  }

  /// [list] (best first) with the stream of [group]'s release moved to the front when it ranks
  /// as well as the best: the next episode stays with the release you were watching.
  static List<AddonStream> sameReleaseFirst(List<AddonStream> list, String? group) {
    if (group == null || list.isEmpty) return list;
    final same = list.takeWhile((s) => s.rank == list.first.rank).where((s) => s.bingeGroup == group).firstOrNull;
    if (same == null) return list;
    return [same, ...list.where((s) => !identical(s, same))];
  }
}
