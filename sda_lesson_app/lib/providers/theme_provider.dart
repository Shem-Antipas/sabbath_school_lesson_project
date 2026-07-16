import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Theme mode provider
final themeProvider = StateNotifierProvider<ThemeController, ThemeMode>((ref) {
  return ThemeController(ref);
});

// Warm flag provider (separate so changing it triggers rebuild)
final isWarmProvider = StateProvider<bool>((ref) => false);

class ThemeController extends StateNotifier<ThemeMode> {
  final Ref _ref;

  ThemeController(this._ref) : super(ThemeMode.system) {
    _loadTheme();
  }

  static const _key = 'theme_mode';

  Future<void> _loadTheme() async {
    final prefs = await SharedPreferences.getInstance();
    final String? savedTheme = prefs.getString(_key);

    if (savedTheme == 'light') {
      state = ThemeMode.light;
      _ref.read(isWarmProvider.notifier).state = false;
    } else if (savedTheme == 'dark') {
      state = ThemeMode.dark;
      _ref.read(isWarmProvider.notifier).state = false;
    } else if (savedTheme == 'warm') {
      state = ThemeMode.dark;
      _ref.read(isWarmProvider.notifier).state = true;
    } else {
      state = ThemeMode.system;
      _ref.read(isWarmProvider.notifier).state = false;
    }
  }

  Future<void> setTheme(ThemeMode mode) async {
    state = mode;
    final prefs = await SharedPreferences.getInstance();
    if (mode == ThemeMode.light) {
      await prefs.setString(_key, 'light');
    } else if (mode == ThemeMode.dark) {
      await prefs.setString(_key, 'dark');
    } else {
      await prefs.setString(_key, 'system');
    }
  }

  Future<void> setWarmTheme() async {
    state = ThemeMode.dark;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, 'warm');
  }
}
