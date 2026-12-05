import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// SwiftRide brand: deep teal primary with a warm amber accent.
class SwiftColors {
  static const brand = Color(0xFF0B7A75);
  static const accent = Color(0xFFF2A541);
  static const success = Color(0xFF2E9E5B);
  static const warning = Color(0xFFE0A100);
  static const danger = Color(0xFFD64545);
  static const info = Color(0xFF3B7DDD);
}

class SwiftTheme {
  static ThemeData light = _build(Brightness.light);
  static ThemeData dark = _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: SwiftColors.brand,
      brightness: brightness,
      secondary: SwiftColors.accent,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      brightness: brightness,
      visualDensity: VisualDensity.adaptivePlatformDensity,
      scaffoldBackgroundColor: brightness == Brightness.light ? const Color(0xFFF6F8F8) : const Color(0xFF0F1414),
    );
  }
}

/// Light / dark / system, remembered on the device.
class ThemeController extends ValueNotifier<ThemeMode> {
  ThemeController() : super(ThemeMode.system);

  static const _key = 'swiftride.themeMode';

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    value = ThemeMode.values.firstWhere((m) => m.name == prefs.getString(_key), orElse: () => ThemeMode.system);
  }

  Future<void> set(ThemeMode mode) async {
    value = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, mode.name);
  }

  /// system → light → dark → system
  Future<void> cycle() => set(switch (value) {
        ThemeMode.system => ThemeMode.light,
        ThemeMode.light => ThemeMode.dark,
        ThemeMode.dark => ThemeMode.system,
      });

  IconData get icon => switch (value) {
        ThemeMode.system => Icons.brightness_auto_outlined,
        ThemeMode.light => Icons.light_mode_outlined,
        ThemeMode.dark => Icons.dark_mode_outlined,
      };

  String get label => switch (value) {
        ThemeMode.system => 'System theme',
        ThemeMode.light => 'Light theme',
        ThemeMode.dark => 'Dark theme',
      };
}
