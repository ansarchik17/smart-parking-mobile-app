import 'package:material_ui/material_ui.dart';

abstract final class C {
  static const bg = Color(0xFF0B0E1A);
  static const card = Color(0xFF151A2C);
  static const cardTop = Color(0xFF1B2040);
  static const line = Color(0xFF232A44);
  static const raised = Color(0xFF1A1F33);
  static const text = Color(0xFFEEF0F5);
  static const muted = Color(0xFF9AA1B9);
  static const accent = Color(0xFF5E6AD2);
  static const accentLight = Color(0xFF8B94F0);
  static const free = Color(0xFF3DDC97);
  static const warn = Color(0xFFFF8A65);
  static const gas = Color(0xFFFFB86B);
  static const ev = Color(0xFF5FD4F4);
  static const unknown = Color(0xFF8A90A6);
}

/// Body text. The fonts are variable, so the weight is also set as an axis.
TextStyle body(
  double size, {
  FontWeight weight = FontWeight.w400,
  Color color = C.text,
  double? height,
}) => TextStyle(
  fontFamily: 'Inter',
  fontSize: size,
  fontWeight: weight,
  fontVariations: [FontVariation('wght', weight.value.toDouble())],
  color: color,
  height: height,
);

/// Large numbers and screen titles.
TextStyle display(
  double size, {
  FontWeight weight = FontWeight.w700,
  Color color = C.text,
  double? height,
}) => body(size, weight: weight, color: color, height: height).copyWith(
  fontFamily: 'Unbounded',
  fontFamilyFallback: const ['Inter'],
  fontFeatures: const [FontFeature.tabularFigures()],
);

ThemeData buildTheme() => ThemeData(
  brightness: Brightness.dark,
  fontFamily: 'Inter',
  scaffoldBackgroundColor: C.bg,
  colorScheme: const ColorScheme.dark(
    primary: C.accent,
    onPrimary: Colors.white,
    secondary: C.accentLight,
    surface: C.card,
    onSurface: C.text,
    error: C.warn,
  ),
  snackBarTheme: SnackBarThemeData(
    backgroundColor: C.raised,
    contentTextStyle: body(15),
    behavior: SnackBarBehavior.floating,
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: C.raised,
    labelStyle: body(15, color: C.muted),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: const BorderSide(color: C.line),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: const BorderSide(color: C.line),
    ),
  ),
);
