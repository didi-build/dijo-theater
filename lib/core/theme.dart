import 'dart:async';
import 'dart:io' show Platform;

import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../data/app_settings.dart';
import 'platform/platform_detector.dart' show PlatformDetector;
import 'tv_theme.dart';
import 'sunset_ground.dart';

/// The app's own colours, for the widgets that draw themselves (most of the app predates
/// Material 3). They are a view of the [ColorScheme] in use ([use]): the theme picked in Settings >
/// Appearance, Material You's colours, light or dark. So a page drawn by hand and a Material 3
/// control beside it always agree. Read as the app builds: a change of scheme rebuilds every page
/// once ([rebuildForTheme]).
class VyseColors {
  // (until the app is built: the default theme's, Sunset glass)
  static ColorScheme _s = glowScheme(sunsetOrange, Brightness.light);

  /// Takes [scheme]'s colours. True when they changed (the caller then rebuilds the app).
  static bool use(ColorScheme scheme) {
    if (scheme == _s) return false;
    _s = scheme;
    return true;
  }

  /// The colour scheme the app is drawn with.
  static ColorScheme get scheme => _s;

  /// Whether the app is light (Settings > Appearance, or the system's).
  static bool get light => _s.brightness == Brightness.light;

  static Color get bg => _s.surface;

  /// Sunset glass: Dijo Theater's own style in the light app, every page on the sunset.
  static bool get sunset => light && !AppSettings.solidStyle;

  static Color get surface => _s.surfaceContainer;

  /// What opens over a page and must hide it: a dialog, a sheet, a menu. Sunset glass's
  /// containers are see-through ([surface]), so this is its frosted glass made solid.
  static Color get panel => panelFor(_s);
  static Color get surfaceHi => _s.surfaceContainerHigh;
  static Color get stroke => _s.onSurface.withValues(alpha: .08);
  static Color get strokeHi => _s.onSurface.withValues(alpha: .2);
  static Color get text => _s.onSurface;
  static Color get textDim => _s.onSurfaceVariant;
  static Color get textFaint => _s.outline;

  /// The main button's fill: the accent in a light app, Sunset glass's ink, its one main action (a
  /// touch deeper under the pointer); white in a dark one ([rest] at rest, [lit] under the
  /// pointer). And its words ([onPill]).
  static Color pill(bool hovered, {Color rest = Colors.white, Color lit = const Color(0xFFE6E7EE)}) =>
      light ? (hovered ? deeper(accent) : accent) : (hovered ? lit : rest);
  static Color get onPill => light ? onAccent : Colors.black;

  /// Body text a step softer than [text]: descriptions, the names under cards.
  static Color get textSoft => Color.lerp(text, textDim, .35)!;

  /// The ink for hover tints and hairlines over the page: white on dark, black on light.
  static Color get ink => light ? Colors.black : Colors.white;

  /// The accent: the scheme's primary, from the theme picked in Settings > Appearance (it was a
  /// fixed amber, whatever was picked), or Material You's.
  static Color get accent => _s.primary;

  /// The accent's deeper end, for gradients (Golden Hour's orange sets into its pink dusk).
  static Color get accentHot => accent == goldenHourOrange ? dusk : deeper(accent);

  /// Text and icons on an accent fill.
  static Color get onAccent => _s.onPrimary;

  /// A page's soft haze at the top. Dijo Theater's own style: sunset orange into its pink dusk
  /// (fainter in a light app). Solid: in the accent, none for the default theme, and none in the
  /// TV look.
  static RadialGradient? haze(double alpha) {
    if (!AppSettings.solidStyle) {
      // (Sunset glass: the sunset behind the page is all the glow it needs)
      if (light) return null;
      final a = alpha;
      return RadialGradient(colors: [accent.withValues(alpha: a), dusk.withValues(alpha: a * .5), dusk.withValues(alpha: 0)], stops: const [0, .45, 1]);
    }
    if (!AppSettings.theme.glow || light || tvLook) return null;
    return RadialGradient(colors: [accent.withValues(alpha: alpha), accent.withValues(alpha: alpha * .4), accent.withValues(alpha: 0)], stops: const [0, .45, 1]);
  }

  /// Errors and warnings: a soft red, whatever the theme.
  static const alert = Color(0xFFFF6B5B);

  /// Warnings and failures in words on the page: a soft red, or on the sunset the ink (no red
  /// keeps its contrast from the gold end to the red one; the icon beside it says it is a
  /// warning).
  static Color get danger => sunset ? text : const Color(0xFFF26B6B);

  /// A rating's number: the star's gold, or on the sunset the ink (gold vanished on its gold
  /// end); the star icon beside it stays gold.
  static Color get ratingText => sunset ? text : star;

  /// [c]'s deeper end: a touch further round the wheel and darker.
  static Color deeper(Color c) {
    final hsl = HSLColor.fromColor(c);
    return hsl.withHue((hsl.hue - 10) % 360).withLightness((hsl.lightness - .08).clamp(0, 1)).toColor();
  }

  /// Golden Hour's dusk: the pink the sunset ends in (the logo's lower bands, gradients' far end).
  static const dusk = Color(0xFFF0457A);

  /// Golden Hour's sun: the gold the sunset starts from (the top of the logo).
  static const sun = Color(0xFFFFC24B);
  static const star = Color(0xFFFFC23A);
}

/// The dark colours, whatever the app's: for what is drawn over a video or a picture (the player,
/// the readers, the full players), which stays dark in a light app.
abstract final class VyseDark {
  static const bg = BrandColors.dark;
  static const surface = Color(0xFF1E1E1E);
  static const surfaceHi = Color(0xFF262626);
  static const stroke = Color(0x14FFFFFF);
  static const strokeHi = Color(0x33FFFFFF);
  static const text = BrandColors.ink;
  static const textDim = Color(0xFFBDBDBD);
  static const textFaint = Color(0xFF8E8E8E);
  static const ink = Colors.white;
}

/// VyseTV's own look, on a phone or a computer (Settings > Appearance > Style: VyseTV): its glass
/// panels, its white and see-through buttons, its gradients. Solid draws Material 3's controls,
/// and a TV always the TV look's.
bool get classicLook => !AppSettings.solidStyle && !tvLook;

/// How long a pointer rests on a control before its tooltip opens: [pointer] where there is a
/// mouse, never on a TV. A TV is driven by its remote, and a pointer parked on the screen (a
/// remote with a touchpad, an air mouse) opened "Favorite" over a card the remote was not on.
/// The tooltip itself stays in the tree, so a screen reader still reads it as the control's name.
Duration tooltipWait([Duration pointer = const Duration(milliseconds: 500)]) => PlatformDetector.isTV() ? const Duration(days: 365) : pointer;

/// The Solid style's font: the system's. Roboto on Android (and a TV), Segoe UI on Windows;
/// others keep their own. VyseTV's own look keeps Inter ([_classicTheme]).
String? get appFont => defaultTargetPlatform == TargetPlatform.windows ? 'Segoe UI' : null;

/// The colour scheme for [brightness]. Dijo Theater's own style ([glowScheme]): Golden Hour's
/// black, the theme picked in Settings > Appearance in the accents. Solid: the theme seeds every colour, and the
/// default theme follows [system] (Material You, or Windows' accent) where there is one, the
/// logo's monochrome where there isn't.
ColorScheme schemeFor(Brightness brightness, {ColorScheme? system}) {
  final picked = AppSettings.theme;
  if (!AppSettings.solidStyle) return glowScheme(picked.color, brightness);
  if (picked.id != 'vyse') return ColorScheme.fromSeed(seedColor: picked.color, brightness: brightness);
  return system ?? monoScheme(brightness);
}

/// Dijo Theater's own colours with [accent]: Sunset glass (dark: Golden Hour's warm black),
/// the accent on its controls, and the accent's tint where Material 3 fills a selected control.
ColorScheme glowScheme(Color accent, Brightness brightness) {
  final tone = ColorScheme.fromSeed(seedColor: accent, brightness: brightness);
  if (brightness == Brightness.light) {
    // Dijo Theater's own theme: Sunset glass as drawn, its ink as it is
    if (accent == sunsetOrange) return sunsetScheme;
    const base = sunsetScheme;
    return base.copyWith(
      primary: tone.primary,
      onPrimary: tone.onPrimary,
      primaryContainer: tone.primaryContainer,
      onPrimaryContainer: tone.onPrimaryContainer,
      secondaryContainer: Color.alphaBlend(tone.primary.withValues(alpha: .14), base.surfaceContainer),
      onSecondaryContainer: base.onSurface,
      inversePrimary: tone.inversePrimary,
    );
  }
  return goldenHourScheme.copyWith(
    primary: accent,
    onPrimary: accent.computeLuminance() > .3 ? Colors.black : Colors.white,
    primaryContainer: tone.primaryContainer,
    onPrimaryContainer: tone.onPrimaryContainer,
    secondaryContainer: Color.alphaBlend(accent.withValues(alpha: .18), goldenHourScheme.surfaceContainer),
    onSecondaryContainer: goldenHourScheme.onSurface,
    inversePrimary: tone.inversePrimary,
  );
}

/// Dijo Theater's display face (bundled, assets/fonts): titles that should carry weight, and the
/// wordmark. Everything read or acted on stays in the body font.
const brandDisplayFont = 'Anton';

/// Dijo Theater's title face (bundled, assets/fonts, SIL Open Font License 1.1): Plus Jakarta Sans,
/// at 800 for titles and the wordmark (the 2026-12 redesign; it takes over from Anton screen by
/// screen as each locked design is built).
const brandTitleFont = 'Plus Jakarta Sans';

/// The ember gradient (Didi's locked colours, 2026-12-16): the splash's mark and DIJO.
const emberGradientColors = [Color(0xFFE3481C), Color(0xFFFF7A1F), Color(0xFFFFA21F)];
const emberGradientStops = [0.0, .55, 1.0];

/// The redesign's row headings: ink deepening to ember (#2A0A02 > #8E1A06 > #D8361A).
const emberInkGradientColors = [sunsetInk, Color(0xFF8E1A06), Color(0xFFD8361A)];

/// The redesign's soft warm glow (Didi's locked focus look, no ring): a focused card or button.
const emberGlow = [
  BoxShadow(color: Color.fromRGBO(216, 54, 26, .30), offset: Offset(0, 14), blurRadius: 40),
  BoxShadow(color: Color.fromRGBO(255, 170, 60, .26), blurRadius: 46),
];

/// The redesign's full-screen glass over the sunset ([PageGround.cover]): warm white at 42%.
const sunsetGlass = Color.fromRGBO(255, 246, 236, .42);

/// Golden Hour's orange: the dark scheme's accent (the logo's middle tone).
const goldenHourOrange = Color(0xFFFF7A45);

/// The sunset's middle orange: the default theme's swatch in Settings > Appearance, the colour
/// that picks Sunset glass ([sunsetScheme]).
const sunsetOrange = Color(0xFFF2601E);

/// Sunset glass's ink: its words, its icons, its main button's fill and focus ring. White on the
/// sunset fails contrast (about 2:1 on its orange); this keeps 4.8:1 on the deep red end and
/// nearly 10:1 on the orange.
const sunsetInk = Color(0xFF2A0A02);

/// The sunset behind every page: deep red low on the left, through orange, to gold high on the
/// right (branding/README.md).
const sunsetGradient = LinearGradient(
  begin: Alignment.bottomLeft,
  end: Alignment.topRight,
  colors: [Color(0xFFE3301A), sunsetOrange, Color(0xFFFF9A1F), Color(0xFFFFCB2E)],
  stops: [0, .32, .66, 1],
);

/// Sunset glass, Dijo Theater's own colours (branding/README.md): the app is light only, every
/// page on the sunset ([sunsetGradient], painted by [PageGround]), frosted white glass for its
/// panels and cards, dark ink for words and the one main action. [ColorScheme.surface] is the
/// sunset's opaque middle, for what must hide what is under it (dialogs, sheets); the containers
/// are see-through white, the glass. The player and what draws over pictures stay dark
/// ([VyseDark], [StageTheme]). With another theme's accent picked, the accents change and the
/// sunset stays.
const sunsetScheme = ColorScheme(
  brightness: Brightness.light,
  primary: sunsetInk,
  onPrimary: Color(0xFFFFFFFF),
  primaryContainer: Color(0xFFFFE2C2),
  onPrimaryContainer: sunsetInk,
  secondary: Color(0xFF7A1A08),
  onSecondary: Color(0xFFFFFFFF),
  secondaryContainer: Color(0x99FFFFFF),
  onSecondaryContainer: sunsetInk,
  tertiary: Color(0xFF6A3A00),
  onTertiary: Color(0xFFFFFFFF),
  error: Color(0xFF7A0010),
  onError: Color(0xFFFFFFFF),
  surface: Color(0xFFF47A22),
  onSurface: sunsetInk,
  // (a deep brown, not a lighter orange: secondary words have to read on the gold end too)
  onSurfaceVariant: Color(0xFF36100A),
  surfaceContainerLowest: Color(0x26FFFFFF),
  surfaceContainerLow: Color(0x3DFFFFFF),
  surfaceContainer: Color(0x59FFFFFF),
  surfaceContainerHigh: Color(0x80FFFFFF),
  surfaceContainerHighest: Color(0xA6FFFFFF),
  outline: Color(0xFF5A2410),
  outlineVariant: Color(0xB3FFFFFF),
  inverseSurface: sunsetInk,
  onInverseSurface: Color(0xFFFFF4EC),
  inversePrimary: Color(0xFFFFCB2E),
  scrim: Color(0xFF000000),
  shadow: Color(0xFF7A2A08),
);

/// Sunset glass's type: a step heavier than Material's, so words read on the sunset without
/// a panel behind every line (the boards: body 500, labels 600, titles 700-800). Other looks
/// keep [t] as it is.
TextTheme sunsetWeights(TextTheme t, ColorScheme s) {
  if (s.surfaceContainer.a >= 1 || s.brightness != Brightness.light) return t;
  TextStyle? w(TextStyle? x, FontWeight f) => x?.copyWith(fontWeight: f);
  return t.copyWith(
    bodySmall: w(t.bodySmall, FontWeight.w500),
    bodyMedium: w(t.bodyMedium, FontWeight.w500),
    bodyLarge: w(t.bodyLarge, FontWeight.w500),
    labelSmall: w(t.labelSmall, FontWeight.w600),
    labelMedium: w(t.labelMedium, FontWeight.w600),
    labelLarge: w(t.labelLarge, FontWeight.w700),
    titleSmall: w(t.titleSmall, FontWeight.w700),
    titleMedium: w(t.titleMedium, FontWeight.w700),
    titleLarge: w(t.titleLarge, FontWeight.w800),
    headlineSmall: w(t.headlineSmall, FontWeight.w800),
    headlineMedium: w(t.headlineMedium, FontWeight.w800),
  );
}

/// [VyseColors.panel] for [s]: a solid colour for dialogs, sheets and menus, Sunset glass's
/// frosted white over its orange; [ColorScheme.surfaceContainerHigh] for an opaque scheme.
Color panelFor(ColorScheme s) =>
    s.surfaceContainer.a < 1 ? Color.alphaBlend(Colors.white.withValues(alpha: .62), s.surface) : s.surfaceContainerHigh;

/// Golden Hour, the dark side of Dijo Theater's colours: a warm black ground. The app is light
/// only ([sunsetScheme]); this stays for the dark scheme [glowScheme] can still make.
const goldenHourScheme = ColorScheme(
  brightness: Brightness.dark,
  primary: goldenHourOrange,
  onPrimary: Color(0xFF140800),
  primaryContainer: Color(0xFF5A2614),
  onPrimaryContainer: Color(0xFFFFDBCB),
  secondary: VyseColors.dusk,
  onSecondary: Color(0xFF14000A),
  secondaryContainer: Color(0xFF4A1A2C),
  onSecondaryContainer: Color(0xFFFFD9E3),
  tertiary: VyseColors.sun,
  onTertiary: Color(0xFF000000),
  error: Color(0xFFFF6B5B),
  onError: Color(0xFF000000),
  surface: Color(0xFF0D0A0A),
  onSurface: Color(0xFFFFF4EC),
  onSurfaceVariant: Color(0xFFB9A8A0),
  surfaceContainerLowest: Color(0xFF080606),
  surfaceContainerLow: Color(0xFF141010),
  surfaceContainer: Color(0xFF1A1413),
  surfaceContainerHigh: Color(0xFF2A201E),
  surfaceContainerHighest: Color(0xFF362A27),
  outline: Color(0xFF7A6A64),
  outlineVariant: Color(0xFF3A2E2A),
  inverseSurface: Color(0xFFFFF4EC),
  onInverseSurface: Color(0xFF0D0A0A),
  inversePrimary: Color(0xFF9A3A12),
  scrim: Color(0xFF000000),
  shadow: Color(0xFF000000),
);

/// The system's colours for the default theme, where a device has them: Material You on Android
/// 12 and later (a phone or a tablet), the accent colour on Windows and macOS. Never asked on a
/// TV, which keeps the logo's monochrome, nor anywhere else: [builder] gets nulls there.
class SystemColors extends StatefulWidget {
  const SystemColors({super.key, required this.builder});
  final Widget Function(ColorScheme? light, ColorScheme? dark) builder;

  static bool get _asked =>
      !kIsWeb &&
      !tvLook &&
      !Platform.environment.containsKey('FLUTTER_TEST') &&
      switch (defaultTargetPlatform) {
        TargetPlatform.android || TargetPlatform.windows || TargetPlatform.macOS => true,
        _ => false,
      };

  @override
  State<SystemColors> createState() => _SystemColorsState();
}

class _SystemColorsState extends State<SystemColors> {
  ColorScheme? _light, _dark;

  @override
  void initState() {
    super.initState();
    if (SystemColors._asked) unawaited(_ask());
  }

  // (anything going wrong leaves the logo's monochrome: a device without them, an old Android)
  Future<void> _ask() async {
    try {
      final palette = await DynamicColorPlugin.getCorePalette();
      if (palette != null) {
        if (mounted) {
          setState(() {
            _light = palette.toColorScheme();
            _dark = palette.toColorScheme(brightness: Brightness.dark);
          });
        }
        return;
      }
    } catch (_) {}
    try {
      final accent = await DynamicColorPlugin.getAccentColor();
      if (accent != null && mounted) {
        setState(() {
          _light = ColorScheme.fromSeed(seedColor: accent);
          _dark = ColorScheme.fromSeed(seedColor: accent, brightness: Brightness.dark);
        });
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) => widget.builder(_light, _dark);
}

/// Material 3 for [brightness]. The app asks for light only (Sunset glass); a TV gets its TV look.
ThemeData buildVyseTheme({Brightness brightness = Brightness.dark, ColorScheme? system}) {
  if (tvLook) return _tvTheme();
  final s = schemeFor(brightness, system: system);
  if (classicLook) return _classicTheme(s);
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: s,
    fontFamily: appFont,
    scaffoldBackgroundColor: s.surface,
    splashFactory: InkSparkle.splashFactory,
  );
  const pill = StadiumBorder();
  return base.copyWith(
    textTheme: sunsetWeights(base.textTheme.apply(bodyColor: s.onSurface, displayColor: s.onSurface), s),
    // M3's shape scale: small 8 (chips), medium 12 (cards), large 16, extra large 28 (dialogs, sheets)
    cardTheme: CardThemeData(
      color: s.surfaceContainerHighest,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      clipBehavior: Clip.antiAlias,
    ),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(shape: pill, minimumSize: const Size(64, 40))),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(shape: pill, minimumSize: const Size(64, 40))),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(shape: pill)),
    chipTheme: ChipThemeData(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
    dialogTheme: DialogThemeData(
      backgroundColor: panelFor(s),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: s.surfaceContainerLow,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
    popupMenuTheme: PopupMenuThemeData(color: s.surfaceContainer, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4))),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    navigationBarTheme: NavigationBarThemeData(backgroundColor: s.surfaceContainer, indicatorColor: s.secondaryContainer, height: 80),
    navigationRailTheme: NavigationRailThemeData(backgroundColor: s.surface, indicatorColor: s.secondaryContainer),
    searchBarTheme: SearchBarThemeData(
      backgroundColor: WidgetStatePropertyAll(s.surfaceContainerHigh),
      elevation: const WidgetStatePropertyAll(0),
    ),
    listTileTheme: ListTileThemeData(iconColor: s.onSurfaceVariant),
    dividerTheme: DividerThemeData(color: s.outlineVariant),
    inputDecorationTheme: InputDecorationTheme(filled: true, fillColor: s.surfaceContainerHighest),
    tooltipTheme: TooltipThemeData(waitDuration: tooltipWait()),
  );
}

/// VyseTV's own look (Settings > Appearance > Style: VyseTV): Inter, no ripples, its own
/// tooltips; Material's few controls of its own in the scheme's colours.
ThemeData _classicTheme(ColorScheme s) {
  final base = ThemeData(
    brightness: s.brightness,
    useMaterial3: true,
    // google_fonts 9 speaks material_ui's TextTheme, so take just the family (this also starts the download).
    fontFamily: GoogleFonts.inter().fontFamily,
    scaffoldBackgroundColor: s.surface,
    colorScheme: s,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
  );
  return base.copyWith(
    textTheme: sunsetWeights(base.textTheme.apply(bodyColor: s.onSurface, displayColor: s.onSurface), s),
    tooltipTheme: TooltipThemeData(
      waitDuration: tooltipWait(),
      decoration: BoxDecoration(
        color: s.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: s.onSurface.withValues(alpha: .08)),
      ),
      textStyle: TextStyle(color: s.onSurface, fontSize: 12),
    ),
    dialogTheme: DialogThemeData(backgroundColor: panelFor(s)),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: panelFor(s)),
    popupMenuTheme: PopupMenuThemeData(color: panelFor(s)),
  );
}

/// The logo's monochrome: white on #121212 dark, #121212 on near-white light.
ColorScheme monoScheme(Brightness brightness) => brightness == Brightness.dark
    ? tvColorScheme()
    : const ColorScheme(
        brightness: Brightness.light,
        primary: Color(0xFF1F1F1F),
        onPrimary: Color(0xFFFFFFFF),
        primaryContainer: Color(0xFFE3E3E3),
        onPrimaryContainer: BrandColors.dark,
        secondary: Color(0xFF5E5E5E),
        onSecondary: Color(0xFFFFFFFF),
        secondaryContainer: Color(0xFFE6E6E6),
        onSecondaryContainer: BrandColors.dark,
        tertiary: Color(0xFF5E5E5E),
        onTertiary: Color(0xFFFFFFFF),
        error: Color(0xFFBA1A1A),
        onError: Color(0xFFFFFFFF),
        surface: Color(0xFFFAFAFA),
        onSurface: BrandColors.dark,
        onSurfaceVariant: Color(0xFF474747),
        surfaceContainerLowest: Color(0xFFFFFFFF),
        surfaceContainerLow: Color(0xFFF4F4F4),
        surfaceContainer: Color(0xFFEEEEEE),
        surfaceContainerHigh: Color(0xFFE8E8E8),
        surfaceContainerHighest: Color(0xFFE2E2E2),
        outline: Color(0xFF777777),
        outlineVariant: Color(0xFFC6C6C6),
        inverseSurface: Color(0xFF2F2F2F),
        onInverseSurface: BrandColors.ink,
        inversePrimary: Color(0xFFC6C6C6),
        scrim: Colors.black,
        shadow: Colors.black,
      );

/// The TV look: TV Material 3's colours (monochrome from the logo, or tinted by the accent picked
/// in Settings > Appearance), the M3 type scale at 960 x 540 dp, and Roboto from the system (no
/// font to download, one font less in a TV's memory).
ThemeData _tvTheme() {
  final picked = AppSettings.theme;
  // (Dijo Theater's own style: Sunset glass, here too; Solid: the
  // theme seeds every colour, the default theme the near-white monochrome)
  final scheme = AppSettings.solidStyle
      ? (picked.id == 'vyse' ? monoScheme(Brightness.light) : ColorScheme.fromSeed(seedColor: picked.color))
      : glowScheme(picked.color, Brightness.light);
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    // nothing lights up under a pointer parked on the screen: the remote is in charge
    hoverColor: Colors.transparent,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    scaffoldBackgroundColor: scheme.surface,
    extensions: [tvThemeFor(scheme)],
  );
  return base.copyWith(
    textTheme: sunsetWeights(base.textTheme.apply(bodyColor: scheme.onSurface, displayColor: scheme.onSurface), scheme),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(hoverColor: Colors.transparent, focusColor: scheme.onSurface.withValues(alpha: .12), highlightColor: scheme.onSurface.withValues(alpha: .12)),
    ),
    tooltipTheme: TooltipThemeData(waitDuration: tooltipWait()),
    dialogTheme: DialogThemeData(backgroundColor: panelFor(scheme)),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: panelFor(scheme)),
    popupMenuTheme: PopupMenuThemeData(color: panelFor(scheme)),
  );
}

/// Dark colours under [child], in the light app: for the pages that stay dark because they sit
/// over a picture or play something (the sources page, the music player). Their widgets read
/// the theme, so they draw in Golden Hour's colours with the theme's accent; what reads
/// [VyseColors] directly should use [VyseDark] there.
class StageTheme extends StatelessWidget {
  const StageTheme({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    // (Sunset glass's ink is its main colour, and ink on the dark is lost: the sunset's orange there)
    final s = glowScheme(VyseColors.sunset ? sunsetOrange : base.colorScheme.primary, Brightness.dark);
    return Theme(
      data: base.copyWith(
        colorScheme: s,
        scaffoldBackgroundColor: s.surface,
        textTheme: sunsetWeights(base.textTheme.apply(bodyColor: s.onSurface, displayColor: s.onSurface), s),
        iconTheme: base.iconTheme.copyWith(color: s.onSurface),
        extensions: [if (base.extension<TvTheme>() != null) tvThemeFor(s)],
      ),
      child: DefaultTextStyle.merge(style: TextStyle(color: s.onSurface), child: child),
    );
  }
}

/// A page's root on the page's ground: the sunset with its lava lamp in Sunset glass
/// ([SunsetGround]; still on a TV, and painted from a picture of itself), [VyseColors.bg] otherwise. Painted once: a page inside another page's
/// ground (a section in the shell, a page opened beside the rail) lets that one show through, as
/// a second screen of pixels under every page is what a TV can least afford (and the shell's
/// pages crossfade, so nothing of the page under it shows once it is open). [material]: in a
/// see-through Material, so its text and ink have one (where the page had a Material in the
/// page's colour).
class PageGround extends StatelessWidget {
  const PageGround({super.key, required this.child, this.material = true, this.sheet, this.cover});
  final Widget child;
  final bool material;

  /// Sunset glass: a sheet of glass over the sunset, inset this far ([SunsetGround.sheet]).
  final EdgeInsets? sheet;

  /// Sunset glass: frosted glass over the whole screen, in this colour ([SunsetGround.cover]).
  final Color? cover;

  @override
  Widget build(BuildContext context) {
    final inner = material ? Material(type: MaterialType.transparency, child: child) : child;
    if (context.dependOnInheritedWidgetOfExactType<_OnGround>() != null) return inner;
    final ground = VyseColors.sunset ? SunsetGround(gradient: sunsetGradient, sheet: sheet, cover: cover, child: inner) : ColoredBox(color: VyseColors.bg, child: inner);
    return _OnGround(child: ground);
  }
}

class _OnGround extends InheritedWidget {
  const _OnGround({required super.child});

  @override
  bool updateShouldNotify(_OnGround old) => false;
}

/// A page's title: as [style] has it, or in Sunset glass in Anton, a size larger (the
/// boards' page and hero titles).
class PageTitle extends StatelessWidget {
  const PageTitle(this.text, {super.key, required this.style, this.maxLines, this.overflow, this.textAlign});
  final String text;
  final TextStyle style;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) => VyseColors.sunset
      ? Text(
          text,
          maxLines: maxLines,
          overflow: overflow,
          textAlign: textAlign,
          style: style.copyWith(fontFamily: brandDisplayFont, fontWeight: FontWeight.w400, letterSpacing: 0, fontSize: (style.fontSize ?? 30) * 1.15, height: 1),
        )
      : Text(text, maxLines: maxLines, overflow: overflow, textAlign: textAlign, style: style);
}

/// Sunset glass's picture frame (Home's hero, a title's page): rounded, a rim of white glass (no shadow:
/// Didi's call, 2026-12-15).
class GlassFrame extends StatelessWidget {
  const GlassFrame({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          color: Colors.white.withValues(alpha: .35),
          border: Border.all(color: Colors.white.withValues(alpha: .75), width: 1.5),
        ),
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: ClipRRect(borderRadius: BorderRadius.circular(17), child: child),
        ),
      );
}

/// Rebuilds every page once, after the theme picked in Settings > Appearance changes: the app's
/// own colours ([VyseColors.accent]) are read as it builds, not looked up in an inherited theme.
/// A rare, deliberate step, so one full rebuild is fine, even on a weak TV.
void rebuildForTheme() {
  void mark(Element e) {
    e.markNeedsBuild();
    e.visitChildren(mark);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(mark);
}

/// Drag-to-scroll with mouse and trackpad, no scrollbars: feels like a native media app.
class VyseScrollBehavior extends MaterialScrollBehavior {
  const VyseScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => PointerDeviceKind.values.toSet();

  @override
  Widget buildScrollbar(BuildContext context, Widget child, ScrollableDetails details) => child;

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
}
