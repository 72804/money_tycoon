import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'bill_visual.dart';
import 'counting_feel.dart';
import 'denominations.dart';
import 'swipeable_top_bill.dart';

/// Exit variation seed — kept small so consecutive bills don't look identical.
class DepartingBillVariation {
  DepartingBillVariation({
    required this.horizontalDrift,
    required this.extraRotation,
    required this.durationScale,
    required this.scale,
    required this.shadowOffset,
  });

  factory DepartingBillVariation.random(math.Random rng, {int? avoidSign}) {
    var drift = (rng.nextDouble() * 2 - 1) * CountingFeel.exitHorizontalDriftRange;
    if (avoidSign != null && drift.sign == avoidSign && drift.abs() > 4) {
      drift = -drift;
    }
    return DepartingBillVariation(
      horizontalDrift: drift,
      extraRotation:
          (rng.nextDouble() * 2 - 1) * CountingFeel.exitRotationJitter,
      durationScale:
          1.0 + (rng.nextDouble() * 2 - 1) * CountingFeel.exitDurationJitter,
      scale: 1.0 + (rng.nextDouble() * 2 - 1) * CountingFeel.exitScaleJitter,
      shadowOffset: Offset(
        (rng.nextDouble() * 2 - 1) * 2.5,
        2 + rng.nextDouble() * 2,
      ),
    );
  }

  final double horizontalDrift;
  final double extraRotation;
  final double durationScale;
  final double scale;
  final Offset shadowOffset;

  int get driftSign => horizontalDrift == 0 ? 0 : horizontalDrift.sign.toInt();
}

/// A bill (or small multi-bill fan) that has been counted and is flying off-screen.
///
/// For multi-bill swipes:
/// - 1 bill → single banknote (unchanged)
/// - 2 bills → two slightly offset layers
/// - 3+ bills → up to three visible layers; `×N` when N > 3
class DepartingBill extends StatefulWidget {
  const DepartingBill({
    super.key,
    required this.width,
    required this.height,
    required this.startOffset,
    required this.startRotation,
    required this.velocity,
    required this.origin,
    required this.isFinalBill,
    required this.variation,
    required this.onCompleted,
    this.billsProcessed = 1,
    this.denominationId = DenominationId.one,
  });

  final double width;
  final double height;
  final Offset startOffset;
  final double startRotation;
  final Offset velocity;
  final Offset origin;
  final bool isFinalBill;
  final DepartingBillVariation variation;
  final VoidCallback onCompleted;

  /// Number of gameplay bills represented by this departing group.
  final int billsProcessed;

  /// Visual denomination for this departing group (start-of-swipe stack).
  final DenominationId denominationId;

  @override
  State<DepartingBill> createState() => _DepartingBillState();
}

class _DepartingBillState extends State<DepartingBill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<Offset> _position;
  late final Animation<double> _rotation;
  late final Animation<double> _opacity;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();

    final v = widget.variation;
    final baseMs = CountingFeel.successfulExitDuration.inMilliseconds *
        v.durationScale *
        (widget.isFinalBill ? CountingFeel.finalBillExitScale : 1.0);
    final duration = Duration(milliseconds: baseMs.round().clamp(200, 700));

    _controller = AnimationController(vsync: this, duration: duration);

    final start = widget.origin + widget.startOffset;
    final vx = widget.velocity.dx.clamp(-900.0, 900.0);
    final upwardBoost = math.min(widget.velocity.dy, -700).abs() * 0.04;

    final end = Offset(
      start.dx + vx * 0.12 + v.horizontalDrift,
      start.dy - 480 - upwardBoost - (widget.isFinalBill ? 60 : 0),
    );

    _position = Tween<Offset>(begin: start, end: end).animate(
      CurvedAnimation(
        parent: _controller,
        curve: Curves.easeInCubic,
      ),
    );

    final endRot = exitRotationFrom(widget.velocity, widget.startRotation) +
        v.extraRotation * (widget.isFinalBill ? 1.3 : 1.0);
    _rotation = Tween<double>(begin: widget.startRotation, end: endRot).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOut),
    );

    _opacity = Tween<double>(begin: 1, end: 0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.72, 1, curve: Curves.easeOut),
      ),
    );

    final endScale = v.scale * (widget.isFinalBill ? 1.06 : 1.0);
    _scale = Tween<double>(begin: 1.0, end: endScale).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOut),
    );

    _controller.forward().whenComplete(() {
      if (mounted) widget.onCompleted();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.billsProcessed.clamp(1, 999);
    final visibleLayers = count >= 3 ? 3 : count;
    final showMultiplier = count > 3;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return Positioned(
          left: _position.value.dx + widget.variation.shadowOffset.dx * 0.15,
          top: _position.value.dy,
          child: Opacity(
            opacity: _opacity.value,
            child: Transform.rotate(
              angle: _rotation.value,
              child: Transform.scale(
                scale: _scale.value,
                child: child,
              ),
            ),
          ),
        );
      },
      child: SizedBox(
        width: widget.width + 18,
        height: widget.height + 18,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            for (var i = visibleLayers - 1; i >= 0; i--)
              Positioned(
                left: i * 5.0,
                top: i * 3.5,
                child: BillVisual(
                  width: widget.width,
                  height: widget.height,
                  shadow: i == 0,
                  elevation: (3.5 + widget.variation.shadowOffset.dy * 0.2) -
                      i * 0.4,
                  denominationId: widget.denominationId,
                ),
              ),
            if (showMultiplier)
              Positioned(
                right: -4,
                bottom: -2,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xFF1A3D14).withValues(alpha: 0.88),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    child: Text(
                      '×$count',
                      style: const TextStyle(
                        color: Color(0xFFE8F5E0),
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.3,
                      ),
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
