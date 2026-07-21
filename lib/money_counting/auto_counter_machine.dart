import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'denominations.dart';
import 'money_formatter.dart';
import 'workspace_environments.dart';

/// Decorative Auto Counter machine beside the cash stack.
///
/// Reads economy state only — never drives counting, sound, or haptics.
class AutoCounterMachine extends StatefulWidget {
  const AutoCounterMachine({
    super.key,
    required this.autoLevel,
    required this.rateMilliBillsPerSecond,
    required this.denominationId,
    required this.environment,
    required this.active,
    required this.width,
    this.overdriveActive = false,
  });

  final int autoLevel;
  final int rateMilliBillsPerSecond;
  final DenominationId denominationId;
  final WorkspaceEnvironmentDefinition environment;
  final bool active;
  final double width;
  final bool overdriveActive;

  @override
  State<AutoCounterMachine> createState() => _AutoCounterMachineState();
}

class _AutoCounterMachineState extends State<AutoCounterMachine>
    with SingleTickerProviderStateMixin {
  late final AnimationController _loop;

  @override
  void initState() {
    super.initState();
    _loop = AnimationController(vsync: this);
    _syncLoop();
  }

  @override
  void didUpdateWidget(covariant AutoCounterMachine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active ||
        oldWidget.autoLevel != widget.autoLevel ||
        oldWidget.rateMilliBillsPerSecond !=
            widget.rateMilliBillsPerSecond ||
        oldWidget.overdriveActive != widget.overdriveActive) {
      _syncLoop();
    }
  }

  void _syncLoop() {
    final shouldRun =
        widget.active && widget.autoLevel > 0 && widget.rateMilliBillsPerSecond > 0;
    if (!shouldRun) {
      _loop.stop();
      return;
    }
    // Cap visual cycles so high rates stay readable (not 1:1 with economy).
    final rate = widget.rateMilliBillsPerSecond / 1000.0;
    var cyclesPerSec = math.min(6.0, math.max(1.2, rate * 0.45));
    if (widget.overdriveActive) {
      cyclesPerSec = math.min(7.5, cyclesPerSec * 1.35);
    }
    final durationMs = (1000 / cyclesPerSec).round().clamp(140, 900);
    _loop.duration = Duration(milliseconds: durationMs);
    if (!_loop.isAnimating) {
      _loop.repeat();
    }
  }

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final level = widget.autoLevel.clamp(0, 6);
    final height = widget.width * _heightFactorFor(level);
    final rateLabel = MoneyFormatter.formatAutoRateMilliBillsPerSec(
      widget.rateMilliBillsPerSecond,
    );
    final denom = Denominations.byId(widget.denominationId);

    return Semantics(
      label: level <= 0
          ? 'Auto Counter off'
          : 'Auto Counter active at $rateLabel',
      child: IgnorePointer(
        child: SizedBox(
          width: widget.width,
          height: height,
          child: AnimatedBuilder(
            animation: _loop,
            builder: (context, _) {
              return CustomPaint(
                painter: AutoCounterMachinePainter(
                  level: level,
                  phase: level > 0 && widget.active ? _loop.value : 0,
                  active: widget.active && level > 0,
                  overdriveActive: widget.overdriveActive && widget.active,
                  theme: denom.theme,
                  housing: widget.environment.housingStyle,
                  displayLabel: denom.displayLabel,
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  double _heightFactorFor(int level) {
    switch (level) {
      case 0:
        return 0.72;
      case 1:
        return 0.78;
      case 2:
        return 0.82;
      case 3:
        return 0.88;
      case 4:
        return 0.94;
      case 5:
        return 1.0;
      default:
        return 1.08;
    }
  }
}

/// Paints a compact counting machine. One painter for all levels/styles.
class AutoCounterMachinePainter extends CustomPainter {
  AutoCounterMachinePainter({
    required this.level,
    required this.phase,
    required this.active,
    required this.theme,
    required this.housing,
    required this.displayLabel,
    this.overdriveActive = false,
  });

  final int level;
  final double phase;
  final bool active;
  final bool overdriveActive;
  final DenominationTheme theme;
  final MachineHousingStyle housing;
  final String displayLabel;

  @override
  void paint(Canvas canvas, Size size) {
    final body = _bodyColor();
    final edge = _edgeColor();
    final alpha = level <= 0 ? 0.35 : 1.0;

    final machineRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(size.width * 0.06, size.height * 0.08, size.width * 0.88,
          size.height * 0.78),
      Radius.circular(level >= 5 ? 8 : 6),
    );

    canvas.drawRRect(
      machineRect,
      Paint()..color = body.withValues(alpha: 0.92 * alpha),
    );
    canvas.drawRRect(
      machineRect,
      Paint()
        ..color = edge.withValues(alpha: 0.55 * alpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );

    if (level <= 0) {
      // Inactive silhouette only.
      _drawIdleSlot(canvas, size, alpha);
      return;
    }

    _drawInputTray(canvas, size);
    _drawRollers(canvas, size);
    _drawBillStrip(canvas, size);
    _drawOutputTray(canvas, size);
    _drawStatusLight(canvas, size);
    if (level >= 4) {
      _drawDisplay(canvas, size);
    }
    if (level >= 6) {
      _drawSecondOutput(canvas, size);
    }
  }

  Color _bodyColor() {
    switch (housing) {
      case MachineHousingStyle.compact:
        return const Color(0xFF8A7A68);
      case MachineHousingStyle.consumer:
        return const Color(0xFF7A8B7C);
      case MachineHousingStyle.professional:
        return const Color(0xFF6D8190);
      case MachineHousingStyle.institutional:
        return const Color(0xFF5C6A75);
      case MachineHousingStyle.industrial:
        return const Color(0xFF4E585E);
      case MachineHousingStyle.premium:
        return const Color(0xFF3A4046);
    }
  }

  Color _edgeColor() {
    switch (housing) {
      case MachineHousingStyle.compact:
        return const Color(0xFF6B5A48);
      case MachineHousingStyle.consumer:
        return const Color(0xFF5A6B5C);
      case MachineHousingStyle.professional:
        return const Color(0xFF4A5E6C);
      case MachineHousingStyle.institutional:
        return const Color(0xFF3E4A54);
      case MachineHousingStyle.industrial:
        return const Color(0xFF343C40);
      case MachineHousingStyle.premium:
        return const Color(0xFFC4A35A);
    }
  }

  void _drawIdleSlot(Canvas canvas, Size size, double alpha) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          size.width * 0.22,
          size.height * 0.35,
          size.width * 0.56,
          size.height * 0.12,
        ),
        const Radius.circular(3),
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.18 * alpha),
    );
  }

  void _drawInputTray(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          size.width * 0.14,
          size.height * 0.14,
          size.width * 0.34,
          size.height * 0.14,
        ),
        const Radius.circular(3),
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.2),
    );
  }

  void _drawRollers(Canvas canvas, Size size) {
    final cx = size.width * 0.52;
    final cy = size.height * 0.42;
    final r = size.width * 0.09;
    final paint = Paint()
      ..color = const Color(0xFF2A2A2A).withValues(alpha: 0.85);
    canvas.drawCircle(Offset(cx, cy), r, paint);
    if (level >= 6) {
      canvas.drawCircle(Offset(cx + r * 1.7, cy), r * 0.85, paint);
    }
    if (active) {
      final spoke = Paint()
        ..color = Colors.white.withValues(alpha: 0.35)
        ..strokeWidth = 1.5;
      final angle = phase * math.pi * 2;
      canvas.drawLine(
        Offset(cx + math.cos(angle) * r * 0.2, cy + math.sin(angle) * r * 0.2),
        Offset(cx + math.cos(angle) * r * 0.85, cy + math.sin(angle) * r * 0.85),
        spoke,
      );
    }
  }

  void _drawBillStrip(Canvas canvas, Size size) {
    if (!active && level < 2) return;
    final travel = active ? math.sin(phase * math.pi * 2) * 0.04 : 0.0;
    final rect = Rect.fromLTWH(
      size.width * (0.28 + travel),
      size.height * 0.36,
      size.width * 0.34,
      size.height * 0.1,
    );
    final fill = Paint()
      ..shader = LinearGradient(
        colors: [theme.fillTop, theme.fillBottom],
      ).createShader(rect);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(2)),
      fill,
    );
    final tp = TextPainter(
      text: TextSpan(
        text: displayLabel,
        style: TextStyle(
          color: theme.ink.withValues(alpha: 0.85),
          fontSize: size.width * 0.11,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: rect.width);
    tp.paint(
      canvas,
      Offset(
        rect.left + (rect.width - tp.width) / 2,
        rect.top + (rect.height - tp.height) / 2,
      ),
    );
  }

  void _drawOutputTray(Canvas canvas, Size size) {
    final pulseAmp = overdriveActive ? 0.55 : 0.45;
    final pulse = active
        ? 0.55 + pulseAmp * math.sin(phase * math.pi * 2)
        : 0.45;
    final thickness = size.height * (0.06 + level * 0.012) * pulse;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          size.width * 0.58,
          size.height * 0.62 - thickness,
          size.width * 0.28,
          thickness + size.height * 0.08,
        ),
        const Radius.circular(2),
      ),
      Paint()..color = theme.fillMid.withValues(alpha: 0.75),
    );
  }

  void _drawSecondOutput(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          size.width * 0.14,
          size.height * 0.62,
          size.width * 0.22,
          size.height * 0.12,
        ),
        const Radius.circular(2),
      ),
      Paint()..color = theme.fillBottom.withValues(alpha: 0.65),
    );
  }

  void _drawStatusLight(Canvas canvas, Size size) {
    final on = active;
    final color = !on
        ? const Color(0xFF666666).withValues(alpha: 0.5)
        : overdriveActive
            ? const Color(0xFFD4A017).withValues(alpha: 0.95)
            : const Color(0xFF3D9B45).withValues(alpha: 0.9);
    canvas.drawCircle(
      Offset(size.width * 0.82, size.height * 0.18),
      size.width * (overdriveActive ? 0.055 : 0.045),
      Paint()..color = color,
    );
  }

  void _drawDisplay(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(
      size.width * 0.18,
      size.height * 0.72,
      size.width * 0.36,
      size.height * 0.1,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(2)),
      Paint()..color = const Color(0xFF1A1A1A).withValues(alpha: 0.75),
    );
  }

  @override
  bool shouldRepaint(covariant AutoCounterMachinePainter oldDelegate) {
    return oldDelegate.level != level ||
        oldDelegate.phase != phase ||
        oldDelegate.active != active ||
        oldDelegate.overdriveActive != overdriveActive ||
        oldDelegate.housing != housing ||
        oldDelegate.displayLabel != displayLabel ||
        oldDelegate.theme.fillMid != theme.fillMid;
  }
}
