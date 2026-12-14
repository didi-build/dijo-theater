part of '../shell.dart';

// Desktop window chrome.

class WindowBar extends StatelessWidget {
  const WindowBar({super.key});

  @override
  Widget build(BuildContext context) => SizedBox(
        height: Layout.windowChrome(context),
        child: Row(children: [
          const Expanded(child: DragToMoveArea(child: SizedBox.expand())),
          if (hasCustomWindowButtons) ...[
            _WinButton(icon: Icons.remove_rounded, onTap: () => windowManager.minimize()),
            _WinButton(
              icon: Icons.crop_square_rounded,
              onTap: () async => await windowManager.isMaximized()
                  ? windowManager.unmaximize()
                  : windowManager.maximize(),
            ),
            _WinButton(icon: Icons.close_rounded, danger: true, onTap: () => windowManager.close()),
          ],
        ]),
      );
}

class _WinButton extends StatelessWidget {
  const _WinButton({required this.icon, required this.onTap, this.danger = false});
  final IconData icon;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        builder: (context, hovered, _) => AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          width: 40,
          height: 32,
          color: hovered
              ? (danger ? const Color(0xFFE5383B) : VyseColors.ink.withValues(alpha: .08))
              : Colors.transparent,
          child: Icon(icon, size: 13, color: hovered ? (danger ? Colors.white : VyseColors.text) : Color.lerp(VyseColors.textDim, VyseColors.textFaint, .5)),
        ),
      );
}
