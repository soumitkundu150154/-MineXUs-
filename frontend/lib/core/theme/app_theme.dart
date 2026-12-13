import 'package:flutter/material.dart';

/// Custom color tokens extending Material 3 for MineXus's muted palette.
@immutable
class MineXusPalette extends ThemeExtension<MineXusPalette> {
  const MineXusPalette({
    required this.surfaceElevated,
    required this.accentSoft,
    required this.borderSubtle,
    required this.textMuted,
    required this.statusSuccess,
    required this.statusSuccessContainer,
    required this.statusWarning,
    required this.statusWarningContainer,
    required this.statusError,
    required this.statusErrorContainer,
    required this.heroGlow,
  });

  final Color surfaceElevated;
  final Color accentSoft;
  final Color borderSubtle;
  final Color textMuted;
  final Color statusSuccess;
  final Color statusSuccessContainer;
  final Color statusWarning;
  final Color statusWarningContainer;
  final Color statusError;
  final Color statusErrorContainer;
  final Color heroGlow;

  static const light = MineXusPalette(
    surfaceElevated: Color(0xFFFFFDF9),
    accentSoft: Color(0xFFF6DDE4),
    borderSubtle: Color(0xFFE9DCD6),
    textMuted: Color(0xFF6E5A60),
    statusSuccess: Color(0xFF3D7A5A),
    statusSuccessContainer: Color(0xFFE4F2EA),
    statusWarning: Color(0xFF9C6B30),
    statusWarningContainer: Color(0xFFFAF0E1),
    statusError: Color(0xFFB34B5E),
    statusErrorContainer: Color(0xFFFAE6EA),
    heroGlow: Color(0xFFF2D6DF),
  );

  static const dark = MineXusPalette(
    surfaceElevated: Color(0xFF1F1F2A),
    accentSoft: Color(0xFF2D2742),
    borderSubtle: Color(0xFF333346),
    textMuted: Color(0xFFA39FB4),
    statusSuccess: Color(0xFF7BC49B),
    statusSuccessContainer: Color(0xFF1E342A),
    statusWarning: Color(0xFFE0B472),
    statusWarningContainer: Color(0xFF362D1F),
    statusError: Color(0xFFE58B9A),
    statusErrorContainer: Color(0xFF3B222A),
    heroGlow: Color(0xFF2B2846),
  );

  @override
  MineXusPalette copyWith({
    Color? surfaceElevated,
    Color? accentSoft,
    Color? borderSubtle,
    Color? textMuted,
    Color? statusSuccess,
    Color? statusSuccessContainer,
    Color? statusWarning,
    Color? statusWarningContainer,
    Color? statusError,
    Color? statusErrorContainer,
    Color? heroGlow,
  }) {
    return MineXusPalette(
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      accentSoft: accentSoft ?? this.accentSoft,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      textMuted: textMuted ?? this.textMuted,
      statusSuccess: statusSuccess ?? this.statusSuccess,
      statusSuccessContainer:
          statusSuccessContainer ?? this.statusSuccessContainer,
      statusWarning: statusWarning ?? this.statusWarning,
      statusWarningContainer:
          statusWarningContainer ?? this.statusWarningContainer,
      statusError: statusError ?? this.statusError,
      statusErrorContainer: statusErrorContainer ?? this.statusErrorContainer,
      heroGlow: heroGlow ?? this.heroGlow,
    );
  }

  @override
  MineXusPalette lerp(ThemeExtension<MineXusPalette>? other, double t) {
    if (other is! MineXusPalette) return this;
    return MineXusPalette(
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      borderSubtle: Color.lerp(borderSubtle, other.borderSubtle, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      statusSuccess: Color.lerp(statusSuccess, other.statusSuccess, t)!,
      statusSuccessContainer: Color.lerp(
        statusSuccessContainer,
        other.statusSuccessContainer,
        t,
      )!,
      statusWarning: Color.lerp(statusWarning, other.statusWarning, t)!,
      statusWarningContainer: Color.lerp(
        statusWarningContainer,
        other.statusWarningContainer,
        t,
      )!,
      statusError: Color.lerp(statusError, other.statusError, t)!,
      statusErrorContainer: Color.lerp(
        statusErrorContainer,
        other.statusErrorContainer,
        t,
      )!,
      heroGlow: Color.lerp(heroGlow, other.heroGlow, t)!,
    );
  }
}

/// Material 3 light and dark theme definitions for MineXus.
class AppTheme {
  const AppTheme._();

  static const Color _lightBackground = Color(0xFFFBF7F2);
  static const Color _lightSurface = Color(0xFFFFFDF9);
  static const Color _lightSurfaceVariant = Color(0xFFF3EAE3);
  static const Color _lightPrimary = Color(0xFFC86D85);
  static const Color _lightSecondary = Color(0xFF9E6B7B);
  static const Color _lightTertiary = Color(0xFFD6A08E);
  static const Color _lightOnSurface = Color(0xFF2E2226);

  static const Color _darkBackground = Color(0xFF15151B);
  static const Color _darkSurface = Color(0xFF1D1D26);
  static const Color _darkSurfaceVariant = Color(0xFF272736);
  static const Color _darkPrimary = Color(0xFFA08EC8);
  static const Color _darkSecondary = Color(0xFF6679A8);
  static const Color _darkTertiary = Color(0xFFB58DA4);
  static const Color _darkOnSurface = Color(0xFFE7E4EF);

  static ThemeData get lightTheme {
    final colorScheme = const ColorScheme.light(
      primary: _lightPrimary,
      onPrimary: Colors.white,
      primaryContainer: Color(0xFFF6DDE4),
      onPrimaryContainer: Color(0xFF4B2130),
      secondary: _lightSecondary,
      onSecondary: Colors.white,
      secondaryContainer: Color(0xFFEEE0E5),
      onSecondaryContainer: Color(0xFF3E262E),
      tertiary: _lightTertiary,
      onTertiary: Color(0xFF3B241E),
      surface: _lightSurface,
      onSurface: _lightOnSurface,
      surfaceContainerHighest: _lightSurfaceVariant,
      onSurfaceVariant: Color(0xFF6E5A60),
      outline: Color(0xFFE5D7D1),
      outlineVariant: Color(0xFFF0E5E0),
      error: Color(0xFFB34B5E),
      onError: Colors.white,
    );

    return _buildTheme(
      colorScheme: colorScheme,
      scaffoldBackgroundColor: _lightBackground,
      palette: MineXusPalette.light,
    );
  }

  static ThemeData get darkTheme {
    final colorScheme = const ColorScheme.dark(
      primary: _darkPrimary,
      onPrimary: Color(0xFF1A1626),
      primaryContainer: Color(0xFF2F2945),
      onPrimaryContainer: Color(0xFFE3DCF5),
      secondary: _darkSecondary,
      onSecondary: Color(0xFF121826),
      secondaryContainer: Color(0xFF242D45),
      onSecondaryContainer: Color(0xFFD7E0F5),
      tertiary: _darkTertiary,
      onTertiary: Color(0xFF281922),
      surface: _darkSurface,
      onSurface: _darkOnSurface,
      surfaceContainerHighest: _darkSurfaceVariant,
      onSurfaceVariant: Color(0xFFA39FB4),
      outline: Color(0xFF353549),
      outlineVariant: Color(0xFF282838),
      error: Color(0xFFE58B9A),
      onError: Color(0xFF36141B),
    );

    return _buildTheme(
      colorScheme: colorScheme,
      scaffoldBackgroundColor: _darkBackground,
      palette: MineXusPalette.dark,
    );
  }

  static ThemeData _buildTheme({
    required ColorScheme colorScheme,
    required Color scaffoldBackgroundColor,
    required MineXusPalette palette,
  }) {
    final baseText = colorScheme.brightness == Brightness.light
        ? Typography.material2021().black
        : Typography.material2021().white;

    final textTheme = baseText.copyWith(
      displaySmall: baseText.displaySmall?.copyWith(
        fontSize: 34,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.5,
        height: 1.2,
        color: colorScheme.onSurface,
      ),
      headlineMedium: baseText.headlineMedium?.copyWith(
        fontSize: 26,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.3,
        height: 1.25,
        color: colorScheme.onSurface,
      ),
      titleLarge: baseText.titleLarge?.copyWith(
        fontSize: 20,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.1,
        height: 1.35,
        color: colorScheme.onSurface,
      ),
      titleMedium: baseText.titleMedium?.copyWith(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        height: 1.4,
        color: colorScheme.onSurface,
      ),
      bodyLarge: baseText.bodyLarge?.copyWith(
        fontSize: 16,
        fontWeight: FontWeight.w400,
        height: 1.55,
        color: colorScheme.onSurface,
      ),
      bodyMedium: baseText.bodyMedium?.copyWith(
        fontSize: 14.5,
        fontWeight: FontWeight.w400,
        height: 1.5,
        color: palette.textMuted,
      ),
      labelLarge: baseText.labelLarge?.copyWith(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.1,
      ),
      labelMedium: baseText.labelMedium?.copyWith(
        fontSize: 12.5,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.2,
        color: palette.textMuted,
      ),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: scaffoldBackgroundColor,
      textTheme: textTheme,
      extensions: <ThemeExtension<dynamic>>[palette],
      cardTheme: CardThemeData(
        color: palette.surfaceElevated,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: palette.borderSubtle),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          side: BorderSide(color: palette.borderSubtle),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: palette.borderSubtle,
        thickness: 1,
        space: 1,
      ),
    );
  }
}

extension MineXusThemeContext on BuildContext {
  MineXusPalette get palette =>
      Theme.of(this).extension<MineXusPalette>() ?? MineXusPalette.light;
}
