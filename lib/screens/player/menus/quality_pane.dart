/// The Quality menu.
library;

import 'package:flutter/material.dart';

import '../tv_menus.dart';
import 'menu_rows.dart';
import 'panel.dart';

class MenuQuality {
  const MenuQuality({required this.label, this.detail, this.selected = false, this.onTap});
  final String label;
  final String? detail;
  final bool selected;
  final VoidCallback? onTap;
}

class QualityPane extends StatelessWidget {
  const QualityPane({super.key, required this.items, this.auto, this.only});
  final List<MenuQuality> items;
  final MenuQuality? auto;
  final MenuQuality? only; // the server has one quality

  @override
  Widget build(BuildContext context) {
    var i = 0;
    // On a TV it is one of Settings' columns: narrow, so a quality's size goes under its name.
    if (TvMenuScope.isIn(context)) {
      return TvRail(
        title: 'Quality',
        width: 240,
        children: [
          if (only != null) MenuRow(title: only!.label, detail: only!.detail, selected: true, entry: true, onTap: () {}),
          if (auto != null) MenuRow(title: auto!.label, detail: auto!.detail, selected: auto!.selected, entry: auto!.selected, onTap: auto!.onTap),
          for (final q in items) MenuRow(title: q.label, detail: q.detail, selected: q.selected, entry: q.selected, onTap: q.onTap),
        ],
      );
    }
    return MenuScroll(
      children: [
        if (only != null) Rise(index: i++, child: MenuRow(title: only!.label, detail: only!.detail, selected: true, onTap: () {})),
        if (auto != null) Rise(index: i++, child: MenuRow(title: auto!.label, detail: auto!.detail, selected: auto!.selected, onTap: auto!.onTap)),
        for (final q in items)
          Rise(
            index: i++,
            child: MenuRow(title: q.label, value: q.detail, selected: q.selected, onTap: q.onTap),
          ),
      ],
    );
  }
}
