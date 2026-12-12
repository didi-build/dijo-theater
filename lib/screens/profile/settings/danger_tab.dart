/// Settings → Danger Zone: resets that can't be undone, and deleting the account.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme.dart';
import '../../../data/account/account.dart';
import '../../../data/app_settings.dart';
import '../../../data/usenet/usenet.dart' show Usenet;
import '../../../data/usenet/usenet_sources.dart';
import '../../../widgets/common.dart';
import 'settings_kit.dart';

/// Settings → Danger Zone.
class DangerTab extends StatelessWidget {
  const DangerTab({super.key});

  Future<bool> _confirm(BuildContext context, String title, String body, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: VyseColors.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          content: Text(body, style: TextStyle(color: VyseColors.textDim)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(action, style: const TextStyle(color: settingsDanger, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ) ??
      false;

  static void _done(BuildContext context, String message, IconData icon) {
    if (context.mounted) showToast(context, Text(message, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)), icon: icon);
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SettingsSection(
        title: 'Reset',
        children: [
          SettingsRow(
            title: 'Reset preferences',
            subtitle: 'Appearance, home, playback, subtitle and sync settings go back to defaults. Your name, avatar and addons stay.',
            trailing: SettingsButton(
              label: 'Reset',
              danger: true,
              onTap: () async {
                if (!await _confirm(context, 'Reset preferences?', 'Every setting goes back to its default. Your name, avatar and addons stay.', 'Reset')) return;
                AppSettings.resetPreferences();
                if (context.mounted) _done(context, 'Preferences reset', Icons.restart_alt_rounded);
              },
            ),
          ),
          SettingsRow(
            title: 'Forget Usenet setup',
            subtitle: 'Removes your Usenet providers and indexers, with their passwords and API keys, from this device, and forgets what releases did and the statistics.',
            trailing: SettingsButton(
              label: 'Forget',
              danger: true,
              onTap: () async {
                final u = UsenetSourcesStore.current.value;
                if (u.providers.isEmpty && u.indexers.isEmpty) return _done(context, 'No Usenet setup on this device', Icons.dns_outlined);
                if (!await _confirm(
                  context,
                  'Forget Usenet setup?',
                  'Your ${u.providers.length} ${u.providers.length == 1 ? 'provider' : 'providers'} and ${u.indexers.length} ${u.indexers.length == 1 ? 'indexer' : 'indexers'} are removed from this device, with what releases did and the statistics.',
                  'Forget',
                )) {
                  return;
                }
                await Usenet.reset();
                if (context.mounted) _done(context, 'Usenet setup forgotten', Icons.dns_outlined);
              },
            ),
          ),
        ],
      ),
      ValueListenableBuilder(
        valueListenable: Account.user,
        builder: (context, u, _) => u == null
            ? const SizedBox.shrink()
            : SettingsSection(
                title: 'Account',
                children: [
                  SettingsRow(
                    title: 'Delete account',
                    subtitle: 'Deletes @${u.username} with your profile, friends, messages and synced data. This can\'t be undone.',
                    trailing: SettingsButton(
                      label: 'Delete',
                      danger: true,
                      onTap: () async {
                        final gone = await showDialog<bool>(context: context, builder: (_) => const _DeleteAccountDialog());
                        if (gone == true && context.mounted) _done(context, 'Account deleted', Icons.person_off_rounded);
                      },
                    ),
                  ),
                ],
              ),
      ),
    ],
  );
}

/// Asks for the password before the account is deleted for good.
class _DeleteAccountDialog extends StatefulWidget {
  const _DeleteAccountDialog();

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    if (_busy || _password.text.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final problem = await Account.deleteAccount(_password.text);
    if (!mounted) return;
    if (problem == null) return Navigator.pop(context, true);
    setState(() {
      _busy = false;
      _error = problem;
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: VyseColors.surface,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    title: const Text('Delete your account?', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
    content: SizedBox(
      width: 380,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "Your profile, friends, messages and everything synced to your account are deleted from the server. What's saved on this device stays.",
            style: TextStyle(color: VyseColors.textDim, height: 1.35),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _password,
            obscureText: true,
            autofocus: true,
            enabled: !_busy,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _delete(),
            cursorColor: VyseColors.accent,
            decoration: InputDecoration(
              hintText: 'Your password',
              hintStyle: TextStyle(color: VyseColors.textFaint, fontSize: 14),
              errorText: _error,
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
      TextButton(
        onPressed: _busy || _password.text.isEmpty ? null : _delete,
        child: Text(
          _busy ? 'Deleting…' : 'Delete for good',
          style: TextStyle(color: _busy || _password.text.isEmpty ? VyseColors.textFaint : settingsDanger, fontWeight: FontWeight.w700),
        ),
      ),
    ],
  );
}

