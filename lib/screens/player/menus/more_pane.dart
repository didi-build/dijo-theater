/// The More menu.
library;

import 'package:flutter/material.dart';

import '../tv_menus.dart';
import 'menu_rows.dart';
import 'panel.dart';

/// The More tab: captioned groups of rows (picture, sleep, display, other players).
class MorePane extends StatelessWidget {
  const MorePane({super.key, required this.sections});
  final List<(String, List<Widget>)> sections;

  @override
  Widget build(BuildContext context) {
    var i = 0;
    final children = [
      for (final (caption, rows) in sections)
        if (rows.isNotEmpty) ...[
          MenuCaption(caption),
          for (final r in rows) Rise(index: i++, child: r),
        ],
    ];
    // (on a TV it is the last of Settings' columns)
    return TvMenuScope.isIn(context) ? TvRail(title: 'More', width: 400, children: children) : MenuScroll(children: children);
  }
}
