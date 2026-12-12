# source_kit

The interface between the app and a film/TV source provider (`packages/builtin_sources`).

* **The app** implements `SourceHost` (its HTTP client, TMDB access, subtitle and quality
  helpers) and calls `installSourceHost` at start-up. It runs the sources: asks them in the
  order Settings gives, checks each link plays, and remembers what a watch party picked.
* **A provider** hands the app a list of `FilmSource`s. Each finds streams with a `Scraper`
  (one call per title) or a fixed list of `SourceServer`s asked one at a time through a
  `ServerLookup`. A source that needs a sign-in gives a `SourceAccount`; Settings shows a row for it.

Nothing here knows about any particular site. The app depends on this package only; it imports a
provider in one place (`lib/main.dart`), and a guard test keeps it that way.
