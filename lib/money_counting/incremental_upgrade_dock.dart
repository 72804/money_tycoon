import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'incremental_upgrades.dart';
import 'money_counting_progress.dart';
import 'money_formatter.dart';

/// Presentation metadata for upgrades.
class UpgradePresentation {
  const UpgradePresentation({
    required this.title,
    required this.icon,
  });

  final String title;
  final IconData icon;

  static UpgradePresentation forId(UpgradeId id) {
    switch (id) {
      case UpgradeId.billsPerSwipe:
        return const UpgradePresentation(
          title: 'Bills per Swipe',
          icon: Icons.layers_outlined,
        );
      case UpgradeId.billEarnings:
        return const UpgradePresentation(
          title: 'Bill Earnings',
          icon: Icons.trending_up_rounded,
        );
      case UpgradeId.stackBonus:
        return const UpgradePresentation(
          title: 'Stack Bonus',
          icon: Icons.percent_rounded,
        );
      case UpgradeId.autoCounter:
        return const UpgradePresentation(
          title: 'Auto Counter',
          icon: Icons.autorenew_rounded,
        );
    }
  }

  static String effectLabel(UpgradeId id, int effectValue) {
    switch (id) {
      case UpgradeId.billsPerSwipe:
        return effectValue == 1
            ? '1 bill per swipe'
            : '$effectValue bills per swipe';
      case UpgradeId.billEarnings:
        return '${MoneyFormatter.formatMultiplierBasisPoints(effectValue)} earnings';
      case UpgradeId.stackBonus:
        return '${MoneyFormatter.formatBonusBasisPoints(effectValue)} completion bonus';
      case UpgradeId.autoCounter:
        return MoneyFormatter.formatAutoRateMilliBillsPerSec(effectValue);
    }
  }

  static String shortEffect(UpgradeId id, int effectValue) {
    switch (id) {
      case UpgradeId.billsPerSwipe:
        return effectValue == 1 ? '1 bill/swipe' : '$effectValue bills/swipe';
      case UpgradeId.billEarnings:
        return MoneyFormatter.formatMultiplierBasisPoints(effectValue);
      case UpgradeId.stackBonus:
        return MoneyFormatter.formatBonusBasisPoints(effectValue);
      case UpgradeId.autoCounter:
        return MoneyFormatter.formatAutoRateMilliBillsPerSec(effectValue);
    }
  }
}

/// Collapsed-dock summary derived from live upgrade status.
class AffordableUpgradeSummary {
  const AffordableUpgradeSummary({
    required this.label,
    required this.affordableCount,
    required this.allMaxed,
  });

  final String label;
  final int affordableCount;
  final bool allMaxed;

  factory AffordableUpgradeSummary.from(MoneyCountingProgress progress) {
    final statuses = [
      for (final id in IncrementalUpgrades.dockOrder) progress.statusFor(id),
    ];
    final affordable = statuses.where((s) => s.affordable).length;
    final allMaxed = statuses.every((s) => s.maxed);

    if (allMaxed) {
      return const AffordableUpgradeSummary(
        label: 'All upgrades maxed',
        affordableCount: 0,
        allMaxed: true,
      );
    }
    if (affordable == 1) {
      return const AffordableUpgradeSummary(
        label: '1 upgrade available',
        affordableCount: 1,
        allMaxed: false,
      );
    }
    if (affordable > 1) {
      return AffordableUpgradeSummary(
        label: '$affordable upgrades available',
        affordableCount: affordable,
        allMaxed: false,
      );
    }

    UpgradeStatus? cheapest;
    for (final s in statuses) {
      if (s.maxed) continue;
      if (cheapest == null || s.needCents < cheapest.needCents) {
        cheapest = s;
      }
    }
    if (cheapest == null) {
      return const AffordableUpgradeSummary(
        label: 'All upgrades maxed',
        affordableCount: 0,
        allMaxed: true,
      );
    }
    final need = MoneyFormatter.formatCents(cheapest.needCents);
    return AffordableUpgradeSummary(
      label: 'Next: ${UpgradeTitles.short(cheapest.id)} · $need more',
      affordableCount: 0,
      allMaxed: false,
    );
  }
}

/// Bottom upgrade dock — collapsed header + expandable card panel.
///
/// Lives outside the counting swipe [Listener]. Session-only expand state.
class IncrementalUpgradeDock extends StatefulWidget {
  const IncrementalUpgradeDock({
    super.key,
    required this.progress,
    required this.onPurchase,
  });

  final MoneyCountingProgress progress;
  final UpgradePurchaseResult Function(UpgradeId id) onPurchase;

  static const collapsedHeight = 64.0;
  static const headerHeight = 63.0;

  @override
  State<IncrementalUpgradeDock> createState() => _IncrementalUpgradeDockState();
}

class _IncrementalUpgradeDockState extends State<IncrementalUpgradeDock>
    with SingleTickerProviderStateMixin {
  bool _expanded = false;
  late final AnimationController _cueController;

  @override
  void initState() {
    super.initState();
    _cueController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    widget.progress.addListener(_maybeEmphasizeFirstAffordable);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _maybeEmphasizeFirstAffordable();
    });
  }

  @override
  void didUpdateWidget(covariant IncrementalUpgradeDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.progress != widget.progress) {
      oldWidget.progress.removeListener(_maybeEmphasizeFirstAffordable);
      widget.progress.addListener(_maybeEmphasizeFirstAffordable);
    }
  }

  @override
  void dispose() {
    widget.progress.removeListener(_maybeEmphasizeFirstAffordable);
    _cueController.dispose();
    super.dispose();
  }

  void _maybeEmphasizeFirstAffordable() {
    if (!mounted) return;
    final progress = widget.progress;
    if (progress.firstAffordableUpgradeCueShown) return;
    final summary = AffordableUpgradeSummary.from(progress);
    if (summary.affordableCount <= 0) return;
    progress.markFirstAffordableUpgradeCueShown();
    _cueController.forward(from: 0);
  }

  void _toggle() {
    setState(() => _expanded = !_expanded);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final maxExpanded = (media.size.height * 0.42).clamp(280.0, 400.0);

    return ListenableBuilder(
      listenable: widget.progress,
      builder: (context, _) {
        final summary = AffordableUpgradeSummary.from(widget.progress);

        return AnimatedBuilder(
          animation: _cueController,
          builder: (context, child) {
            final cue = Curves.easeOut.transform(
              math.sin(_cueController.value * math.pi).clamp(0.0, 1.0),
            );
            return Material(
              color: Colors.transparent,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                height: _expanded
                    ? maxExpanded
                    : IncrementalUpgradeDock.collapsedHeight,
                decoration: BoxDecoration(
                  color: Color.lerp(
                    const Color(0xFFF3F7EF),
                    const Color(0xFFE5F0DC),
                    cue * 0.85,
                  ),
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(18)),
                  boxShadow: [
                    BoxShadow(
                      color: Color.lerp(
                            const Color(0xFF1A3D14).withValues(alpha: 0.08),
                            const Color(0xFF2F6B28).withValues(alpha: 0.35),
                            cue,
                          ) ??
                          const Color(0xFF1A3D14).withValues(alpha: 0.08),
                      blurRadius: 12 + cue * 10,
                      spreadRadius: cue * 1.5,
                      offset: const Offset(0, -2),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: child,
              ),
            );
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                height: 1,
                color: const Color(0xFF1A3D14).withValues(alpha: 0.12),
              ),
              _DockHeader(
                expanded: _expanded,
                summary: summary,
                onToggle: _toggle,
              ),
              if (_expanded)
                Expanded(
                  child: _UpgradeCardList(
                    progress: widget.progress,
                    ids: IncrementalUpgrades.dockOrder,
                    onPurchase: widget.onPurchase,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _DockHeader extends StatelessWidget {
  const _DockHeader({
    required this.expanded,
    required this.summary,
    required this.onToggle,
  });

  final bool expanded;
  final AffordableUpgradeSummary summary;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      expanded: expanded,
      label: expanded
          ? 'Collapse upgrades panel'
          : 'Expand upgrades panel. ${summary.label}',
      child: InkWell(
        onTap: onToggle,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
        child: SizedBox(
          height: IncrementalUpgradeDock.headerHeight,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                const Text(
                  'Upgrades',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF1A3D14),
                    letterSpacing: 0.2,
                  ),
                ),
                const SizedBox(width: 10),
                if (summary.affordableCount > 0)
                  Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: Color(0xFF2F6B28),
                      shape: BoxShape.circle,
                    ),
                  ),
                if (summary.affordableCount > 0) const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    summary.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF1A3D14).withValues(alpha: 0.55),
                    ),
                  ),
                ),
                AnimatedRotation(
                  turns: expanded ? 0.5 : 0,
                  duration: const Duration(milliseconds: 220),
                  child: Icon(
                    Icons.keyboard_arrow_up_rounded,
                    color: const Color(0xFF1A3D14).withValues(alpha: 0.7),
                    size: 28,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _UpgradeCardList extends StatelessWidget {
  const _UpgradeCardList({
    required this.progress,
    required this.ids,
    required this.onPurchase,
  });

  final MoneyCountingProgress progress;
  final List<UpgradeId> ids;
  final UpgradePurchaseResult Function(UpgradeId id) onPurchase;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final cards = [
            for (final id in ids)
              UpgradeCard(
                key: ValueKey('upgrade-card-$id'),
                status: progress.statusFor(id),
                totalCashCents: progress.totalCashCents,
                onPurchase: onPurchase,
              ),
          ];

          // Prefer fitting without scroll; scroll only if cards overflow.
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Column(
                children: [
                  for (var i = 0; i < cards.length; i++) ...[
                    if (i > 0) const SizedBox(height: 8),
                    cards[i],
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// One upgrade row/card in the dock.
class UpgradeCard extends StatefulWidget {
  const UpgradeCard({
    super.key,
    required this.status,
    required this.totalCashCents,
    required this.onPurchase,
  });

  final UpgradeStatus status;
  final int totalCashCents;
  final UpgradePurchaseResult Function(UpgradeId id) onPurchase;

  @override
  State<UpgradeCard> createState() => _UpgradeCardState();
}

class _UpgradeCardState extends State<UpgradeCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _settleController;
  bool _busy = false;
  bool _showUpgraded = false;
  bool _showMaximumLevel = false;
  bool _emphasizeNeed = false;

  @override
  void initState() {
    super.initState();
    _settleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    );
  }

  @override
  void dispose() {
    _settleController.dispose();
    super.dispose();
  }

  int get _needCents {
    final cost = widget.status.nextCostCents ?? 0;
    return math.max(0, cost - widget.totalCashCents);
  }

  void _buy() {
    if (_busy || widget.status.maxed || !widget.status.affordable) return;

    final reachesMax = widget.status.level + 1 >= widget.status.maxLevel;

    setState(() {
      _busy = true;
      _emphasizeNeed = false;
    });

    final result = widget.onPurchase(widget.status.id);

    switch (result) {
      case UpgradePurchaseResult.purchased:
        HapticFeedback.lightImpact();
        _settleController.forward(from: 0);
        setState(() {
          _showUpgraded = !reachesMax;
          _showMaximumLevel = reachesMax;
        });
        Future<void>.delayed(const Duration(milliseconds: 900), () {
          if (mounted) {
            setState(() {
              _showUpgraded = false;
              _showMaximumLevel = false;
            });
          }
        });
      case UpgradePurchaseResult.insufficientFunds:
        setState(() => _emphasizeNeed = true);
        Future<void>.delayed(const Duration(milliseconds: 1200), () {
          if (mounted) setState(() => _emphasizeNeed = false);
        });
      case UpgradePurchaseResult.maxLevel:
        break;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _busy = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final status = widget.status;
    final presentation = UpgradePresentation.forId(status.id);
    final current = UpgradePresentation.effectLabel(status.id, status.currentEffectValue);
    final shortCurrent =
        UpgradePresentation.shortEffect(status.id, status.currentEffectValue);
    final shortNext = status.nextEffectValue == null
        ? null
        : UpgradePresentation.shortEffect(status.id, status.nextEffectValue!);

    final affordable = status.affordable && !status.maxed;
    final near = status.nearAffordable && !affordable && !status.maxed;
    final borderColor = status.maxed
        ? const Color(0xFF1A3D14).withValues(alpha: 0.10)
        : affordable
            ? const Color(0xFF2F6B28).withValues(alpha: 0.45)
            : near
                ? const Color(0xFF2F6B28).withValues(alpha: 0.28)
                : const Color(0xFF1A3D14).withValues(alpha: 0.12);

    final settle = Curves.easeOut.transform(_settleController.value);
    final scale = 1.0 + math.sin(settle * math.pi) * 0.025;

    return AnimatedBuilder(
      animation: _settleController,
      builder: (context, child) {
        return Transform.scale(scale: scale, child: child);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: borderColor,
            width: affordable ? 1.5 : (near ? 1.35 : 1),
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF1A3D14).withValues(alpha: 0.05),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: const Color(0xFF1A3D14).withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    presentation.icon,
                    size: 20,
                    color: const Color(0xFF1A3D14).withValues(alpha: 0.75),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              presentation.title,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF1A3D14),
                              ),
                            ),
                          ),
                          Text(
                            'Lv ${status.level}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF1A3D14)
                                  .withValues(alpha: 0.45),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        current,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color:
                              const Color(0xFF1A3D14).withValues(alpha: 0.72),
                        ),
                      ),
                      if (!status.maxed && shortNext != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          '$shortCurrent → $shortNext',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF2F6B28),
                          ),
                        ),
                      ],
                      if (_showUpgraded) ...[
                        const SizedBox(height: 2),
                        const Text(
                          'Upgraded',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF2F6B28),
                          ),
                        ),
                      ],
                      if (_showMaximumLevel) ...[
                        const SizedBox(height: 2),
                        const Text(
                          'Maximum level',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF2F6B28),
                          ),
                        ),
                      ],
                      if (!status.maxed && !affordable) ...[
                        const SizedBox(height: 2),
                        AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 150),
                          style: TextStyle(
                            fontSize: _emphasizeNeed ? 12 : 11,
                            fontWeight: _emphasizeNeed
                                ? FontWeight.w800
                                : FontWeight.w600,
                            color: _emphasizeNeed
                                ? const Color(0xFF8A3A2A)
                                : const Color(0xFF8A3A2A)
                                    .withValues(alpha: 0.85),
                          ),
                          child: Text(
                            near
                                ? '${status.affordPercent}% · '
                                    'Need ${MoneyFormatter.formatCents(_needCents)} more'
                                : 'Need ${MoneyFormatter.formatCents(_needCents)} more',
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                UpgradePurchaseButton(
                  status: status,
                  busy: _busy,
                  needCents: _needCents,
                  onPressed: _buy,
                ),
              ],
            ),
            if (near) ...[
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: status.affordPercent / 100,
                  minHeight: 2.5,
                  backgroundColor:
                      const Color(0xFF1A3D14).withValues(alpha: 0.08),
                  color: const Color(0xFF2F6B28).withValues(alpha: 0.55),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Purchase / MAX control for an upgrade card.
class UpgradePurchaseButton extends StatelessWidget {
  const UpgradePurchaseButton({
    super.key,
    required this.status,
    required this.busy,
    required this.needCents,
    required this.onPressed,
  });

  final UpgradeStatus status;
  final bool busy;
  final int needCents;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    if (status.maxed) {
      return Semantics(
        label:
            '${UpgradePresentation.forId(status.id).title} is at maximum level, '
            '${UpgradePresentation.effectLabel(status.id, status.currentEffectValue)}.',
        child: Container(
          constraints: const BoxConstraints(minWidth: 72, minHeight: 44),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFF1A3D14).withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Text(
            'MAX',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: Color(0xFF1A3D14),
              letterSpacing: 0.6,
            ),
          ),
        ),
      );
    }

    final cost = status.nextCostCents ?? 0;
    final costLabel = MoneyFormatter.formatCents(cost);
    final enabled = status.affordable && !busy;
    final title = UpgradePresentation.forId(status.id).title;
    final current =
        UpgradePresentation.shortEffect(status.id, status.currentEffectValue);
    final next = status.nextEffectValue == null
        ? ''
        : UpgradePresentation.shortEffect(status.id, status.nextEffectValue!);

    final semantic = enabled
        ? 'Upgrade $title from $current to $next for $costLabel'
        : '$title upgrade unavailable. Need ${MoneyFormatter.formatCents(needCents)} more.';

    return Semantics(
      button: true,
      enabled: enabled,
      label: semantic,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 96, minHeight: 44),
        child: FilledButton(
          onPressed: enabled ? onPressed : null,
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF2F6B28),
            foregroundColor: Colors.white,
            disabledBackgroundColor:
                const Color(0xFF1A3D14).withValues(alpha: 0.12),
            disabledForegroundColor:
                const Color(0xFF1A3D14).withValues(alpha: 0.45),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            tapTargetSize: MaterialTapTargetSize.padded,
          ),
          child: Text(
            'Upgrade · $costLabel',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              height: 1.15,
            ),
          ),
        ),
      ),
    );
  }
}
