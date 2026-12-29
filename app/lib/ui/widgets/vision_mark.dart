import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// The Orbit V mark, drawn in code so it scales cleanly everywhere.
class VisionMark extends StatelessWidget {
  const VisionMark({super.key, this.size = 32, this.color, this.background});

  final double size;
  final Color? color;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final colors = VisionColors.of(context);
    final accent = color ?? colors.accent;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: background ?? colors.surfaceAlt,
        borderRadius: BorderRadius.circular(size * 0.30),
        border: Border.all(color: accent.withValues(alpha: 0.25)),
      ),
      child: CustomPaint(
        painter: _OrbitVPainter(accent),
        size: Size.square(size),
      ),
    );
  }
}

class _OrbitVPainter extends CustomPainter {
  _OrbitVPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final s = size.width;

    final orbit = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.025
      ..color = color.withValues(alpha: 0.45);
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-0.42);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset.zero,
        width: s * 0.72,
        height: s * 0.42,
      ),
      orbit,
    );
    canvas.restore();

    final v = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.12
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [color.withValues(alpha: 0.95), color],
      ).createShader(Rect.fromLTWH(0, 0, s, s));

    final path = Path()
      ..moveTo(s * 0.28, s * 0.30)
      ..lineTo(s * 0.50, s * 0.72)
      ..lineTo(s * 0.72, s * 0.30);
    canvas.drawPath(path, v);

    canvas.drawCircle(
      Offset(s * 0.76, s * 0.25),
      s * 0.035,
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant _OrbitVPainter oldDelegate) =>
      oldDelegate.color != color;
}
