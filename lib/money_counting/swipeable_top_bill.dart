import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'bill_visual.dart';
import 'counting_feel.dart';
import 'denominations.dart';

/// Result of a completed (or cancelled) top-bill gesture.
class TopBillSwipeResult {
  const TopBillSwipeResult({
    required this.success,
    required this.offset,
    required this.rotation,
    required this.velocity,
  });

  final bool success;
  final Offset offset;
  final double rotation;
  final Offset velocity;
}

/// Pure visual for the top bill — no gesture ownership.
class TopBillVisual extends StatelessWidget {
  const TopBillVisual({
    super.key,
    required this.width,
    required this.height,
    required this.offset,
    required this.rotation,
    required this.scale,
    this.peelProgress = 0,
    this.lifted = false,
    this.denominationId = DenominationId.one,
  });

  final double width;
  final double height;
  final Offset offset;
  final double rotation;
  final double scale;

  /// 0–1 drag progress used for subtle flex / perspective illusion.
  final double peelProgress;
  final bool lifted;
  final DenominationId denominationId;

  @override
  Widget build(BuildContext context) {
    final p = peelProgress.clamp(0.0, 1.0);
    final vScale = 1.0 - CountingFeel.peelVerticalScaleAmount * p;
    final tilt = CountingFeel.peelPerspectiveTilt * p;
    final elevation = lifted
        ? 1.0 + CountingFeel.liftShadowBoost * (0.35 + 0.65 * p)
        : 1.0;

    // Lower-biased pivot so the top edge leads the peel.
    final alignment = Alignment(0, 0.55 + 0.25 * p);

    return Transform.translate(
      offset: offset,
      child: Transform.rotate(
        angle: rotation,
        alignment: alignment,
        child: Transform(
          alignment: alignment,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.0012)
            ..rotateX(tilt)
            ..scaleByDouble(scale, scale * vScale, 1.0, 1.0),
          child: BillVisual(
            width: width,
            height: height,
            shadow: true,
            elevation: elevation,
            denominationId: denominationId,
          ),
        ),
      ),
    );
  }
}

/// Maps raw finger displacement → bill visual offset / rotation.
///
/// Piecewise attached → free curve: early travel is dampened so the bill feels
/// lightly stuck to the stack, then eases toward ~1:1 without a hard jump.
class SwipeMotion {
  SwipeMotion._();

  static double mapUpward(double fingerUp) {
    final zone = CountingFeel.resistanceZoneDistance;
    final a = CountingFeel.resistanceMoveMultiplier;
    final b = CountingFeel.freeMoveMultiplier;
    if (fingerUp <= 0) return 0;
    if (fingerUp <= zone) {
      return fingerUp * a;
    }
    // Smooth handoff: continue from zone*a with free multiplier.
    return zone * a + (fingerUp - zone) * b;
  }

  static Offset visualFromRaw(Offset raw) {
    final dx = raw.dx.clamp(
      -CountingFeel.maxHorizontalDisplacement,
      CountingFeel.maxHorizontalDisplacement,
    );

    final up = math.max(0.0, -raw.dy);
    final down = math.max(0.0, raw.dy);
    final peeled = mapUpward(up);
    final dy = -peeled + down * 0.18;
    return Offset(dx, dy.clamp(-800.0, 12.0));
  }

  static double rotationFor(Offset visual) {
    return (visual.dx / CountingFeel.maxHorizontalDisplacement) *
        CountingFeel.maxBillRotation *
        (visual.dy < 0 ? 1.0 : 0.35);
  }

  static double dragProgress(Offset visual) {
    final up = (-visual.dy).clamp(0.0, CountingFeel.swipeCompleteDistance);
    return (up / CountingFeel.swipeCompleteDistance).clamp(0.0, 1.0);
  }
}

/// Slight settle bounce when a new top bill appears.
class SettlingTopBillHost extends StatefulWidget {
  const SettlingTopBillHost({
    super.key,
    required this.child,
    required this.settleKey,
  });

  final Widget child;
  final Object settleKey;

  @override
  State<SettlingTopBillHost> createState() => _SettlingTopBillHostState();
}

class _SettlingTopBillHostState extends State<SettlingTopBillHost>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _bounce;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    );
    _bounce = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.985, end: 1.015), weight: 55),
      TweenSequenceItem(tween: Tween(begin: 1.015, end: 1.0), weight: 45),
    ]).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOut));
    _controller.forward();
  }

  @override
  void didUpdateWidget(covariant SettlingTopBillHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.settleKey != widget.settleKey) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _bounce,
      builder: (context, child) => Transform.scale(
        scale: _bounce.value,
        child: child,
      ),
      child: widget.child,
    );
  }
}

/// Exit rotation drift for departing bills.
double exitRotationFrom(Offset velocity, double base) {
  final extra = (velocity.dx / 1800).clamp(-0.35, 0.35);
  return base + extra + (velocity.dy < 0 ? -0.05 : 0.05) * math.pi / 8;
}
