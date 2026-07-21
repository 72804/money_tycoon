import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'money_counting_progress.dart';
import 'money_formatter.dart';
import 'session_balance_metrics.dart';

/// Compact debug-only session balance panel (never shown in release).
class DebugBalancePanel extends StatefulWidget {
  const DebugBalancePanel({
    super.key,
    required this.progress,
    required this.metrics,
  });

  final MoneyCountingProgress progress;
  final SessionBalanceMetrics metrics;

  @override
  State<DebugBalancePanel> createState() => _DebugBalancePanelState();
}

class _DebugBalancePanelState extends State<DebugBalancePanel> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    if (!kDebugMode) return const SizedBox.shrink();

    return ListenableBuilder(
      listenable: widget.progress,
      builder: (context, _) {
        final m = widget.metrics;
        m.ensureStarted();
        final manualPerSwipe =
            SessionBalanceMetrics.manualEarningsPerSwipeCents(
          billsPerSwipe: widget.progress.billsPerSwipe,
          billValueCents: widget.progress.currentBillValueCents,
          earningsMultiplierBasisPoints:
              widget.progress.manualEarningsMultiplierBasisPoints,
        );
        final autoPerSec = SessionBalanceMetrics.autoEarningsPerSecondCents(
          rateMilliBillsPerSecond:
              widget.progress.autoRateMilliBillsPerSecond,
          billValueCents: widget.progress.currentBillValueCents,
          earningsMultiplierBasisPoints:
              widget.progress.manualEarningsMultiplierBasisPoints,
        );

        return Material(
          color: Colors.transparent,
          child: Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 220),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xFF1A3D14).withValues(alpha: 0.88),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InkWell(
                      onTap: () => setState(() => _expanded = !_expanded),
                      borderRadius: BorderRadius.circular(10),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Balance debug',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Icon(
                              _expanded
                                  ? Icons.expand_less
                                  : Icons.expand_more,
                              color: Colors.white70,
                              size: 18,
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_expanded)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                        child: DefaultTextStyle(
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 10,
                            height: 1.35,
                            fontWeight: FontWeight.w500,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Session ${m.formatDuration(m.elapsed)}'),
                              Text(
                                'Swipes ${m.manualSwipesCommitted} · '
                                'Manual bills ${m.manualBillsProcessed}',
                              ),
                              Text(
                                'Auto bills ${m.automaticBillsProcessed} · '
                                'Stacks ${m.stacksCompletedThisSession}',
                              ),
                              Text(
                                'Earned ${MoneyFormatter.formatCentsCompact(m.cashEarnedThisSessionCents)} · '
                                'Spent ${MoneyFormatter.formatCentsCompact(m.cashSpentThisSessionCents)}',
                              ),
                              Text(
                                'Manual/swipe ${MoneyFormatter.formatCents(manualPerSwipe)}',
                              ),
                              Text(
                                'Auto/sec ${MoneyFormatter.formatCents(autoPerSec)}',
                              ),
                              Text(
                                '\$5 unlock ${m.fiveUnlockedAt == null ? '—' : m.formatDuration(m.fiveUnlockedAt!)}',
                              ),
                              Text(
                                '\$10 unlock ${m.tenUnlockedAt == null ? '—' : m.formatDuration(m.tenUnlockedAt!)}',
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
