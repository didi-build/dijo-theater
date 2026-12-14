// The line between the app and its built-in film/TV sources (packages/source_kit,
// packages/builtin_sources). The app runs sources only through source_kit; the site-specific code
// lives in builtin_sources and is named in one place, lib/main.dart. Read from the files
// themselves, so a new import that crosses the line fails here before review.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Every import and export directive of the .dart files under [root], as 'path: directive'.
List<String> _directives(String root) => [
  for (final (file, line) in _lines(root)) '$file: $line',
];

/// The relative imports and exports under [root] that point outside it (a `../` that climbs
/// out of the package), as 'path: directive'. One between its own folders stays inside.
List<String> _leaving(String root) {
  final top = Directory(root).absolute.uri;
  return [
    for (final (file, line) in _lines(root))
      if (RegExp(r"""^(?:import|export) '([^':]+)'""").firstMatch(line) case final m?)
        if (!File(file).absolute.uri.resolve(m[1]!).path.startsWith(top.path)) '$file: $line',
  ];
}

Iterable<(String, String)> _lines(String root) => [
  for (final f in Directory(root).listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart')))
    for (final line in f.readAsLinesSync())
      if (line.startsWith('import ') || line.startsWith('export ')) (f.path.replaceAll('\\', '/'), line),
];

void main() {
  test('in the app, only lib/main.dart names builtin_sources, and only its public library', () {
    final crossing = [for (final d in _directives('lib')) if (d.contains('package:builtin_sources/')) d];
    expect(crossing, ["lib/main.dart: import 'package:builtin_sources/builtin_sources.dart';"]);
  });

  test('source_kit knows nothing of the app or of any provider', () {
    final bad = [
      for (final d in _directives('packages/source_kit/lib'))
        if (d.contains('package:vyse_tv/') || d.contains('package:builtin_sources/')) d,
      ..._leaving('packages/source_kit/lib'),
    ];
    expect(bad, isEmpty);
  });

  test('builtin_sources reaches the app only through source_kit', () {
    final bad = [
      for (final d in _directives('packages/builtin_sources/lib'))
        if (d.contains('package:vyse_tv/')) d,
      ..._leaving('packages/builtin_sources/lib'),
    ];
    expect(bad, isEmpty);
  });
}
