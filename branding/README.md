# Dijo Theater brand: Sunset glass

Clean, bold, minimal, and warm like a summer evening. The app is light only: every page sits on
a sunset that runs from deep red low on the left, through orange, to gold high on the right.
Panels and cards are frosted white glass on top of it, and words and the one main action are
dark ink. The player, and the pages that sit over a picture, stay dark (Golden Hour) so video
always plays on black.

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

- On the icon and TV banner the mark keeps its sunset colours and the bands read as black.
- In the app, on the sunset, the mark is one colour: ink in the menu and on Home, white on the
  splash. Its bands are cut out, so the sunset shows through them.
- Keep clear space of at least a quarter of the mark's width on every side.
- Below 32 px the bands blur together: that is fine, the D still reads.
- The wordmark is **DIJO** in Anton over **THEATER** in Inter Bold, tracked 0.42em, both in
  ink on the sunset (cream and orange on the dark icon and banner).

Regenerate every asset with `tool/brand/make_brand_assets.py` (instructions at its top).
`flutter_launcher_icons` in `pubspec.yaml` points at the same sources for iOS, web and Windows.

## Colour

Sunset glass, the app's colours (`sunsetScheme` and `sunsetGradient` in `lib/core/theme.dart`):

| Token | Value | Use |
|---|---|---|
| Sunset (`sunsetGradient`) | `#E3301A` → `#F2601E` (32%) → `#FF9A1F` (66%) → `#FFCB2E`, bottom left to top right | Every page's ground (`VyseColors.ground`, `PageGround`), splash |
| Sunset middle (`surface`) | `#F47A22` | Where something solid is needed under the glass; the Android launch window is `#F2601E` |
| Glass (`surfaceContainer`) | white at 35% | Panels, cards, rows; `Glass` adds a white 50% border (and a blur off Android) |
| Glass raised / highest | white at 50% / 65% | Hover, chips, inputs |
| Panel (`VyseColors.panel`) | white at 62% over `#F47A22`, solid | Dialogs, sheets, menus: what must hide the page under it |
| Ink (`onSurface`, `primary`) | `#2A0A02` | Titles, body, icons, the main button's fill, the focus ring |
| Ink dim (`onSurfaceVariant`) | `#36100A` | Meta lines, descriptions (a deep brown, so they read on the gold end too) |
| Danger (`VyseColors.danger`) | ink | Warnings and failures in words (red and gold fail on the sunset; ratings are ink too, `VyseColors.ratingText`) |
| On ink (`onPrimary`) | `#FFFFFF` | Words on the main button |

Contrast: ink is 4.8:1 on the deepest red and about 10:1 on the orange. White text on the
sunset fails (about 2:1 on the orange), so words are never white on it.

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

Sunset is the default theme in Settings > Appearance (id `vyse`, kept so saved choices still
work). Picking another theme swaps the accents and keeps the sunset. There is no dark mode.

Rules: the sunset is the only gradient on a page; everything on it is glass or ink. One ink
button per screen; everything else is glass. Text over artwork is always light, on a dark
shade.

### Lava lamp

The sunset moves, a little (`SunsetGround` in `lib/core/sunset_ground.dart`, from the canvas's
"Living texture", choice B). Over the unchanged gradient, five soft glows drift on loops of 17
to 25 seconds, so they never line up: deep red `rgb(176,14,24)` at 75% low left, pale gold
`rgb(255,232,120)` at 90% top right, hot pink `rgb(240,69,122)` at 55% low in the middle,
red-orange `rgb(227,48,26)` at 60% low right, gold `rgb(255,196,70)` at 70% top left. Each moves
only by moving, turning and stretching (0.8 to 1.35); nothing changes shape and nothing is
blurred live. A gold veil, `rgba(255,214,130,.35)`, sits still behind the left text column.

On a TV the glows drift too, for now: the sunset and veil are one picture made once and each
glow a small picture of itself, moved and stretched, so a frame has no gradient arithmetic.
Whether they keep moving there is decided after trying it on a real TV (`SunsetGround.driftOnTv`
turns it off). They hold still where the system asks for less motion or Settings asks for fewer
animations; held still on a TV, the whole ground is one picture and a page at rest draws
nothing (`test/dpad/tv_cost_test.dart` measures the pages that way). Film grain may come later.

## Type

| Role | Face | Size (TV, 960 x 540 dp) |
|---|---|---|
| Hero and title-page titles | Anton, ink | 52 / 48 |
| Page titles (`PageTitle`, `SectionHeader`) | Anton | about 40 |
| Row title | Inter ExtraBold (800) | 19 |
| Body | Inter Medium (500), line height 1.5 | 16 |
| Labels and buttons | Inter SemiBold / Bold (600 / 700) | 13-15 |
| Meta | Inter, ink dim | 13 |

On the sunset every weight is a step heavier than Material's (`sunsetWeights` in
`lib/core/theme.dart`): thin words disappear into the orange. Anton is for display only;
everything you read or act on is Inter (Roboto from the system on a TV). Anton is bundled
(`assets/fonts`, SIL Open Font License 1.1) as `brandDisplayFont`.

## Components

- **Focus (TV):** an ink outline with a small gap and a lift. Only one thing on the screen is
  outlined at a time.
- **Buttons:** primary is filled ink with white words; secondary is glass.
- **Cards:** artwork with a glass caption or a glass row, a progress bar in ink.
- **Rail:** a floating pane of glass (inset 10, corners 22); open, it is solid glass and a
  light veil covers the page.
- **Pictures on Home's hero and a title's page:** in a glass frame (`GlassFrame`) at the top
  right, the words on the sunset beside it, never a dimmed picture under the whole page.
- **Home:** one hero (title, one meta line, Play + More info), then rows. No more than one
  hero per page.

## Splash

Didi's locked design (2026-12-16, design canvas "Locked designs" > Splash): the sunset under
one full-screen sheet of frosted glass (warm white at 42%, `PageGround(cover:)`), the mark left
of **DIJO** over **THEATER** in Plus Jakarta Sans (800 / 700, tracked 0.42em), the mark and DIJO
in the ember gradient `#E3481C` → `#FF7A1F` (55%) → `#FFA21F`. The lockup breathes (scale 1 →
1.07 → 1, 2.4 s, ease in and out; no shadow, no shimmer) while a thin ember bar fills under it,
and it keeps breathing until Home's first rows have loaded (at least one breath, at most 10 s),
then fades into Home at the end of a breath (`lib/screens/shell/intro_screen.dart`). A tap, OK,
Space or Back skips it. The Android launch window before it is the sunset's orange, so nothing
flashes.

## In the app so far

Done: the launcher icon (adaptive and legacy), the TV banner, the splash, the in-app mark and
wordmark (`DijoMark`, `DijoWordmark`), and Sunset glass as the only look, TV included.

Still to do, if wanted: glass captions on the poster cards, the shorter menu, and the
remaining "VyseTV" words in the app.

The design boards (every direction explored, the splash and the screens, dark and light) are
on the design canvas linked from the PR.
