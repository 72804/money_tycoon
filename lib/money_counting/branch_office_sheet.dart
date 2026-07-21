import 'package:flutter/material.dart';

import 'denominations.dart';
import 'money_counting_progress.dart';
import 'money_formatter.dart';
import 'prestige.dart';
import 'workspace_environments.dart';

/// Compact HUD control showing branch number, Reputation, and multiplier.
class BranchStatusChip extends StatelessWidget {
  const BranchStatusChip({
    super.key,
    required this.progress,
    required this.onTap,
  });

  final MoneyCountingProgress progress;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: progress,
      builder: (context, _) {
        final multiplier = MoneyFormatter.formatMultiplierBasisPoints(
          progress.reputationEarningsMultiplierBasisPoints,
        );
        final workspace = WorkspaceEnvironmentResolver.forBranch(
          progress.branchNumber,
        );
        final label =
            'Branch ${progress.branchNumber} · Rep ${progress.reputationPoints} · $multiplier';
        final ink = workspace.id == WorkspaceEnvironmentId.privateVault
            ? const Color(0xFFE8E4D8)
            : const Color(0xFF1A3D14);
        return Semantics(
          button: true,
          label:
              '$label. Workspace: ${workspace.displayName}. Open Branch Office.',
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(12),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: ink.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: ink.withValues(alpha: 0.14),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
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
                          const SizedBox(height: 2),
                          Text(
                            'Branch ${progress.branchNumber} · ${workspace.displayName}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: ink.withValues(alpha: 0.7),
                              letterSpacing: 0.1,
                            ),
                          ),
                        ],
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

/// Opens the Branch Office bottom sheet. Returns prestige result if opened.
Future<OpenNewBranchResult?> showBranchOfficeSheet({
  required BuildContext context,
  required MoneyCountingProgress progress,
}) {
  return showModalBottomSheet<OpenNewBranchResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (context) => BranchOfficeSheet(progress: progress),
  );
}

/// Player-facing Branch Office panel.
class BranchOfficeSheet extends StatefulWidget {
  const BranchOfficeSheet({super.key, required this.progress});

  final MoneyCountingProgress progress;

  @override
  State<BranchOfficeSheet> createState() => _BranchOfficeSheetState();
}

class _BranchOfficeSheetState extends State<BranchOfficeSheet> {
  bool _processing = false;
  bool _historyExpanded = false;

  Future<void> _onPrimaryPressed() async {
    if (_processing) return;
    final preview = widget.progress.prestigePreview;
    if (!preview.isEligible) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        final gain = preview.reputationPointsToGain;
        final nextMult = MoneyFormatter.formatMultiplierBasisPoints(
          preview.nextPermanentMultiplierBasisPoints,
        );
        return AlertDialog(
          title: Text('Open Branch ${preview.nextBranchNumber}?'),
          content: Text(
            'Gain +$gain Reputation and increase permanent earnings to $nextMult.\n\n'
            'Cash, denominations, normal upgrades, Auto Counter, and current '
            'branch progress will reset.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Open New Branch'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;

    setState(() => _processing = true);
    final result = widget.progress.openNewBranch();
    if (!mounted) return;

    if (result.succeeded) {
      Navigator.of(context).pop(result);
      return;
    }

    setState(() => _processing = false);
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(
          result.outcome == OpenNewBranchOutcome.alreadyProcessing
              ? 'Opening already in progress'
              : 'Branch is no longer ready',
        ),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(milliseconds: 1400),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.88;

    return ListenableBuilder(
      listenable: widget.progress,
      builder: (context, _) {
        final preview = widget.progress.prestigePreview;
        final history = widget.progress.branchHistoryNewestFirst;

        return Semantics(
          namesRoute: true,
          label: 'Branch Office',
          child: Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              height: maxHeight,
              width: double.infinity,
              child: Material(
                color: const Color(0xFFF3F7EF),
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(20)),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 8),
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: const Color(0xFF1A3D14).withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
                      child: Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Branch Office',
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF1A3D14),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Close',
                            onPressed: () => Navigator.pop(context),
                            icon: const Icon(Icons.close_rounded),
                            color: const Color(0xFF1A3D14),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                        children: [
                          _PermanentStatusSection(progress: widget.progress),
                          const SizedBox(height: 16),
                          _BranchProgressSection(
                            progress: widget.progress,
                            preview: preview,
                          ),
                          const SizedBox(height: 16),
                          PrestigePreviewCard(preview: preview),
                          const SizedBox(height: 16),
                          const _ResetExplainer(),
                          const SizedBox(height: 16),
                          BranchHistorySection(
                            entries: history,
                            expanded: _historyExpanded,
                            onToggleExpand: () {
                              setState(
                                () => _historyExpanded = !_historyExpanded,
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                    SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                        child: _PrimaryPrestigeAction(
                          preview: preview,
                          processing: _processing,
                          onPressed: _onPrimaryPressed,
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

class _PermanentStatusSection extends StatelessWidget {
  const _PermanentStatusSection({required this.progress});

  final MoneyCountingProgress progress;

  @override
  Widget build(BuildContext context) {
    final mult = MoneyFormatter.formatMultiplierBasisPoints(
      progress.reputationEarningsMultiplierBasisPoints,
    );
    final bonusPct = progress.reputationPoints * 25;
    final workspace = WorkspaceEnvironmentResolver.forBranch(
      progress.branchNumber,
    );
    return _SectionCard(
      title: 'Permanent status',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _kv('Branch', '${progress.branchNumber}'),
          _kv('Current workspace', workspace.displayName),
          _kv('Reputation', '${progress.reputationPoints}'),
          _kv('Permanent earnings bonus', '+$bonusPct%'),
          _kv('Total permanent multiplier', mult),
          _kv(
            'All-time earnings',
            MoneyFormatter.formatCentsCompact(progress.allTimeCashEarnedCents),
          ),
          _kv('Branches opened', '${progress.totalBranchesOpened}'),
        ],
      ),
    );
  }
}

class _BranchProgressSection extends StatelessWidget {
  const _BranchProgressSection({
    required this.progress,
    required this.preview,
  });

  final MoneyCountingProgress progress;
  final PrestigePreview preview;

  @override
  Widget build(BuildContext context) {
    final earned = preview.currentBranchLifetimeCashEarnedCents;
    final required = preview.requiredBranchLifetimeCashEarnedCents;
    final cashDone = earned >= required;
    final denomDone = preview.hundredDenominationUnlocked;
    final barValue = (earned / required).clamp(0.0, 1.0);
    final earnedLabel = MoneyFormatter.formatCentsCompact(earned);
    final reqLabel = MoneyFormatter.formatCentsCompact(required);
    final gain = PrestigeDefinition.reputationGainedFromBranchEarnings(earned);
    final nextThreshold =
        PrestigeDefinition.nextReputationThresholdCents(earned);
    final nextLabel = MoneyFormatter.formatCentsCompact(nextThreshold);
    final highest = Denominations.byId(
      Denominations.highestUnlockedByLifetime(earned),
    ).displayLabel;

    return _SectionCard(
      title: 'This branch',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PrestigeRequirementRow(
            done: cashDone,
            label: 'Earn $reqLabel this branch',
            detail: '$earnedLabel / $reqLabel',
          ),
          const SizedBox(height: 8),
          PrestigeRequirementRow(
            done: denomDone,
            label: 'Unlock \$100 bills',
            detail: denomDone
                ? 'Unlocked'
                : 'Highest unlocked: $highest · Reach \$100 bills',
          ),
          const SizedBox(height: 12),
          Semantics(
            label: 'Branch earnings progress $earnedLabel of $reqLabel',
            value: '${(barValue * 100).round()} percent',
            child: ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: barValue,
                minHeight: 6,
                backgroundColor:
                    const Color(0xFF1A3D14).withValues(alpha: 0.08),
                color: const Color(0xFF2F6B28),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            preview.isEligible
                ? (gain > 0
                    ? '$earnedLabel earned · +$gain Reputation'
                    : 'Branch ready to expand')
                : (!cashDone
                    ? '$earnedLabel / $reqLabel branch earnings'
                    : 'Highest unlocked: $highest · Reach \$100 bills'),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF1A3D14).withValues(alpha: 0.7),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            cashDone
                ? 'Open now for +$gain Reputation · Next at $nextLabel'
                : 'First Reputation at $reqLabel',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: const Color(0xFF1A3D14).withValues(alpha: 0.55),
            ),
          ),
        ],
      ),
    );
  }
}

/// One eligibility checklist row (not color-only).
class PrestigeRequirementRow extends StatelessWidget {
  const PrestigeRequirementRow({
    super.key,
    required this.done,
    required this.label,
    required this.detail,
  });

  final bool done;
  final String label;
  final String detail;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: done ? 'Completed: $label. $detail' : 'Incomplete: $label. $detail',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            done ? '✓' : '○',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: done
                  ? const Color(0xFF2F6B28)
                  : const Color(0xFF1A3D14).withValues(alpha: 0.45),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: done
                        ? const Color(0xFF1A3D14)
                        : const Color(0xFF1A3D14).withValues(alpha: 0.75),
                  ),
                ),
                Text(
                  detail,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF1A3D14).withValues(alpha: 0.55),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Prestige reward preview card.
class PrestigePreviewCard extends StatelessWidget {
  const PrestigePreviewCard({super.key, required this.preview});

  final PrestigePreview preview;

  @override
  Widget build(BuildContext context) {
    final current = MoneyFormatter.formatMultiplierBasisPoints(
      preview.currentPermanentMultiplierBasisPoints,
    );
    final next = MoneyFormatter.formatMultiplierBasisPoints(
      preview.nextPermanentMultiplierBasisPoints,
    );
    return _SectionCard(
      title: 'Next branch',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Open Branch ${preview.nextBranchNumber}',
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: Color(0xFF1A3D14),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            preview.isEligible
                ? 'Gain +${preview.reputationPointsToGain} Reputation'
                : 'Reputation gain preview unlocks when eligible',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF1A3D14).withValues(alpha: 0.75),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            preview.isEligible
                ? 'Permanent earnings: $current → $next'
                : 'Current permanent earnings: $current',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF2F6B28).withValues(alpha: 0.9),
            ),
          ),
        ],
      ),
    );
  }
}

class _ResetExplainer extends StatelessWidget {
  const _ResetExplainer();

  @override
  Widget build(BuildContext context) {
    return const _SectionCard(
      title: 'What happens',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Resets',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: Color(0xFF8A3A2A),
            ),
          ),
          SizedBox(height: 4),
          Text(
            'Spendable cash · Current stack · Denominations · '
            'Bills per Swipe · Bill Earnings · Stack Bonus · '
            'Auto Counter · Current Branch Contracts · '
            'Current branch earnings',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              height: 1.35,
              color: Color(0xFF1A3D14),
            ),
          ),
          SizedBox(height: 10),
          Text(
            'Permanent',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: Color(0xFF2F6B28),
            ),
          ),
          SizedBox(height: 4),
          Text(
            'Reputation · Permanent earnings bonus · Branch number · '
            'All-time earnings · All-time completed stacks · Branch history',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              height: 1.35,
              color: Color(0xFF1A3D14),
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact branch-history list (newest first).
class BranchHistorySection extends StatelessWidget {
  const BranchHistorySection({
    super.key,
    required this.entries,
    required this.expanded,
    required this.onToggleExpand,
  });

  final List<BranchHistoryEntry> entries;
  final bool expanded;
  final VoidCallback onToggleExpand;

  @override
  Widget build(BuildContext context) {
    final visible = expanded ? entries : entries.take(3).toList();
    return _SectionCard(
      title: 'Branch History',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (entries.isEmpty)
            Text(
              'Your completed branches will appear here.',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF1A3D14).withValues(alpha: 0.55),
              ),
            )
          else ...[
            for (var i = 0; i < visible.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              _HistoryRow(entry: visible[i]),
            ],
            if (entries.length > 3) ...[
              const SizedBox(height: 8),
              TextButton(
                onPressed: onToggleExpand,
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFF2F6B28),
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(44, 36),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(expanded ? 'Show less' : 'View all'),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({required this.entry});

  final BranchHistoryEntry entry;

  @override
  Widget build(BuildContext context) {
    final earned =
        MoneyFormatter.formatCentsCompact(entry.branchEarningsCents);
    final date = DateTime.fromMillisecondsSinceEpoch(
      entry.openedAtUtcMs,
      isUtc: true,
    ).toLocal();
    final dateLabel =
        '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    return Semantics(
      label:
          'Branch ${entry.completedBranchNumber} to ${entry.newBranchNumber}. '
          'Plus ${entry.reputationGained} Reputation. '
          '$earned earned. ${entry.branchCompletedStacks} stacks.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Branch ${entry.completedBranchNumber} → ${entry.newBranchNumber}',
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: Color(0xFF1A3D14),
            ),
          ),
          Text(
            '+${entry.reputationGained} Rep · $earned earned · '
            '${entry.branchCompletedStacks} stacks · $dateLabel',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: const Color(0xFF1A3D14).withValues(alpha: 0.6),
            ),
          ),
        ],
      ),
    );
  }
}

class _PrimaryPrestigeAction extends StatelessWidget {
  const _PrimaryPrestigeAction({
    required this.preview,
    required this.processing,
    required this.onPressed,
  });

  final PrestigePreview preview;
  final bool processing;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final enabled = preview.isEligible && !processing;
    final label = processing
        ? 'Opening Branch…'
        : preview.isEligible
            ? 'Open Branch ${preview.nextBranchNumber} · '
                'Gain +${preview.reputationPointsToGain} Rep'
            : 'Branch not ready';

    return Semantics(
      button: true,
      enabled: enabled,
      label: preview.isEligible
          ? 'Open Branch ${preview.nextBranchNumber}. '
              'Gain ${preview.reputationPointsToGain} Reputation. '
              'This resets current branch cash, upgrades, denominations, '
              'and Auto Counter.'
          : 'Branch not ready. Complete eligibility requirements first.',
      child: SizedBox(
        width: double.infinity,
        height: 48,
        child: FilledButton(
          onPressed: enabled ? onPressed : null,
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF2F6B28),
            foregroundColor: Colors.white,
            disabledBackgroundColor:
                const Color(0xFF1A3D14).withValues(alpha: 0.12),
            disabledForegroundColor:
                const Color(0xFF1A3D14).withValues(alpha: 0.45),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xFF1A3D14).withValues(alpha: 0.1),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: Color(0xFF1A3D14),
                letterSpacing: 0.2,
              ),
            ),
            const SizedBox(height: 8),
            child,
          ],
        ),
      ),
    );
  }
}

Widget _kv(String key, String value) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            key,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: const Color(0xFF1A3D14).withValues(alpha: 0.6),
            ),
          ),
        ),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1A3D14),
            ),
          ),
        ),
      ],
    ),
  );
}
