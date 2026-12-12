// Runs before every test file under test/: sets the app's film and TV sources up as lib/main.dart
// does, so a test sees the same sources (and the same SourceHost) as the app.
import 'dart:async';

import 'package:builtin_sources/builtin_sources.dart';
import 'package:source_kit/source_kit.dart' show installSourceHost;
import 'package:vyse_tv/data/sources/film_sources/film_sources.dart' show registerFilmSources;
import 'package:vyse_tv/data/sources/film_sources/source_host.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  installSourceHost(const AppSourceHost());
  registerFilmSources(builtinSources);
  await testMain();
}
