import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Stylized fictional one-dollar-style banknote.
///
/// Intentionally not a replica of a real US bill — just enough visual language
/// (green paper, ornate border, corner denomination) to read as cash.
class BillVisual extends StatelessWidget {
  const BillVisual({
    super.key,
    this.width = 220,
    this.height = 108,
    this.shadow = true,
    this.elevation = 0,
  });

  final double width;
  final double height;
  final bool shadow;
  final double elevation;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: CustomPaint(
        painter: _BillPainter(shadow: shadow, elevation: elevation),
      ),
    );
  }
}

class _BillPainter extends CustomPainter {
  _BillPainter({required this.shadow, required this.elevation});

  final bool shadow;
  final double elevation;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(6),
    );

    if (shadow) {
      final shadowPaint = Paint()
        ..color = Colors.black.withValues(alpha: 0.18 + elevation * 0.04)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 4 + elevation);
      canvas.drawRRect(rrect.shift(Offset(0, 2 + elevation * 0.5)), shadowPaint);
    }

    // Paper fill — muted green, not authentic currency green.
    final fill = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Color(0xFFB8D4A8),
          Color(0xFF9FBF8E),
          Color(0xFF8FB07E),
        ],
      ).createShader(Offset.zero & size);
    canvas.drawRRect(rrect, fill);

    // Soft paper grain wash.
    final grain = Paint()
      ..color = const Color(0xFF6E8F5C).withValues(alpha: 0.08);
    for (var i = 0; i < 8; i++) {
      final y = size.height * (0.12 + i * 0.1);
      canvas.drawLine(Offset(8, y), Offset(size.width - 8, y), grain);
    }

    // Outer ornate border.
    final border = Paint()
      ..color = const Color(0xFF3D5A32)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(5, 5, size.width - 10, size.height - 10),
        const Radius.circular(4),
      ),
      border,
    );

    // Inner decorative frame.
    final inner = Paint()
      ..color = const Color(0xFF4A6B3C).withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(10, 10, size.width - 20, size.height - 20),
        const Radius.circular(3),
      ),
      inner,
    );

    // Corner medallions with "1".
    _drawCorner(canvas, const Offset(22, 22));
    _drawCorner(canvas, Offset(size.width - 22, 22), mirrorX: true);
    _drawCorner(canvas, Offset(22, size.height - 22), mirrorY: true);
    _drawCorner(
      canvas,
      Offset(size.width - 22, size.height - 22),
      mirrorX: true,
      mirrorY: true,
    );

    // Center seal — abstract rosette, not a portrait.
    final cx = size.width / 2;
    final cy = size.height / 2;
    final seal = Paint()
      ..color = const Color(0xFF3D5A32).withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    canvas.drawCircle(Offset(cx, cy), 22, seal);
    canvas.drawCircle(Offset(cx, cy), 16, seal);
    for (var i = 0; i < 12; i++) {
      final a = i * math.pi / 6;
      canvas.drawLine(
        Offset(cx + math.cos(a) * 10, cy + math.sin(a) * 10),
        Offset(cx + math.cos(a) * 22, cy + math.sin(a) * 22),
        seal,
      );
    }

    // Fictional bank label.
    final label = TextPainter(
      text: const TextSpan(
        text: 'TYCOON NOTE',
        style: TextStyle(
          color: Color(0xFF2F4528),
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.6,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    label.paint(canvas, Offset(cx - label.width / 2, 16));

    final one = TextPainter(
      text: TextSpan(
        text: 'ONE',
        style: TextStyle(
          color: const Color(0xFF2F4528).withValues(alpha: 0.85),
          fontSize: 13,
          fontWeight: FontWeight.w800,
          letterSpacing: 3,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    one.paint(canvas, Offset(cx - one.width / 2, size.height - 28));
  }

  void _drawCorner(
    Canvas canvas,
    Offset center, {
    bool mirrorX = false,
    bool mirrorY = false,
  }) {
    final paint = Paint()
      ..color = const Color(0xFF2F4528)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    canvas.drawCircle(center, 11, paint);

    final tp = TextPainter(
      text: const TextSpan(
        text: '1',
        style: TextStyle(
          color: Color(0xFF2F4528),
          fontSize: 13,
          fontWeight: FontWeight.w900,
          height: 1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(center.dx - tp.width / 2, center.dy - tp.height / 2));

    // Tiny flourish lines near corners.
    final flourish = Paint()
      ..color = const Color(0xFF4A6B3C).withValues(alpha: 0.5)
      ..strokeWidth = 1;
    final dx = mirrorX ? -1.0 : 1.0;
    final dy = mirrorY ? -1.0 : 1.0;
    canvas.drawLine(
      Offset(center.dx + dx * 14, center.dy),
      Offset(center.dx + dx * 22, center.dy),
      flourish,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy + dy * 14),
      Offset(center.dx, center.dy + dy * 22),
      flourish,
    );
  }

  @override
  bool shouldRepaint(covariant _BillPainter oldDelegate) =>
      shadow != oldDelegate.shadow || elevation != oldDelegate.elevation;
}
