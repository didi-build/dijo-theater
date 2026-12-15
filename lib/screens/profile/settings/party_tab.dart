/// Settings → Party profile: how everyone in Party sees you.
library;

import 'package:flutter/material.dart';

import '../../../core/layout.dart';
import '../../../core/theme.dart';
import '../../../data/account/account.dart';
import '../../../data/app_settings.dart';
import '../../../data/party/friends.dart';
import '../../../data/party/party.dart';
import '../../party/friends_view.dart';
import '../../party/party_widgets.dart';
import '../account_sheet.dart';
import '../avatar_picker.dart';
import 'settings_kit.dart';

/// Settings → Party profile.
class PartyTab extends StatelessWidget {
  const PartyTab({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<AccountUser?>(
    valueListenable: Account.user,
    builder: (context, u, _) {
      if (u == null) {
        return SettingsSection(
          title: 'Your Party profile',
          subtitle: 'Bio, banner, privacy and status belong to your account.',
          children: [
            SettingsRow(
              title: 'Not signed in',
              subtitle: 'Sign in to set up how others see you.',
              trailing: SettingsButton(label: 'Sign in', primary: true, onTap: () => showAccountSheet(context)),
            ),
          ],
        );
      }
      final phone = Layout.isPhone(context);
      final preview = ListenableBuilder(
        listenable: Listenable.merge([AppSettings.displayName, AppSettings.avatarUrl]),
        builder: (context, _) => PartyProfileCard(profile: PartyProfile.mine()!, preview: true),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'PREVIEW',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: .8, color: VyseColors.textDim),
          ),
          const SizedBox(height: 10),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: phone ? double.infinity : 380),
            child: preview,
          ),
          const SizedBox(height: 34),
          SettingsSection(
            title: 'Look',
            children: [
              ValueListenableBuilder(
                valueListenable: AppSettings.avatarLabel,
                builder: (context, label, _) => SettingsRow(
                  title: 'Avatar',
                  subtitle: label ?? 'Default',
                  trailing: SettingsButton(label: 'Change', onTap: () => showAvatarPicker(context)),
                ),
              ),
              SettingsRow(
                title: 'Banner',
                subtitle: u.bannerUrl.isEmpty ? 'None yet. A colour from your username shows instead.' : 'Shown across the top of your profile.',
                trailing: SettingsButton(label: u.bannerUrl.isEmpty ? 'Add' : 'Change', onTap: () => showBannerDialog(context)),
              ),
              SettingsRow(
                title: 'Bio',
                subtitle: u.bio.isEmpty ? 'A few words about you.' : u.bio,
                trailing: SettingsButton(
                  label: 'Edit',
                  onTap: () async {
                    final v = await showTextEditDialog(context, title: 'Bio', initial: u.bio, maxLength: 190, maxLines: 4, hint: 'Movies, shows, vibes…');
                    if (v != null && v != u.bio && context.mounted) await saveProfile(context, {'bio': v});
                  },
                ),
              ),
              SettingsRow(
                title: 'Status line',
                subtitle: u.customStatus.isEmpty ? 'Shows under your name, e.g. "rewatching Dark".' : u.customStatus,
                trailing: SettingsButton(
                  label: 'Edit',
                  onTap: () async {
                    final v = await showTextEditDialog(context, title: 'Status line', initial: u.customStatus, maxLength: 80, hint: 'What are you up to?');
                    if (v != null && v != u.customStatus && context.mounted) await saveProfile(context, {'customStatus': v});
                  },
                ),
              ),
            ],
          ),
          SettingsSection(
            title: 'Privacy',
            children: [
              SettingsRow(
                title: 'Profile',
                subtitle: u.private
                    ? "Private. Nobody can add you or message you, and only friends see your bio, banner, status line and what you watch. You can still add people, and once you're friends it works both ways."
                    : 'Public. Anyone can add you and see your profile and what you watch. Friends can message you.',
                below: SettingsChoice<bool>(
                  value: u.private,
                  options: const [false, true],
                  label: (v) => v ? 'Private' : 'Public',
                  onChanged: (v) => saveProfile(context, {'visibility': v ? 'private' : 'public'}),
                ),
              ),
              SettingsRow(
                title: 'Online list',
                subtitle: u.onlineListHidden
                    ? "Hidden. You never appear in Party's online list, but your profile still shows when you're online. To look offline everywhere, set Status to Invisible."
                    : u.private
                    ? "Shown. You appear in Party's online list with your name and avatar; your status line and what you watch stay with friends."
                    : "Shown. You appear in Party's online list, with what you're watching.",
                below: SettingsChoice<bool>(
                  value: u.onlineListHidden,
                  options: const [false, true],
                  label: (v) => v ? 'Hide' : 'Show',
                  onChanged: (v) => saveProfile(context, {'onlineList': v ? 'hide' : 'show'}),
                ),
              ),
              SettingsRow(
                title: 'Who can message me',
                subtitle: 'Messages disappear 24 hours after they are sent.',
                below: SettingsChoice<bool>(
                  value: u.dmsOff,
                  options: const [false, true],
                  label: (v) => v ? 'Nobody' : 'Friends',
                  onChanged: (v) => saveProfile(context, {'dmPolicy': v ? 'nobody' : 'friends'}),
                ),
              ),
              SettingsRow(
                title: "Show what I'm watching",
                subtitle: u.private
                    ? 'Only your friends see the title you have playing while your profile is private.'
                    : 'Your profile and the online list show the title you have playing.',
                trailing: SettingsSwitch(value: !u.hideActivity, onChanged: (v) => saveProfile(context, {'hideActivity': !v})),
              ),
              SettingsRow(
                title: 'Show my library',
                subtitle: u.private
                    ? 'Friends can open your My List, liked songs, public playlists and the artists you follow from your profile.'
                    : 'People can open your My List, liked songs, public playlists and the artists you follow from your profile.',
                trailing: SettingsToggle(AppSettings.partyLibrary),
              ),
              SettingsRow(
                title: 'Music autoplay',
                subtitle: 'When your queue runs out, keep playing songs like the last one.',
                trailing: SettingsToggle(AppSettings.musicAutoplay),
              ),
              ValueListenableBuilder<FriendLists>(
                valueListenable: Friends.lists,
                builder: (context, l, _) => SettingsRow(
                  title: 'Blocked people',
                  subtitle: l.blocked.isEmpty
                      ? "Nobody. Blocked people can't add you, message you or see your profile."
                      : '${l.blocked.length} blocked. They can\'t add you, message you or see your profile.',
                  trailing: SettingsButton(label: 'Manage', onTap: () => showBlockedDialog(context)),
                ),
              ),
              SettingsRow(
                title: 'Party rules',
                subtitle: switch (u.termsAt) {
                  final d? => 'You accepted these on ${d.day} ${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][d.month - 1]} ${d.year}.',
                  null => 'What everyone in Party agrees to.',
                },
                trailing: SettingsButton(label: 'Read', onTap: () => showPartyRules(context)),
              ),
            ],
          ),
          SettingsSection(
            title: 'Status',
            children: [
              SettingsRow(
                title: 'Show me as',
                subtitle: switch (u.statusMode) {
                  'idle' => 'Idle: you look away from keyboard.',
                  'dnd' => 'Do not disturb: no message pop-ups.',
                  'invisible' => 'Invisible: you appear offline but can use everything.',
                  _ => 'Online: everyone sees when you are around.',
                },
                below: SingleChildScrollView(
                  scrollDirection: Axis.horizontal, // four options don't fit a phone's width
                  child: SettingsChoice<String>(
                    value: u.statusMode,
                    options: const ['online', 'idle', 'dnd', 'invisible'],
                    label: (v) => switch (v) {
                      'idle' => 'Idle',
                      'dnd' => 'Do not disturb',
                      'invisible' => 'Invisible',
                      _ => 'Online',
                    },
                    onChanged: (v) => saveProfile(context, {'statusMode': v}),
                  ),
                ),
              ),
            ],
          ),
        ],
      );
    },
  );
}
