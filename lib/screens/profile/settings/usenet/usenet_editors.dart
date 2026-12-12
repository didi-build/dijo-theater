/// Settings → Usenet's editors: a provider, an indexer, and the User-Agent an indexer is asked with.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter, LengthLimitingTextInputFormatter;

import '../../../../core/platform/platform_detector.dart' show PlatformDetector;
import '../../../../core/theme.dart';
import '../../../../data/app_settings.dart';
import '../../../../data/phone_edit/phone_session.dart';
import '../../../../data/usenet/newznab.dart' show Newznab;
import '../../../../data/usenet/nntp.dart' show NntpResult, NntpTarget, nntpResultText, testProvider;
import '../../../../data/usenet/usenet_play.dart' show UsenetPlay;
import '../../../../data/usenet/usenet_sources.dart';
import '../../../party/party_widgets.dart';
import '../settings_kit.dart';
import 'usenet_kit.dart';

/// Add or edit an NNTP provider. Test provider signs in with what is typed, before anything is
/// saved; its answer shows only while the fields still hold what was tested.
class UsenetProviderEditor extends StatefulWidget {
  const UsenetProviderEditor({super.key, this.provider});
  final UsenetProvider? provider;

  @override
  State<UsenetProviderEditor> createState() => _UProviderEditorState();
}

class _UProviderEditorState extends State<UsenetProviderEditor> {
  late final UsenetProvider _base = widget.provider ?? UsenetProvider();
  late final _name = TextEditingController(text: _base.name);
  late final _host = TextEditingController(text: _base.host);
  late final _port = TextEditingController(text: '${_base.port}');
  late final _user = TextEditingController(text: _base.username);
  late final _pass = TextEditingController(text: _base.password);
  late final _conn = TextEditingController(text: '${_base.connections}');
  late bool _tls = _base.tls;
  bool _reveal = false;
  String? _error;
  bool _testing = false;
  bool _saving = false;
  String? _tested; // the fields the result below is for
  String? _result;
  bool _resultOk = false;

  List<TextEditingController> get _all => [_name, _host, _port, _user, _pass, _conn];

  @override
  void initState() {
    super.initState();
    for (final c in _all) {
      c.addListener(_edited);
    }
  }

  @override
  void dispose() {
    for (final c in _all) {
      c.dispose();
    }
    super.dispose();
  }

  void _edited() {
    if (mounted) setState(() => _error = null);
  }

  String get _fields => [for (final c in _all) c.text, '$_tls'].join('\u0000');

  UsenetProvider get _draft => _base.copyWith(
    name: _name.text.trim(),
    host: _host.text.trim(),
    port: int.tryParse(_port.text.trim()) ?? 0,
    tls: _tls,
    username: _user.text,
    password: _pass.text,
    connections: int.tryParse(_conn.text.trim()) ?? 0,
  );

  /// TLS on or off, and the usual port with it when the port is still a usual one.
  void _setTls(bool on) => setState(() {
    _tls = on;
    final p = _port.text.trim();
    if (p == '119' || p == '563') _port.text = on ? '563' : '119';
  });

  Future<void> _test() async {
    if (_testing) return;
    final d = _draft;
    final bad = d.problem;
    if (bad != null) {
      setState(() => _error = bad);
      return;
    }
    setState(() {
      _testing = true;
      _error = null;
      _tested = _fields;
      _result = null;
    });
    final target = NntpTarget(host: d.host, port: d.port, tls: d.tls, username: d.username, password: d.password);
    final r = await testProvider(target, allowPrivate: AppSettings.usenetAllowPrivate.value);
    if (!mounted) return;
    setState(() {
      _testing = false;
      _result = nntpResultText(r, anonymous: target.anonymous);
      _resultOk = r == NntpResult.success;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final d = _draft;
    final bad = d.problem;
    if (bad != null) {
      setState(() => _error = bad);
      return;
    }
    final s = UsenetSourcesStore.current.value;
    final list = [...s.providers];
    final i = list.indexWhere((x) => x.id == d.id);
    if (i >= 0) {
      list[i] = d;
    } else {
      list.add(d);
    }
    setState(() => _saving = true);
    final problem = await storeUsenet(s.copyWith(providers: list), own: true);
    if (!mounted) return;
    if (problem != null) {
      setState(() {
        _saving = false;
        _error = problem;
      });
      return;
    }
    Navigator.of(context).pop(UsenetEditorExit.saved);
  }

  @override
  Widget build(BuildContext context) {
    final fresh = widget.provider == null;
    final digits = [FilteringTextInputFormatter.digitsOnly];
    return UsenetSheetBody(
      title: fresh ? 'Add NNTP provider' : 'Edit NNTP provider',
      subtitle: "Your Usenet provider's news server, and your account on it.",
      fields: [
        if (fresh && PlatformDetector.isTV() && PhoneSession.available) UsenetPhoneRow(onTap: () => Navigator.of(context).pop(UsenetEditorExit.phone)),
        UsenetField(controller: _name, label: 'Name', hint: 'My provider', maxLength: 80),
        UsenetField(controller: _host, label: 'Server host', hint: 'news.example.com', keyboard: TextInputType.url, maxLength: 253),
        UsenetField(controller: _port, label: 'Port', hint: '563', keyboard: TextInputType.number, formatters: digits, maxLength: 5),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Use TLS', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
                  SizedBox(height: 2),
                  Text('A secure connection: usually port 563, or 119 without', style: TextStyle(fontSize: 12.5, color: VyseColors.textDim, height: 1.3)),
                ],
              ),
            ),
            const SizedBox(width: 12),
            SettingsSwitch(value: _tls, onChanged: _setTls),
          ],
        ),
        UsenetField(controller: _user, label: 'Username', maxLength: 500),
        UsenetField(controller: _pass, label: 'Password', obscure: !_reveal, onReveal: () => setState(() => _reveal = !_reveal), maxLength: 500),
        UsenetField(controller: _conn, label: 'Connection allowance', hint: '20', keyboard: TextInputType.number, formatters: digits, maxLength: 4, last: true, onSubmitted: _save),
        Text(
          "How many connections your account allows at once (1 to 4096). Tune connections, in the provider's options once it is saved, finds the number that works best.",
          style: TextStyle(fontSize: 12.5, color: VyseColors.textDim, height: 1.35),
        ),
      ],
      footer: [
        if (_error != null) UsenetMessage(_error!, bad: true),
        if (_testing)
          const UsenetMessage('Connecting to the provider…', busy: true)
        else if (_result != null && _tested == _fields)
          UsenetMessage(_result!, bad: !_resultOk, good: _resultOk),
      ],
      actions: [
        SettingsButton(label: 'Cancel', onTap: () => Navigator.of(context).pop()),
        SettingsButton(label: _testing ? 'Testing…' : 'Test provider', icon: Icons.wifi_tethering_rounded, onTap: _test),
        SettingsButton(label: _saving ? 'Saving…' : 'Save', icon: Icons.check_rounded, primary: true, onTap: _save),
      ],
    );
  }
}

String _usenetFetchLabel(int? n) => switch (n) {
  null => 'Use global setting',
  0 => 'Unlimited',
  _ => '$n',
};

/// Add or edit a Newznab indexer. Test indexer asks it for its capabilities and one result with
/// what is typed, before anything is saved (one API hit).
class UsenetIndexerEditor extends StatefulWidget {
  const UsenetIndexerEditor({super.key, this.indexer});
  final UsenetIndexer? indexer;

  @override
  State<UsenetIndexerEditor> createState() => _UIndexerEditorState();
}

class _UIndexerEditorState extends State<UsenetIndexerEditor> {
  late final UsenetIndexer _base = widget.indexer ?? UsenetIndexer(apiPath: '/api');
  late final _name = TextEditingController(text: _base.name);
  late final _url = TextEditingController(text: _base.apiUrl);
  late final _path = TextEditingController(text: _base.apiPath);
  late final _key = TextEditingController(text: _base.apiKey);
  late int? _fetch = _base.fetchLimit;
  bool _reveal = false;
  String? _error;
  bool _testing = false;
  bool _saving = false;
  String? _tested;
  String? _result;
  bool _resultOk = false;

  List<TextEditingController> get _all => [_name, _url, _path, _key];

  @override
  void initState() {
    super.initState();
    for (final c in _all) {
      c.addListener(_edited);
    }
  }

  @override
  void dispose() {
    for (final c in _all) {
      c.dispose();
    }
    super.dispose();
  }

  void _edited() {
    if (mounted) setState(() => _error = null);
  }

  String get _fields => [for (final c in _all) c.text].join('\u0000');

  UsenetIndexer get _draft => _base.copyWith(name: _name.text.trim(), apiUrl: _url.text.trim(), apiPath: _path.text.trim(), apiKey: _key.text.trim(), fetchLimit: () => _fetch);

  Future<void> _test() async {
    if (_testing) return;
    final d = _draft;
    final bad = d.problem;
    if (bad != null) {
      setState(() => _error = bad);
      return;
    }
    setState(() {
      _testing = true;
      _error = null;
      _tested = _fields;
      _result = null;
    });
    final r = await Newznab.instance.test(d);
    if (!mounted) return;
    setState(() {
      _testing = false;
      _result = r.message;
      _resultOk = r.ok;
    });
  }

  Future<void> _pickFetch() async {
    final r = await pickUsenetOption<int?>(
      context,
      title: 'Fetch limit',
      subtitle: usenetFetchHint,
      options: [for (final n in const <int?>[null, 0, 100, 200, 500, 1000]) (n, _usenetFetchLabel(n))],
      current: _fetch,
    );
    if (r != null && mounted) setState(() => _fetch = r.$1);
  }

  Future<void> _save() async {
    if (_saving) return;
    final d = _draft;
    final bad = d.problem;
    if (bad != null) {
      setState(() => _error = bad);
      return;
    }
    final s = UsenetSourcesStore.current.value;
    final list = [...s.indexers];
    final i = list.indexWhere((x) => x.id == d.id);
    if (i >= 0) {
      list[i] = d;
    } else {
      list.add(d);
    }
    setState(() => _saving = true);
    final problem = await storeUsenet(s.copyWith(indexers: list), own: true);
    if (!mounted) return;
    if (problem != null) {
      setState(() {
        _saving = false;
        _error = problem;
      });
      return;
    }
    Navigator.of(context).pop(UsenetEditorExit.saved);
  }

  @override
  Widget build(BuildContext context) {
    final fresh = widget.indexer == null;
    return UsenetSheetBody(
      title: fresh ? 'Add Newznab indexer' : 'Edit Newznab indexer',
      subtitle: usenetIndexerHint,
      fields: [
        if (fresh && PlatformDetector.isTV() && PhoneSession.available) UsenetPhoneRow(onTap: () => Navigator.of(context).pop(UsenetEditorExit.phone)),
        UsenetField(controller: _name, label: 'Name', hint: 'My indexer', maxLength: 80),
        UsenetField(controller: _url, label: 'URL', hint: 'https://indexer.example', keyboard: TextInputType.url, maxLength: 2000),
        UsenetField(controller: _path, label: 'API path', hint: '/api', keyboard: TextInputType.url, maxLength: 200),
        UsenetField(controller: _key, label: 'API key', obscure: !_reveal, onReveal: () => setState(() => _reveal = !_reveal), maxLength: 500, last: true, onSubmitted: _save),
        LayoutBuilder(
          builder: (context, c) {
            final words = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Fetch limit', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
                SizedBox(height: 3),
                Text(usenetFetchHint, style: TextStyle(fontSize: 12.5, color: VyseColors.textDim, height: 1.35)),
              ],
            );
            final pick = UsenetPick(value: _usenetFetchLabel(_fetch), onTap: _pickFetch);
            return c.maxWidth < 420
                ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [words, const SizedBox(height: 10), pick])
                : Row(children: [Expanded(child: words), const SizedBox(width: 14), pick]);
          },
        ),
      ],
      footer: [
        if (_error != null) UsenetMessage(_error!, bad: true),
        if (_testing)
          const UsenetMessage('Checking indexer capabilities…', busy: true)
        else if (_result != null && _tested == _fields)
          UsenetMessage(_result!, bad: !_resultOk, good: _resultOk),
      ],
      actions: [
        SettingsButton(label: 'Cancel', onTap: () => Navigator.of(context).pop()),
        SettingsButton(label: _testing ? 'Testing…' : 'Test indexer', icon: Icons.wifi_tethering_rounded, onTap: _test),
        SettingsButton(label: _saving ? 'Saving…' : 'Save', icon: Icons.check_rounded, primary: true, onTap: _save),
      ],
    );
  }
}

/// Search User-Agent or NZB download User-Agent: what VyseTV is called there. Shown with what is
/// sent now; saving VyseTV's own (or nothing) goes back to following it.
class UsenetUserAgentDialog extends StatefulWidget {
  const UsenetUserAgentDialog({super.key, required this.setting, required this.title, required this.subtitle});
  final Setting<String> setting;
  final String title;
  final String subtitle;

  @override
  State<UsenetUserAgentDialog> createState() => _UUserAgentDialogState();
}

class _UUserAgentDialogState extends State<UsenetUserAgentDialog> {
  late final _text = TextEditingController(text: _sent);
  String? _error;

  String get _sent {
    final v = widget.setting.value.trim();
    return v.isEmpty || !UsenetPlay.validUserAgent(v) ? UsenetPlay.defaultUserAgent : v;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() {
    final t = _text.text.trim();
    if (!UsenetPlay.validUserAgent(t)) {
      setState(() => _error = 'Use plain text on one line, up to 256 characters.');
      return;
    }
    widget.setting.set(t.isEmpty || t == UsenetPlay.defaultUserAgent ? '' : t);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: VyseColors.surface,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    title: Text(widget.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
    content: SizedBox(
      width: 460,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.subtitle, style: TextStyle(color: VyseColors.textDim, height: 1.4)),
            const SizedBox(height: 14),
            TextField(
              controller: _text,
              autocorrect: false,
              enableSuggestions: false,
              inputFormatters: [LengthLimitingTextInputFormatter(300)],
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              onSubmitted: (_) => _save(),
              onTapOutside: dismissKeyboard,
              cursorColor: VyseColors.accent,
              style: const TextStyle(fontSize: 14),
              decoration: InputDecoration(
                labelText: 'User-Agent',
                hintText: UsenetPlay.defaultUserAgent,
                hintStyle: TextStyle(color: VyseColors.textFaint, fontSize: 14),
                errorText: _error,
                errorMaxLines: 2,
              ),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () {
          widget.setting.set('');
          Navigator.of(context).pop();
        },
        child: const Text('Reset to default'),
      ),
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
      TextButton(onPressed: _save, child: const Text('Save', style: TextStyle(fontWeight: FontWeight.w700))),
    ],
  );
}
