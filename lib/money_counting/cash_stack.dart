import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'bill_visual.dart';
import 'counting_feel.dart';
import 'denominations.dart';

/// Physical cash pile: discrete top layers + a painted stack-body thickness.
class CashStack extends StatelessWidget {
  const CashStack({
    super.key,
    required this.remainingBills,
    required this.billWidth,
    required this.billHeight,
    required this.compression,
    this.startingBills,
    this.impulse = 0,
    this.denominationId = DenominationId.one,
  });

  /// Bills still left to count (including the interactive top bill).
  final int remainingBills;

  /// Starting size of the current stack — used for visual progress (not 1:1 layers).
  final int? startingBills;

  final double billWidth;
  final double billHeight;

  /// 0 = rest, 1 = fully compressed.
  final double compression;

  /// Extra visual pulse from streak milestones (0–1-ish).
  final double impulse;

  final DenominationId denominationId;

  double get _scale => CountingFeel.stackScaleFor(billWidth);

  double get _maxBody => CountingFeel.maxStackBodyHeight * _scale;
  double get _minBody => CountingFeel.minStackBodyHeight * _scale;
  double get _layerGap => CountingFeel.topLayerGap * _scale;

  int get _start =>
      (startingBills ?? CountingFeel.initialBillCount).clamp(1, 1000000);

  double get _progress {
    return (remainingBills / _start).clamp(0.0, 1.0);
  }

  /// Stack-body height grows with remaining bills but never drops below min.
  double get bodyHeight {
    if (remainingBills <= 0) return 0;
    final t = _progress;
    final eased = remainingBills <= 10
        ? (remainingBills / 10) * (_minBody + (_maxBody - _minBody) * 0.18)
        : _minBody +
            (_maxBody - _minBody) * Curves.easeOutCubic.transform(t);

    final pxCompress =
        compression * CountingFeel.maxStackCompressionPx * _scale;
    final fracCompress = compression * CountingFeel.stackCompressionAmount;
    final pulse = 1.0 + impulse * 0.06;
    final raw = eased * (1.0 - fracCompress) * pulse - pxCompress;
    return raw.clamp(
      remainingBills > 0 ? _minBody * 0.45 : 0,
      _maxBody * 1.15,
    );
  }

  double get widthScale =>
      1.0 + compression * CountingFeel.maxStackWidthExpansion;

  int get _layerCount {
    if (remainingBills <= 0) return 0;
    final underTop = remainingBills - 1;
    if (underTop <= 0) return 0;
    return underTop.clamp(0, CountingFeel.visibleTopLayers);
  }

  @override
  Widget build(BuildContext context) {
    if (remainingBills <= 0) {
      return SizedBox(width: billWidth, height: billHeight);
    }

    final layers = _layerCount;
    final layerStackHeight = layers > 0 ? (layers - 1) * _layerGap : 0.0;
    final totalHeight = billHeight + bodyHeight + layerStackHeight + 8 * _scale;
    final layerTighten = compression * 0.55 * _scale;

    return Transform.scale(
      scaleX: widthScale,
      alignment: Alignment.bottomCenter,
      child: SizedBox(
        width: billWidth + 8,
        height: totalHeight,
        child: Stack(
          alignment: Alignment.bottomCenter,
          clipBehavior: Clip.none,
          children: [
            Positioned(
              bottom: 0,
              child: _StackBody(
                width: billWidth,
                height: bodyHeight,
                remaining: remainingBills,
                compression: compression,
              ),
            ),
            for (var i = layers - 1; i >= 0; i--)
              Positioned(
                bottom: bodyHeight +
                    i * math.max(0.4, _layerGap - layerTighten),
                child: Opacity(
                  opacity: 0.92 - i * 0.04,
                  child: Transform.translate(
                    offset: Offset(
                      (i % 2 == 0 ? 1 : -1) * (0.6 + compression * 0.4),
                      compression * 0.8,
                    ),
                    child: BillVisual(
                      width: billWidth,
                      height: billHeight,
                      shadow: i == 0,
                      elevation: i * 0.3 * (1.0 - compression * 0.4),
                      denominationId: denominationId,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _StackBody extends StatelessWidget {
  const _StackBody({
    required this.width,
    required this.height,
    required this.remaining,
    required this.compression,
  });

  final double width;
  final double height;
  final int remaining;
  final double compression;

  @override
  Widget build(BuildContext context) {
    if (height <= 0) return const SizedBox.shrink();

    return CustomPaint(
      size: Size(width, height),
      painter: _StackBodyPainter(
        remaining: remaining,
        compression: compression,
      ),
    );
  }
}

class _StackBodyPainter extends CustomPainter {
  _StackBodyPainter({
    required this.remaining,
    required this.compression,
  });

  final int remaining;
  final double compression;

  @override
  void paint(Canvas canvas, Size size) {
    // Soft bottom shadow under the brick.
    final shadow = Paint()
      ..color = Colors.black.withValues(alpha: 0.16 + compression * 0.06)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(6, size.height - 2, size.width - 12, 8),
        const Radius.circular(4),
      ),
      shadow,
    );

    // Mild perspective taper toward the bottom.
    final topInset = 3.0;
    final bottomOut = 1.5;
    final path = Path()
      ..moveTo(topInset, 0)
      ..lineTo(size.width - topInset, 0)
      ..lineTo(size.width + bottomOut, size.height)
      ..lineTo(-bottomOut, size.height)
      ..close();

    final fill = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color(0xFF93B482),
          Color(0xFF7A9E68),
          Color(0xFF5F7E4E),
          Color(0xFF526F42),
        ],
        stops: [0, 0.28, 0.7, 1],
      ).createShader(Offset.zero & size);
    canvas.drawPath(path, fill);

    // Irregular paper striations (seeded by remaining for stability).
    final seed = remaining * 9973;
    final rng = _FastRng(seed);
    final count = (size.height / 2.6).clamp(4, 36).round();
    var y = 1.5;
    for (var i = 0; i < count && y < size.height - 1; i++) {
      final spacing = 2.0 + rng.nextDouble() * 1.8;
      y += spacing;
      final alpha = 0.10 + rng.nextDouble() * 0.18;
      final bright = rng.nextBool();
      final stripe = Paint()
        ..color = bright
            ? const Color(0xFFC5D9B4).withValues(alpha: alpha * 0.55)
            : const Color(0xFF2F4528).withValues(alpha: alpha)
        ..strokeWidth = 0.7 + rng.nextDouble() * 0.6;
      final insetL = topInset + (y / size.height) * 2 + rng.nextDouble() * 1.5;
      final insetR = topInset + (y / size.height) * 2 + rng.nextDouble() * 1.5;
      // Slight width variation / micro-wiggle.
      final wobble = (rng.nextDouble() - 0.5) * 1.2;
      canvas.drawLine(
        Offset(insetL, y + wobble),
        Offset(size.width - insetR, y - wobble * 0.5),
        stripe,
      );

      // Occasional tiny protruding paper edge.
      if (rng.nextDouble() < 0.12) {
        final side = rng.nextBool();
        final edge = Paint()
          ..color = const Color(0xFFB8D4A8).withValues(alpha: 0.45)
          ..strokeWidth = 1.1;
        final ey = y + (rng.nextDouble() - 0.5);
        if (side) {
          canvas.drawLine(
            Offset(-1.5, ey),
            Offset(2.5, ey - 0.4),
            edge,
          );
        } else {
          canvas.drawLine(
            Offset(size.width - 2.5, ey),
            Offset(size.width + 1.5, ey + 0.3),
            edge,
          );
        }
      }
    }

    // Separation band under the top bills.
    final seam = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.black.withValues(alpha: 0.12),
          Colors.transparent,
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, 8));
    canvas.drawRect(Rect.fromLTWH(2, 0, size.width - 4, 7), seam);

    // Side shading for thickness.
    final edgeShade = Paint()
      ..shader = LinearGradient(
        colors: [
          Colors.black.withValues(alpha: 0.16),
          Colors.transparent,
          Colors.black.withValues(alpha: 0.12),
        ],
        stops: const [0, 0.5, 1],
      ).createShader(Offset.zero & size);
    canvas.drawPath(path, edgeShade);
  }

  @override
  bool shouldRepaint(covariant _StackBodyPainter oldDelegate) =>
      remaining != oldDelegate.remaining ||
      compression != oldDelegate.compression;
}

/// Tiny deterministic RNG for stable stripe irregularity.
class _FastRng {
  _FastRng(this._state);
  int _state;

  double nextDouble() {
    _state = (1103515245 * _state + 12345) & 0x7fffffff;
    return _state / 0x7fffffff;
  }

  bool nextBool() => nextDouble() > 0.5;
}
