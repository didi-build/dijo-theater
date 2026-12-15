# Dijo Theater brand: Midsummer

Clean, bold, minimal, and bright like a midsummer day. The app is light only: a sunlit cream
ground with dark ink, so it feels open and alive while the posters lead. The sunset (gold,
orange, pink) shows up only where the eye should go: the logo, the one main action, and focus.
One hero, one bright button, then rows. The player, and the pages that sit over a picture,
stay dark (Golden Hour) so video always plays on black.

## Logo

| File | What it is |
|---|---|
| `dijo_icon.svg` / `.png` | The app icon: the Horizon D on the ground colour, rounded square (1024 px) |
| `dijo_icon_square.svg` | The same, full bleed, for stores and platforms that round it themselves |
| `dijo_icon_foreground.svg` / `.png` | Adaptive icon foreground (inside the 66 dp safe zone, transparent bands) |
| `dijo_icon_monochrome.svg` / `.png` | Themed icon layer (Android 13+): the D in white |
| `dijo_mark.svg` | The mark alone, transparent, cropped tight (the app's copy, all paths: `assets/brand/dijo_mark.svg`) |
| `dijo_tv_banner.png` | Android TV banner at 1280 x 720 (the app ships it at 320 x 180) |

The mark is a half-sun setting on a stem, cut by three widening bands of ground: a D and a
sunset at once. Its fill runs top to bottom: Sun `#FFC24B` → Orange `#FF7A45` (55%) →
Dusk `#F0457A`.

- On the app's cream ground the bands read as cream; on the icon and banner, as black.
- Keep clear space of at least a quarter of the mark's width on every side.
- Below 32 px the bands blur together: that is fine, the D still reads.
- The wordmark is **DIJO** in Anton (cream `#FFF4EC`) over **THEATER** in Inter Bold,
  tracked 0.42em, in orange.

Regenerate every asset with `tool/brand/make_brand_assets.py` (instructions at its top).
`flutter_launcher_icons` in `pubspec.yaml` points at the same sources for iOS, web and Windows.

## Colour

Midsummer, the app's colours (`midsummerScheme` in `lib/core/theme.dart`):

| Token | Hex | Use |
|---|---|---|
| Ground (`surface`) | `#FFF8EF` | Page background, splash |
| Sand (`surfaceContainer`) | `#FFEEDC` | Panels, nav, sheets |
| Raised (`surfaceContainerHigh`) | `#FBE2CA` | Cards at rest, secondary buttons |
| Highest (`surfaceContainerHighest`) | `#F6D3B3` | Inputs, chips |
| Ink (`onSurface`) | `#1E1410` | Titles and body |
| Ink dim (`onSurfaceVariant`) | `#6B5A52` | Meta lines, descriptions (6:1 on the ground) |
| Primary / focus (`primary`) | `#F05A1A` | The one main action, focus ring (3.3:1 on the ground), progress |
| On primary | `#1E1410` | Text on orange (dark text: 5:1; white would fail) |
| Eyebrow text | `#B8420C` | Small orange labels like TONIGHT'S PICK (4.5:1) |

Golden Hour, the dark side (`goldenHourScheme`), for the player and what draws over a
picture (`VyseDark`, and `StageTheme` for a whole page that stays dark):

| Token | Hex |
|---|---|
| Ground | `#0D0A0A` (also the app icon's and TV banner's ground) |
| Surface / Raised | `#1A1413` / `#2A201E` |
| Text / dim | `#FFF4EC` / `#B9A8A0` |
| Orange | `#FF7A45` |

The sunset itself: Sun `#FFC24B` → Orange `#FF7A45` → Dusk `#F0457A` (`VyseColors.sun`,
`goldenHourOrange`, `VyseColors.dusk`).

Midsummer is the default theme in Settings > Appearance (id `vyse`, kept so saved choices still
work). Picking another theme swaps the accents and keeps the ground. There is no dark mode.

Rules: screens are flat. A gradient appears only in the logo, the page haze and artwork.
One orange button per screen; everything else is Raised or outlined. Text over artwork is
always light, on a dark shade.

## Type

| Role | Face | Size (TV, 960 x 540 dp) |
|---|---|---|
| Hero title | Anton, caps | 64 |
| Page title | Anton, caps | 36 |
| Row title | Inter Bold | 22 |
| Body | Inter Regular, line height 1.5 | 16 |
| Meta | Inter Medium, dim | 13 |

Anton is for display only (titles, the wordmark); everything you read or act on is Inter
(Roboto from the system on a TV, as today). Anton is bundled (`assets/fonts`, SIL Open
Font License 1.1) as `brandDisplayFont`.

## Components

- **Focus (TV):** a 3 dp orange outline with a small gap and a 1.08–1.1x lift. Only one thing
  on the screen is orange and lit at a time.
- **Buttons:** primary is filled orange with dark text; secondary is Raised or a 12% white fill.
  Corners 6 px.
- **Cards:** corners 6 px, Raised at rest, a 4 px progress bar in orange.
- **Home:** one hero (title, one meta line, Play + More info), then rows. No more than one
  hero per page.

## Splash

On the ground, a sun rises over a thin orange horizon, three bands of ground sweep across it
from the left and make it the D, then DIJO slides out from behind it with THEATER under it, and
everything fades into Home. About two seconds (`lib/screens/shell/intro_screen.dart`); a tap,
OK, Space or Back skips it. The Android launch window before it is the same cream, so nothing flashes.

## In the app so far

Done: the launcher icon (adaptive and legacy), the TV banner, the splash, the in-app mark and
wordmark (`DijoMark`, `DijoWordmark`), and Midsummer as the only look (focus is orange on a TV).

Still to do: Anton for hero and page titles, the 6 px corners, the one-hero home layout, the
shorter menu, and the remaining "VyseTV" words in the app.

The design boards (every direction explored, the splash and the screens, dark and light) are
on the design canvas linked from the PR.
