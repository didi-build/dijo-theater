<h1 align="center">Dijo Theater</h1>

<p align="center">
  A personal fork of <a href="https://gitlab.com/ayman707-ux/vysetv">VyseTV</a>, set up mainly for Android TV.<br>
  Movies, shows, anime, live TV and music in one app.
</p>

<p align="center">
  <a href="https://github.com/didi-build/dijo-theater/releases/latest">Latest release</a> ·
  <a href="https://gitlab.com/ayman707-ux/vysetv">Original project (VyseTV)</a> ·
  <a href="LICENSE">Licence: GPL-3.0</a>
</p>

## Where this comes from

Dijo Theater is a fork of **[VyseTV](https://gitlab.com/ayman707-ux/vysetv)**, written by ayman707-ux and the VyseTV authors. Almost everything the app does was built by them, and on top of other people's work they credit (see [Credits](#credits)). If you just want the app, use the official one: get it from [vysetv.cc](https://vysetv.cc/) or [VyseTV's downloads page](https://gitlab.com/ayman707-ux/vysetvdownloads/-/releases/permalink/latest).

This fork is not affiliated with or endorsed by VyseTV. It started from VyseTV 1.0.9 and is kept for personal use. Bugs in this fork belong in [this repository's issues](https://github.com/didi-build/dijo-theater/issues), not with VyseTV.

### What is different here

Changes made in this fork, on top of VyseTV 1.0.9:

- **Its own app ID and name** (`com.dijo.theater`, "Dijo Theater"), so it installs next to VyseTV and never takes its updates.
- **Updates from this repository's GitHub releases.** It has its own release keystore and update key (see [Releases and updates](#releases-and-updates)).
- **Fewer features.** Manga and audiobooks are gone.
- **Reorganised code.** The built-in film and TV scrapers moved to `packages/builtin_sources`, and the largest files were split into smaller ones. Behaviour was kept the same, and the test suite passes.
- **Fixes and sources taken from VyseTV 1.1.x:**
  - stream proxy retries;
  - the Movy domain move;
  - Windows start-up and Linux screensaver fixes;
  - watch-party addon matching;
  - 17 new built-in film sources, and the Cinejoy and CNO updates.

  These were taken from VyseTV's own code, and the commits say where each came from.

Everything else, including the player, the sources, live TV, music, Party and remote navigation, is VyseTV's work.

## Installing on an Android TV

1. On the [latest release](https://github.com/didi-build/dijo-theater/releases/latest), take `dijo-theater-<version>-universal.apk`. It runs on any processor. The smaller per-processor APKs are what the updater uses.
2. Get it onto the TV. A downloader app on the TV can open the link directly, or you can send the file from a phone.
3. When Android asks whether to allow installs from that app, allow it.

From then on the app updates itself (next section).

## Releases and updates

Every push to `main` that passes the tests is released. `.github/workflows/auto-release.yml` runs `flutter analyze` and `flutter test`, then tags the commit with the next patch version (v1.1.3 after v1.1.2, or v1.1.0 when there are no tags yet). The tag's message, which the app shows in its update box, lists the commit subjects since the previous tag. A push that fails the tests releases nothing, and a push that only changes Markdown files or `docs/` runs nothing.

To bump the minor or major version, push a `vX.Y.0` tag yourself. `.github/workflows/release.yml` releases it, and the pushes after it count on from it:

```bash
git tag -a v1.2.0 -m "What changed (shown in the app's update box)"
git push origin v1.2.0
```

Both run `.github/workflows/android-release.yml`, one release at a time and in the order they were pushed. It:

1. builds the APKs, signed with the release keystore;
2. writes `latest.json`, which lists the version and each APK's address and SHA-256;
3. signs `latest.json` with the update key;
4. publishes everything as a GitHub release.

The installed app asks `releases/latest/download/latest.json` a few seconds after it starts, then every six hours. When a newer version exists it offers it, downloads the APK for the TV's processor and checks its hash. Android then asks you to confirm the install. Nothing is believed unless the update key signed it.

Things to know:

- **The tag is the version.** Write it as `vX.Y.Z`, and a tag you push yourself must be newer than the last release. Android's version code is made from it (1.2.3 becomes 1002003), so `pubspec.yaml`'s version doesn't need bumping.
- **The workflows need these secrets** (Settings → Secrets and variables → Actions):
  - `ANDROID_KEYSTORE_BASE64`
  - `ANDROID_KEYSTORE_PASSWORD`
  - `ANDROID_KEY_ALIAS`
  - `UPDATE_SIGNING_KEY`
  - optionally `SERVER_CONFIG`
- **Keep offline copies of the keystore and the update key.** Lose either one and installed copies can't be updated. They would have to be uninstalled and installed again by hand.
- **Builds you make yourself are signed with your machine's debug key.** They work, but can't update a copy installed from a release, and the other way round.

## Building from source

You need:

- **Flutter 3.47.1** exactly;
- **Git** and **Python 3**;
- for Android, the Android SDK and **Java 21**.

The other platforms (Windows, Linux, macOS, iOS) are built as VyseTV describes, and `.github/workflows/build.yml` has the exact steps for each.

```bash
git clone https://github.com/didi-build/dijo-theater.git
cd dijo-theater
cp lib/data/server_config.example.dart lib/data/server_config.dart
flutter pub get
flutter build apk --release --split-per-abi
```

`server_config.dart` holds the address of an account server. With the example's empty value there are no accounts and no Party, and everything else works. Git ignores that file. The account server's code is VyseTV's [vyseserver](https://gitlab.com/ayman707-ux/vyseserver).

To run the tests:

```bash
flutter test
```

## How the code is laid out

```
lib/
  main.dart            start-up
  core/                theme, layout rules, navigation, platform detection
  data/                everything the screens ask for: settings, sources, playback, subtitles,
                       live TV, music, downloads, Party, trackers, updates
  dpad/                TV remote and keyboard navigation
  media_servers/       Plex, Jellyfin and Emby
  mpv/                 the Dart side of the player
  screens/             one folder per section, with the widgets only that section uses
  widgets/             shared pieces of interface
packages/
  builtin_sources/     the built-in film and TV scrapers
  torrserver_flutter/  the torrent engine and its binaries
android/ ios/ macos/ linux/ windows/   the native players and runners
scripts/               release helpers (make_update.py writes and signs latest.json)
test/                  the test suite
```

## Credits

All of the credit for the app goes to **[VyseTV](https://gitlab.com/ayman707-ux/vysetv)** and its authors. VyseTV in turn credits:

- **[Plezy](https://github.com/edde746/plezy)** (GPL-3.0), by edde746:
  - the player in `lib/mpv` and the native players;
  - the Plex, Jellyfin and Emby engine under `lib/media_servers`;
  - the base of the TV remote navigation in `lib/dpad`.

  Comments in the code call it "upstream".
- **[flutter-plezy](https://github.com/edde746/flutter-plezy)** (the patched Flutter engine for Windows) and **[mpv-build](https://github.com/edde746/mpv-build)** (the libmpv builds).
- **[mpv](https://mpv.io/)**, **FFmpeg** and **libass**, which do the actual playing.
- **[TorrServer](https://github.com/YouROK/TorrServer)** (GPL-3.0), by YouROK: the torrent engine.
- **PlayTorrio** (GPL-3.0): the anime sources, the built-in torrent search and the debrid providers.
- **[nextlib](https://github.com/anilbeesetti/nextlib)** (GPL-3.0), by Anil Beesetti: the FFmpeg video decoder inside Media3 on Android TV.
- **[Metrolist](https://github.com/MetrolistGroup/Metrolist)** and its **InnerTubeX** library (GPL-3.0): the YouTube Music lookup.
- **The Vyla SDK**: the film and TV sources.
- **Anime4K**, **ArtCNN** and **NVIDIA Image Scaling**: the upscaling shaders.
- **[TMDB](https://www.themoviedb.org/)**: the catalogue. This product uses the TMDB API but is not endorsed or certified by TMDB.
- **[AniList](https://anilist.co/)**, **TheIntroDB** and **ESPN's public scoreboard**.
- **[PocketBase](https://pocketbase.io/)** and **[LiveKit](https://livekit.io/)**: the account server and voice.
- **Flutter**, and every package in `pubspec.yaml`.

## Disclaimer

Like VyseTV, this is a player and a browser. It doesn't host, store or distribute any video, music or streams. What it plays comes from sources on the internet, from your own servers, and from the addons, portals and playlists you add yourself. What you open with it, and whether that is allowed where you live, is up to you.

## Licence

Free software under the GNU General Public License, version 3. The full text is in [LICENSE](LICENSE).

- Copyright (C) 2026 the VyseTV authors.
- Modified in 2026 for this fork. The changes are listed under [What is different here](#what-is-different-here), and in full in the git history.

The parts that come from other projects keep their own copyright notices and licences.

This program is distributed in the hope that it will be useful, but without any warranty; without even the implied warranty of merchantability or fitness for a particular purpose. See the licence for details.
