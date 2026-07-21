import 'package:flutter/material.dart';

import 'money_counting_progress.dart';
import 'money_formatter.dart';
import 'overdrive.dart';

/// Compact Overdrive meter near the Auto Counter machine.
class OverdriveMeter extends StatelessWidget {
  const OverdriveMeter({
    super.key,
    required this.progress,
    this.darkSurface = false,
  });

  final MoneyCountingProgress progress;
  final bool darkSurface;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: progress,
      builder: (context, _) {
        if (!progress.isOverdriveAvailable) {
          return const SizedBox.shrink();
        }

        final ink = darkSurface
            ? const Color(0xFFE8E4D8)
            : const Color(0xFF1A3D14);
        final accent = darkSurface
            ? const Color(0xFFC4A35A)
            : const Color(0xFF2F6B28);
        final active = progress.isOverdriveActive;
        final snap = progress.overdriveSnapshot;

        final semantic = active
            ? 'Overdrive active, '
                '${MoneyFormatter.formatOverdriveRemainingMs(snap.remainingActiveMs)} '
                'remaining, Auto Counter doubled.'
            : 'Overdrive charging, ${snap.charge} of '
                '${OverdriveDefinition.maxCharge}.';

        return Semantics(
          label: semantic,
          child: IgnorePointer(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 118),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: (active ? accent : ink).withValues(
                    alpha: active ? 0.22 : 0.1,
                  ),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: (active ? accent : ink).withValues(
                      alpha: active ? 0.55 : 0.22,
                    ),
                    width: active ? 1.4 : 1,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        active ? 'OVERDRIVE · ACTIVE' : 'OVERDRIVE',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.4,
                          color: active ? accent : ink,
                        ),
                      ),
                      const SizedBox(height: 3),
                      if (active) ...[
                        Text(
                          MoneyFormatter.formatOverdriveRemainingMs(
                            snap.remainingActiveMs,
                          ),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: ink,
                          ),
                        ),
                        Text(
                          'AUTO ${MoneyFormatter.formatAutoRateMilliBillsPerSec(snap.effectiveRateMilliBillsPerSecond)}',
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w600,
                            color: ink.withValues(alpha: 0.75),
                          ),
                        ),
                      ] else ...[
                        Text(
                          '${snap.charge} / ${OverdriveDefinition.maxCharge}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: ink,
                          ),
                        ),
                        const SizedBox(height: 4),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                            value: snap.charge / OverdriveDefinition.maxCharge,
                            minHeight: 4,
                            backgroundColor: ink.withValues(alpha: 0.12),
                            color: accent.withValues(alpha: 0.85),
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
