import 'package:flutter/material.dart';

@immutable
class AppColors extends ThemeExtension<AppColors> {
  final Color background;
  final Color surface;
  final Color surfaceTint;
  final Color textPrimary;
  final Color textSecondary;
  final Color accent;
  final Color onAccent;
  final Color border;
  final Color warningBg;
  final Color warningText;

  const AppColors({
    required this.background,
    required this.surface,
    required this.surfaceTint,
    required this.textPrimary,
    required this.textSecondary,
    required this.accent,
    required this.onAccent,
    required this.border,
    required this.warningBg,
    required this.warningText,
  });

  // ── Light ─────────────────────────────────────────────────────
  static const light = AppColors(
    background: Color(0xFFF7F8FB),
    surface: Color(0xFFFFFFFF),
    surfaceTint: Color(0x1A06275C),
    textPrimary: Color(0xFF172033),
    textSecondary: Color(0xFF6B7280),
    accent: Color(0xFF06275C),
    onAccent: Color(0xFFFFFFFF),
    border: Color(0xFFE0E7FF),
    warningBg: Color(0xFFFFF7ED),
    warningText: Color(0xFFC9952C),
  );

  // ── Dark ──────────────────────────────────────────────────────
  static const dark = AppColors(
    background: Color(0xFF07111F),
    surface: Color(0xFF111827),
    surfaceTint: Color(0x2006275C),
    textPrimary: Color(0xFFFFFFFF),
    textSecondary: Color(0xFF9CA3AF),
    accent: Color(0xFF06275C),
    onAccent: Color(0xFFFFFFFF),
    border: Color(0xFF3B5F91),
    warningBg: Color(0xFF1C1917),
    warningText: Color(0xFFD4A853),
  );

  // ── Warm (dark brown tone) ────────────────────────────────────
  static const warm = AppColors(
    background: Color(0xFF1B1712),
    surface: Color(0xFF262019),
    surfaceTint: Color(0x24C49A52),
    textPrimary: Color(0xFFF3EEE3),
    textSecondary: Color(0xFFA89E8C),
    accent: Color(0xFFC49A52),
    onAccent: Color(0xFFFFFFFF),
    border: Color(0xFF3A3226),
    warningBg: Color(0xFF33291A),
    warningText: Color(0xFFC49A52),
  );

  @override
  AppColors copyWith({
    Color? background,
    Color? surface,
    Color? surfaceTint,
    Color? textPrimary,
    Color? textSecondary,
    Color? accent,
    Color? onAccent,
    Color? border,
    Color? warningBg,
    Color? warningText,
  }) {
    return AppColors(
      background: background ?? this.background,
      surface: surface ?? this.surface,
      surfaceTint: surfaceTint ?? this.surfaceTint,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      accent: accent ?? this.accent,
      onAccent: onAccent ?? this.onAccent,
      border: border ?? this.border,
      warningBg: warningBg ?? this.warningBg,
      warningText: warningText ?? this.warningText,
    );
  }

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    return AppColors(
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceTint: Color.lerp(surfaceTint, other.surfaceTint, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      border: Color.lerp(border, other.border, t)!,
      warningBg: Color.lerp(warningBg, other.warningBg, t)!,
      warningText: Color.lerp(warningText, other.warningText, t)!,
    );
  }
}
