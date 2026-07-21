import 'package:flutter/material.dart';

import 'counting_feel.dart';

/// Floating `+$1` that rises and fades after a successful count.
class FloatingMoneyFeedback extends StatefulWidget {
  const FloatingMoneyFeedback({
    super.key,
    required this.origin,
    required this.onCompleted,
    this.horizontalDrift = 0,
    this.label = '+\$1',
    this.automatic = false,
  });

  final Offset origin;
  final VoidCallback onCompleted;
  final double horizontalDrift;
  final String label;

  /// Quieter styling for aggregated Auto Counter feedback.
  final bool automatic;

  @override
  State<FloatingMoneyFeedback> createState() => _FloatingMoneyFeedbackState();
}

class _FloatingMoneyFeedbackState extends State<FloatingMoneyFeedback>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<Offset> _travel;
  late final Animation<double> _opacity;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: CountingFeel.floatingFeedbackDuration,
    );
    _travel = Tween<Offset>(
      begin: Offset.zero,
      end: Offset(
        widget.horizontalDrift * 0.35,
        -CountingFeel.floatingFeedbackRise,
      ),
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
    _opacity = Tween<double>(begin: 1, end: 0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.25, 1, curve: Curves.easeIn),
      ),
    );
    _scale = Tween<double>(begin: 0.92, end: 1.04).animate(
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
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final o = widget.origin + _travel.value;
        return Positioned(
          left: o.dx,
          top: o.dy,
          child: Opacity(
            opacity: _opacity.value,
            child: Transform.scale(scale: _scale.value, child: child),
          ),
        );
      },
      child: Text(
        widget.label,
        style: TextStyle(
          color: widget.automatic
              ? const Color(0xFF2F6B28).withValues(alpha: 0.75)
              : const Color(0xFF1F7A3A),
          fontSize: widget.automatic ? 14 : 20,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.4,
          shadows: [
            Shadow(
              color: Colors.white.withValues(alpha: widget.automatic ? 0.7 : 0.9),
              blurRadius: widget.automatic ? 4 : 6,
            ),
          ],
        ),
      ),
    );
  }
}

/// Transient streak / completion banners.
class FeelBanner extends StatefulWidget {
  const FeelBanner({
    super.key,
    required this.text,
    required this.onCompleted,
    this.duration = CountingFeel.smoothBannerDuration,
  });

  final String text;
  final VoidCallback onCompleted;
  final Duration duration;

  @override
  State<FeelBanner> createState() => _FeelBannerState();
}

class _FeelBannerState extends State<FeelBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    _opacity = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0, end: 1), weight: 15),
      TweenSequenceItem(tween: ConstantTween(1), weight: 55),
      TweenSequenceItem(tween: Tween(begin: 1, end: 0), weight: 30),
    ]).animate(_controller);
    _scale = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.9, end: 1.05), weight: 20),
      TweenSequenceItem(tween: Tween(begin: 1.05, end: 1.0), weight: 80),
    ]).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOut));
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
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) => Opacity(
        opacity: _opacity.value,
        child: Transform.scale(scale: _scale.value, child: child),
      ),
      child: Text(
        widget.text,
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: Color(0xFF1A3D14),
          fontSize: 28,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.8,
        ),
      ),
    );
  }
}
