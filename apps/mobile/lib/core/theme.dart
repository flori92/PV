import 'package:material_ui/material_ui.dart';

const midnight = Color(0xFF0B1018);
const carbon = Color(0xFF151E2B);
const lime = Color(0xFFC2FF38);
/// Ardoise : la seule couleur secondaire, pour rester sobre. Le vert citron reste la marque.
const slate = Color(0xFF64748B);
const goldColor = Color(0xFFF6C453);
const ice = Color(0xFFF5F7FA);

/// Couleurs hors ColorScheme. [accent] est la version du vert lisible en texte sur le fond du thème.
class Pv extends ThemeExtension<Pv> {
  const Pv({required this.accent, required this.muted, required this.card, required this.raised, required this.line, required this.gold, required this.good, required this.bad});
  final Color accent, muted, card, raised, line, gold, good, bad;

  static const dark = Pv(
    accent: lime, muted: Color(0xFFA3B0C2), card: carbon, raised: Color(0xFF1F2B3B), line: Color(0xFF2A384A),
    gold: goldColor, good: Color(0xFF7BE39A), bad: Color(0xFFFF9C8F),
  );
  static const light = Pv(
    accent: Color(0xFF3B6E00), muted: Color(0xFF52607A), card: Colors.white, raised: Color(0xFFE8ECF2), line: Color(0xFFD3DAE4),
    gold: Color(0xFF8A5B00), good: Color(0xFF12703A), bad: Color(0xFFB3261E),
  );

  @override
  Pv copyWith() => this;
  @override
  Pv lerp(Pv? other, double t) => t < .5 ? this : other ?? this;
}

extension PvContext on BuildContext {
  Pv get pv => Theme.of(this).extension<Pv>()!;
  TextTheme get text => Theme.of(this).textTheme;
}

const tabular = [FontFeature.tabularFigures()];

ThemeData buildTheme(Brightness b) {
  final dark = b == Brightness.dark;
  final pv = dark ? Pv.dark : Pv.light;
  final ink = dark ? ice : midnight;
  final scheme = ColorScheme.fromSeed(seedColor: slate, brightness: b, dynamicSchemeVariant: DynamicSchemeVariant.neutral).copyWith(
    primary: dark ? lime : midnight, onPrimary: dark ? midnight : Colors.white,
    secondary: slate, onSecondary: Colors.white,
    surface: dark ? midnight : ice, onSurface: ink, onSurfaceVariant: pv.muted,
    surfaceContainer: pv.card, surfaceContainerHigh: pv.card, surfaceContainerHighest: pv.raised, surfaceContainerLow: pv.card,
    outline: pv.muted, outlineVariant: pv.line, error: pv.bad, onError: dark ? midnight : Colors.white,
  );
  TextStyle title(double s, [FontWeight w = FontWeight.w800]) =>
      TextStyle(fontFamily: 'Montserrat', fontSize: s, fontWeight: w, height: 1.15, letterSpacing: -.3, color: ink);
  TextStyle body(double s, [FontWeight w = FontWeight.w400]) => TextStyle(fontFamily: 'Inter', fontSize: s, fontWeight: w, height: 1.4, letterSpacing: 0, color: ink);
  final radius = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));

  return ThemeData(
    // Effet tactile sans chargement du shader InkSparkle sur les terminaux modestes.
    splashFactory: InkRipple.splashFactory,
    brightness: b, colorScheme: scheme, scaffoldBackgroundColor: scheme.surface, fontFamily: 'Inter', extensions: [pv],
    textTheme: TextTheme(
      displaySmall: title(32), headlineMedium: title(26), headlineSmall: title(22), titleLarge: title(18), titleMedium: body(16, FontWeight.w600),
      titleSmall: body(14, FontWeight.w600), bodyLarge: body(16), bodyMedium: body(14), bodySmall: body(12).copyWith(color: pv.muted),
      labelLarge: body(15, FontWeight.w700), labelMedium: body(13, FontWeight.w600), labelSmall: body(12, FontWeight.w600),
    ),
    appBarTheme: AppBarTheme(backgroundColor: scheme.surface, surfaceTintColor: Colors.transparent, centerTitle: false, titleTextStyle: title(20), elevation: 0),
    cardTheme: CardThemeData(color: pv.card, elevation: 0, margin: EdgeInsets.zero, clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: dark ? BorderSide.none : BorderSide(color: pv.line))),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: const Size(48, 50), shape: radius, textStyle: body(15, FontWeight.w700))),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(minimumSize: const Size(48, 50), shape: radius, side: BorderSide(color: pv.muted), foregroundColor: ink, textStyle: body(15, FontWeight.w600))),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: pv.accent, textStyle: body(14, FontWeight.w700))),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(minimumSize: const Size(48, 48))),
    inputDecorationTheme: InputDecorationTheme(
      filled: true, fillColor: pv.card, errorMaxLines: 3, helperMaxLines: 3, hintStyle: body(16).copyWith(color: pv.muted),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pv.muted)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: dark ? const Color(0xFF64748B) : pv.muted)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pv.accent, width: 2)),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: pv.card, selectedColor: scheme.primary, side: BorderSide(color: pv.line), showCheckmark: false, shape: radius,
      labelStyle: body(14, FontWeight.w600), secondaryLabelStyle: body(14, FontWeight.w700).copyWith(color: scheme.onPrimary),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: pv.card, height: 68, indicatorColor: scheme.primary, surfaceTintColor: Colors.transparent,
      labelTextStyle: WidgetStateProperty.resolveWith((s) => body(12, s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500).copyWith(color: s.contains(WidgetState.selected) ? ink : pv.muted)),
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(size: 24, color: s.contains(WidgetState.selected) ? scheme.onPrimary : pv.muted)),
    ),
    tabBarTheme: TabBarThemeData(labelColor: pv.accent, unselectedLabelColor: pv.muted, indicatorColor: pv.accent, dividerColor: pv.line, labelStyle: body(14, FontWeight.w700), unselectedLabelStyle: body(14, FontWeight.w500)),
    segmentedButtonTheme: SegmentedButtonThemeData(style: ButtonStyle(
      shape: WidgetStatePropertyAll(radius), minimumSize: const WidgetStatePropertyAll(Size(48, 48)), textStyle: WidgetStatePropertyAll(body(13, FontWeight.w600)),
      backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? scheme.primary : pv.card),
      foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? scheme.onPrimary : ink),
      side: WidgetStatePropertyAll(BorderSide(color: pv.line)),
    )),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: pv.card, surfaceTintColor: Colors.transparent, showDragHandle: true, shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20)))),
    dialogTheme: DialogThemeData(backgroundColor: pv.card, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)), titleTextStyle: title(18), contentTextStyle: body(15)),
    snackBarTheme: SnackBarThemeData(behavior: SnackBarBehavior.floating, shape: radius, backgroundColor: pv.raised, contentTextStyle: body(14)),
    dividerTheme: DividerThemeData(color: pv.line, space: 1, thickness: 1),
    listTileTheme: ListTileThemeData(iconColor: pv.muted, titleTextStyle: body(15, FontWeight.w600), subtitleTextStyle: body(13).copyWith(color: pv.muted), minVerticalPadding: 12),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: pv.accent, linearTrackColor: pv.raised),
  );
}
