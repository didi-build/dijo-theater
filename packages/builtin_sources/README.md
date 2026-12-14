# builtin_sources

The film and TV sources the app ships with, behind `source_kit`'s `FilmSource` interface:

* **Movy**: servers of its own, each asked when it is tried (`src/movy.dart`).
* **Scrapers** ported from the Vyla SDK and from a providers engine, one file per site in
  `src/sites/`, listed in `src/scrapers.dart`. The helpers they share are in `src/sdk.dart`
  (Vyla SDK), `src/providers_engine.dart` (the providers-engine sites) and `src/html_text.dart`
  (the HTML-scraping sites upstream VyseTV added in 1.1.0).
* **FebBox**: films and shows from your own FebBox account (`src/febbox.dart`), and its sign-in
  as a `SourceAccount` (`src/febbox_account.dart`).

Everything here is site-specific: addresses, keys and request shapes follow each site's, and break
when the site changes. Nothing in the app depends on any of it. `lib/main.dart` registers
`builtinSources` and that is the only place the app names this package (enforced by
`test/architecture/source_boundary_test.dart`). Without it the app still runs, with addons and
scraper plugins as its sources.

* Public API: `builtin_sources.dart` (`builtinSources`, `movySource`).
* `testing.dart` exposes the scrapers themselves, for the app's tests only.
* It reaches the app only through `SourceHost` (the HTTP client, TMDB, subtitle and quality helpers).
