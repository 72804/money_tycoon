import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'counting_feel.dart';
import 'denominations.dart';
import 'money_counting_progress.dart';
import 'money_formatter.dart';

/// Compact denomination control + progress toward the next unlock.
class DenominationSelectorBar extends StatelessWidget {
  const DenominationSelectorBar({
    super.key,
    required this.progress,
  });

  final MoneyCountingProgress progress;

  @override
  Widget build(BuildContext context) {
    final current = Denominations.byId(progress.currentStackDenominationId);
    final selected = Denominations.byId(progress.selectedDenominationId);
    final nextLocked = Denominations.nextLocked(progress.branchLifetimeCashEarnedCents);
    final nextStackDiffers =
        progress.selectedDenominationId != progress.currentStackDenominationId;

    return Column(
      children: [
        Semantics(
          button: true,
          label:
              'Current stack denomination, ${current.displayLabel.replaceFirst(r'$', '')} dollars. '
              'Open denomination selector.',
          child: InkWell(
            onTap: () => _openSelector(context),
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: const Color(0xFF1A3D14).withValues(alpha: 0.14),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${current.displayLabel} bills',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF1A3D14),
                    ),
                  ),
                  if (nextStackDiffers) ...[
                    const SizedBox(width: 8),
                    Text(
                      'Next: ${selected.displayLabel}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF2F6B28).withValues(alpha: 0.9),
                      ),
                    ),
                  ],
                  const SizedBox(width: 4),
                  Icon(
                    Icons.expand_more_rounded,
                    size: 18,
                    color: const Color(0xFF1A3D14).withValues(alpha: 0.55),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        DenominationProgressIndicator(
          branchEarningsCents: progress.branchLifetimeCashEarnedCents,
          nextLocked: nextLocked,
        ),
      ],
    );
  }

  Future<void> _openSelector(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFFF3F7EF),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: DenominationSelectorSheet(progress: progress),
          ),
        );
      },
    );
  }
}

/// Progress toward the next locked denomination (current-branch earnings).
class DenominationProgressIndicator extends StatelessWidget {
  const DenominationProgressIndicator({
    super.key,
    required this.branchEarningsCents,
    required this.nextLocked,
  });

  final int branchEarningsCents;
  final DenominationDefinition? nextLocked;

  @override
  Widget build(BuildContext context) {
    if (nextLocked == null) {
      return Text(
        'All denominations unlocked',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: const Color(0xFF1A3D14).withValues(alpha: 0.5),
        ),
      );
    }

    final req = nextLocked!.unlockLifetimeCashCents;
    final progress = (branchEarningsCents / req).clamp(0.0, 1.0);
    final currentLabel = MoneyFormatter.formatCentsCompact(branchEarningsCents);
    final reqLabel = MoneyFormatter.formatCentsCompact(req);

    return Semantics(
      label:
          'Progress toward ${nextLocked!.displayLabel} bills: '
          '$currentLabel of $reqLabel this branch.',
      child: Column(
        children: [
          Text(
            'Next ${nextLocked!.displayLabel} · $currentLabel / $reqLabel this branch',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF1A3D14).withValues(alpha: 0.55),
            ),
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 4,
              backgroundColor: const Color(0xFF1A3D14).withValues(alpha: 0.08),
              color: const Color(0xFF2F6B28).withValues(alpha: 0.7),
            ),
          ),
        ],
      ),
    );
  }
}

/// Bottom-sheet list of denominations.
class DenominationSelectorSheet extends StatelessWidget {
  const DenominationSelectorSheet({
    super.key,
    required this.progress,
  });

  final MoneyCountingProgress progress;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: progress,
      builder: (context, _) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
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
            const SizedBox(height: 12),
            const Text(
              'Denominations',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: Color(0xFF1A3D14),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Changes apply to the next stack unless the current stack is untouched.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF1A3D14).withValues(alpha: 0.55),
              ),
            ),
            const SizedBox(height: 12),
            for (final def in Denominations.ordered)
              _DenominationOption(
                definition: def,
                progress: progress,
                onSelect: () {
                  final ok = progress.selectDenomination(def.id);
                  if (ok && context.mounted) {
                    Navigator.pop(context);
                  }
                },
              ),
          ],
        );
      },
    );
  }
}

class _DenominationOption extends StatelessWidget {
  const _DenominationOption({
    required this.definition,
    required this.progress,
    required this.onSelect,
  });

  final DenominationDefinition definition;
  final MoneyCountingProgress progress;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final unlocked = progress.isDenominationUnlocked(definition.id);
    final isCurrent = progress.currentStackDenominationId == definition.id;
    final isSelected = progress.selectedDenominationId == definition.id;
    final req = MoneyFormatter.formatCentsCompact(
      definition.unlockLifetimeCashCents,
    );

    String status;
    String semantic;
    if (!unlocked) {
      status = 'Unlock at $req this branch';
      semantic =
          '${definition.displayLabel} bills locked. Unlock at $req branch earnings.';
    } else if (isCurrent && isSelected) {
      status = 'Current stack';
      semantic =
          'Current stack denomination, ${definition.displayLabel} bills.';
    } else if (isSelected && !isCurrent) {
      status = 'Next stack';
      semantic =
          'Selected ${definition.displayLabel} bills for the next stack.';
    } else if (isCurrent && !isSelected) {
      status = 'Current stack';
      semantic =
          'Current stack denomination, ${definition.displayLabel} bills.';
    } else {
      status = 'Available';
      semantic =
          'Select ${definition.displayLabel} bills for the next stack.';
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        button: unlocked,
        enabled: unlocked,
        label: semantic,
        child: Material(
          color: Colors.white.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            onTap: unlocked ? onSelect : null,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isSelected
                      ? const Color(0xFF2F6B28).withValues(alpha: 0.55)
                      : const Color(0xFF1A3D14).withValues(alpha: 0.12),
                  width: isSelected ? 1.5 : 1,
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 28,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: definition.theme.fillMid.withValues(alpha: 0.9),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: definition.theme.border),
                    ),
                    child: Text(
                      definition.displayLabel,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                        color: definition.theme.ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${definition.displayLabel} bills',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: unlocked
                                ? const Color(0xFF1A3D14)
                                : const Color(0xFF1A3D14).withValues(alpha: 0.4),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          status,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: !unlocked
                                ? const Color(0xFF8A3A2A).withValues(alpha: 0.85)
                                : isSelected
                                    ? const Color(0xFF2F6B28)
                                    : const Color(0xFF1A3D14)
                                        .withValues(alpha: 0.55),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!unlocked)
                    Icon(
                      Icons.lock_outline_rounded,
                      size: 18,
                      color: const Color(0xFF1A3D14).withValues(alpha: 0.35),
                    )
                  else if (isSelected)
                    const Icon(
                      Icons.check_circle_rounded,
                      size: 20,
                      color: Color(0xFF2F6B28),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Queued non-blocking denomination unlock banners.
class DenominationUnlockBannerHost extends StatefulWidget {
  const DenominationUnlockBannerHost({
    super.key,
    required this.progress,
    this.onUnlockedSideEffect,
  });

  final MoneyCountingProgress progress;
  final void Function(List<DenominationId> ids)? onUnlockedSideEffect;

  @override
  State<DenominationUnlockBannerHost> createState() =>
      DenominationUnlockBannerHostState();
}

class DenominationUnlockBannerHostState
    extends State<DenominationUnlockBannerHost> {
  final List<DenominationId> _queue = [];
  DenominationId? _showing;

  @override
  void initState() {
    super.initState();
    widget.progress.onDenominationsUnlocked = _onUnlocked;
  }

  @override
  void didUpdateWidget(covariant DenominationUnlockBannerHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.progress != widget.progress) {
      oldWidget.progress.onDenominationsUnlocked = null;
      widget.progress.onDenominationsUnlocked = _onUnlocked;
    }
  }

  @override
  void dispose() {
    widget.progress.onDenominationsUnlocked = null;
    super.dispose();
  }

  void _onUnlocked(List<DenominationId> ids) {
    enqueueUnlocked(ids, playHaptic: true);
  }

  /// Queues unlock banners (used after welcome-back summary dismissal).
  void enqueueUnlocked(
    List<DenominationId> ids, {
    bool playHaptic = true,
  }) {
    if (ids.isEmpty) return;
    widget.onUnlockedSideEffect?.call(ids);
    setState(() {
      _queue.addAll(ids);
      _queue.sort(
        (a, b) => Denominations.byId(a)
            .sortOrder
            .compareTo(Denominations.byId(b).sortOrder),
      );
    });
    _showNext(playHaptic: playHaptic);
  }

  void _showNext({bool playHaptic = true}) {
    if (_showing != null || _queue.isEmpty) return;
    setState(() => _showing = _queue.removeAt(0));
    if (playHaptic && CountingFeel.hapticsEnabled) {
      HapticFeedback.lightImpact();
    }
  }

  void _onBannerDone() {
    setState(() => _showing = null);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _showNext(playHaptic: false);
    });
  }

  /// Clears pending/showing unlock banners (e.g. after Reset Progress).
  void clearQueue() {
    setState(() {
      _queue.clear();
      _showing = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final id = _showing;
    if (id == null) return const SizedBox.shrink();
    final label = Denominations.byId(id).displayLabel;
    return DenominationUnlockBanner(
      key: ValueKey('unlock-$id'),
      text: '$label bills unlocked\nSelect for your next stack',
      onCompleted: _onBannerDone,
    );
  }
}

class DenominationUnlockBanner extends StatefulWidget {
  const DenominationUnlockBanner({
    super.key,
    required this.text,
    required this.onCompleted,
  });

  final String text;
  final VoidCallback onCompleted;

  @override
  State<DenominationUnlockBanner> createState() =>
      _DenominationUnlockBannerState();
}

class _DenominationUnlockBannerState extends State<DenominationUnlockBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );
    _opacity = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0, end: 1), weight: 12),
      TweenSequenceItem(tween: ConstantTween(1), weight: 62),
      TweenSequenceItem(tween: Tween(begin: 1, end: 0), weight: 26),
    ]).animate(_controller);
    _scale = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.92, end: 1.03), weight: 18),
      TweenSequenceItem(tween: Tween(begin: 1.03, end: 1.0), weight: 82),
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
          fontSize: 22,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.4,
          height: 1.25,
        ),
      ),
    );
  }
}
