import 'dart:io';

import 'package:flutter/material.dart';

/// MIIT / PMI 2.0 design tokens (design/miit-ui-kit/resources/css/pmi-tokens.css).
/// Light: indigo accent, navy headings. Dark: sky is the only accent.
@immutable
class Pmi extends ThemeExtension<Pmi> {
  final Color canvas, surface, surfaceMuted, ink, inkMuted, inkSubtle, line, lineStrong;
  final Color accent, accentHover, accentSoft, onAccent, heading;
  final Color success, successSoft, onSuccessSoft;
  final Color warning, warningSoft, onWarningSoft;
  final Color danger, dangerSoft, onDangerSoft;
  final List<BoxShadow> shadow1, shadow2, shadow4;

  const Pmi({
    required this.canvas,
    required this.surface,
    required this.surfaceMuted,
    required this.ink,
    required this.inkMuted,
    required this.inkSubtle,
    required this.line,
    required this.lineStrong,
    required this.accent,
    required this.accentHover,
    required this.accentSoft,
    required this.onAccent,
    required this.heading,
    required this.success,
    required this.successSoft,
    required this.onSuccessSoft,
    required this.warning,
    required this.warningSoft,
    required this.onWarningSoft,
    required this.danger,
    required this.dangerSoft,
    required this.onDangerSoft,
    required this.shadow1,
    required this.shadow2,
    required this.shadow4,
  });

  static const light = Pmi(
    canvas: Color(0xFFF3F7FC),
    surface: Color(0xFFFFFFFF),
    surfaceMuted: Color(0xFFF8FAFD),
    ink: Color(0xFF111111),
    inkMuted: Color(0xFF45556C),
    inkSubtle: Color(0xFF5F7790),
    line: Color(0xFFE2E8F0),
    lineStrong: Color(0xFFCFD9E6),
    accent: Color(0xFF4A51DD),
    accentHover: Color(0xFF3B43B8),
    accentSoft: Color(0x144A51DD), // rgba(74,81,221,.08)
    onAccent: Color(0xFFFFFFFF),
    heading: Color(0xFF122A6A),
    success: Color(0xFF18A058),
    successSoft: Color(0x1A18A058),
    onSuccessSoft: Color(0xFF0F7A41),
    warning: Color(0xFFF0A020),
    warningSoft: Color(0x21F0A020),
    onWarningSoft: Color(0xFF9A5B00),
    danger: Color(0xFFD03050),
    dangerSoft: Color(0x17D03050),
    onDangerSoft: Color(0xFFB4223F),
    shadow1: [BoxShadow(color: Color(0x0D0F172A), blurRadius: 2, offset: Offset(0, 1))],
    shadow2: [BoxShadow(color: Color(0x140F172A), blurRadius: 8, offset: Offset(0, 4))],
    shadow4: [BoxShadow(color: Color(0x290F172A), blurRadius: 40, offset: Offset(0, 16))],
  );

  static const dark = Pmi(
    canvas: Color(0xFF05070A),
    surface: Color(0xFF181D26),
    surfaceMuted: Color(0xFF1F2530),
    ink: Color(0xFFE2E8F0),
    inkMuted: Color(0xFFCAD5E2),
    inkSubtle: Color(0xFFA3B6CC),
    line: Color(0xFF303846),
    lineStrong: Color(0xFF414B5C),
    accent: Color(0xFF3FC5FF),
    accentHover: Color(0xFF61CFFF),
    accentSoft: Color(0x173FC5FF), // rgba(63,197,255,.09)
    onAccent: Color(0xFF03203A),
    heading: Color(0xFFE2E8F0),
    success: Color(0xFF3FD189),
    successSoft: Color(0x2918A058),
    onSuccessSoft: Color(0xFF3FD189),
    warning: Color(0xFFF6B444),
    warningSoft: Color(0x24F0A020),
    onWarningSoft: Color(0xFFF6B444),
    danger: Color(0xFFFF8A9E),
    dangerSoft: Color(0x29D03050),
    onDangerSoft: Color(0xFFFF8A9E),
    shadow1: [BoxShadow(color: Color(0x66020617), blurRadius: 2, offset: Offset(0, 1))],
    shadow2: [BoxShadow(color: Color(0x73020617), blurRadius: 8, offset: Offset(0, 4))],
    shadow4: [BoxShadow(color: Color(0x8C020617), blurRadius: 40, offset: Offset(0, 16))],
  );

  static Pmi of(BuildContext context) => Theme.of(context).extension<Pmi>()!;

  @override
  Pmi copyWith() => this;

  @override
  Pmi lerp(Pmi? other, double t) => t < .5 ? this : (other ?? this);
}

/// Type scale (px) and geometry from the kit rules.
class T {
  static const micro = 9.5,
      caption = 10.5,
      small = 11.5,
      body = 12.5,
      medium = 13.0,
      title = 14.0,
      section = 15.0,
      heading = 18.0,
      page = 24.0;
  static const regular = FontWeight.w400, semibold = FontWeight.w500, bold = FontWeight.w600;
  static const rInput = 8.0, rButton = 10.0, rPanel = 12.0, rCard = 16.0;
  static const control = 40.0;
  static const fallback = ['Montserrat', 'MontserratExt'];
}

class AppTheme {
  static String get mono => Platform.isWindows ? 'Consolas' : 'Menlo';

  static TextStyle monoStyle(BuildContext context, {double size = T.small, Color? color}) =>
      TextStyle(fontFamily: mono, fontSize: size, height: 1.5, color: color ?? Pmi.of(context).ink);

  static ThemeData build(Brightness b) {
    final p = b == Brightness.dark ? Pmi.dark : Pmi.light;
    final scheme = ColorScheme(
      brightness: b,
      primary: p.accent,
      onPrimary: p.onAccent,
      primaryContainer: p.accentSoft,
      onPrimaryContainer: b == Brightness.dark ? p.accent : const Color(0xFF3B49D6),
      secondary: p.heading,
      onSecondary: p.surface,
      tertiary: p.warning,
      onTertiary: p.ink,
      error: p.danger,
      onError: Colors.white,
      errorContainer: p.dangerSoft,
      onErrorContainer: p.onDangerSoft,
      surface: p.surface,
      onSurface: p.ink,
      onSurfaceVariant: p.inkSubtle,
      surfaceContainerLowest: p.surface,
      surfaceContainerLow: p.surfaceMuted,
      surfaceContainer: p.surfaceMuted,
      surfaceContainerHigh: p.canvas,
      surfaceContainerHighest: p.canvas,
      outline: p.lineStrong,
      outlineVariant: p.line,
    );
    final text = Typography.material2021(platform: TargetPlatform.macOS).black
        .apply(fontFamily: 'Poppins', bodyColor: p.ink, displayColor: p.heading);
    TextStyle s(double size, FontWeight w, {Color? c, double h = 1.5}) =>
        TextStyle(fontFamily: 'Poppins', fontFamilyFallback: T.fallback, fontSize: size, fontWeight: w, height: h, color: c ?? p.ink);
    final buttonShape = WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(T.rButton)));
    final focusOutline = WidgetStateProperty.resolveWith<BorderSide?>(
      (st) => st.contains(WidgetState.focused) ? BorderSide(color: p.accent, width: 2) : null,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: b,
      colorScheme: scheme,
      extensions: [p],
      fontFamily: 'Poppins',
      fontFamilyFallback: T.fallback,
      scaffoldBackgroundColor: p.canvas,
      visualDensity: VisualDensity.standard,
      splashFactory: InkSparkle.splashFactory,
      textTheme: text.copyWith(
        headlineMedium: s(T.page, T.bold, c: p.heading, h: 1.33),
        headlineSmall: s(T.heading, T.bold, c: p.heading, h: 1.4),
        titleLarge: s(T.section, T.bold, c: p.heading),
        titleMedium: s(T.title, T.bold, c: p.heading),
        titleSmall: s(T.medium, T.semibold),
        bodyLarge: s(T.title, T.regular, h: 1.6),
        bodyMedium: s(T.body, T.regular),
        bodySmall: s(T.small, T.regular, c: p.inkSubtle),
        labelLarge: s(T.body, T.semibold),
        labelMedium: s(T.small, T.semibold, c: p.inkMuted),
        labelSmall: s(T.caption, T.semibold, c: p.inkSubtle),
      ),
      dividerTheme: DividerThemeData(color: p.line, space: 1, thickness: 1),
      iconTheme: IconThemeData(color: p.inkSubtle, size: 18),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 400),
        decoration: BoxDecoration(
          color: b == Brightness.dark ? p.surfaceMuted : const Color(0xFF122A6A),
          borderRadius: BorderRadius.circular(T.rInput),
        ),
        textStyle: s(T.small, T.regular, c: Colors.white),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(T.rPanel),
          side: BorderSide(color: p.line),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: p.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 4,
        shadowColor: const Color(0x290F172A),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(T.rPanel),
          side: BorderSide(color: p.line),
        ),
        textStyle: s(T.body, T.regular),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(0, T.control)),
          padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 16)),
          shape: buttonShape,
          side: focusOutline,
          textStyle: WidgetStatePropertyAll(s(T.body, T.semibold)),
          backgroundColor: WidgetStateProperty.resolveWith(
            (st) => st.contains(WidgetState.disabled)
                ? p.line
                : st.contains(WidgetState.hovered)
                ? p.accentHover
                : p.accent,
          ),
          foregroundColor: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.disabled) ? p.inkSubtle : p.onAccent),
          elevation: const WidgetStatePropertyAll(0),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(0, T.control)),
          padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 16)),
          shape: buttonShape,
          textStyle: WidgetStatePropertyAll(s(T.body, T.semibold)),
          foregroundColor: WidgetStatePropertyAll(p.ink),
          backgroundColor: WidgetStatePropertyAll(p.surface),
          side: WidgetStateProperty.resolveWith(
            (st) => BorderSide(
              color: st.contains(WidgetState.focused) ? p.accent : p.lineStrong,
              width: st.contains(WidgetState.focused) ? 2 : 1,
            ),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(0, T.control)),
          padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12)),
          shape: buttonShape,
          side: focusOutline,
          textStyle: WidgetStatePropertyAll(s(T.body, T.semibold)),
          foregroundColor: WidgetStatePropertyAll(p.accent),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          textStyle: WidgetStatePropertyAll(s(T.small, T.semibold)),
          shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(T.rInput))),
          side: WidgetStatePropertyAll(BorderSide(color: p.lineStrong)),
          backgroundColor: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.selected) ? p.accentSoft : p.surface),
          foregroundColor: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.selected) ? p.accent : p.inkMuted),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        filled: true,
        fillColor: p.surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        labelStyle: s(T.body, T.regular, c: p.inkSubtle),
        hintStyle: s(T.body, T.regular, c: p.inkSubtle),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(T.rInput),
          borderSide: BorderSide(color: p.lineStrong),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(T.rInput),
          borderSide: BorderSide(color: p.lineStrong),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(T.rInput),
          borderSide: BorderSide(color: p.accent, width: 2),
        ),
      ),
      dataTableTheme: DataTableThemeData(
        headingTextStyle: s(T.small, T.semibold, c: p.inkMuted),
        dataTextStyle: s(T.body, T.regular),
        dividerThickness: 1,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: p.accent, linearTrackColor: p.accentSoft),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: b == Brightness.dark ? p.surfaceMuted : const Color(0xFF122A6A),
        contentTextStyle: s(T.body, T.regular, c: Colors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(T.rButton)),
      ),
    );
  }
}
