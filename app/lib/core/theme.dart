import 'dart:ui';
import 'package:flutter/material.dart';

/// Design tokens taken from the reference: soft glassy cards on a pale blue
/// gradient, black pill chips, a floating nav, lime and amber accents.
class Palette extends ThemeExtension<Palette> {
  final List<Color> background; // gradient, top to bottom
  final Color glass;            // card fill
  final Color glassBorder;
  final Color text;
  final Color muted;
  final Color ink;              // the dark pill / active nav button
  final Color onInk;
  final Color lime;
  final Color amber;
  final Color coral;
  final Color rose;
  final Color sky;
  final Color track;            // empty bar / input fill
  final Color shadow;

  const Palette({
    required this.background, required this.glass, required this.glassBorder, required this.text, required this.muted,
    required this.ink, required this.onInk, required this.lime, required this.amber, required this.coral, required this.rose,
    required this.sky, required this.track, required this.shadow,
  });

  static const light = Palette(
    background: [Color(0xFFD9E9F6), Color(0xFFEAF1F7), Color(0xFFF5F6F4)],
    glass: Color(0xB8FFFFFF),
    glassBorder: Color(0xCCFFFFFF),
    text: Color(0xFF14171A),
    muted: Color(0xFF7D8590),
    ink: Color(0xFF1D2318),
    onInk: Colors.white,
    lime: Color(0xFFB2E03B),
    amber: Color(0xFFFFC65C),
    coral: Color(0xFFFF6A3D),
    rose: Color(0xFFF0A3A3),
    sky: Color(0xFF8FB8DE),
    track: Color(0x1A1D2318),
    shadow: Color(0x14203040),
  );

  static const dark = Palette(
    background: [Color(0xFF0F1A22), Color(0xFF10151A), Color(0xFF0C0F12)],
    glass: Color(0x991E252C),
    glassBorder: Color(0x1FFFFFFF),
    text: Color(0xFFF1F4F6),
    muted: Color(0xFF8E98A3),
    ink: Color(0xFFB2E03B),     // in dark mode the "ink" pill turns lime
    onInk: Color(0xFF151A10),
    lime: Color(0xFFB2E03B),
    amber: Color(0xFFFFC65C),
    coral: Color(0xFFFF7A52),
    rose: Color(0xFFE38E8E),
    sky: Color(0xFF6E9CC8),
    track: Color(0x1FFFFFFF),
    shadow: Color(0x66000000),
  );

  @override
  Palette copyWith() => this;

  @override
  Palette lerp(Palette? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return Palette(
      background: [for (var i = 0; i < background.length; i++) l(background[i], other.background[i])],
      glass: l(glass, other.glass), glassBorder: l(glassBorder, other.glassBorder), text: l(text, other.text),
      muted: l(muted, other.muted), ink: l(ink, other.ink), onInk: l(onInk, other.onInk), lime: l(lime, other.lime),
      amber: l(amber, other.amber), coral: l(coral, other.coral), rose: l(rose, other.rose), sky: l(sky, other.sky),
      track: l(track, other.track), shadow: l(shadow, other.shadow),
    );
  }
}

extension PaletteX on BuildContext {
  Palette get pal => Theme.of(this).extension<Palette>()!;
}

ThemeData buildTheme(Brightness b) {
  final p = b == Brightness.light ? Palette.light : Palette.dark;
  final sheet = Color.alphaBlend(p.glass, p.background.last); // solid, so sheets and dialogs never show the page through
  final scheme = ColorScheme.fromSeed(seedColor: p.lime, brightness: b).copyWith(
    primary: p.ink, onPrimary: p.onInk, secondary: p.lime, surface: p.background.last, onSurface: p.text, error: p.coral,
  );
  final base = ThemeData(useMaterial3: true, brightness: b, colorScheme: scheme);
  OutlineInputBorder border(Color c) => OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide(color: c));
  return base.copyWith(
    extensions: [p],
    scaffoldBackgroundColor: Colors.transparent,
    textTheme: base.textTheme.apply(bodyColor: p.text, displayColor: p.text).copyWith(
      headlineLarge: base.textTheme.headlineLarge?.copyWith(fontWeight: FontWeight.w600, letterSpacing: -1, color: p.text),
      titleLarge: base.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w500, fontSize: 19, color: p.text),
      titleMedium: base.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w500, color: p.text),
    ),
    appBarTheme: AppBarTheme(backgroundColor: Colors.transparent, elevation: 0, foregroundColor: p.text, centerTitle: true, scrolledUnderElevation: 0),
    inputDecorationTheme: InputDecorationTheme(
      filled: true, fillColor: p.glass, hintStyle: TextStyle(color: p.muted),
      labelStyle: TextStyle(color: p.muted),
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      border: border(p.glassBorder), enabledBorder: border(p.glassBorder), focusedBorder: border(p.lime),
      errorBorder: border(p.coral), focusedErrorBorder: border(p.coral),
    ),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
      backgroundColor: p.ink, foregroundColor: p.onInk, minimumSize: const Size(48, 50),
      shape: const StadiumBorder(), textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
    )),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(
      foregroundColor: p.text, side: BorderSide(color: p.glassBorder), backgroundColor: p.glass,
      minimumSize: const Size(48, 46), shape: const StadiumBorder(),
    )),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: p.text)),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: sheet, modalBackgroundColor: sheet, surfaceTintColor: Colors.transparent,
      showDragHandle: true, dragHandleColor: p.muted,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28)))),
    dialogTheme: DialogThemeData(backgroundColor: sheet, surfaceTintColor: Colors.transparent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26))),
    snackBarTheme: SnackBarThemeData(backgroundColor: p.ink, contentTextStyle: TextStyle(color: p.onInk), behavior: SnackBarBehavior.floating,
      shape: const StadiumBorder()),
    dividerTheme: DividerThemeData(color: p.track, space: 1),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: p.lime),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.onInk : p.muted),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.ink : p.track),
    ),
  );
}

/// Frosted blur used by cards and the floating nav.
class Frost extends StatelessWidget {
  final Widget child;
  final BorderRadius radius;
  final double sigma;
  const Frost({super.key, required this.child, required this.radius, this.sigma = 18});
  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma), child: child),
      );
}
