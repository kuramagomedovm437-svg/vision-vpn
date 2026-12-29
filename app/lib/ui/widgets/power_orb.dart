import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

class PowerOrb extends StatefulWidget {
  const PowerOrb({
    super.key,
    required this.running,
    required this.busy,
    required this.onTap,
    this.size = 206,
  });

  final bool running;
  final bool busy;
  final VoidCallback onTap;
  final double size;

  @override
  State<PowerOrb> createState() => _PowerOrbState();
}

class _PowerOrbState extends State<PowerOrb>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin;

  @override
  void initState() {
    super.initState();
    _spin = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 16),
    );
    _sync();
  }

  @override
  void didUpdateWidget(covariant PowerOrb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.running != widget.running || oldWidget.busy != widget.busy) {
      _sync();
    }
  }

  void _sync() {
    final animate = widget.running || widget.busy;
    if (!animate) {
      _spin.stop();
      _spin.value = 0;
      return;
    }
    _spin.duration = Duration(seconds: widget.busy ? 4 : 18);
    if (!_spin.isAnimating) _spin.repeat();
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = VisionColors.of(context);
    final active = widget.running;
    final tint = widget.busy
        ? colors.warning
        : active
            ? colors.accent
            : colors.muted;
    final label = widget.busy
        ? 'Подключение'
        : active
            ? 'Отключить'
            : 'Подключить';
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;

    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        onTap: widget.onTap,
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: AnimatedBuilder(
            animation: _spin,
            builder: (context, child) {
              return CustomPaint(
                painter: _OrbPainter(
                  color: tint,
                  color2: active || widget.busy ? colors.accentAlt : tint,
                  surface: colors.surface,
                  angle: reduceMotion ? 0 : _spin.value * math.pi * 2,
                  running: active,
                  busy: widget.busy,
                ),
                child: child,
              );
            },
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 350),
                width: widget.size * 0.51,
                height: widget.size * 0.51,
                decoration: BoxDecoration(
                  color: colors.surfaceAlt.withValues(
                    alpha: colors.glass ? 0.38 : 0.92,
                  ),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: tint.withValues(alpha: active ? 0.62 : 0.24),
                    width: 1.2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: tint.withValues(alpha: active ? 0.24 : 0.06),
                      blurRadius: active ? 34 : 14,
                      spreadRadius: active ? 4 : 0,
                    ),
                  ],
                ),
                child: Icon(
                  widget.busy
                      ? Icons.sync_rounded
                      : Icons.power_settings_new_rounded,
                  color: tint,
                  size: widget.size * 0.19,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OrbPainter extends CustomPainter {
  _OrbPainter({
    required this.color,
    required this.color2,
    required this.surface,
    required this.angle,
    required this.running,
    required this.busy,
  });

  final Color color;
  final Color color2;
  final Color surface;
  final double angle;
  final bool running;
  final bool busy;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final s = size.shortestSide;

    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = color.withValues(alpha: 0.13);
    canvas.drawCircle(center, s * 0.47, base);
    canvas.drawCircle(center, s * 0.41, base);

    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.012
      ..strokeCap = StrokeCap.round
      ..color = color.withValues(alpha: running ? 0.85 : 0.3);
    if (color2 != color) {
      ring.shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          color.withValues(alpha: running ? 0.85 : 0.3),
          color2.withValues(alpha: running ? 0.9 : 0.3),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: s * 0.47));
    }

    for (var i = 0; i < 3; i++) {
      final start = angle + i * math.pi * 2 / 3;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: s * 0.47),
        start,
        math.pi * 0.26,
        false,
        ring,
      );
    }

    final inner = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.006
      ..strokeCap = StrokeCap.round
      ..color = color.withValues(alpha: running ? 0.35 : 0.14);
    for (var i = 0; i < 6; i++) {
      final start = -angle * 0.5 + i * math.pi / 3;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: s * 0.41),
        start,
        math.pi * 0.12,
        false,
        inner,
      );
    }

    if (busy) {
      final dot = Paint()..color = color;
      final p = Offset(
        center.dx + math.cos(angle - math.pi / 2) * s * 0.47,
        center.dy + math.sin(angle - math.pi / 2) * s * 0.47,
      );
      canvas.drawCircle(p, s * 0.018, dot);
    }
  }

  @override
  bool shouldRepaint(covariant _OrbPainter oldDelegate) =>
      oldDelegate.angle != angle ||
      oldDelegate.color != color ||
      oldDelegate.color2 != color2 ||
      oldDelegate.running != running ||
      oldDelegate.busy != busy;
}
