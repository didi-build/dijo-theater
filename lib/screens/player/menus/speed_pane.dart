/// The Speed menu.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../tv_menus.dart';
import 'menu_rows.dart';
import 'panel.dart';

class SpeedPane extends StatelessWidget {
  const SpeedPane({super.key, required this.speeds, this.more = const [], required this.value, required this.onChanged, required this.position, required this.duration});
  final List<(double, String)> speeds;
  final List<(double, String)> more; // a second row: slow motion and fast forward
  final double value;
  final ValueChanged<double> onChanged;
  final ValueListenable<Duration> position;
  final ValueListenable<Duration> duration;

  @override
  Widget build(BuildContext context) {
    final tight = tightMenus(context);
    final shown = value == value.roundToDouble() ? value.toStringAsFixed(0) : '$value';
    // On a TV it is one of Settings' columns: every speed a row, slowest first.
    if (TvMenuScope.isIn(context)) {
      final all = [...speeds, ...more]..sort((a, b) => a.$1.compareTo(b.$1));
      return TvRail(
        title: 'Speed',
        width: 190,
        children: [
          for (final (speed, label) in all) MenuRow(title: label, selected: speed == value, entry: speed == value, onTap: () => onChanged(speed)),
        ],
      );
    }
    return MenuScroll(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
      children: [
        Rise(
          index: 0,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: shown),
                    TextSpan(text: '×', style: TextStyle(fontSize: tight ? 22 : 28, fontWeight: FontWeight.w500, letterSpacing: 0, color: MenuInk.dim)),
                  ],
                ),
                style: TextStyle(fontSize: tight ? 38 : 50, height: 1, fontWeight: FontWeight.w800, letterSpacing: tight ? -1.4 : -2, color: MenuInk.title, fontFeatures: const [FontFeature.tabularFigures()]),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: AnimatedBuilder(
                  animation: Listenable.merge([position, duration]),
                  builder: (context, _) {
                    final left = duration.value - position.value;
                    final real = left * (1 / value);
                    final ends = duration.value > Duration.zero ? TimeOfDay.fromDateTime(DateTime.now().add(real)).format(context) : null;
                    final saved = (left - real).inMinutes;
                    return Text(
                      [
                        if (ends != null) 'Ends $ends',
                        if (saved > 0) '$saved min sooner',
                        if (saved < 0) '${-saved} min later',
                      ].join('\n'),
                      textAlign: TextAlign.right,
                      style: TextStyle(fontSize: tight ? 12 : 13, height: 1.35, color: MenuInk.dim),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: tight ? 12 : 16),
        Rise(
          index: 1,
          child: MenuSegments<double>(value: value, height: tight ? 38 : 42, fontSize: tight ? 12 : 13, options: speeds, onChanged: onChanged),
        ),
        if (more.isNotEmpty) ...[
          const SizedBox(height: 8),
          Rise(
            index: 2,
            child: MenuSegments<double>(value: value, height: tight ? 34 : 38, fontSize: tight ? 12 : 12.5, options: more, onChanged: onChanged),
          ),
        ],
      ],
    );
  }
}
