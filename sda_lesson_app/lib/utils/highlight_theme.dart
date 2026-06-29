import 'package:flutter/material.dart';

class AppTextHighlightStyle {
  final Color background;
  final Color foreground;
  final Color border;

  const AppTextHighlightStyle({
    required this.background,
    required this.foreground,
    required this.border,
  });
}

class AppHighlightTheme {
  static const String yellowStorageHex = '0xFFFFD54F';
  static const String blueStorageHex = '0xFF93C5FD';
  static const Color yellowSwatch = Color(0xFFFFD54F);
  static const Color blueSwatch = Color(0xFF93C5FD);

  static AppTextHighlightStyle savedTextHighlight(
    Color savedColor,
    Brightness brightness,
  ) {
    if (_isYellow(savedColor)) return yellow(brightness);
    if (_isBlue(savedColor)) return blue(brightness);

    final isDark = brightness == Brightness.dark;
    final background = isDark
        ? savedColor.withValues(alpha: 0.82)
        : savedColor.withValues(alpha: 0.48);
    final foreground = background.computeLuminance() > 0.52
        ? const Color(0xFF111827)
        : Colors.white;
    return AppTextHighlightStyle(
      background: background,
      foreground: foreground,
      border: savedColor.withValues(alpha: isDark ? 0.62 : 0.54),
    );
  }

  static AppTextHighlightStyle yellow(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    return AppTextHighlightStyle(
      background: isDark ? const Color(0xFFFDE68A) : const Color(0xFFF4C430),
      foreground: isDark ? const Color(0xFF111827) : const Color(0xFF241A00),
      border: isDark ? const Color(0xFFFBBF24) : const Color(0xFFB7791F),
    );
  }

  static AppTextHighlightStyle blue(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    return AppTextHighlightStyle(
      background: isDark ? const Color(0xFF7DD3FC) : const Color(0xFFBAE6FD),
      foreground: isDark ? const Color(0xFF082F49) : const Color(0xFF06275C),
      border: isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7),
    );
  }

  static AppTextHighlightStyle search(Brightness brightness) {
    return yellow(brightness);
  }

  static AppTextHighlightStyle adultLessonTextHighlight(Brightness brightness) {
    return blue(brightness);
  }

  static String lessonMarkStyle(Brightness brightness) {
    final style = adultLessonTextHighlight(brightness);
    return 'background-color:${_hex(style.background)}; '
        'color:${_hex(style.foreground)}; '
        'border-radius:3px; padding:0 2px;';
  }

  static bool _isYellow(Color color) {
    final value = color.toARGB32();
    return value == 0xFFFFF59D || value == 0xFFFFFF00 || value == 0xFFFFD54F;
  }

  static bool _isBlue(Color color) {
    final value = color.toARGB32();
    return value == 0xFF64B5F6 || value == 0xFF2196F3 || value == 0xFF93C5FD;
  }

  static String _hex(Color color) {
    final value = color.toARGB32() & 0x00FFFFFF;
    return '#${value.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }
}
