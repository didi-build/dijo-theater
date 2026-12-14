/// The Audio menu.
library;

import 'package:flutter/material.dart';

import '../tv_menus.dart';
import 'menu_rows.dart';
import 'panel.dart';

class MenuAudio {
  const MenuAudio({required this.title, this.detail, this.current = false, this.onTap});
  final String title;
  final String? detail;
  final bool current;
  final VoidCallback? onTap;
}

/// A link's or server's language as its source words it, for a menu: 'Hindi', and 'English
/// subtitles' for the sources' 'English sub' (the sound stays as it is, the subtitles are in).
String audioLabel(String audio) {
  final a = audio.trim();
  final m = RegExp(r'^(.*\S)\s+subs?$', caseSensitive: false).firstMatch(a);
  return m == null ? a : '${m[1]} subtitles';
}

/// The same as a tag on a link: 'Hindi audio', 'English subtitles'.
String audioTag(String audio) {
  final label = audioLabel(audio);
  return label.endsWith(' subtitles') ? label : '$label audio';
}

class AudioPane extends StatelessWidget {
  const AudioPane({super.key, required this.tracks, this.links = const [], this.linksCaption = 'ON ANOTHER LINK', this.elsewhere = const [], this.sound = const []});
  final List<MenuAudio> tracks;
  final List<MenuAudio> links; // languages on the playing source's other links
  final String linksCaption;
  final List<MenuAudio> elsewhere; // languages on other servers
  final List<Widget> sound; // sync, passthrough, channels, levelling

  @override
  Widget build(BuildContext context) {
    var i = 0;
    // On a TV: what there is to hear in one column, how it sounds in the one beside it.
    if (TvMenuScope.isIn(context)) {
      return TvRails([
        TvRail(
          title: 'Tracks',
          width: 400,
          count: tracks.length > 1 ? tracks.length : null,
          children: [
            if (tracks.isEmpty) const TvNote('Loading…', busy: true),
            for (final t in tracks) MenuRow(title: t.title, detail: t.detail, selected: t.current, entry: t.current, live: true, onTap: t.onTap),
            if (links.isNotEmpty) ...[
              MenuCaption(linksCaption),
              for (final t in links) MenuRow(title: t.title, detail: t.detail, chevron: true, onTap: t.onTap),
            ],
            if (elsewhere.isNotEmpty) ...[
              const MenuCaption('ON ANOTHER SERVER'),
              for (final t in elsewhere) MenuRow(title: t.title, detail: t.detail, chevron: true, onTap: t.onTap),
            ],
          ],
        ),
        if (sound.isNotEmpty) TvRail(title: 'Sound', width: 430, children: sound),
      ]);
    }
    return MenuScroll(
      children: [
        if (tracks.isEmpty) Rise(index: i++, child: const MenuRow(title: 'Loading…')),
        for (final t in tracks)
          Rise(
            index: i++,
            child: MenuRow(title: t.title, detail: t.detail, selected: t.current, live: true, onTap: t.onTap),
          ),
        if (links.isNotEmpty) ...[
          MenuCaption(linksCaption),
          for (final t in links)
            Rise(
              index: i++,
              child: MenuRow(title: t.title, detail: t.detail, chevron: true, onTap: t.onTap),
            ),
        ],
        if (elsewhere.isNotEmpty) ...[
          const MenuCaption('ON ANOTHER SERVER'),
          for (final t in elsewhere)
            Rise(
              index: i++,
              child: MenuRow(title: t.title, detail: t.detail, chevron: true, onTap: t.onTap),
            ),
        ],
        if (sound.isNotEmpty) ...[
          const MenuCaption('SOUND'),
          for (final w in sound) Rise(index: i++, child: w),
        ],
      ],
    );
  }
}
