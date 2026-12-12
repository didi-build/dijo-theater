import 'package:flutter/material.dart';

import '../../core/layout.dart';
import '../../core/lean.dart';
import '../../core/platform/platform_detector.dart' show PlatformDetector;
import '../../core/theme.dart';
import '../../core/tv_theme.dart';
import '../../data/account/account.dart';
import '../../data/app_settings.dart';
import '../../data/phone_edit/phone_session.dart';
import '../../dpad/dpad_traversal.dart';
import '../../widgets/common.dart';
import '../../widgets/m3.dart';
import '../../widgets/page_scrollbar.dart';
import '../../widgets/section_chrome.dart';
import '../../widgets/tv.dart';
import 'account_sheet.dart';
import 'avatar_picker.dart';
import 'phone_edit_dialog.dart';
import 'profile_avatar.dart';
import 'settings/about_tab.dart';
import 'settings/account_tab.dart';
import 'settings/addons_tab.dart';
import 'settings/appearance_tab.dart';
import 'settings/danger_tab.dart';
import 'settings/debrid_tab.dart';
import 'settings/party_tab.dart';
import 'settings/playback_tab.dart';
import 'settings/settings_kit.dart';
import 'settings/sources_tab.dart';
import 'settings/subtitles_tab.dart';
import 'settings/usenet/usenet_tab.dart';

/// Profile & settings, opened from the avatar at the bottom of the rail.
///
/// This file is the page itself: the header (your name and avatar) and the list of tabs. Each
/// tab is a file of its own in `settings/` ([SettingsTab] lists them), built from the shared
/// pieces in `settings/settings_kit.dart`.
class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key, this.partyProfile = false, this.addons = false});
  static const route = 'profile';

  /// Open on the Party profile tab.
  final bool partyProfile;

  /// Open on the Addons tab.
  final bool addons;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  static SettingsTab _last = SettingsTab.account;
  late SettingsTab _tab = widget.partyProfile ? (_last = SettingsTab.party) : (widget.addons ? (_last = SettingsTab.addons) : _last);
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _pick(SettingsTab t) => setState(() => _tab = _last = t);

  // (lean: the tab just changes, with no cross-fade of two pages of settings)
  Widget _content() => AnimatedSwitcher(
    duration: Lean.on ? Duration.zero : const Duration(milliseconds: 220),
    child: SettingsTabScope(
      key: ValueKey(_tab),
      open: _pick,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_tab.label,
              style: tvLook
                  ? Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)
                  : const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -.8)),
          const SizedBox(height: 6),
          Text(_tab.blurb, style: TextStyle(fontSize: 13, color: VyseColors.textDim)),
          const SizedBox(height: 26),
          switch (_tab) {
            SettingsTab.account => const AccountTab(),
            SettingsTab.party => const PartyTab(),
            SettingsTab.appearance => const AppearanceTab(),
            SettingsTab.addons => const AddonsTab(),
            SettingsTab.sources => const SourcesTab(),
            SettingsTab.debrid => const DebridTab(),
            SettingsTab.usenet => const UsenetTab(),
            SettingsTab.playback => const PlaybackTab(),
            SettingsTab.subtitles => const SubtitlesTab(),
            SettingsTab.about => const AboutTab(),
            SettingsTab.danger => const DangerTab(),
          },
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final phone = Layout.isPhone(context);
    final inset = Layout.inset(context);
    final right = pageRight(context);
    final top = Layout.topChrome(context) + (phone ? 12 : 30);

    return Material(
      color: VyseColors.bg,
      child: Stack(
        children: [
          const Positioned(top: -220, right: -160, child: PageGlow()),
          PageScrollbar(
            controller: _scroll,
            child: CustomScrollView(
              controller: _scroll,
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(inset, top, right, 0),
                  sliver: SliverToBoxAdapter(
                    // One layer for the page: it is a single scrolled child (not a list, whose
                    // rows each get a layer), so without this every frame of a scroll drew the
                    // header and all the tabs' names again.
                    child: RepaintBoundary(
                      child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1100),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (Navigator.of(context).canPop()) ...[
                              Transform.translate(
                                offset: const Offset(-8, 0),
                                child: BackLink(onTap: () => Navigator.of(context).maybePop()),
                              ),
                              const SizedBox(height: 14),
                            ],
                            const _Header(),
                            const SizedBox(height: 34),
                            if (phone) ...[
                              SizedBox(
                                height: 40,
                                // the tabs: one row to a D-pad, entered on the tab that is showing
                                child: DpadRail(
                                  child: ListView(
                                    scrollDirection: Axis.horizontal,
                                    children: [
                                      for (final t in SettingsTab.values)
                                        Padding(
                                          padding: const EdgeInsets.only(right: 6),
                                          child: t == SettingsTab.danger
                                              ? _DangerPill(selected: _tab == t, onTap: () => _pick(t))
                                              : FilterChipPill(label: t.label, selected: _tab == t, tab: true, onTap: () => _pick(t)),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 20),
                              _content(),
                            ] else
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SizedBox(
                                    width: 220,
                                    // the tabs: one list to a D-pad, entered on the tab that is showing
                                    child: DpadRail(
                                      axis: Axis.vertical,
                                      child: Column(
                                        children: [for (final t in SettingsTab.values) _SideItem(tab: t, selected: _tab == t, onTap: () => _pick(t))],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 40),
                                  Expanded(child: _content()),
                                ],
                              ),
                          ],
                        ),
                      ),
                      ),
                    ),
                  ),
                ),
                SliverToBoxAdapter(child: SizedBox(height: pageBottom(context))),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ───────────────────────── Header ─────────────────────────

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    final phone = Layout.isPhone(context);
    final size = phone ? 84.0 : 116.0;
    final avatar = Pressable(
      tooltip: 'Change avatar',
      onTap: () => showAvatarPicker(context),
      builder: (context, hovered, _) => Stack(
        clipBehavior: Clip.none,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: VyseColors.ink.withValues(alpha: hovered ? 1 : .85), width: 2),
            ),
            child: ProfileAvatar(size: size - 10),
          ),
          Positioned(
            right: 2,
            bottom: 2,
            child: Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: VyseColors.bg, width: 3),
              ),
              child: const Icon(Icons.edit_rounded, size: 13, color: Colors.black),
            ),
          ),
        ],
      ),
    );

    final info = ListenableBuilder(
      listenable: Listenable.merge([AppSettings.displayName, Account.user]),
      builder: (context, _) {
        final u = Account.user.value;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              AppSettings.displayName.value,
              style: TextStyle(fontSize: phone ? 28 : 40, fontWeight: FontWeight.w800, letterSpacing: -1.2, height: 1.05),
            ),
            const SizedBox(height: 8),
            Text(u == null ? 'Local profile  ·  not signed in' : '@${u.username}', style: TextStyle(fontSize: 14, color: VyseColors.textDim)),
            const SizedBox(height: 3),
            Text(u == null ? 'Sign in to use your profile on every device' : u.email, style: TextStyle(fontSize: 12.5, color: VyseColors.textFaint)),
          ],
        );
      },
    );

    final actions = ValueListenableBuilder<AccountUser?>(
      valueListenable: Account.user,
      builder: (context, u, _) => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          // On a TV: change everything here from a phone instead of with the remote.
          if (PlatformDetector.isTV() && PhoneSession.available)
            SettingsButton(label: 'Edit on your phone', icon: Icons.qr_code_2_rounded, onTap: () => showPhoneEditDialog(context)),
          if (u == null) ...[
            SettingsButton(label: 'Create account', onTap: () => showAccountSheet(context, register: true)),
            SettingsButton(label: 'Sign in', onTap: () => showAccountSheet(context), primary: true),
          ] else
            SettingsButton(label: 'Sign out', icon: Icons.logout_rounded, onTap: Account.signOut),
        ],
      ),
    );

    if (phone) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              avatar,
              const SizedBox(width: 18),
              Expanded(child: info),
            ],
          ),
          const SizedBox(height: 16),
          actions,
        ],
      );
    }
    return Row(
      children: [
        avatar,
        const SizedBox(width: 30),
        Expanded(child: info),
        actions,
      ],
    );
  }
}

/// Settings category in the left column: icon + label, a lit bar and tint when selected.
class _SideItem extends StatelessWidget {
  const _SideItem({required this.tab, required this.selected, required this.onTap});
  final SettingsTab tab;
  final bool selected;
  final VoidCallback onTap;

  // with a D-pad, settings start on the tab that is showing, and Left from what it shows comes
  // back to it (autofocusFallback). TV M3's list item, or M3's navigation drawer item.
  // VyseTV's own look (Settings > Appearance > Style); Material 3's, or the TV look's, in _m3
  @override
  Widget build(BuildContext context) => classicLook ? _vyse(context) : _m3(context);

  Widget _m3(BuildContext context) {
    final danger = tab == SettingsTab.danger;
    final pad = EdgeInsets.only(bottom: 4, top: danger ? 14 : 0);
    if (tvLook) {
      return Padding(
        padding: pad,
        child: TvListItem(
          headline: tab.label,
          leading: Icon(tab.icon),
          selected: selected,
          dense: true,
          autofocusFallback: selected,
          content: danger ? settingsDanger : (selected ? null : Theme.of(context).colorScheme.onSurfaceVariant),
          onTap: onTap,
        ),
      );
    }
    return Padding(
      padding: pad,
      child: M3NavPill(
        label: tab.label,
        icon: Icon(tab.icon),
        selected: selected,
        autofocusFallback: selected,
        color: danger ? Theme.of(context).colorScheme.error : null,
        onTap: onTap,
      ),
    );
  }

  Widget _vyse(BuildContext context) {
    final danger = tab == SettingsTab.danger;
    final fg = danger ? settingsDanger : (selected ? VyseColors.text : VyseColors.textDim);
    return Pressable(
      onTap: onTap,
      // with a D-pad, settings start on the tab that is showing, and Left from what it shows
      // comes back to it
      autofocusFallback: selected,
      builder: (context, hovered, _) => AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        margin: EdgeInsets.only(bottom: 4, top: danger ? 14 : 0),
        padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          color: selected ? (danger ? settingsDanger.withValues(alpha: .12) : VyseColors.ink.withValues(alpha: .08)) : VyseColors.ink.withValues(alpha: hovered ? .04 : 0),
        ),
        child: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              width: 3,
              height: selected ? 18 : 0,
              margin: const EdgeInsets.only(right: 10),
              decoration: BoxDecoration(color: danger ? settingsDanger : VyseColors.accent, borderRadius: BorderRadius.circular(2)),
            ),
            Icon(tab.icon, size: 19, color: fg),
            const SizedBox(width: 12),
            // a long name (or a large interface size) ends in an ellipsis instead of overflowing the sidebar
            Flexible(
              child: Text(
                tab.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14, fontWeight: selected ? FontWeight.w700 : FontWeight.w600, color: hovered && !danger ? VyseColors.text : fg),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DangerPill extends StatelessWidget {
  const _DangerPill({required this.selected, required this.onTap});
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    autofocusFallback: selected,
    builder: (context, hovered, _) => AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: selected ? settingsDanger : settingsDanger.withValues(alpha: hovered ? .14 : 0),
      ),
      child: Text(
        'Danger Zone',
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: selected ? Colors.black : settingsDanger),
      ),
    ),
  );
}
