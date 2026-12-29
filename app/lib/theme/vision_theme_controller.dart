import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_theme.dart';

enum VisionThemeId { auto, forest, violet, glass, amber, light, dark }

extension VisionThemeIdX on VisionThemeId {
  String get label => switch (this) {
        VisionThemeId.auto => 'Авто',
        VisionThemeId.forest => 'Зелёная',
        VisionThemeId.violet => 'Фиолетовая',
        VisionThemeId.glass => 'Стекло',
        VisionThemeId.amber => 'Янтарь',
        VisionThemeId.light => 'Светлая',
        VisionThemeId.dark => 'Тёмная',
      };

  String get description => switch (this) {
        VisionThemeId.auto => 'Следует системе',
        VisionThemeId.forest => 'Тёмный лес с лаймом',
        VisionThemeId.violet => 'Неоновый фиолетовый с розовым закатом',
        VisionThemeId.glass => 'Liquid Glass: прозрачные панели и блики',
        VisionThemeId.amber => 'Тёплый янтарь, терракота и мягкий свет',
        VisionThemeId.light => 'Светлый режим с мягким фоном',
        VisionThemeId.dark => 'Нейтральный графит',
      };

  VisionColors get palette => switch (this) {
        VisionThemeId.auto => VisionTheme.forest,
        VisionThemeId.forest => VisionTheme.forest,
        VisionThemeId.violet => VisionTheme.violet,
        VisionThemeId.glass => VisionTheme.glass,
        VisionThemeId.amber => VisionTheme.amber,
        VisionThemeId.light => VisionTheme.light,
        VisionThemeId.dark => VisionTheme.dark,
      };
}

/// Owns the selected appearance. Loaded before the first frame so the app
/// never flashes the wrong palette.
class VisionThemeController extends ChangeNotifier {
  VisionThemeId _id = VisionThemeId.forest;
  SharedPreferences? _prefs;

  VisionThemeId get id => _id;
  bool get isAuto => _id == VisionThemeId.auto;

  ThemeMode get mode => switch (_id) {
        VisionThemeId.auto => ThemeMode.system,
        VisionThemeId.light => ThemeMode.light,
        _ => ThemeMode.dark,
      };

  ThemeData get lightTheme =>
      VisionTheme.build(VisionTheme.light, Brightness.light);

  ThemeData get darkTheme => VisionTheme.build(
        switch (_id) {
          VisionThemeId.dark => VisionTheme.dark,
          VisionThemeId.violet => VisionTheme.violet,
          VisionThemeId.glass => VisionTheme.glass,
          VisionThemeId.amber => VisionTheme.amber,
          _ => VisionTheme.forest,
        },
        Brightness.dark,
      );

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    final raw = _prefs?.getString('ui.theme') ?? 'forest';
    _id = VisionThemeId.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => VisionThemeId.forest,
    );
  }

  Future<void> setTheme(VisionThemeId value) async {
    if (_id == value) return;
    _id = value;
    notifyListeners();
    await _prefs?.setString('ui.theme', value.name);
  }
}
