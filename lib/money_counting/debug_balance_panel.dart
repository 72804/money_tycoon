import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'money_counting_progress.dart';
import 'money_formatter.dart';
import 'offline_earnings.dart';
import 'session_balance_metrics.dart';

/// Compact debug-only session balance panel (never shown in release).
///
/// Read-only prestige values only — production Branch Office executes prestige.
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
        final p = widget.progress;
        m.ensureStarted();
        final preview = p.prestigePreview;
        final reputationBps = p.reputationEarningsMultiplierBasisPoints;
        final manualPerSwipe =
            SessionBalanceMetrics.manualEarningsPerSwipeCents(
          billsPerSwipe: p.billsPerSwipe,
          billValueCents: p.currentBillValueCents,
          earningsMultiplierBasisPoints:
              p.manualEarningsMultiplierBasisPoints,
          reputationMultiplierBasisPoints: reputationBps,
        );
        final autoPerSec = SessionBalanceMetrics.autoEarningsPerSecondCents(
          rateMilliBillsPerSecond: p.effectiveAutoRateMilliBillsPerSecond,
          billValueCents: p.currentBillValueCents,
          earningsMultiplierBasisPoints:
              p.manualEarningsMultiplierBasisPoints,
          reputationMultiplierBasisPoints: reputationBps,
        );
        final multiplierLabel =
            MoneyFormatter.formatMultiplierBasisPoints(reputationBps);

        return Material(
          color: Colors.transparent,
          child: Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 240),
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
                                'Session earned ${MoneyFormatter.formatCentsCompact(m.cashEarnedThisSessionCents)}',
                              ),
                              Text(
                                'Branch ${p.branchNumber} earned '
                                '${MoneyFormatter.formatCentsCompact(p.branchLifetimeCashEarnedCents)}',
                              ),
                              Text(
                                'All-time ${MoneyFormatter.formatCentsCompact(p.allTimeCashEarnedCents)}',
                              ),
                              Text(
                                'Rep ${p.reputationPoints} · $multiplierLabel',
                              ),
                              Text(
                                'History ${p.branchHistory.length} entries',
                              ),
                              Text(
                                'Swipes ${m.manualSwipesCommitted} · '
                                'Manual bills ${m.manualBillsProcessed}',
                              ),
                              Text(
                                'Auto bills ${m.automaticBillsProcessed} · '
                                'Stacks ${m.stacksCompletedThisSession}',
                              ),
                              Text(
                                'Manual/swipe ${MoneyFormatter.formatCents(manualPerSwipe)}',
                              ),
                              Text(
                                'Auto/sec ${MoneyFormatter.formatCents(autoPerSec)}',
                              ),
                              Text(
                                p.isOverdriveActive
                                    ? 'Overdrive ACTIVE '
                                        '${MoneyFormatter.formatOverdriveRemainingMs(p.overdriveRemainingActiveMs)}'
                                    : 'Overdrive charge ${p.overdriveCharge}/1000',
                              ),
                              Text(
                                'Overdrive activations ${m.overdriveActivationsThisSession}',
                              ),
                              Text(
                                'Contracts ready ${p.readyContractCount} · '
                                'claims ${m.contractClaimsThisSession}',
                              ),
                              Text(
                                'Contract cash ${MoneyFormatter.formatCentsCompact(m.contractCashEarnedThisSessionCents)}',
                              ),
                              Text(
                                'Offline returns ${m.offlineReturnsThisSession}',
                              ),
                              if (m.lastOfflineBills > 0)
                                Text(
                                  'Last offline ${m.lastOfflineBills} bills · '
                                  '${MoneyFormatter.formatCentsCompact(m.lastOfflineEarningsCents)} · '
                                  '${m.lastOfflineStacks} stacks',
                                ),
                              if (m.lastOfflineAwayDurationMs > 0)
                                Text(
                                  'Last away ${OfflineEarningsCalculator.formatAwayDuration(m.lastOfflineAwayDurationMs)}'
                                  '${m.lastOfflineCreditedDurationMs != m.lastOfflineAwayDurationMs ? ' (credited ${OfflineEarningsCalculator.formatAwayDuration(m.lastOfflineCreditedDurationMs)})' : ''}',
                                ),
                              const SizedBox(height: 6),
                              const Text(
                                'Prestige (read-only)',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                'Need ${MoneyFormatter.formatCentsCompact(preview.requiredBranchLifetimeCashEarnedCents)} '
                                '+ \$100 unlocked',
                              ),
                              Text(
                                preview.isEligible
                                    ? 'Eligible · +${preview.reputationPointsToGain} Rep'
                                    : 'Not eligible'
                                        '${preview.missingCashCents > 0 ? ' · need ${MoneyFormatter.formatCentsCompact(preview.missingCashCents)} more' : ''}',
                              ),
                              const Text(
                                'Use Branch chip → Branch Office to open.',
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
