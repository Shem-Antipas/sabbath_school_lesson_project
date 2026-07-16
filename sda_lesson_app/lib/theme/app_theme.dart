import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'app_colors.dart';

class AppTokens {
  static const double spaceXs = 6;
  static const double spaceSm = 10;
  static const double spaceMd = 16;
  static const double spaceLg = 24;
  static const double spaceXl = 32;

  static const double radiusSm = 10;
  static const double radiusMd = 14;
  static const double radiusLg = 20;
  static const double radiusPill = 999;

  static const double cardElevation = 4;

  static const Color brandBlue = Color(0xFF06275C);
  static const Color brandNavy = Color(0xFF07111F);
  static const Color brandSurfaceDark = Color(0xFF111827);
  static const Color accentMaroon = Color(0xFF7D2D3B);
  static const Color accentCyan = Color(0xFF42A6B8);
  static const Color accentGold = Color(0xFFC9952C);
  static const Color accentGoldLight = Color(0xFFD4A853);
  static const Color darkAccentBlue = Color(0xFFB9D4FF);
  static const Color darkAccentBlueStrong = Color(0xFF2E5FAD);
  static const Color darkAccentBlueSurface = Color(0xFF13233F);
  static const Color darkAccentBlueBorder = Color(0xFF3B5F91);

  static Color interactiveBlue(Brightness brightness) {
    return brightness == Brightness.dark ? darkAccentBlue : brandBlue;
  }

  static Color interactiveBlueStrong(Brightness brightness) {
    return brightness == Brightness.dark ? darkAccentBlueStrong : brandBlue;
  }

  static Color interactiveBlueSurface(Brightness brightness) {
    return brightness == Brightness.dark
        ? darkAccentBlueSurface
        : const Color(0xFFE0E7FF);
  }

  static Color interactiveBlueBorder(Brightness brightness) {
    return brightness == Brightness.dark
        ? darkAccentBlueBorder
        : const Color(0xFFB8C7F8);
  }

  static Color accentGoldFor(Brightness brightness) {
    return brightness == Brightness.dark
        ? const Color(0xFFD4A853)
        : const Color(0xFFC9952C);
  }
}

class AppTheme {
  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppTokens.brandBlue,
      brightness: Brightness.light,
    ).copyWith(
      tertiary: AppTokens.accentGold,
    );

    final poppinsText = GoogleFonts.poppinsTextTheme(
      ThemeData.light().textTheme,
    );
    final displayText = GoogleFonts.poppinsTextTheme(
      ThemeData.light().textTheme,
    );

    final baseTextTheme = poppinsText.copyWith(
      displayLarge: displayText.displayLarge?.copyWith(
        fontWeight: FontWeight.w700,
      ),
      displayMedium: displayText.displayMedium?.copyWith(
        fontWeight: FontWeight.w700,
      ),
      displaySmall: displayText.displaySmall?.copyWith(
        fontWeight: FontWeight.w700,
      ),
      headlineLarge: displayText.headlineLarge?.copyWith(
        fontWeight: FontWeight.w700,
      ),
      headlineMedium: displayText.headlineMedium?.copyWith(
        fontWeight: FontWeight.w700,
      ),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      textTheme: baseTextTheme,
      primaryTextTheme: GoogleFonts.poppinsTextTheme(
        ThemeData.light().primaryTextTheme,
      ),
      scaffoldBackgroundColor: const Color(0xFFF7F8FB),
      appBarTheme: AppBarTheme(
        backgroundColor: AppTokens.brandBlue,
        foregroundColor: Colors.white,
        centerTitle: true,
        elevation: 0,
        titleTextStyle: GoogleFonts.poppins(
          color: Colors.white,
          fontWeight: FontWeight.w700,
          fontSize: 20,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: AppTokens.cardElevation,
        shadowColor: Colors.black.withValues(alpha: 0.08),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppTokens.spaceMd,
          vertical: AppTokens.spaceSm,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          borderSide: BorderSide.none,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: scheme.primary.withValues(alpha: 0.15),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final bool selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? scheme.primary : Colors.grey.shade600,
          );
        }),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(foregroundColor: scheme.onSurface),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF172033),
        contentTextStyle: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w600,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 46),
          backgroundColor: AppTokens.brandBlue,
          foregroundColor: Colors.white,
          textStyle: GoogleFonts.poppins(
            fontWeight: FontWeight.w700,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 46),
          foregroundColor: AppTokens.brandBlue,
          textStyle: GoogleFonts.poppins(
            fontWeight: FontWeight.w700,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          ),
        ),
      ),
      extensions: [AppColors.light],
    );
  }

  static ThemeData dark() {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: AppTokens.brandBlue,
          brightness: Brightness.dark,
        ).copyWith(
          primary: AppTokens.darkAccentBlue,
          onPrimary: AppTokens.brandNavy,
          primaryContainer: AppTokens.darkAccentBlueSurface,
          onPrimaryContainer: const Color(0xFFE4F8FD),
          secondary: AppTokens.accentCyan,
          onSecondary: AppTokens.brandNavy,
          tertiary: AppTokens.accentGoldLight,
        );

    final poppinsText = GoogleFonts.poppinsTextTheme(
      ThemeData.dark().textTheme,
    );
    final displayText = GoogleFonts.poppinsTextTheme(
      ThemeData.dark().textTheme,
    );

    final baseTextTheme = poppinsText.copyWith(
      displayLarge: displayText.displayLarge?.copyWith(
        fontWeight: FontWeight.w700,
      ),
      displayMedium: displayText.displayMedium?.copyWith(
        fontWeight: FontWeight.w700,
      ),
      displaySmall: displayText.displaySmall?.copyWith(
        fontWeight: FontWeight.w700,
      ),
      headlineLarge: displayText.headlineLarge?.copyWith(
        fontWeight: FontWeight.w700,
      ),
      headlineMedium: displayText.headlineMedium?.copyWith(
        fontWeight: FontWeight.w700,
      ),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      textTheme: baseTextTheme,
      primaryTextTheme: GoogleFonts.poppinsTextTheme(
        ThemeData.dark().primaryTextTheme,
      ),
      scaffoldBackgroundColor: AppTokens.brandNavy,
      appBarTheme: AppBarTheme(
        backgroundColor: AppTokens.brandBlue,
        foregroundColor: Colors.white,
        centerTitle: true,
        elevation: 0,
        titleTextStyle: GoogleFonts.poppins(
          color: Colors.white,
          fontWeight: FontWeight.w700,
          fontSize: 20,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: AppTokens.cardElevation,
        shadowColor: Colors.black.withValues(alpha: 0.35),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFF171B22),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppTokens.spaceMd,
          vertical: AppTokens.spaceSm,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          borderSide: BorderSide.none,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: AppTokens.brandSurfaceDark,
        indicatorColor: Colors.white.withValues(alpha: 0.12),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final bool selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? Colors.white : Colors.grey.shade500,
          );
        }),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(foregroundColor: Colors.white),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: const Color(0xFF151922),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFFE8EEF8),
        contentTextStyle: const TextStyle(
          color: Color(0xFF101722),
          fontWeight: FontWeight.w700,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 46),
          backgroundColor: AppTokens.brandBlue,
          foregroundColor: Colors.white,
          textStyle: GoogleFonts.poppins(
            fontWeight: FontWeight.w700,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 46),
          foregroundColor: Colors.white,
          textStyle: GoogleFonts.poppins(
            fontWeight: FontWeight.w700,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          ),
        ),
      ),
      extensions: [AppColors.dark],
    );
  }

  static ThemeData warm() {
    final c = AppColors.warm;
    final scheme = ColorScheme.fromSeed(
      seedColor: c.accent,
      brightness: Brightness.dark,
    ).copyWith(
      surface: c.surface,
      onSurface: c.textPrimary,
      onSurfaceVariant: c.textSecondary,
      primary: c.accent,
      onPrimary: c.onAccent,
      secondary: c.accent,
      onSecondary: c.onAccent,
      outline: c.border,
      outlineVariant: c.border,
    );

    final poppinsText = GoogleFonts.poppinsTextTheme(ThemeData.dark().textTheme);
    final displayText = GoogleFonts.poppinsTextTheme(ThemeData.dark().textTheme);

    final baseTextTheme = poppinsText.copyWith(
      displayLarge: displayText.displayLarge?.copyWith(fontWeight: FontWeight.w700, color: c.textPrimary),
      displayMedium: displayText.displayMedium?.copyWith(fontWeight: FontWeight.w700, color: c.textPrimary),
      displaySmall: displayText.displaySmall?.copyWith(fontWeight: FontWeight.w700, color: c.textPrimary),
      headlineLarge: displayText.headlineLarge?.copyWith(fontWeight: FontWeight.w700, color: c.textPrimary),
      headlineMedium: displayText.headlineMedium?.copyWith(fontWeight: FontWeight.w700, color: c.textPrimary),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      textTheme: baseTextTheme,
      primaryTextTheme: GoogleFonts.poppinsTextTheme(
        ThemeData.dark().primaryTextTheme,
      ).copyWith(
        titleLarge: GoogleFonts.poppins(color: c.textPrimary, fontWeight: FontWeight.w700),
        titleMedium: GoogleFonts.poppins(color: c.textPrimary, fontWeight: FontWeight.w600),
        bodyLarge: GoogleFonts.poppins(color: c.textPrimary),
        bodyMedium: GoogleFonts.poppins(color: c.textPrimary),
      ),
      scaffoldBackgroundColor: c.background,
      appBarTheme: AppBarTheme(
        backgroundColor: c.surface,
        foregroundColor: c.textPrimary,
        centerTitle: true,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: GoogleFonts.poppins(
          color: c.textPrimary,
          fontWeight: FontWeight.w700,
          fontSize: 20,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: AppTokens.cardElevation,
        shadowColor: Colors.black.withValues(alpha: 0.35),
        color: c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppTokens.spaceMd,
          vertical: AppTokens.spaceSm,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          borderSide: BorderSide.none,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: c.surface,
        indicatorColor: c.surfaceTint,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final bool selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? c.accent : c.textSecondary,
          );
        }),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(foregroundColor: c.accent),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: c.textPrimary,
        contentTextStyle: TextStyle(
          color: c.background,
          fontWeight: FontWeight.w700,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.radiusMd),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 46),
          backgroundColor: c.accent,
          foregroundColor: c.onAccent,
          textStyle: GoogleFonts.poppins(fontWeight: FontWeight.w700),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 46),
          foregroundColor: c.accent,
          textStyle: GoogleFonts.poppins(fontWeight: FontWeight.w700),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTokens.radiusMd),
          ),
        ),
      ),
      extensions: [c],
    );
  }
}
