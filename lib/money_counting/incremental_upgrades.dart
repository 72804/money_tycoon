/// Centralized upgrade tables for the incremental money-counting game.
///
/// Levels are 0-based. Cost at index `L` is the price to purchase level `L`
/// (level 0 has no cost and is the starting value).
enum UpgradeId {
  billsPerSwipe,
  billEarnings,
  stackBonus,
  autoCounter,
}

/// One row in an upgrade progression table.
class UpgradeLevelSpec {
  const UpgradeLevelSpec({
    required this.level,
    required this.effectValue,
    required this.purchaseCostCents,
  });

  final int level;

  /// Effect units depend on the upgrade:
  /// - billsPerSwipe: bills counted per swipe
  /// - billEarnings: multiplier basis points (10,000 = 1.00×)
  /// - stackBonus: completion bonus basis points (1,000 = 10%)
  /// - autoCounter: milli-bills per second (1,000 = 1 bill/sec)
  final int effectValue;

  /// Cost to purchase this level from the previous one. Level 0 is always 0.
  final int purchaseCostCents;
}

/// Definition for one upgrade.
class UpgradeDefinition {
  const UpgradeDefinition({
    required this.id,
    required this.levels,
  });

  final UpgradeId id;
  final List<UpgradeLevelSpec> levels;

  int get maxLevel => levels.length - 1;

  int effectAt(int level) {
    final clamped = level.clamp(0, maxLevel);
    return levels[clamped].effectValue;
  }

  /// Cost to advance from [currentLevel] to currentLevel+1, or null if maxed.
  int? costToReachNext(int currentLevel) {
    final next = currentLevel + 1;
    if (next > maxLevel) return null;
    return levels[next].purchaseCostCents;
  }

  bool isMaxed(int level) => level >= maxLevel;
}

/// Snapshot of one upgrade for UI.
class UpgradeStatus {
  const UpgradeStatus({
    required this.id,
    required this.level,
    required this.maxLevel,
    required this.currentEffectValue,
    required this.nextEffectValue,
    required this.nextCostCents,
    required this.affordable,
    required this.maxed,
    required this.needCents,
    required this.nearAffordable,
    required this.affordPercent,
  });

  final UpgradeId id;
  final int level;
  final int maxLevel;
  final int currentEffectValue;
  final int? nextEffectValue;
  final int? nextCostCents;
  final bool affordable;
  final bool maxed;

  /// Extra cash needed for the next level (0 when affordable/maxed).
  final int needCents;

  /// True when cash is at least 75% of next cost but not yet affordable.
  final bool nearAffordable;

  /// 0–100 progress toward next cost (100 when affordable).
  final int affordPercent;
}

/// Purchase outcome for upgrade buys.
enum UpgradePurchaseResult {
  purchased,
  insufficientFunds,
  maxLevel,
}

/// Source of a [countBills] transaction.
enum CountingSource {
  manual,
  automatic,
}

/// Short player-facing names for dock summaries.
class UpgradeTitles {
  UpgradeTitles._();

  static String short(UpgradeId id) {
    switch (id) {
      case UpgradeId.billsPerSwipe:
        return 'Bills per Swipe';
      case UpgradeId.billEarnings:
        return 'Bill Earnings';
      case UpgradeId.stackBonus:
        return 'Stack Bonus';
      case UpgradeId.autoCounter:
        return 'Auto Counter';
    }
  }
}

/// Static tables for the four upgrades (Prompt 6 first-session balance).
class IncrementalUpgrades {
  IncrementalUpgrades._();

  static const UpgradeDefinition billsPerSwipe = UpgradeDefinition(
    id: UpgradeId.billsPerSwipe,
    levels: [
      UpgradeLevelSpec(level: 0, effectValue: 1, purchaseCostCents: 0),
      UpgradeLevelSpec(level: 1, effectValue: 2, purchaseCostCents: 6000),
      UpgradeLevelSpec(level: 2, effectValue: 3, purchaseCostCents: 25000),
      UpgradeLevelSpec(level: 3, effectValue: 5, purchaseCostCents: 90000),
      UpgradeLevelSpec(level: 4, effectValue: 8, purchaseCostCents: 350000),
      UpgradeLevelSpec(level: 5, effectValue: 12, purchaseCostCents: 1400000),
      UpgradeLevelSpec(level: 6, effectValue: 20, purchaseCostCents: 6000000),
    ],
  );

  /// Multiplier basis points: 10,000 = 1.00×.
  static const UpgradeDefinition billEarnings = UpgradeDefinition(
    id: UpgradeId.billEarnings,
    levels: [
      UpgradeLevelSpec(level: 0, effectValue: 10000, purchaseCostCents: 0),
      UpgradeLevelSpec(level: 1, effectValue: 12500, purchaseCostCents: 14000),
      UpgradeLevelSpec(level: 2, effectValue: 15000, purchaseCostCents: 55000),
      UpgradeLevelSpec(level: 3, effectValue: 20000, purchaseCostCents: 220000),
      UpgradeLevelSpec(level: 4, effectValue: 30000, purchaseCostCents: 900000),
      UpgradeLevelSpec(level: 5, effectValue: 50000, purchaseCostCents: 3800000),
      UpgradeLevelSpec(level: 6, effectValue: 80000, purchaseCostCents: 16000000),
    ],
  );

  /// Completion bonus basis points: 1,000 = 10%.
  static const UpgradeDefinition stackBonus = UpgradeDefinition(
    id: UpgradeId.stackBonus,
    levels: [
      UpgradeLevelSpec(level: 0, effectValue: 1000, purchaseCostCents: 0),
      UpgradeLevelSpec(level: 1, effectValue: 1500, purchaseCostCents: 18000),
      UpgradeLevelSpec(level: 2, effectValue: 2500, purchaseCostCents: 70000),
      UpgradeLevelSpec(level: 3, effectValue: 4000, purchaseCostCents: 280000),
      UpgradeLevelSpec(level: 4, effectValue: 6000, purchaseCostCents: 1100000),
      UpgradeLevelSpec(level: 5, effectValue: 10000, purchaseCostCents: 4800000),
      UpgradeLevelSpec(level: 6, effectValue: 15000, purchaseCostCents: 20000000),
    ],
  );

  /// Auto Counter rate in milli-bills per second (1,000 = 1 bill/sec).
  static const UpgradeDefinition autoCounter = UpgradeDefinition(
    id: UpgradeId.autoCounter,
    levels: [
      UpgradeLevelSpec(level: 0, effectValue: 0, purchaseCostCents: 0),
      UpgradeLevelSpec(level: 1, effectValue: 500, purchaseCostCents: 45000),
      UpgradeLevelSpec(level: 2, effectValue: 1000, purchaseCostCents: 180000),
      UpgradeLevelSpec(level: 3, effectValue: 2000, purchaseCostCents: 700000),
      UpgradeLevelSpec(level: 4, effectValue: 4000, purchaseCostCents: 2800000),
      UpgradeLevelSpec(level: 5, effectValue: 8000, purchaseCostCents: 11000000),
      UpgradeLevelSpec(level: 6, effectValue: 15000, purchaseCostCents: 45000000),
    ],
  );

  static const List<UpgradeId> dockOrder = [
    UpgradeId.billsPerSwipe,
    UpgradeId.billEarnings,
    UpgradeId.stackBonus,
    UpgradeId.autoCounter,
  ];

  static UpgradeDefinition definitionFor(UpgradeId id) {
    switch (id) {
      case UpgradeId.billsPerSwipe:
        return billsPerSwipe;
      case UpgradeId.billEarnings:
        return billEarnings;
      case UpgradeId.stackBonus:
        return stackBonus;
      case UpgradeId.autoCounter:
        return autoCounter;
    }
  }
}
