import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import 'glass.dart';
import 'vision_mark.dart';

class PageBody extends StatelessWidget {
  const PageBody({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.back = false,
    this.children = const [],
    this.bottomPadding = 120,
    this.maxWidth = 820,
    this.scroll = true,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final bool back;
  final List<Widget> children;
  final double bottomPadding;
  final double maxWidth;

  /// Games and other drag-driven pages pass `false`: a scrollable parent would
  /// win the gesture arena and swallow swipes meant for the board.
  final bool scroll;

  @override
  Widget build(BuildContext context) {
    final colors = VisionColors.of(context);
    final content = <Widget>[
      _Header(
        title: title,
        subtitle: subtitle,
        trailing: trailing,
        back: back,
      ),
      const SizedBox(height: 22),
      ...children,
    ];
    return Scaffold(
      backgroundColor: colors.glass || colors.ambient
          ? Colors.transparent
          : colors.background,
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: scroll
                ? ListView(
                    padding: EdgeInsets.fromLTRB(20, 18, 20, bottomPadding),
                    children: content,
                  )
                : LayoutBuilder(
                    builder: (context, constraints) => SingleChildScrollView(
                      physics: const NeverScrollableScrollPhysics(),
                      padding: EdgeInsets.fromLTRB(20, 18, 20, bottomPadding),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: constraints.maxHeight - 18 - bottomPadding,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: content,
                        ),
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.title,
    this.subtitle,
    this.trailing,
    this.back = false,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final bool back;

  @override
  Widget build(BuildContext context) {
    final colors = VisionColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (back) ...[
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: IconButton(
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.arrow_back_rounded, size: 20),
            ),
          ),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontSize: 25,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.6,
                    ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 4),
                Text(
                  subtitle!,
                  style: TextStyle(fontSize: 12, color: colors.muted),
                ),
              ],
            ],
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

class HomeHeader extends StatelessWidget {
  const HomeHeader({super.key, this.trailing});

  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = VisionColors.of(context);
    return Row(
      children: [
        const VisionMark(size: 34),
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: 'VISION',
                    style: TextStyle(
                      color: colors.accent,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2,
                    ),
                  ),
                  TextSpan(
                    text: ' CLIENT',
                    style: TextStyle(
                      color: colors.text,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1.2,
                    ),
                  ),
                ],
              ),
              style: const TextStyle(fontSize: 14),
            ),
            Text(
              'v0.1.0',
              style: TextStyle(
                color: colors.muted,
                fontSize: 9,
                letterSpacing: 0.6,
              ),
            ),
          ],
        ),
        const Spacer(),
        if (trailing != null) trailing!,
      ],
    );
  }
}

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = VisionColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 9, top: 4),
      child: Row(
        children: [
          Text(
            text.toUpperCase(),
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.4,
              color: colors.muted,
            ),
          ),
          const Spacer(),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class VisionCard extends StatelessWidget {
  const VisionCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.color,
    this.borderColor,
    this.radius = 20,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final Color? borderColor;
  final double radius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = VisionColors.of(context);
    final Widget content;
    if (colors.glass) {
      content = GlassPanel(
        radius: radius,
        borderColor: borderColor,
        tint: color,
        child: Padding(padding: padding, child: child),
      );
    } else {
      content = Container(
        padding: padding,
        decoration: BoxDecoration(
          color: color ?? colors.surface,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: borderColor ?? colors.border),
        ),
        child: child,
      );
    }
    if (onTap == null) return content;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        onTap: onTap,
        child: content,
      ),
    );
  }
}

class SettingsGroup extends StatelessWidget {
  const SettingsGroup({super.key, required this.children, this.padding});
  final List<Widget> children;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final colors = VisionColors.of(context);
    final divider = Divider(
      height: 1,
      indent: 50,
      color: colors.border.withValues(alpha: 0.6),
    );
    final column = Column(
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) divider,
          children[i],
        ],
      ],
    );
    if (colors.glass) {
      return GlassPanel(
        radius: 20,
        padding: padding ?? EdgeInsets.zero,
        child: column,
      );
    }
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colors.border),
      ),
      child: column,
    );
  }
}

class SettingsTile extends StatelessWidget {
  const SettingsTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.value,
    this.trailing,
    this.onTap,
    this.accent,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final colors = VisionColors.of(context);
    final iconColor = accent ?? colors.accent;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: iconColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 17, color: iconColor),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: colors.text,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: TextStyle(color: colors.muted, fontSize: 10.5),
                    ),
                  ],
                ],
              ),
            ),
            if (value != null) ...[
              const SizedBox(width: 8),
              Text(
                value!,
                style: TextStyle(color: colors.muted, fontSize: 11.5),
              ),
            ],
            if (trailing != null)
              trailing!
            else if (onTap != null) ...[
              const SizedBox(width: 6),
              Icon(Icons.chevron_right_rounded, size: 18, color: colors.muted),
            ],
          ],
        ),
      ),
    );
  }
}

class Pill extends StatelessWidget {
  const Pill({
    super.key,
    required this.label,
    this.active = false,
    this.icon,
    this.onTap,
    this.color,
  });

  final String label;
  final bool active;
  final IconData? icon;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = VisionColors.of(context);
    final tint = color ?? colors.accent;
    final content = Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: active ? tint.withValues(alpha: 0.16) : colors.surfaceAlt,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: active ? tint.withValues(alpha: 0.5) : colors.border,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: active ? tint : colors.muted),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: active ? tint : colors.muted,
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return content;
    return GestureDetector(onTap: onTap, child: content);
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = VisionColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
      child: Column(
        children: [
          Icon(icon, size: 34, color: colors.muted),
          const SizedBox(height: 12),
          Text(
            title,
            style: TextStyle(
              color: colors.text,
              fontWeight: FontWeight.w700,
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.muted, fontSize: 12),
          ),
        ],
      ),
    );
  }
}
