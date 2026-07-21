import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import 'counting_feel.dart';
import 'money_formatter.dart';
import 'prestige.dart';
import 'workspace_environments.dart';

/// Short non-blocking full-screen branch-opening transition (~1.1s).
class BranchOpeningOverlay extends StatefulWidget {
  const BranchOpeningOverlay({
    super.key,
    required this.result,
    required this.onCompleted,
  });

  final OpenNewBranchResult result;
  final VoidCallback onCompleted;

  static const totalDuration = Duration(milliseconds: 1100);

  @override
  State<BranchOpeningOverlay> createState() => _BranchOpeningOverlayState();
}

class _BranchOpeningOverlayState extends State<BranchOpeningOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _hapticFired = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: BranchOpeningOverlay.totalDuration,
    )..addListener(_onTick);
    _controller.forward().whenComplete(() {
      if (mounted) widget.onCompleted();
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final r = widget.result;
      final mult = MoneyFormatter.formatMultiplierBasisPoints(
        PrestigeDefinition.reputationEarningsMultiplierBasisPoints(
          r.reputationAfter,
        ),
      );
      final workspace = WorkspaceEnvironmentResolver.forBranch(
        r.branchNumberAfter,
      ).displayName;
      final message = 'Branch ${r.branchNumberBefore} complete. '
          'Plus ${r.reputationGained} Reputation. '
          'Branch ${r.branchNumberAfter} open. '
          '$workspace. '
          'Permanent earnings $mult.';
      SemanticsService.sendAnnouncement(
        View.of(context),
        message,
        TextDirection.ltr,
      );
    });
  }

  void _onTick() {
    // Phase 2 (~0.33–0.66): fire one haptic once.
    if (!_hapticFired && _controller.value >= 0.36) {
      _hapticFired = true;
      if (CountingFeel.hapticsEnabled) {
        HapticFeedback.mediumImpact();
      }
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onTick);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.result;
    final beforeMult = MoneyFormatter.formatMultiplierBasisPoints(
      PrestigeDefinition.reputationEarningsMultiplierBasisPoints(
        r.reputationBefore,
      ),
    );
    final afterMult = MoneyFormatter.formatMultiplierBasisPoints(
      PrestigeDefinition.reputationEarningsMultiplierBasisPoints(
        r.reputationAfter,
      ),
    );

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        // Phase 1: 0–0.33, Phase 2: 0.33–0.66, Phase 3: 0.66–1.0
        final phase1 = Curves.easeOut.transform((t / 0.33).clamp(0.0, 1.0));
        final phase2 = t < 0.33
            ? 0.0
            : Curves.easeOut.transform(((t - 0.33) / 0.33).clamp(0.0, 1.0));
        final phase3 = t < 0.66
            ? 0.0
            : Curves.easeOut.transform(((t - 0.66) / 0.34).clamp(0.0, 1.0));

        final dim = (0.55 * phase1 * (1.0 - phase3 * 0.85)).clamp(0.0, 0.55);
        String headline;
        String subtitle;
        if (t < 0.33) {
          headline = 'Branch ${r.branchNumberBefore} complete';
          subtitle = '';
        } else if (t < 0.66) {
          headline = '+${r.reputationGained} Reputation';
          subtitle = 'Permanent earnings $beforeMult → $afterMult';
        } else {
          final workspace = WorkspaceEnvironmentResolver.forBranch(
            r.branchNumberAfter,
          ).displayName;
          headline = 'Branch ${r.branchNumberAfter} open';
          subtitle = workspace;
        }

        final textOpacity = t < 0.66
            ? (t < 0.33 ? phase1 : phase2).clamp(0.0, 1.0)
            : (1.0 - phase3 * 0.15).clamp(0.0, 1.0);

        return IgnorePointer(
          child: Material(
            color: Colors.black.withValues(alpha: dim),
            child: Center(
              child: Opacity(
                opacity: textOpacity,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        headline,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          letterSpacing: 0.4,
                        ),
                      ),
                      if (subtitle.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          subtitle,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: Colors.white.withValues(alpha: 0.88),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
