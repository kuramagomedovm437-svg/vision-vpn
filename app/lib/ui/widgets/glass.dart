import 'dart:ui';

import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// Full-screen aurora backdrop used by the Liquid Glass theme. Drawn once
/// behind every route, so translucent panels have something to refract.
class GlassBackdrop extends StatelessWidget {
  const GlassBackdrop({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = VisionColors.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                colors.background,
                Color.lerp(colors.background, colors.accentAlt, 0.10)!,
                colors.background,
              ],
              stops: const [0, 0.55, 1],
            ),
          ),
        ),
        _Blob(
          color: colors.accent.withValues(alpha: 0.22),
          size: 460,
          alignment: const Alignment(-0.85, -0.95),
        ),
        _Blob(
          color: colors.accentAlt.withValues(alpha: 0.26),
          size: 420,
          alignment: const Alignment(0.95, 0.55),
        ),
        _Blob(
          color: colors.accent.withValues(alpha: 0.12),
          size: 300,
          alignment: const Alignment(0.55, -0.75),
        ),
      ],
    );
  }
}

class _Blob extends StatelessWidget {
  const _Blob({
    required this.color,
    required this.size,
    required this.alignment,
  });

  final Color color;
  final double size;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: alignment,
      child: ImageFiltered(
        imageFilter: ImageFilter.blur(sigmaX: 90, sigmaY: 90),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [color, color.withValues(alpha: 0)],
            ),
          ),
        ),
      ),
    );
  }
}

/// A translucent, blurred surface with a specular top sheen and a fine
/// white border — the core building block of the Liquid Glass theme.
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.radius = 20,
    this.borderColor,
    this.tint,
    this.blur = 22,
    this.padding = EdgeInsets.zero,
  });

  final Widget child;
  final double radius;
  final Color? borderColor;
  final Color? tint;
  final double blur;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final radiusValue = BorderRadius.circular(radius);
    final sheen = tint ?? Colors.white;
    return ClipRRect(
      borderRadius: radiusValue,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                sheen.withValues(alpha: tint == null ? 0.13 : 0.10),
                Colors.white.withValues(alpha: 0.035),
                sheen.withValues(alpha: tint == null ? 0.06 : 0.05),
              ],
              stops: const [0, 0.52, 1],
            ),
            border: Border.all(
              color: borderColor ?? Colors.white.withValues(alpha: 0.16),
            ),
            borderRadius: radiusValue,
          ),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// Translucent navigation bar surface (bottom bar / side rail).
class GlassBar extends StatelessWidget {
  const GlassBar({
    super.key,
    required this.child,
    this.border,
    this.radius = 0,
  });

  final Widget child;
  final Border? border;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final colors = VisionColors.of(context);
    if (!colors.glass) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surface,
          border: border,
          borderRadius: BorderRadius.circular(radius),
        ),
        child: child,
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surface.withValues(alpha: 0.52),
            border: border,
            borderRadius: BorderRadius.circular(radius),
          ),
          child: child,
        ),
      ),
    );
  }
}
