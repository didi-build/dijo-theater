# Dijo Theater brand: Golden Hour

Clean, bold, minimal. The screen stays dark and quiet so the posters lead; the sunset
(gold, orange, pink) shows up only where the eye should go: the logo, the one main action,
and focus. One hero, one bright button, then rows.

## Logo

| File | What it is |
|---|---|
| `dijo_icon.svg` / `.png` | The app icon: the Horizon D on the ground colour, rounded square (1024 px) |
| `dijo_icon_square.svg` | The same, full bleed, for stores and platforms that round it themselves |
| `dijo_icon_foreground.svg` / `.png` | Adaptive icon foreground (inside the 66 dp safe zone, transparent bands) |
| `dijo_icon_monochrome.svg` / `.png` | Themed icon layer (Android 13+): the D in white |
| `dijo_mark.svg` | The mark alone, transparent, cropped tight |
| `dijo_tv_banner.png` | Android TV banner at 1280 x 720 (the app ships it at 320 x 180) |

The mark is a half-sun setting on a stem, cut by three widening bands of ground: a D and a
sunset at once. Its fill runs top to bottom: Sun `#FFC24B` → Orange `#FF7A45` (55%) →
Dusk `#F0457A`.

- Always on Golden Hour's ground (`#0D0A0A`) or a darker photo; never on a light surface.
- Keep clear space of at least a quarter of the mark's width on every side.
- Below 32 px the bands blur together: that is fine, the D still reads.
- The wordmark is **DIJO** in Anton (cream `#FFF4EC`) over **THEATER** in Inter Bold,
  tracked 0.42em, in orange.

Regenerate every asset with `tool/brand/make_brand_assets.py` (instructions at its top).
`flutter_launcher_icons` in `pubspec.yaml` points at the same sources for iOS, web and Windows.

## Colour

| Token | Hex | Use |
|---|---|---|
| Ground (`surface`) | `#0D0A0A` | Page background, icon and banner ground, splash |
| Surface (`surfaceContainer`) | `#1A1413` | Panels, nav, sheets |
| Raised (`surfaceContainerHigh`) | `#2A201E` | Cards at rest, secondary buttons |
| Highest (`surfaceContainerHighest`) | `#362A27` | Inputs, chips |
| Text (`onSurface`) | `#FFF4EC` | Titles and body |
| Text dim (`onSurfaceVariant`) | `#B9A8A0` | Meta lines, descriptions |
| Primary / focus (`primary`) | `#FF7A45` | The one main action, focus ring, progress |
| On primary | `#140800` | Text on orange (black text: 7:1; white would fail) |
| Sun (`tertiary`) | `#FFC24B` | Ratings, small highlights |
| Dusk (`secondary`) | `#F0457A` | The far end of gradients, the haze |
| Error | `#FF6B5B` | Errors and warnings |

Code: `goldenHourScheme` and `goldenHourOrange` in `lib/core/theme.dart`;
`VyseColors.sun` and `VyseColors.dusk` for the two sunset ends. Golden Hour is the default
theme in Settings > Appearance (id `vyse`, kept so saved choices still work). Picking another
theme swaps the accents and keeps the ground.

Rules: screens are flat. A gradient appears only in the logo, the page haze and artwork.
One orange button per screen; everything else is Raised or outlined.

## Type

| Role | Face | Size (TV, 960 x 540 dp) |
|---|---|---|
| Hero title | Anton, caps | 64 |
| Page title | Anton, caps | 36 |
| Row title | Inter Bold | 22 |
| Body | Inter Regular, line height 1.5 | 16 |
| Meta | Inter Medium, dim | 13 |

Anton is for display only (titles, the wordmark); everything you read or act on is Inter
(Roboto from the system on a TV, as today).

## Components

- **Focus (TV):** a 3 dp orange outline with a small gap and a 1.08–1.1x lift. Only one thing
  on the screen is orange and lit at a time.
- **Buttons:** primary is filled orange with dark text; secondary is Raised or a 12% white fill.
  Corners 6 px.
- **Cards:** corners 6 px, Raised at rest, a 4 px progress bar in orange.
- **Home:** one hero (title, one meta line, Play + More info), then rows. No more than one
  hero per page.

## In the app so far

Done: the launcher icon (adaptive and legacy), the TV banner, the splash ground, and the
Golden Hour colours as the default theme (so focus is orange on a TV).

Still to do: Anton for display titles, the 6 px corners, the one-hero home layout, and the
in-app logo (the intro and profile pages still draw VyseTV's helm, `assets/brand/vyse_*.svg`).

The preview boards (every direction explored) are on the design canvas linked from the PR.
