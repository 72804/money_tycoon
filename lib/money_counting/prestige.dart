/// Branch prestige (Open New Branch) economic definitions.
///
/// Prestige is themed as opening a new cash-counting branch. Permanent
/// Reputation boosts all earned cash in subsequent branches.
///
/// All calculations use integer cents and basis points. Do not use floating
/// point for threshold-sensitive prestige math.
library;

import 'denominations.dart';

/// Central prestige constants and pure helpers.
class PrestigeDefinition {
  PrestigeDefinition._();

  /// Minimum current-branch lifetime earnings to open a new branch.
  /// $5,000,000 = 500,000,000 cents.
  static const int eligibilityBranchLifetimeCashCents = 500000000;

  /// Denomination that must be unlocked in the current branch.
  static const DenominationId eligibilityDenominationId = DenominationId.hundred;

  /// Base earnings multiplier (1.00×) in basis points.
  static const int baseMultiplierBasisPoints = 10000;

  /// Permanent earnings bonus per Reputation point (+25% = 2,500 bps).
  static const int bonusPerReputationBasisPoints = 2500;

  /// Divisor inside the Reputation gain square-root formula.
  /// reputationGained = floor(sqrt(branchLifetime / this)).
  static const int reputationGainDivisorCents = 500000000;

  /// Permanent earnings multiplier from Reputation count.
  ///
  /// Additive per point: 0 → 1.00×, 1 → 1.25×, 2 → 1.50×, 10 → 3.50×.
  static int reputationEarningsMultiplierBasisPoints(int reputationPoints) {
    final points = reputationPoints < 0 ? 0 : reputationPoints;
    return baseMultiplierBasisPoints +
        points * bonusPerReputationBasisPoints;
  }

  /// Reputation gained from current-branch lifetime earnings.
  ///
  /// Formula: floor(sqrt(branchLifetimeCashEarnedCents / 500,000,000)).
  ///
  /// Thresholds:
  /// - $5M → 1
  /// - $20M → 2
  /// - $45M → 3
  /// - $80M → 4
  /// - $125M → 5
  ///
  /// Returns 0 below the eligibility cash floor. At eligibility the gain is
  /// always at least 1.
  static int reputationGainedFromBranchEarnings(
    int branchLifetimeCashEarnedCents,
  ) {
    if (branchLifetimeCashEarnedCents < eligibilityBranchLifetimeCashCents) {
      return 0;
    }
    final quotient =
        branchLifetimeCashEarnedCents ~/ reputationGainDivisorCents;
    final gained = integerSqrt(quotient);
    return gained < 1 ? 1 : gained;
  }

  /// Whether the branch may open a new branch (eligibility).
  static bool isEligible({
    required int branchLifetimeCashEarnedCents,
    required bool hundredDenominationUnlocked,
  }) {
    return hundredDenominationUnlocked &&
        branchLifetimeCashEarnedCents >= eligibilityBranchLifetimeCashCents;
  }

  /// Floor integer square root for non-negative [n].
  ///
  /// Deterministic; avoids floating-point threshold errors.
  static int integerSqrt(int n) {
    if (n <= 0) return 0;
    if (n < 4) return 1;

    // Newton's method for integer square root.
    var x = n;
    var y = (x + 1) ~/ 2;
    while (y < x) {
      x = y;
      y = (x + n ~/ x) ~/ 2;
    }
    return x;
  }

  /// Apply Bill Earnings and Reputation multipliers to one bill.
  ///
  /// Rounding: floor after each basis-point division via integer `~/`.
  /// Order: base × billEarningsBps ÷ 10_000 × reputationBps ÷ 10_000.
  static int billEarningsCents({
    required int baseDenominationValueCents,
    required int billEarningsMultiplierBasisPoints,
    required int reputationMultiplierBasisPoints,
  }) {
    final afterBill = (baseDenominationValueCents *
            billEarningsMultiplierBasisPoints) ~/
        10000;
    return (afterBill * reputationMultiplierBasisPoints) ~/ 10000;
  }

  /// Stack-completion bonus with Reputation (no Bill Earnings multiplier).
  ///
  /// Rounding: floor after each basis-point division via integer `~/`.
  static int stackCompletionBonusCents({
    required int stackStartingBills,
    required int baseDenominationValueCents,
    required int stackBonusBasisPoints,
    required int reputationMultiplierBasisPoints,
  }) {
    final afterStack = (stackStartingBills *
            baseDenominationValueCents *
            stackBonusBasisPoints) ~/
        10000;
    return (afterStack * reputationMultiplierBasisPoints) ~/ 10000;
  }

  /// Minimum branch earnings (cents) required to gain exactly [points] Reputation.
  ///
  /// Derived from floor(sqrt(earnings / divisor)) >= points
  /// → earnings >= points² × divisor.
  static int earningsRequiredForReputation(int points) {
    if (points <= 0) return 0;
    return points * points * reputationGainDivisorCents;
  }

  /// Next Reputation threshold above the player's current gain level.
  ///
  /// Returns null only if [points] would overflow int for absurd values
  /// (not expected in normal play). Always returns a positive cent value.
  static int nextReputationThresholdCents(int branchLifetimeCashEarnedCents) {
    final current =
        reputationGainedFromBranchEarnings(branchLifetimeCashEarnedCents);
    final nextPoints = current < 1 ? 1 : current + 1;
    return earningsRequiredForReputation(nextPoints);
  }

  /// Maximum persisted completed-branch history entries.
  static const int maxBranchHistoryEntries = 20;
}

/// Compact persistent record of one successfully completed branch.
class BranchHistoryEntry {
  const BranchHistoryEntry({
    required this.completedBranchNumber,
    required this.newBranchNumber,
    required this.reputationGained,
    required this.reputationTotalAfter,
    required this.branchEarningsCents,
    required this.branchCompletedStacks,
    required this.permanentMultiplierBasisPointsAfter,
    required this.openedAtUtcMs,
  });

  final int completedBranchNumber;
  final int newBranchNumber;
  final int reputationGained;
  final int reputationTotalAfter;
  final int branchEarningsCents;
  final int branchCompletedStacks;
  final int permanentMultiplierBasisPointsAfter;
  final int openedAtUtcMs;

  Map<String, dynamic> toJson() => {
        'completedBranchNumber': completedBranchNumber,
        'newBranchNumber': newBranchNumber,
        'reputationGained': reputationGained,
        'reputationTotalAfter': reputationTotalAfter,
        'branchEarningsCents': branchEarningsCents,
        'branchCompletedStacks': branchCompletedStacks,
        'permanentMultiplierBasisPointsAfter':
            permanentMultiplierBasisPointsAfter,
        'openedAtUtcMs': openedAtUtcMs,
      };

  /// Returns null when the entry fails validation.
  static BranchHistoryEntry? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);

    int? readInt(String key) {
      final v = map[key];
      if (v is int) return v;
      if (v is num) return v.toInt();
      return null;
    }

    final completed = readInt('completedBranchNumber');
    final next = readInt('newBranchNumber');
    final gained = readInt('reputationGained');
    final totalAfter = readInt('reputationTotalAfter');
    final earnings = readInt('branchEarningsCents');
    final stacks = readInt('branchCompletedStacks');
    final multiplier = readInt('permanentMultiplierBasisPointsAfter');
    final openedAt = readInt('openedAtUtcMs');

    if (completed == null ||
        next == null ||
        gained == null ||
        totalAfter == null ||
        earnings == null ||
        stacks == null ||
        multiplier == null ||
        openedAt == null) {
      return null;
    }
    if (completed < 1 || next < 1) return null;
    if (next != completed + 1) return null;
    if (gained < 0 || totalAfter < 0) return null;
    if (earnings < 0 || stacks < 0) return null;
    if (multiplier < PrestigeDefinition.baseMultiplierBasisPoints) {
      return null;
    }
    // Plausible UTC epoch ms: after 2020-01-01 and not absurdly far future.
    if (openedAt < 1577836800000 || openedAt > 4102444800000) {
      return null;
    }

    return BranchHistoryEntry(
      completedBranchNumber: completed,
      newBranchNumber: next,
      reputationGained: gained,
      reputationTotalAfter: totalAfter,
      branchEarningsCents: earnings,
      branchCompletedStacks: stacks,
      permanentMultiplierBasisPointsAfter: multiplier,
      openedAtUtcMs: openedAt,
    );
  }
}

/// Authoritative prestige preview for UI (not persisted).
class PrestigePreview {
  const PrestigePreview({
    required this.isEligible,
    required this.currentBranchNumber,
    required this.nextBranchNumber,
    required this.currentBranchLifetimeCashEarnedCents,
    required this.requiredBranchLifetimeCashEarnedCents,
    required this.currentReputationPoints,
    required this.reputationPointsToGain,
    required this.reputationPointsAfterPrestige,
    required this.currentPermanentMultiplierBasisPoints,
    required this.nextPermanentMultiplierBasisPoints,
    required this.hundredDenominationUnlocked,
    required this.missingCashCents,
  });

  final bool isEligible;
  final int currentBranchNumber;
  final int nextBranchNumber;
  final int currentBranchLifetimeCashEarnedCents;
  final int requiredBranchLifetimeCashEarnedCents;
  final int currentReputationPoints;
  final int reputationPointsToGain;
  final int reputationPointsAfterPrestige;
  final int currentPermanentMultiplierBasisPoints;
  final int nextPermanentMultiplierBasisPoints;
  final bool hundredDenominationUnlocked;

  /// Extra branch earnings needed when cash is the missing requirement.
  /// Zero when cash requirement is met (even if denomination is locked).
  final int missingCashCents;
}

/// Outcome of [MoneyCountingProgress.openNewBranch].
enum OpenNewBranchOutcome {
  completed,
  notEligible,
  alreadyProcessing,
}

/// Structured result of a prestige (Open New Branch) attempt.
class OpenNewBranchResult {
  const OpenNewBranchResult({
    required this.outcome,
    this.reputationGained = 0,
    this.reputationBefore = 0,
    this.reputationAfter = 0,
    this.branchNumberBefore = 0,
    this.branchNumberAfter = 0,
    this.branchLifetimeBeforeCents = 0,
  });

  final OpenNewBranchOutcome outcome;
  final int reputationGained;
  final int reputationBefore;
  final int reputationAfter;
  final int branchNumberBefore;
  final int branchNumberAfter;
  final int branchLifetimeBeforeCents;

  bool get succeeded => outcome == OpenNewBranchOutcome.completed;

  static const notEligible = OpenNewBranchResult(
    outcome: OpenNewBranchOutcome.notEligible,
  );

  static const alreadyProcessing = OpenNewBranchResult(
    outcome: OpenNewBranchOutcome.alreadyProcessing,
  );
}
