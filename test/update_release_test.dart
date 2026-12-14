// The seam between how releases are published and how the app reads them.
//
// The release workflow signs latest.json with scripts/make_update.py (openssl); the app checks it
// with updateSignatureIsValid and reads it with UpdateInfo.fromJson. These tests run the real
// script with a throwaway key and feed its output to the app's code, so the two can't drift apart
// unnoticed. They also pin the shape of the update address and the public key built into the app.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pointycastle/export.dart' as pc;
import 'package:vyse_tv/data/updates/update_signature.dart';
import 'package:vyse_tv/data/updates/update_source.dart';
import 'package:vyse_tv/data/updates/updater.dart';

bool _has(String tool) {
  try {
    return Process.runSync(tool, const ['--version']).exitCode == 0 || Process.runSync(tool, const ['version']).exitCode == 0;
  } catch (_) {
    return false;
  }
}

void main() {
  group('built into the app', () {
    test('the update address is the newest GitHub release of the release repository', () {
      expect(updateListAddresses, ['https://github.com/$releaseRepository/releases/latest/download/latest.json']);
      expect(releaseRepository, matches(RegExp(r'^[\w.-]+/[\w.-]+$')));
      expect(Updater.manifestUrls, updateListAddresses);
    });

    test('the public key is a point on P-256', () {
      final params = pc.ECDomainParameters('prime256v1');
      final bytes = Uint8List.fromList([for (var i = 0; i < updatePublicKey.length; i += 2) int.parse(updatePublicKey.substring(i, i + 2), radix: 16)]);
      expect(bytes.length, 65);
      final point = params.curve.decodePoint(bytes);
      expect(point, isNotNull);
      expect(point!.isInfinity, isFalse);
      // y² = x³ + ax + b holds for it (decodePoint of an uncompressed point doesn't check)
      final x = point.x!, y = point.y!;
      expect(y * y, x * x * x + params.curve.a! * x + params.curve.b!);
    });

    test('garbage is not taken for a signature', () {
      expect(updateSignatureIsValid(Uint8List.fromList(utf8.encode('{}')), Uint8List(70)), isFalse);
      expect(updateSignatureIsValid(Uint8List.fromList(utf8.encode('{}')), Uint8List(0)), isFalse);
    });
  });

  group('scripts/make_update.py output', () {
    final tools = _has('openssl') && _has('python3');
    late Directory dir;
    late String publicKey;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('update_release_test');
      final key = '${dir.path}/key.pem';
      expect(Process.runSync('openssl', ['ecparam', '-name', 'prime256v1', '-genkey', '-noout', '-out', key]).exitCode, 0);
      // the public half, as the app keeps it: the uncompressed point (the last 65 bytes of the DER)
      final der = Process.runSync('openssl', ['ec', '-in', key, '-pubout', '-outform', 'DER'], stdoutEncoding: null).stdout as List<int>;
      publicKey = [for (final b in der.sublist(der.length - 65)) b.toRadixString(16).padLeft(2, '0')].join();
    });

    tearDown(() => dir.deleteSync(recursive: true));

    ProcessResult make(List<String> files) => Process.runSync('python3', [
      'scripts/make_update.py',
      '1.2.3',
      '--notes',
      'Fixes.',
      '--page',
      'https://github.com/$releaseRepository/releases/tag/v1.2.3',
      '--key',
      '${dir.path}/key.pem',
      '--out',
      '${dir.path}/out',
      ...files,
    ]);

    test('is signed so the app believes it, and reads back as what was released', () {
      final apk = File('${dir.path}/dijo-theater-1.2.3-arm64-v8a.apk')..writeAsBytesSync(List.filled(1000, 7));
      final url = 'https://github.com/$releaseRepository/releases/download/v1.2.3/dijo-theater-1.2.3-arm64-v8a.apk';
      final r = make(['--file', 'android-arm64-v8a', apk.path, url]);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');

      final body = File('${dir.path}/out/latest.json').readAsBytesSync();
      final sig = base64.decode(File('${dir.path}/out/latest.json.sig').readAsStringSync().trim());
      expect(updateSignatureIsValid(body, sig, publicKey: publicKey), isTrue);
      // not by the app's own key: a throwaway key's file must not pass as a release
      expect(updateSignatureIsValid(body, sig), isFalse);
      // and not once a byte is changed
      final tampered = Uint8List.fromList(body)..[body.length ~/ 2] ^= 1;
      expect(updateSignatureIsValid(tampered, sig, publicKey: publicKey), isFalse);

      final info = UpdateInfo.fromJson(json.decode(utf8.decode(body)) as Map<String, dynamic>);
      expect(info.version, '1.2.3');
      expect(info.notes, 'Fixes.');
      expect(info.page, 'https://github.com/$releaseRepository/releases/tag/v1.2.3');
      final file = info.files['android-arm64-v8a']!;
      expect(file.urls, [url]);
      expect(file.size, 1000);
      expect(file.sha256, Process.runSync('sha256sum', [apk.path]).stdout.toString().split(' ').first);
    }, skip: tools ? false : 'needs openssl and python3');

    test('refuses a link that is not https', () {
      final apk = File('${dir.path}/a.apk')..writeAsBytesSync([1]);
      final r = make(['--file', 'android-arm64-v8a', apk.path, 'http://example.com/a.apk']);
      expect(r.exitCode, isNot(0));
      expect(File('${dir.path}/out/latest.json').existsSync(), isFalse);
    }, skip: tools ? false : 'needs openssl and python3');
  });
}
