import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// Three concurrent Branch Contract slots.
enum ContractSlot {
  manualWork,
  branchProgress,
  automationSynergy,
}

/// Objective types for Branch Contracts.
enum ContractType {
  manualSwipes,
  manualBills,
  completedStacks,
  upgradePurchases,
  overdriveActivations,
  automaticBills,
}

/// Claim outcome from the authoritative claim operation.
enum ContractClaimOutcome {
  claimed,
  notComplete,
  notFound,
  alreadyProcessing,
}

/// Centralized contract generation, scaling, and reward helpers.
class ContractDefinition {
  ContractDefinition._();

  static const int minimumRewardCents = 2500; // $25
  static const int manualRewardBasisPoints = 2500; // 25%
  static const int progressRewardBasisPoints = 3500; // 35%
  static const int automationRewardBasisPoints = 3000; // 30%

  static const int minManualSwipes = 80;
  static const int maxManualSwipes = 250;
  static const int minManualBills = 200;
  static const int maxManualBills = 1500;
  static const int minCompletedStacks = 3;
  static const int maxCompletedStacks = 12;
  static const int minUpgradePurchases = 2;
  static const int maxUpgradePurchases = 4;
  static const int minOverdriveActivations = 2;
  static const int maxOverdriveActivations = 5;
  static const int minAutomaticBills = 150;
  static const int maxAutomaticBills = 1500;

  static String titleFor(ContractType type) {
    switch (type) {
      case ContractType.manualSwipes:
        return 'Manual Counter';
      case ContractType.manualBills:
        return 'Bill Runner';
      case ContractType.completedStacks:
        return 'Stack Handler';
      case ContractType.upgradePurchases:
        return 'Build the Operation';
      case ContractType.overdriveActivations:
        return 'Power Surge';
      case ContractType.automaticBills:
        return 'Machine Operator';
    }
  }

  static String objectiveLabel(ContractType type, int target) {
    switch (type) {
      case ContractType.manualSwipes:
        return 'Commit $target successful manual swipes';
      case ContractType.manualBills:
        return 'Process $target bills manually';
      case ContractType.completedStacks:
        return 'Complete $target stacks';
      case ContractType.upgradePurchases:
        return 'Purchase $target normal upgrades';
      case ContractType.overdriveActivations:
        return 'Activate Overdrive $target times';
      case ContractType.automaticBills:
        return 'Automatically process $target bills';
    }
  }

  static String progressUnitLabel(ContractType type) {
    switch (type) {
      case ContractType.manualSwipes:
        return 'swipes';
      case ContractType.manualBills:
      case ContractType.automaticBills:
        return 'bills';
      case ContractType.completedStacks:
        return 'stacks';
      case ContractType.upgradePurchases:
        return 'upgrades';
      case ContractType.overdriveActivations:
        return 'Overdrives';
    }
  }

  static int rewardBasisPointsForSlot(ContractSlot slot) {
    switch (slot) {
      case ContractSlot.manualWork:
        return manualRewardBasisPoints;
      case ContractSlot.branchProgress:
        return progressRewardBasisPoints;
      case ContractSlot.automationSynergy:
        return automationRewardBasisPoints;
    }
  }

  /// Deterministic target for [slot] at [sequenceIndex] and [branchNumber].
  static int targetFor({
    required ContractSlot slot,
    required ContractType type,
    required int sequenceIndex,
    required int branchNumber,
  }) {
    final branchBoost = math.max(0, branchNumber - 1);
    final step = sequenceIndex ~/ 4; // modest growth each full rotation
    switch (type) {
      case ContractType.manualSwipes:
        final bases = [80, 120, 160, 200];
        final v = bases[sequenceIndex % bases.length] + branchBoost * 8 + step * 10;
        return v.clamp(minManualSwipes, maxManualSwipes);
      case ContractType.manualBills:
        final bases = [200, 350, 500, 750];
        final v =
            bases[sequenceIndex % bases.length] + branchBoost * 40 + step * 80;
        return v.clamp(minManualBills, maxManualBills);
      case ContractType.completedStacks:
        final bases = [3, 6, 8, 10];
        final v = bases[sequenceIndex % bases.length] + (branchBoost ~/ 2) + step;
        return v.clamp(minCompletedStacks, maxCompletedStacks);
      case ContractType.upgradePurchases:
        final bases = [2, 3, 3, 4];
        final v = bases[sequenceIndex % bases.length];
        return v.clamp(minUpgradePurchases, maxUpgradePurchases);
      case ContractType.overdriveActivations:
        final bases = [2, 3, 4, 5];
        final v = bases[sequenceIndex % bases.length] + (branchBoost ~/ 3);
        return v.clamp(minOverdriveActivations, maxOverdriveActivations);
      case ContractType.automaticBills:
        final bases = [150, 250, 400, 600];
        final v =
            bases[sequenceIndex % bases.length] + branchBoost * 40 + step * 100;
        return v.clamp(minAutomaticBills, maxAutomaticBills);
    }
  }

  /// Rotation type for a slot sequence, respecting automation availability.
  static ContractType typeForSequence({
    required ContractSlot slot,
    required int sequenceIndex,
    required bool autoCounterOwned,
    required bool allUpgradesMaxed,
  }) {
    switch (slot) {
      case ContractSlot.manualWork:
        return sequenceIndex.isEven
            ? ContractType.manualSwipes
            : ContractType.manualBills;
      case ContractSlot.branchProgress:
        final wantUpgrade = sequenceIndex % 2 == 1;
        if (wantUpgrade && !allUpgradesMaxed) {
          return ContractType.upgradePurchases;
        }
        return ContractType.completedStacks;
      case ContractSlot.automationSynergy:
        if (!autoCounterOwned) {
          if (allUpgradesMaxed) return ContractType.completedStacks;
          return ContractType.upgradePurchases;
        }
        // 0 Overdrive, 1 auto bills, 2 Overdrive, 3 auto bills, …
        return sequenceIndex.isEven
            ? ContractType.overdriveActivations
            : ContractType.automaticBills;
    }
  }

  static int computeRewardCents({
    required ContractSlot slot,
    required int stackBaseValueCents,
    required int? cheapestNextUpgradeCostCents,
  }) {
    final floor = math.max(
      minimumRewardCents,
      stackBaseValueCents ~/ 2,
    );
    final basis = cheapestNextUpgradeCostCents != null &&
            cheapestNextUpgradeCostCents > 0
        ? cheapestNextUpgradeCostCents
        : stackBaseValueCents;
    final target =
        basis * rewardBasisPointsForSlot(slot) ~/ 10000;
    return math.max(floor, target);
  }
}

/// One active persistent Branch Contract.
@immutable
class ActiveContract {
  const ActiveContract({
    required this.id,
    required this.slot,
    required this.type,
    required this.sequenceIndex,
    required this.target,
    required this.progress,
    required this.rewardCents,
    required this.generatedBranchNumber,
    this.completionAcknowledged = false,
  });

  final String id;
  final ContractSlot slot;
  final ContractType type;
  final int sequenceIndex;
  final int target;
  final int progress;
  final int rewardCents;
  final int generatedBranchNumber;
  final bool completionAcknowledged;

  bool get isComplete => progress >= target;
  bool get isReadyToClaim => isComplete;

  String get title => ContractDefinition.titleFor(type);

  String get objective => ContractDefinition.objectiveLabel(type, target);

  double get progressFraction {
    if (target <= 0) return 0;
    return (progress / target).clamp(0.0, 1.0);
  }

  ActiveContract copyWith({
    int? progress,
    bool? completionAcknowledged,
  }) {
    return ActiveContract(
      id: id,
      slot: slot,
      type: type,
      sequenceIndex: sequenceIndex,
      target: target,
      progress: progress ?? this.progress,
      rewardCents: rewardCents,
      generatedBranchNumber: generatedBranchNumber,
      completionAcknowledged:
          completionAcknowledged ?? this.completionAcknowledged,
    );
  }

  ActiveContract withProgressDelta(int delta) {
    if (delta <= 0 || isComplete) return this;
    final next = math.min(target, progress + delta);
    return copyWith(progress: next);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'slot': slot.name,
        'type': type.name,
        'sequenceIndex': sequenceIndex,
        'target': target,
        'progress': progress,
        'rewardCents': rewardCents,
        'generatedBranchNumber': generatedBranchNumber,
        'completionAcknowledged': completionAcknowledged,
      };

  static ActiveContract? tryFromJson(Map<String, dynamic> map) {
    try {
      final id = map['id'];
      if (id is! String || id.isEmpty) return null;

      final slot = _parseSlot(map['slot']);
      final type = _parseType(map['type']);
      if (slot == null || type == null) return null;

      final sequenceIndex = _asInt(map['sequenceIndex']) ?? -1;
      final target = _asInt(map['target']) ?? 0;
      var progress = _asInt(map['progress']) ?? 0;
      final rewardCents = _asInt(map['rewardCents']) ?? -1;
      final generatedBranchNumber = _asInt(map['generatedBranchNumber']) ?? 0;
      final completionAcknowledged = map['completionAcknowledged'] == true;

      if (sequenceIndex < 0 || target <= 0 || rewardCents < 0) return null;
      if (generatedBranchNumber < 1) return null;
      progress = progress.clamp(0, target);

      return ActiveContract(
        id: id,
        slot: slot,
        type: type,
        sequenceIndex: sequenceIndex,
        target: target,
        progress: progress,
        rewardCents: rewardCents,
        generatedBranchNumber: generatedBranchNumber,
        completionAcknowledged: completionAcknowledged,
      );
    } catch (_) {
      return null;
    }
  }

  static ContractSlot? _parseSlot(Object? raw) {
    if (raw is! String) return null;
    for (final s in ContractSlot.values) {
      if (s.name == raw) return s;
    }
    return null;
  }

  static ContractType? _parseType(Object? raw) {
    if (raw is! String) return null;
    for (final t in ContractType.values) {
      if (t.name == raw) return t;
    }
    return null;
  }

  static int? _asInt(Object? v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    return null;
  }
}

@immutable
class ContractClaimResult {
  const ContractClaimResult({
    required this.outcome,
    this.rewardCents = 0,
    this.claimedContractId,
    this.replacement,
  });

  final ContractClaimOutcome outcome;
  final int rewardCents;
  final String? claimedContractId;
  final ActiveContract? replacement;

  bool get succeeded => outcome == ContractClaimOutcome.claimed;

  static const notComplete = ContractClaimResult(
    outcome: ContractClaimOutcome.notComplete,
  );
  static const notFound = ContractClaimResult(
    outcome: ContractClaimOutcome.notFound,
  );
  static const alreadyProcessing = ContractClaimResult(
    outcome: ContractClaimOutcome.alreadyProcessing,
  );
}

/// Factory / rotation helpers for the three active contracts.
class ContractCatalog {
  ContractCatalog._();

  static int _idSeq = 0;

  @visibleForTesting
  static void resetIdSequenceForTests() => _idSeq = 0;

  static String _nextId(int branch, ContractSlot slot, int sequence) {
    _idSeq += 1;
    return 'c${branch}_${slot.name}_${sequence}_$_idSeq';
  }

  static ActiveContract generate({
    required ContractSlot slot,
    required int sequenceIndex,
    required int branchNumber,
    required int stackBaseValueCents,
    required int? cheapestNextUpgradeCostCents,
    required bool autoCounterOwned,
    required bool allUpgradesMaxed,
  }) {
    var type = ContractDefinition.typeForSequence(
      slot: slot,
      sequenceIndex: sequenceIndex,
      autoCounterOwned: autoCounterOwned,
      allUpgradesMaxed: allUpgradesMaxed,
    );
    // Safety: never generate impossible automation contracts.
    if (!autoCounterOwned &&
        (type == ContractType.overdriveActivations ||
            type == ContractType.automaticBills)) {
      type = allUpgradesMaxed
          ? ContractType.completedStacks
          : ContractType.upgradePurchases;
    }
    if (type == ContractType.upgradePurchases && allUpgradesMaxed) {
      type = ContractType.completedStacks;
    }

    final target = ContractDefinition.targetFor(
      slot: slot,
      type: type,
      sequenceIndex: sequenceIndex,
      branchNumber: branchNumber,
    );
    final reward = ContractDefinition.computeRewardCents(
      slot: slot,
      stackBaseValueCents: stackBaseValueCents,
      cheapestNextUpgradeCostCents: cheapestNextUpgradeCostCents,
    );

    return ActiveContract(
      id: _nextId(branchNumber, slot, sequenceIndex),
      slot: slot,
      type: type,
      sequenceIndex: sequenceIndex,
      target: target,
      progress: 0,
      rewardCents: reward,
      generatedBranchNumber: branchNumber,
    );
  }

  /// Fresh three contracts for a new / reset branch (sequence 0 each).
  static List<ActiveContract> generateFreshBranch({
    required int branchNumber,
    required int stackBaseValueCents,
    required int? cheapestNextUpgradeCostCents,
    required bool autoCounterOwned,
    required bool allUpgradesMaxed,
  }) {
    return [
      for (final slot in ContractSlot.values)
        generate(
          slot: slot,
          sequenceIndex: 0,
          branchNumber: branchNumber,
          stackBaseValueCents: stackBaseValueCents,
          cheapestNextUpgradeCostCents: cheapestNextUpgradeCostCents,
          autoCounterOwned: autoCounterOwned,
          allUpgradesMaxed: allUpgradesMaxed,
        ),
    ];
  }

  static ActiveContract nextAfterClaim({
    required ActiveContract claimed,
    required int branchNumber,
    required int stackBaseValueCents,
    required int? cheapestNextUpgradeCostCents,
    required bool autoCounterOwned,
    required bool allUpgradesMaxed,
  }) {
    return generate(
      slot: claimed.slot,
      sequenceIndex: claimed.sequenceIndex + 1,
      branchNumber: branchNumber,
      stackBaseValueCents: stackBaseValueCents,
      cheapestNextUpgradeCostCents: cheapestNextUpgradeCostCents,
      autoCounterOwned: autoCounterOwned,
      allUpgradesMaxed: allUpgradesMaxed,
    );
  }

  /// Ensures exactly one valid contract per slot; regenerates broken slots.
  static List<ActiveContract> validateOrRepair({
    required List<ActiveContract?> loaded,
    required int branchNumber,
    required int stackBaseValueCents,
    required int? cheapestNextUpgradeCostCents,
    required bool autoCounterOwned,
    required bool allUpgradesMaxed,
  }) {
    final bySlot = <ContractSlot, ActiveContract>{};
    final seenIds = <String>{};

    for (final c in loaded) {
      if (c == null) continue;
      if (seenIds.contains(c.id)) continue;
      if (bySlot.containsKey(c.slot)) continue;
      // Prefer matching branch; mismatched still kept if unique slot.
      seenIds.add(c.id);
      bySlot[c.slot] = c.generatedBranchNumber == branchNumber
          ? c
          : c; // keep progress; branch mismatch alone does not wipe
    }

    return [
      for (final slot in ContractSlot.values)
        bySlot[slot] ??
            generate(
              slot: slot,
              sequenceIndex: 0,
              branchNumber: branchNumber,
              stackBaseValueCents: stackBaseValueCents,
              cheapestNextUpgradeCostCents: cheapestNextUpgradeCostCents,
              autoCounterOwned: autoCounterOwned,
              allUpgradesMaxed: allUpgradesMaxed,
            ),
    ];
  }
}
