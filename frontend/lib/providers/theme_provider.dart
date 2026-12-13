import 'package:flutter/material.dart';

import '../services/theme_storage_service.dart';

/// Manages the active [ThemeMode] and persists user theme choices locally.
class ThemeProvider extends ChangeNotifier {
  ThemeProvider({
    required this._storageService,
    ThemeMode initialThemeMode = ThemeMode.system,
  })  : _themeMode = initialThemeMode;

  final ThemeStorageService _storageService;
  ThemeMode _themeMode;

  ThemeMode get themeMode => _themeMode;

  Future<void> loadSavedTheme() async {
    final saved = await _storageService.loadThemeMode();
    if (saved != _themeMode) {
      _themeMode = saved;
      notifyListeners();
    }
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (mode == _themeMode) return;
    _themeMode = mode;
    notifyListeners();
    await _storageService.saveThemeMode(mode);
  }
}
