import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'contracts.dart';
import 'counting_feel.dart';
import 'money_counting_progress.dart';
import 'money_formatter.dart';

/// Compact HUD chip that opens Branch Contracts.
class ContractsStatusChip extends StatelessWidget {
  const ContractsStatusChip({
    super.key,
    required this.progress,
    required this.onTap,
    this.darkSurface = false,
  });

  final MoneyCountingProgress progress;
  final VoidCallback onTap;
  final bool darkSurface;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: progress,
      builder: (context, _) {
        final ready = progress.readyContractCount;
        final label = ready > 0
            ? 'Contracts · $ready ready'
            : 'Contracts';
        final ink = darkSurface
            ? const Color(0xFFE8E4D8)
            : const Color(0xFF1A3D14);
        return Semantics(
          button: true,
          label: '$label. Open Branch Contracts.',
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(12),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 40),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: ink.withValues(alpha: ready > 0 ? 0.14 : 0.08),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: ink.withValues(alpha: ready > 0 ? 0.28 : 0.14),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: ink,
                          letterSpacing: 0.1,
                        ),
                      ),
                    ),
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

/// Opens the Branch Contracts bottom sheet on the gameplay screen.
Future<void> showContractsSheet({
  required BuildContext context,
  required MoneyCountingProgress progress,
  required void Function(ContractClaimResult result) onClaimed,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (context) {
      return ContractsSheet(
        progress: progress,
        onClaimed: onClaimed,
      );
    },
  );
}

/// Contained Branch Contracts panel (exactly three cards).
class ContractsSheet extends StatelessWidget {
  const ContractsSheet({
    super.key,
    required this.progress,
    required this.onClaimed,
  });

  final MoneyCountingProgress progress;
  final void Function(ContractClaimResult result) onClaimed;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return ListenableBuilder(
      listenable: progress,
      builder: (context, _) {
        final contracts = progress.activeContracts;
        return Align(
          alignment: Alignment.bottomCenter,
          child: Material(
            color: const Color(0xFFF4F7F0),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.72,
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
                  const Padding(
                    padding: EdgeInsets.fromLTRB(20, 14, 20, 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Branch Contracts',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF1A3D14),
                        ),
                      ),
                    ),
                  ),
                  Flexible(
                    child: ListView.separated(
                      padding: EdgeInsets.fromLTRB(16, 4, 16, 12 + bottom),
                      shrinkWrap: true,
                      itemCount: contracts.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final contract = contracts[index];
                        return _ContractCard(
                          contract: contract,
                          onClaim: () {
                            final result = progress.claimContract(contract.id);
                            if (result.succeeded) {
                              onClaimed(result);
                            }
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ContractCard extends StatelessWidget {
  const _ContractCard({
    required this.contract,
    required this.onClaim,
  });

  final ActiveContract contract;
  final VoidCallback onClaim;

  @override
  Widget build(BuildContext context) {
    final ready = contract.isReadyToClaim;
    final progressLabel =
        '${contract.progress} / ${contract.target} ${ContractDefinition.progressUnitLabel(contract.type)}';
    final reward =
        MoneyFormatter.formatCentsCompact(contract.rewardCents);
    final semantic = '${contract.title} contract, $progressLabel, '
        'reward ${MoneyFormatter.formatCents(contract.rewardCents)}'
        '${ready ? ', ready to claim' : ''}';

    return Semantics(
      label: semantic,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: ready
                ? const Color(0xFF2F6B28).withValues(alpha: 0.45)
                : const Color(0xFF1A3D14).withValues(alpha: 0.1),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      contract.title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF1A3D14),
                      ),
                    ),
                  ),
                  Text(
                    ready ? 'Ready' : 'In progress',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: ready
                          ? const Color(0xFF2F6B28)
                          : const Color(0xFF1A3D14).withValues(alpha: 0.55),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                contract.objective,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFF1A3D14).withValues(alpha: 0.7),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                progressLabel,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF1A3D14),
                ),
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: contract.progressFraction,
                  minHeight: 5,
                  backgroundColor:
                      const Color(0xFF1A3D14).withValues(alpha: 0.08),
                  color: const Color(0xFF2F6B28).withValues(alpha: 0.85),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Text(
                    'Reward $reward',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF1A3D14),
                    ),
                  ),
                  const Spacer(),
                  if (ready)
                    Semantics(
                      button: true,
                      label: 'Claim ${contract.title} reward $reward',
                      child: FilledButton(
                        onPressed: () {
                          if (CountingFeel.hapticsEnabled) {
                            HapticFeedback.lightImpact();
                          }
                          onClaim();
                        },
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF2F6B28),
                          foregroundColor: Colors.white,
                          minimumSize: const Size(88, 40),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                        ),
                        child: const Text('Claim'),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
