import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vpn_app/theme/app_theme.dart';
import 'package:vpn_app/theme/vision_theme_controller.dart';

void main() {
  const palettes = [
    VisionTheme.forest,
    VisionTheme.violet,
    VisionTheme.glass,
    VisionTheme.amber,
    VisionTheme.light,
    VisionTheme.dark,
  ];

  test('every palette builds a valid theme', () {
    for (final palette in palettes) {
      final brightness = palette.background.computeLuminance() > 0.5
          ? Brightness.light
          : Brightness.dark;
      final theme = VisionTheme.build(palette, brightness);
      expect(theme.extension<VisionColors>(), same(palette));
      expect(theme.scaffoldBackgroundColor, isNotNull);
      expect(theme.colorScheme.primary, palette.accent);
      expect(theme.colorScheme.secondary, palette.accentAlt);
    }
  });

  test('theme ids have unique labels and map to a palette', () {
    final labels = VisionThemeId.values.map((id) => id.label).toSet();
    expect(labels.length, VisionThemeId.values.length);
    for (final id in VisionThemeId.values) {
      expect(id.palette.background, isNotNull);
      expect(id.description, isNotEmpty);
    }
  });

  test('amber theme is distinct and uses the ambient backdrop', () {
    expect(VisionTheme.amber.ambient, isTrue);
    expect(VisionTheme.forest.ambient, isFalse);
    expect(VisionTheme.amber.accent, isNot(VisionTheme.forest.accent));
    expect(VisionTheme.amber.background, isNot(VisionTheme.forest.background));
    expect(VisionTheme.amber.glass, isFalse);
  });
}
