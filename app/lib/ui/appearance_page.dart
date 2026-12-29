import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/vpn_controller.dart';
import '../theme/app_theme.dart';
import '../theme/vision_theme_controller.dart';
import 'widgets/common.dart';
import 'widgets/vision_mark.dart';

class AppearancePage extends StatelessWidget {
  const AppearancePage({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<VisionThemeController>();
    final vpn = context.watch<VpnController>();
    final colors = VisionColors.of(context);

    return PageBody(
      back: true,
      title: 'Оформление',
      subtitle: 'Выберите тему интерфейса',
      bottomPadding: 32,
      trailing: TextButton(
        onPressed: () => Navigator.of(context).maybePop(),
        child: const Text('Готово'),
      ),
      children: [
        _ThemePreview(palette: controller.id.palette),
        const SizedBox(height: 18),
        SectionLabel('Темы'),
        for (final theme in VisionThemeId.values) ...[
          _ThemeTile(
            id: theme,
            selected: controller.id == theme,
            onTap: () => controller.setTheme(theme),
          ),
          const SizedBox(height: 8),
        ],
        const SizedBox(height: 10),
        SectionLabel('Флаги серверов'),
        VisionCard(
          child: Row(
            children: [
              Icon(Icons.flag_rounded, size: 18, color: colors.accent),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Отображение стран',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
              for (final entry in const [
                ('emoji', 'Эмодзи'),
                ('badge', 'Бейдж')
              ])
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: Pill(
                    label: entry.$2,
                    active: vpn.flagStyle == entry.$1,
                    onTap: () => vpn.setFlagStyle(entry.$1),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Icon(Icons.info_outline_rounded, size: 14, color: colors.muted),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                'Тема сохраняется на устройстве и применяется сразу.',
                style: TextStyle(color: colors.muted, fontSize: 10.5),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ThemePreview extends StatelessWidget {
  const _ThemePreview({required this.palette});
  final VisionColors palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: palette.border),
      ),
      child: Column(
        children: [
          Row(
            children: [
              VisionMark(
                  size: 28,
                  color: palette.accent,
                  background: palette.surfaceAlt),
              const SizedBox(width: 8),
              Text(
                'VISION',
                style: TextStyle(
                  color: palette.accent,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                  letterSpacing: 1.4,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: palette.accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 5,
                      height: 5,
                      decoration: BoxDecoration(
                        color: palette.accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Protected',
                      style: TextStyle(
                        color: palette.accent,
                        fontSize: 8,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: palette.surfaceAlt,
                  border: Border.all(
                    color: palette.accent.withValues(alpha: 0.5),
                  ),
                ),
                child: Icon(
                  Icons.power_settings_new_rounded,
                  color: palette.accent,
                  size: 21,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Connected',
                      style: TextStyle(
                        color: palette.text,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Нидерланды #1  ·  42 мс',
                      style: TextStyle(color: palette.muted, fontSize: 9.5),
                    ),
                  ],
                ),
              ),
              Container(
                width: 31,
                height: 31,
                decoration: BoxDecoration(
                  color: palette.accent,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(
                  Icons.shield_rounded,
                  size: 16,
                  color: palette.onAccent,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _PreviewPill(label: 'Главная', active: true, palette: palette),
              const SizedBox(width: 6),
              _PreviewPill(label: 'Серверы', active: false, palette: palette),
              const SizedBox(width: 6),
              _PreviewPill(label: 'Настройки', active: false, palette: palette),
            ],
          ),
        ],
      ),
    );
  }
}

class _PreviewPill extends StatelessWidget {
  const _PreviewPill({
    required this.label,
    required this.active,
    required this.palette,
  });
  final String label;
  final bool active;
  final VisionColors palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: active
            ? palette.accent.withValues(alpha: 0.16)
            : palette.surfaceAlt,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color:
              active ? palette.accent.withValues(alpha: 0.4) : palette.border,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: active ? palette.accent : palette.muted,
          fontSize: 8,
          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
    );
  }
}

class _ThemeTile extends StatelessWidget {
  const _ThemeTile({
    required this.id,
    required this.selected,
    required this.onTap,
  });

  final VisionThemeId id;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = VisionColors.of(context);
    final palette = id.palette;
    return VisionCard(
      onTap: onTap,
      padding: const EdgeInsets.all(13),
      borderColor:
          selected ? colors.accent.withValues(alpha: 0.65) : colors.border,
      color: selected ? colors.accent.withValues(alpha: 0.06) : colors.surface,
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: palette.background,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: palette.border),
            ),
            child: Center(
              child: VisionMark(
                size: 28,
                color: palette.accent,
                background: palette.surface,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      id.label,
                      style: TextStyle(
                        color: colors.text,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (id == VisionThemeId.auto) ...[
                      const SizedBox(width: 6),
                      Text(
                        'система',
                        style: TextStyle(color: colors.muted, fontSize: 9),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  id.description,
                  style: TextStyle(color: colors.muted, fontSize: 10),
                ),
                const SizedBox(height: 7),
                Row(
                  children: [
                    _Dot(palette.accent),
                    _Dot(palette.accentAlt),
                    _Dot(palette.surfaceAlt),
                    _Dot(palette.text),
                  ],
                ),
              ],
            ),
          ),
          AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: selected ? colors.accent : Colors.transparent,
              border: Border.all(
                color: selected ? colors.accent : colors.border,
              ),
            ),
            child: selected
                ? Icon(Icons.check_rounded, size: 14, color: colors.onAccent)
                : null,
          ),
        ],
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot(this.color);
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 10,
      height: 10,
      margin: const EdgeInsets.only(right: 4),
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
    );
  }
}
