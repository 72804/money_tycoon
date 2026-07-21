import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'counting_feel.dart';
import 'denominations.dart';
import 'money_formatter.dart';
import 'offline_earnings.dart';

/// Contained welcome-back summary after offline Auto Counter earnings.
class WelcomeBackSheet extends StatelessWidget {
  const WelcomeBackSheet({
    super.key,
    required this.result,
    required this.onContinue,
  });

  final OfflineEarningsResult result;
  final VoidCallback onContinue;

  static Future<void> show({
    required BuildContext context,
    required OfflineEarningsResult result,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return WelcomeBackSheet(
          result: result,
          onContinue: () => Navigator.of(context).pop(),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final cash = MoneyFormatter.formatCentsCompact(result.cashEarnedCents);
    final away = OfflineEarningsCalculator.formatAwayDuration(
      result.awayDurationMs,
    );
    final awaySpoken = OfflineEarningsCalculator.formatAwayDurationSpoken(
      result.awayDurationMs,
    );
    final semantic =
        'Welcome back. Away for $awaySpoken. Earned $cash from '
        '${result.billsProcessed} automatically counted bills.';

    return Semantics(
      label: semantic,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Material(
          color: const Color(0xFFF4F7F0),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.78,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFF1A3D14).withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(20, 16, 20, 8 + bottom),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'Welcome back',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF1A3D14),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Away for $away',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color:
                                const Color(0xFF1A3D14).withValues(alpha: 0.7),
                          ),
                        ),
                        if (result.wasCapped) ...[
                          const SizedBox(height: 4),
                          Text(
                            'Auto Counter worked for the 2h offline limit',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF1A3D14)
                                  .withValues(alpha: 0.6),
                            ),
                          ),
                        ],
                        const SizedBox(height: 18),
                        Text(
                          '+$cash',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 36,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF1A3D14),
                            letterSpacing: 0.2,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Offline efficiency: 50%',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color:
                                const Color(0xFF1A3D14).withValues(alpha: 0.45),
                          ),
                        ),
                        const SizedBox(height: 16),
                        _row(
                          '${MoneyFormatter.formatCount(result.billsProcessed)} bills processed',
                        ),
                        if (result.stacksCompleted > 0)
                          _row(
                            '${result.stacksCompleted} stacks completed',
                          ),
                        if (result.denominationChanged)
                          _row(
                            '${Denominations.byId(result.startingDenominationId).displayLabel}'
                            ' → '
                            '${Denominations.byId(result.endingDenominationId).displayLabel}'
                            ' bills',
                          ),
                        if (result.newlyUnlocked.isNotEmpty)
                          _row(
                            'New denominations: ${_unlockList(result.newlyUnlocked)}',
                          ),
                        if (result.newlyReadyContractCount > 0)
                          _row(
                            result.newlyReadyContractCount == 1
                                ? '1 contract ready'
                                : '${result.newlyReadyContractCount} contracts ready',
                          ),
                        if (result.prestigeBecameEligible ||
                            result.prestigeEligibleAfter)
                          _row('Branch ready to expand'),
                        const SizedBox(height: 20),
                        Semantics(
                          button: true,
                          label: 'Continue to resume counting',
                          child: FilledButton(
                            onPressed: () {
                              if (CountingFeel.hapticsEnabled &&
                                  result.newlyUnlocked.isNotEmpty) {
                                HapticFeedback.lightImpact();
                              }
                              onContinue();
                            },
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF2F6B28),
                              foregroundColor: Colors.white,
                              minimumSize: const Size.fromHeight(48),
                            ),
                            child: const Text(
                              'Continue',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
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
  }

  static String _unlockList(List<DenominationId> ids) {
    final labels = [
      for (final id in ids) '${Denominations.byId(id).displayLabel} bills',
    ];
    if (labels.length == 1) return labels.first;
    if (labels.length == 2) return '${labels[0]} and ${labels[1]}';
    return '${labels.sublist(0, labels.length - 1).join(', ')}, and ${labels.last}';
  }

  Widget _row(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: const Color(0xFF1A3D14).withValues(alpha: 0.82),
        ),
      ),
    );
  }
}
