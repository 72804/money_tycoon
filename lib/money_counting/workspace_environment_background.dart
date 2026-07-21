import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'workspace_environments.dart';

/// Lightweight branch workspace backdrop. Decorative only — no input.
class WorkspaceEnvironmentBackground extends StatelessWidget {
  const WorkspaceEnvironmentBackground({
    super.key,
    required this.environment,
    required this.reputationPoints,
  });

  final WorkspaceEnvironmentDefinition environment;
  final int reputationPoints;

  @override
  Widget build(BuildContext context) {
    final theme = environment.theme;
    return ExcludeSemantics(
      child: IgnorePointer(
        child: RepaintBoundary(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  theme.gradientTop,
                  theme.gradientMid,
                  theme.gradientBottom,
                ],
              ),
            ),
            child: CustomPaint(
              painter: WorkspaceEnvironmentPainter(
                environment: environment,
                reputationMarkers:
                    WorkspaceEnvironmentResolver.reputationMarkerCount(
                  reputationPoints,
                ),
              ),
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
  }
}

/// Draws restrained desk/room silhouettes for the active workspace.
class WorkspaceEnvironmentPainter extends CustomPainter {
  WorkspaceEnvironmentPainter({
    required this.environment,
    required this.reputationMarkers,
  });

  final WorkspaceEnvironmentDefinition environment;
  final int reputationMarkers;

  @override
  void paint(Canvas canvas, Size size) {
    final theme = environment.theme;
    final w = size.width;
    final h = size.height;

    // Desk / work surface across lower mid area (behind stack).
    final deskTop = h * 0.58;
    final deskRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.06, deskTop, w * 0.88, h * 0.22),
      const Radius.circular(10),
    );
    final deskPaint = Paint()..color = theme.surface.withValues(alpha: 0.55);
    canvas.drawRRect(deskRect, deskPaint);
    canvas.drawRRect(
      deskRect,
      Paint()
        ..color = theme.surfaceEdge.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );

    // Soft contact shadow under desk.
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.5, deskTop + h * 0.2),
        width: w * 0.72,
        height: h * 0.04,
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.08),
    );

    switch (environment.id) {
      case WorkspaceEnvironmentId.bedroomDesk:
        _drawLamp(canvas, Offset(w * 0.14, deskTop - h * 0.02), theme);
        _drawNotebook(canvas, Offset(w * 0.78, deskTop + h * 0.04), theme);
      case WorkspaceEnvironmentId.smallShopOffice:
        _drawShelf(canvas, Offset(w * 0.08, h * 0.18), theme, w * 0.22);
        _drawTray(canvas, Offset(w * 0.76, deskTop + h * 0.03), theme);
        _drawCalculator(canvas, Offset(w * 0.16, deskTop + h * 0.05), theme);
      case WorkspaceEnvironmentId.currencyExchange:
        _drawRateBoard(canvas, Offset(w * 0.5, h * 0.14), theme, w * 0.42);
        _drawGlassHint(canvas, Offset(w * 0.12, h * 0.22), theme, h * 0.28);
        _drawTray(canvas, Offset(w * 0.78, deskTop + h * 0.03), theme);
      case WorkspaceEnvironmentId.bankCountingRoom:
        _drawCamera(canvas, Offset(w * 0.86, h * 0.12), theme);
        _drawMetalTray(canvas, Offset(w * 0.14, deskTop + h * 0.04), theme);
        _drawMetalTray(canvas, Offset(w * 0.78, deskTop + h * 0.04), theme);
      case WorkspaceEnvironmentId.secureCashFacility:
        _drawDoor(canvas, Offset(w * 0.08, h * 0.16), theme, h * 0.34);
        _drawPanel(canvas, Offset(w * 0.82, h * 0.18), theme);
        _drawMetalTray(canvas, Offset(w * 0.72, deskTop + h * 0.03), theme);
      case WorkspaceEnvironmentId.privateVault:
        _drawVaultDoor(canvas, Offset(w * 0.5, h * 0.28), theme, w * 0.28);
        _drawGoldTrim(canvas, deskRect.outerRect, theme);
    }

    _drawReputationMarkers(
      canvas,
      Offset(w * 0.5, h * 0.08),
      theme,
      reputationMarkers,
      premium: reputationMarkers >= 4,
    );
  }

  void _drawLamp(Canvas canvas, Offset origin, WorkspaceEnvironmentTheme theme) {
    final paint = Paint()..color = theme.decoration.withValues(alpha: 0.35);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(origin.dx, origin.dy, 10, 36),
        const Radius.circular(3),
      ),
      paint,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(origin.dx + 5, origin.dy - 6),
        width: 28,
        height: 16,
      ),
      Paint()..color = theme.accent.withValues(alpha: 0.35),
    );
  }

  void _drawNotebook(
    Canvas canvas,
    Offset origin,
    WorkspaceEnvironmentTheme theme,
  ) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(origin.dx, origin.dy, 34, 26),
        const Radius.circular(3),
      ),
      Paint()..color = theme.decoration.withValues(alpha: 0.28),
    );
  }

  void _drawShelf(
    Canvas canvas,
    Offset origin,
    WorkspaceEnvironmentTheme theme,
    double width,
  ) {
    final paint = Paint()..color = theme.decoration.withValues(alpha: 0.22);
    for (var i = 0; i < 3; i++) {
      canvas.drawRect(
        Rect.fromLTWH(origin.dx, origin.dy + i * 18, width, 3),
        paint,
      );
    }
  }

  void _drawTray(
    Canvas canvas,
    Offset origin,
    WorkspaceEnvironmentTheme theme,
  ) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(origin.dx, origin.dy, 40, 18),
        const Radius.circular(3),
      ),
      Paint()..color = theme.accentMuted.withValues(alpha: 0.3),
    );
  }

  void _drawCalculator(
    Canvas canvas,
    Offset origin,
    WorkspaceEnvironmentTheme theme,
  ) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(origin.dx, origin.dy, 22, 28),
        const Radius.circular(3),
      ),
      Paint()..color = theme.decoration.withValues(alpha: 0.28),
    );
  }

  void _drawRateBoard(
    Canvas canvas,
    Offset center,
    WorkspaceEnvironmentTheme theme,
    double width,
  ) {
    final rect = Rect.fromCenter(
      center: center,
      width: width,
      height: 44,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(6)),
      Paint()..color = theme.decoration.withValues(alpha: 0.2),
    );
    final line = Paint()
      ..color = theme.accent.withValues(alpha: 0.25)
      ..strokeWidth = 2;
    for (var i = 0; i < 3; i++) {
      final y = rect.top + 12 + i * 10.0;
      canvas.drawLine(
        Offset(rect.left + 12, y),
        Offset(rect.right - 12, y),
        line,
      );
    }
  }

  void _drawGlassHint(
    Canvas canvas,
    Offset origin,
    WorkspaceEnvironmentTheme theme,
    double height,
  ) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(origin.dx, origin.dy, 8, height),
        const Radius.circular(2),
      ),
      Paint()..color = theme.accent.withValues(alpha: 0.18),
    );
  }

  void _drawCamera(
    Canvas canvas,
    Offset origin,
    WorkspaceEnvironmentTheme theme,
  ) {
    canvas.drawCircle(
      origin,
      8,
      Paint()..color = theme.decoration.withValues(alpha: 0.3),
    );
    canvas.drawCircle(
      origin,
      3.5,
      Paint()..color = theme.accent.withValues(alpha: 0.45),
    );
  }

  void _drawMetalTray(
    Canvas canvas,
    Offset origin,
    WorkspaceEnvironmentTheme theme,
  ) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(origin.dx, origin.dy, 44, 16),
        const Radius.circular(2),
      ),
      Paint()..color = theme.surfaceEdge.withValues(alpha: 0.4),
    );
  }

  void _drawDoor(
    Canvas canvas,
    Offset origin,
    WorkspaceEnvironmentTheme theme,
    double height,
  ) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(origin.dx, origin.dy, 36, height),
        const Radius.circular(4),
      ),
      Paint()..color = theme.decoration.withValues(alpha: 0.25),
    );
  }

  void _drawPanel(
    Canvas canvas,
    Offset origin,
    WorkspaceEnvironmentTheme theme,
  ) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(origin.dx, origin.dy, 48, 70),
        const Radius.circular(4),
      ),
      Paint()..color = theme.decoration.withValues(alpha: 0.22),
    );
  }

  void _drawVaultDoor(
    Canvas canvas,
    Offset center,
    WorkspaceEnvironmentTheme theme,
    double radius,
  ) {
    canvas.drawCircle(
      center,
      radius,
      Paint()..color = theme.decoration.withValues(alpha: 0.28),
    );
    canvas.drawCircle(
      center,
      radius * 0.55,
      Paint()
        ..color = theme.accent.withValues(alpha: 0.22)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
    canvas.drawCircle(
      center,
      radius * 0.18,
      Paint()..color = theme.accent.withValues(alpha: 0.35),
    );
  }

  void _drawGoldTrim(
    Canvas canvas,
    Rect desk,
    WorkspaceEnvironmentTheme theme,
  ) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(desk.deflate(4), const Radius.circular(8)),
      Paint()
        ..color = theme.accent.withValues(alpha: 0.22)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
  }

  void _drawReputationMarkers(
    Canvas canvas,
    Offset center,
    WorkspaceEnvironmentTheme theme,
    int count, {
    required bool premium,
  }) {
    if (count <= 0) return;
    final paint = Paint()
      ..color = theme.accent.withValues(alpha: premium ? 0.55 : 0.4);
    if (premium) {
      // Single premium emblem.
      final path = Path();
      final r = 10.0;
      for (var i = 0; i < 5; i++) {
        final a = -math.pi / 2 + i * 2 * math.pi / 5;
        final p = Offset(
          center.dx + math.cos(a) * r,
          center.dy + math.sin(a) * r,
        );
        if (i == 0) {
          path.moveTo(p.dx, p.dy);
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }
      path.close();
      canvas.drawPath(path, paint);
      return;
    }
    final span = (count - 1) * 16.0;
    var x = center.dx - span / 2;
    for (var i = 0; i < count; i++) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(x, center.dy), width: 12, height: 16),
          const Radius.circular(2),
        ),
        paint,
      );
      x += 16;
    }
  }

  @override
  bool shouldRepaint(covariant WorkspaceEnvironmentPainter oldDelegate) {
    return oldDelegate.environment.id != environment.id ||
        oldDelegate.reputationMarkers != reputationMarkers;
  }
}
