import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'denominations.dart';

/// Stylized fictional banknote.
///
/// Intentionally not a replica of real currency — value is communicated via
/// denomination number, word label, and restrained theme colors.
class BillVisual extends StatelessWidget {
  const BillVisual({
    super.key,
    this.width = 220,
    this.height = 108,
    this.shadow = true,
    this.elevation = 0,
    this.denominationId = DenominationId.one,
  });

  final double width;
  final double height;
  final bool shadow;
  final double elevation;
  final DenominationId denominationId;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: CustomPaint(
        painter: _BillPainter(
          shadow: shadow,
          elevation: elevation,
          definition: Denominations.byId(denominationId),
        ),
      ),
    );
  }
}

class _BillPainter extends CustomPainter {
  _BillPainter({
    required this.shadow,
    required this.elevation,
    required this.definition,
  });

  final bool shadow;
  final double elevation;
  final DenominationDefinition definition;

  @override
  void paint(Canvas canvas, Size size) {
    final theme = definition.theme;
    final valueText = definition.displayLabel.replaceFirst(r'$', '');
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

    final fill = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [theme.fillTop, theme.fillMid, theme.fillBottom],
      ).createShader(Offset.zero & size);
    canvas.drawRRect(rrect, fill);

    final grain = Paint()..color = theme.inkMuted.withValues(alpha: 0.08);
    for (var i = 0; i < 8; i++) {
      final y = size.height * (0.12 + i * 0.1);
      canvas.drawLine(Offset(8, y), Offset(size.width - 8, y), grain);
    }

    // Denomination-specific decorative pattern density.
    final pattern = Paint()
      ..color = theme.inkMuted.withValues(alpha: 0.12)
      ..strokeWidth = 1;
    final step = 10.0 + definition.sortOrder * 1.5;
    for (var x = 14.0; x < size.width - 14; x += step) {
      canvas.drawLine(
        Offset(x, 14),
        Offset(x + 4, size.height - 14),
        pattern,
      );
    }

    final border = Paint()
      ..color = theme.border
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(5, 5, size.width - 10, size.height - 10),
        const Radius.circular(4),
      ),
      border,
    );

    final inner = Paint()
      ..color = theme.inkMuted.withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(10, 10, size.width - 20, size.height - 20),
        const Radius.circular(3),
      ),
      inner,
    );

    _drawCorner(canvas, const Offset(22, 22), valueText, theme);
    _drawCorner(canvas, Offset(size.width - 22, 22), valueText, theme,
        mirrorX: true);
    _drawCorner(canvas, Offset(22, size.height - 22), valueText, theme,
        mirrorY: true);
    _drawCorner(
      canvas,
      Offset(size.width - 22, size.height - 22),
      valueText,
      theme,
      mirrorX: true,
      mirrorY: true,
    );

    final cx = size.width / 2;
    final cy = size.height / 2;
    final seal = Paint()
      ..color = theme.border.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;

    // Emblem shape varies lightly by denomination family.
    final rays = 8 + definition.sortOrder;
    final radius = 18.0 + (definition.sortOrder % 3);
    if (definition.sortOrder.isEven) {
      canvas.drawCircle(Offset(cx, cy), radius, seal);
      canvas.drawCircle(Offset(cx, cy), radius - 6, seal);
    } else {
      final path = Path();
      for (var i = 0; i < 6; i++) {
        final a = -math.pi / 2 + i * math.pi / 3;
        final p = Offset(cx + math.cos(a) * radius, cy + math.sin(a) * radius);
        if (i == 0) {
          path.moveTo(p.dx, p.dy);
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }
      path.close();
      canvas.drawPath(path, seal);
    }
    for (var i = 0; i < rays; i++) {
      final a = i * (math.pi * 2 / rays);
      canvas.drawLine(
        Offset(cx + math.cos(a) * 8, cy + math.sin(a) * 8),
        Offset(cx + math.cos(a) * radius, cy + math.sin(a) * radius),
        seal,
      );
    }

    final centerValue = TextPainter(
      text: TextSpan(
        text: definition.displayLabel,
        style: TextStyle(
          color: theme.ink.withValues(alpha: 0.9),
          fontSize: definition.sortOrder >= 4 ? 16 : 18,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.5,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    centerValue.paint(
      canvas,
      Offset(cx - centerValue.width / 2, cy - centerValue.height / 2),
    );

    final label = TextPainter(
      text: TextSpan(
        text: 'TYCOON NOTE',
        style: TextStyle(
          color: theme.ink,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.6,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    label.paint(canvas, Offset(cx - label.width / 2, 16));

    final word = TextPainter(
      text: TextSpan(
        text: theme.wordLabel,
        style: TextStyle(
          color: theme.ink.withValues(alpha: 0.85),
          fontSize: theme.wordLabel.length > 5 ? 11 : 13,
          fontWeight: FontWeight.w800,
          letterSpacing: theme.wordLabel.length > 5 ? 1.2 : 3,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    word.paint(canvas, Offset(cx - word.width / 2, size.height - 28));
  }

  void _drawCorner(
    Canvas canvas,
    Offset center,
    String valueText,
    DenominationTheme theme, {
    bool mirrorX = false,
    bool mirrorY = false,
  }) {
    final paint = Paint()
      ..color = theme.ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    canvas.drawCircle(center, 11, paint);

    final fontSize = valueText.length >= 3 ? 9.0 : 13.0;
    final tp = TextPainter(
      text: TextSpan(
        text: valueText,
        style: TextStyle(
          color: theme.ink,
          fontSize: fontSize,
          fontWeight: FontWeight.w900,
          height: 1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(
      canvas,
      Offset(center.dx - tp.width / 2, center.dy - tp.height / 2),
    );

    final flourish = Paint()
      ..color = theme.inkMuted.withValues(alpha: 0.5)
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
      shadow != oldDelegate.shadow ||
      elevation != oldDelegate.elevation ||
      definition.id != oldDelegate.definition.id;
}
