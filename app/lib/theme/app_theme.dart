import 'package:flutter/material.dart';

/// Semantic colours for the Vision client look. Kept in a ThemeExtension so
/// every screen uses the same tokens and switching a theme is instant.
@immutable
class VisionColors extends ThemeExtension<VisionColors> {
  const VisionColors({
    required this.background,
    required this.surface,
    required this.surfaceAlt,
    required this.border,
    required this.accent,
    required this.accentAlt,
    required this.onAccent,
    required this.text,
    required this.muted,
    required this.danger,
    required this.warning,
    required this.glow,
    this.glass = false,
    this.ambient = false,
  });

  final Color background;
  final Color surface;
  final Color surfaceAlt;
  final Color border;
  final Color accent;

  /// Second accent used for gradients (power orb, logo, primary buttons).
  final Color accentAlt;
  final Color onAccent;
  final Color text;
  final Color muted;
  final Color danger;
  final Color warning;
  final Color glow;

  /// True when surfaces should be rendered as translucent Liquid Glass
  /// (blurred backdrop, specular highlight) instead of flat cards.
  final bool glass;

  /// True when the scaffold must be transparent so a custom ambient backdrop
  /// (warm light pools) shows through.
  final bool ambient;

  static VisionColors of(BuildContext context) =>
      Theme.of(context).extension<VisionColors>()!;

  @override
  VisionColors copyWith({
    Color? background,
    Color? surface,
    Color? surfaceAlt,
    Color? border,
    Color? accent,
    Color? accentAlt,
    Color? onAccent,
    Color? text,
    Color? muted,
    Color? danger,
    Color? warning,
    Color? glow,
    bool? glass,
    bool? ambient,
  }) {
    return VisionColors(
      background: background ?? this.background,
      surface: surface ?? this.surface,
      surfaceAlt: surfaceAlt ?? this.surfaceAlt,
      border: border ?? this.border,
      accent: accent ?? this.accent,
      accentAlt: accentAlt ?? this.accentAlt,
      onAccent: onAccent ?? this.onAccent,
      text: text ?? this.text,
      muted: muted ?? this.muted,
      danger: danger ?? this.danger,
      warning: warning ?? this.warning,
      glow: glow ?? this.glow,
      glass: glass ?? this.glass,
      ambient: ambient ?? this.ambient,
    );
  }

  @override
  VisionColors lerp(covariant VisionColors? other, double t) {
    if (other == null) return this;
    return VisionColors(
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceAlt: Color.lerp(surfaceAlt, other.surfaceAlt, t)!,
      border: Color.lerp(border, other.border, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentAlt: Color.lerp(accentAlt, other.accentAlt, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      text: Color.lerp(text, other.text, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      glow: Color.lerp(glow, other.glow, t)!,
      glass: t < 0.5 ? glass : other.glass,
      ambient: t < 0.5 ? ambient : other.ambient,
    );
  }
}

class VisionTheme {
  const VisionTheme._();

  static const forest = VisionColors(
    background: Color(0xFF07110D),
    surface: Color(0xFF0E1B15),
    surfaceAlt: Color(0xFF14261D),
    border: Color(0xFF22372B),
    accent: Color(0xFFC9F45A),
    accentAlt: Color(0xFF7BE0A8),
    onAccent: Color(0xFF0A1407),
    text: Color(0xFFEAF3EC),
    muted: Color(0xFF8DA197),
    danger: Color(0xFFFF7C7C),
    warning: Color(0xFFE7BE63),
    glow: Color(0x38C9F45A),
  );

  /// Warm editorial palette: roasted brown, amber and terracotta.
  /// Deliberately unrelated to the green/lime language of other clients.
  static const amber = VisionColors(
    background: Color(0xFF140D09),
    surface: Color(0xFF201610),
    surfaceAlt: Color(0xFF2B1E16),
    border: Color(0xFF3F2D20),
    accent: Color(0xFFFFB45C),
    accentAlt: Color(0xFFFF7E5F),
    onAccent: Color(0xFF1B0F04),
    text: Color(0xFFFFF3E6),
    muted: Color(0xFFB7A08C),
    danger: Color(0xFFFF6F6F),
    warning: Color(0xFFFFD166),
    glow: Color(0x40FFB45C),
    ambient: true,
  );

  static const light = VisionColors(
    background: Color(0xFFF3F6EE),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFE9EFE2),
    border: Color(0xFFD5DFCC),
    accent: Color(0xFF5E7F00),
    accentAlt: Color(0xFF9BBF2E),
    onAccent: Color(0xFFFFFFFF),
    text: Color(0xFF122016),
    muted: Color(0xFF62736A),
    danger: Color(0xFFB3261E),
    warning: Color(0xFF8A6100),
    glow: Color(0x285E7F00),
  );

  static const dark = VisionColors(
    background: Color(0xFF090B09),
    surface: Color(0xFF141815),
    surfaceAlt: Color(0xFF1B211C),
    border: Color(0xFF2B332C),
    accent: Color(0xFFD6FF6B),
    accentAlt: Color(0xFFFF9BD2),
    onAccent: Color(0xFF0A1005),
    text: Color(0xFFF0F4EF),
    muted: Color(0xFF96A098),
    danger: Color(0xFFFF8A8A),
    warning: Color(0xFFEAC56C),
    glow: Color(0x38D6FF6B),
  );

  /// Deep violet "iOS" look: near-black plum, neon lilac accent and a
  /// pink-to-violet aurora used by the orb and the logo.
  static const violet = VisionColors(
    background: Color(0xFF0B0616),
    surface: Color(0xFF171024),
    surfaceAlt: Color(0xFF211733),
    border: Color(0xFF362A52),
    accent: Color(0xFFB388FF),
    accentAlt: Color(0xFFFF7AD9),
    onAccent: Color(0xFF150B22),
    text: Color(0xFFF4EEFF),
    muted: Color(0xFFA395BE),
    danger: Color(0xFFFF6E8A),
    warning: Color(0xFFF3C969),
    glow: Color(0x40B388FF),
  );

  /// "Liquid Glass": deep night blue, icy cyan and lavender aurora, with
  /// translucent blurred panels. The calmest of the dark palettes and the
  /// closest to the iOS 26 glass language.
  static const glass = VisionColors(
    background: Color(0xFF060A12),
    surface: Color(0xFF101827),
    surfaceAlt: Color(0xFF182338),
    border: Color(0xFF2B3B57),
    accent: Color(0xFF9BE7FF),
    accentAlt: Color(0xFFC4B5FD),
    onAccent: Color(0xFF04121A),
    text: Color(0xFFEEF6FF),
    muted: Color(0xFF93A6C0),
    danger: Color(0xFFFF8095),
    warning: Color(0xFFF2C879),
    glow: Color(0x409BE7FF),
    glass: true,
  );

  static ThemeData build(VisionColors c, Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: c.accent,
      brightness: brightness,
    ).copyWith(
      primary: c.accent,
      onPrimary: c.onAccent,
      secondary: c.accentAlt,
      onSecondary: c.onAccent,
      surface: c.surface,
      onSurface: c.text,
      error: c.danger,
      onError: Colors.white,
      outline: c.border,
      outlineVariant: c.border,
    );

    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
    );

    final textTheme = base.textTheme.copyWith(
      displaySmall: base.textTheme.displaySmall?.copyWith(
        fontWeight: FontWeight.w800,
        letterSpacing: -1.2,
        height: 1.05,
      ),
      headlineMedium: base.textTheme.headlineMedium?.copyWith(
        fontWeight: FontWeight.w800,
        letterSpacing: -0.8,
      ),
      headlineSmall: base.textTheme.headlineSmall?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
      ),
      titleLarge: base.textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
      ),
      titleMedium: base.textTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.w600,
      ),
      bodyLarge: base.textTheme.bodyLarge?.copyWith(height: 1.35),
      bodyMedium: base.textTheme.bodyMedium?.copyWith(height: 1.35),
      labelSmall: base.textTheme.labelSmall?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: 1.3,
      ),
    );

    return base.copyWith(
      scaffoldBackgroundColor:
          c.glass || c.ambient ? Colors.transparent : c.background,
      canvasColor: c.glass || c.ambient ? Colors.transparent : c.background,
      dialogTheme: c.glass
          ? DialogThemeData(
              backgroundColor: c.surface.withValues(alpha: 0.92),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
                side: BorderSide(
                  color: Colors.white.withValues(alpha: 0.14),
                ),
              ),
            )
          : null,
      textTheme: textTheme.apply(bodyColor: c.text, displayColor: c.text),
      extensions: <ThemeExtension<dynamic>>[c],
      dividerColor: c.border,
      splashColor: c.accent.withValues(alpha: 0.08),
      highlightColor: c.accent.withValues(alpha: 0.04),
      iconTheme: IconThemeData(color: c.text, size: 21),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor:
            c.glass ? Colors.white.withValues(alpha: 0.07) : c.surfaceAlt,
        hintStyle: TextStyle(color: c.muted, fontSize: 13),
        labelStyle: TextStyle(color: c.muted, fontSize: 13),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(
            color: c.glass ? Colors.white.withValues(alpha: 0.14) : c.border,
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(
            color: c.glass ? Colors.white.withValues(alpha: 0.14) : c.border,
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: c.accent, width: 1.4),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: c.danger),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: c.accent,
          foregroundColor: c.onAccent,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: c.accent,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: c.text,
          side: BorderSide(color: c.border),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: c.text,
          backgroundColor: c.surfaceAlt,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? c.onAccent : c.muted,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? c.accent : c.surfaceAlt,
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? c.accent : c.border,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: c.surfaceAlt,
        contentTextStyle: TextStyle(color: c.text, fontSize: 13),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: c.accent,
        linearTrackColor: c.surfaceAlt,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: c.surfaceAlt,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: c.border),
        ),
        textStyle: TextStyle(color: c.text, fontSize: 12),
      ),
    );
  }
}
