import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:source_kit/source_kit.dart';

import 'febbox.dart';

/// Your FebBox account on this device: its "ui" token, in the system keychain (never in plain
/// settings, never synced to your account), and what follows from having one: the FebBox
/// source can be asked.
class FebBoxAccount implements SourceAccount {
  const FebBoxAccount();

  static const _storage = FlutterSecureStorage(mOptions: MacOsOptions(usesDataProtectionKeychain: false));
  static const _key = 'febbox.ui';

  static final _signedIn = ValueNotifier<bool>(false);
  static final _user = ValueNotifier<String?>(null);

  @override
  String get tokenName => 'FebBox UI token';

  @override
  String get about => "Films and shows from your own FebBox account. Its token stays in this device's keychain and never goes to your VyseTV account.";

  @override
  String get howToGet => 'Sign in at febbox.com in a browser, then copy the value of its "ui" cookie and paste it here.';

  @override
  ValueListenable<bool> get signedIn => _signedIn;

  @override
  ValueListenable<String?> get user => _user;

  @override
  Future<void> initialize() async {
    try {
      final v = await _storage.read(key: _key);
      if (v != null && v.isNotEmpty) febboxToken = v;
    } catch (_) {}
    _signedIn.value = febboxReady();
  }

  @override
  Future<String?> signIn(String raw) async {
    final token = febboxTidy(raw);
    final u = await febboxUser(token);
    if (u == null) return null;
    febboxToken = token;
    try {
      await _storage.write(key: _key, value: token);
    } catch (_) {}
    _user.value = u.describe;
    _signedIn.value = true;
    return u.describe;
  }

  @override
  Future<String?> check() async {
    final t = febboxToken;
    if (t == null || t.isEmpty) return null;
    final u = await febboxUser(t);
    if (febboxToken == t) _user.value = u?.describe;
    return u?.describe;
  }

  @override
  Future<void> signOut() async {
    febboxToken = null;
    try {
      await _storage.delete(key: _key);
    } catch (_) {}
    _user.value = null;
    _signedIn.value = false;
  }
}
