/// The contract between the app and a film/TV source provider.
///
/// * The app implements [SourceHost] and installs it with [installSourceHost].
/// * A provider describes each of its sources as a [FilmSource]: its name, how it finds streams
///   (a [Scraper], or [SourceServer]s asked through a [ServerLookup]), and the [SourceAccount]
///   it needs, if any.
/// * Both sides share the values that pass between them ([FilmQuery], [FoundStream],
///   [StreamSource], [SubtitleTrack], [TmdbMeta]) and the HTTP helpers built on the host's client.
library;

export 'src/host.dart';
export 'src/http.dart';
export 'src/models.dart';
export 'src/source.dart';
