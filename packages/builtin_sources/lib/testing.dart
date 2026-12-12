/// For tests only: the site-specific pieces behind [builtinSources], so the app's tests can
/// drive one scraper against a made-up site. The app itself imports `builtin_sources.dart`.
library;

export 'builtin_sources.dart';
export 'src/extra_scrapers.dart';
export 'src/febbox.dart';
export 'src/febbox_account.dart';
export 'src/movy.dart';
export 'src/scrapers.dart';
export 'src/sdk.dart' hide netClient, qualityLabel, streamSubtitle; // (the app's own, under its names)
