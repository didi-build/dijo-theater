/// Settings → About: the version, updates and links.
library;

import 'package:flutter/material.dart';

import '../../../core/theme.dart';
import '../../../data/app_settings.dart';
import '../../../data/updates/updater.dart';
import '../../../widgets/common.dart';
import '../../../widgets/dialogs/update_dialog.dart';
import 'settings_kit.dart';

/// Settings → About.
class AboutTab extends StatelessWidget {
  const AboutTab({super.key});

  @override
  Widget build(BuildContext context) => Column(
    children: [
      ListenableBuilder(
        listenable: Updater.instance,
        builder: (context, _) {
          final up = Updater.instance;
          final newer = up.newer;
          return SettingsSection(
            title: 'VyseTV',
            children: [
              SettingsRow(
                title: 'Version',
                trailing: Text(
                  up.current.isEmpty ? '…' : up.current,
                  style: TextStyle(fontWeight: FontWeight.w700, color: VyseColors.textDim),
                ),
              ),
              SettingsRow(
                title: 'Updates',
                subtitle: switch (up.stage) {
                  UpdateStage.checking => 'Checking…',
                  UpdateStage.failed => up.error ?? "Couldn't check for updates.",
                  _ when newer != null => 'Version ${newer.version} is ready',
                  UpdateStage.upToDate => "You're on the newest version",
                  _ => 'Not checked yet',
                },
                trailing: SettingsButton(
                  label: newer != null ? 'Update' : 'Check now',
                  icon: newer != null ? Icons.system_update_alt_rounded : Icons.refresh_rounded,
                  primary: newer != null,
                  onTap: () async {
                    if (up.busy) return;
                    if (up.newer == null) await up.check();
                    if (up.newer != null && context.mounted) await showUpdateDialog(context);
                  },
                ),
              ),
              SettingsRow(
                title: 'Check automatically',
                subtitle: 'Looks for a new version when VyseTV starts, and tells you',
                trailing: SettingsToggle(AppSettings.updateAuto),
              ),
              const SettingsRow(title: 'Movies, Music and Live TV', subtitle: 'Everything you watch and listen to in one place.'),
            ],
          );
        },
      ),
      SettingsSection(
        title: 'Community',
        children: [
          SettingsRow(
            title: 'Discord',
            subtitle: 'News, help and a place to say what you want next.',
            trailing: SettingsButton(label: 'Join', icon: Icons.open_in_new_rounded, onTap: () => openDiscord(context)),
          ),
        ],
      ),
    ],
  );
}
