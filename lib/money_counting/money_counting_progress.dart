import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auto_counter_accumulator.dart';
import 'contracts.dart';
import 'denominations.dart';
import 'incremental_upgrades.dart';
import 'offline_earnings.dart';
import 'overdrive.dart';
import 'prestige.dart';

/// Result of a [MoneyCountingProgress.countBills] call.
class CountBillsResult {
  const CountBillsResult({
    required this.requestedBills,
    required this.billsProcessed,
    required this.baseBillValueCents,
    required this.manualEarningsCents,
    required this.completionBonusCents,
    required this.totalEarnedCents,
    required this.completedStacks,
    required this.remainingBillsAfterTransaction,
    required this.stackCompleted,
    this.source = CountingSource.manual,
    this.startingDenominationId = DenominationId.one,
    this.endingDenominationId = DenominationId.one,
    this.denominationChanged = false,
  });

  final int requestedBills;
  final int billsProcessed;
  final int baseBillValueCents;

  /// Cash from counted bills after the Bill Earnings multiplier (no bonus).
  final int manualEarningsCents;

  /// Sum of stack-completion bonuses awarded in this transaction.
  final int completionBonusCents;

  /// [manualEarningsCents] + [completionBonusCents].
  final int totalEarnedCents;

  final int completedStacks;
  final int remainingBillsAfterTransaction;
  final bool stackCompleted;
  final CountingSource source;
  final DenominationId startingDenominationId;
  final DenominationId endingDenominationId;
  final bool denominationChanged;

  int get billsCounted => billsProcessed;
  int get cashAddedCents => totalEarnedCents;
  int get bonusesAwardedCents => completionBonusCents;
  int get stacksCompleted => completedStacks;
  bool get finalBillOfStack => stackCompleted;

  static const empty = CountBillsResult(
    requestedBills: 0,
    billsProcessed: 0,
    baseBillValueCents: 0,
    manualEarningsCents: 0,
    completionBonusCents: 0,
    totalEarnedCents: 0,
    completedStacks: 0,
    remainingBillsAfterTransaction: 0,
    stackCompleted: false,
    startingDenominationId: DenominationId.one,
    endingDenominationId: DenominationId.one,
    denominationChanged: false,
  );
}

/// Authoritative persistent economy for the money-counting incremental game.
///
/// All money is stored in integer cents. UI must not invent a parallel counter.
class MoneyCountingProgress extends ChangeNotifier {
  MoneyCountingProgress();

  /// Stable prefs key (name kept from Prompt 1; payload version is inside JSON).
  static const saveKey = 'money_counting_progress_v1';
  static const currentSaveVersion = 9;

  static const defaultStackStartingBills = 100;
  static const defaultBillValueCents = 100;

  static const saveDebounce = Duration(milliseconds: 650);
  static const maxDirtySaveInterval = Duration(seconds: 5);
  static const autoTickPeriod = Duration(milliseconds: 100);

  /// Caps a single live scheduler delta to avoid stalled-callback bursts.
  static const maxAutoElapsedMsPerTick = 750;

  int saveVersion = currentSaveVersion;
  int totalCashCents = 0;
  int currentStackRemainingBills = defaultStackStartingBills;
  int currentStackStartingBills = defaultStackStartingBills;
  int branchCompletedStacks = 0;
  int branchLifetimeCashEarnedCents = 0;

  int branchNumber = 1;
  int reputationPoints = 0;
  int totalBranchesOpened = 0;
  int allTimeCashEarnedCents = 0;
  int allTimeStacksCompleted = 0;

  /// Completed branch history, chronological (oldest first).
  List<BranchHistoryEntry> branchHistory = [];

  /// Duplicate-execution guard for [openNewBranch]. Not persisted.
  bool _openingNewBranch = false;

  DenominationId currentStackDenominationId = DenominationId.one;
  DenominationId selectedDenominationId = DenominationId.one;
  DenominationId highestAcknowledgedDenominationId = DenominationId.one;

  int billsPerSwipeUpgradeLevel = 0;
  int billEarningsUpgradeLevel = 0;
  int stackBonusUpgradeLevel = 0;
  int autoCounterUpgradeLevel = 0;
  bool firstAffordableUpgradeCueShown = false;

  /// Exactly three active Branch Contracts (one per slot). Persisted in v8+.
  List<ActiveContract> activeContracts = [];

  /// UTC ms of last active gameplay moment. Persisted in v9+.
  int lastActiveAtUtcMs = 0;

  /// Session-only Manual Overdrive runtime (never persisted).
  final OverdriveRuntimeState _overdrive = OverdriveRuntimeState();

  /// Last offline settlement this session (debug; not persisted).
  OfflineEarningsResult? lastOfflineResult;

  bool _loaded = false;
  bool _dirty = false;
  bool _disposed = false;
  bool _appActive = true;
  bool _claimingContract = false;
  bool _applyingOffline = false;
  bool _offlineApplyInFlight = false;

  /// Highest last-active stamp already evaluated for offline this session.
  int? _offlineSettledLastActiveStamp;
  Timer? _saveTimer;
  Timer? _maxSaveTimer;
  DateTime? _dirtySince;

  Timer? _autoTimer;
  final Stopwatch _autoWatch = Stopwatch();
  int _autoLastElapsedMs = 0;
  int _overdriveUiNotifyAccumMs = 0;
  final AutoCounterAccumulator _autoAccumulator = AutoCounterAccumulator();

  /// Optional UI hook for automatic transactions (visual feedback only).
  void Function(CountBillsResult result)? onAutomaticTransaction;

  /// Optional UI hook when new denominations unlock during counting.
  void Function(List<DenominationId> newlyUnlocked)? onDenominationsUnlocked;

  /// Fired once when Overdrive auto-activates (UI haptic / banner).
  void Function()? onOverdriveActivated;

  /// Fired once when a contract first becomes ready to claim.
  void Function(ActiveContract contract)? onContractBecameReady;

  bool get isLoaded => _loaded;
  bool get isAppActive => _appActive;
  bool get isAutoSchedulerRunning => _autoTimer != null;

  /// Fractional auto progress units (test / debug). Not persisted.
  int get autoProgressUnits => _autoAccumulator.progressUnits;

  int get currentBillValueCents =>
      Denominations.byId(currentStackDenominationId).baseValueCents;

  bool get isStackUntouched =>
      currentStackRemainingBills == currentStackStartingBills;

  DenominationDefinition get currentStackDenomination =>
      Denominations.byId(currentStackDenominationId);

  bool isDenominationUnlocked(DenominationId id) =>
      Denominations.isUnlocked(id, branchLifetimeCashEarnedCents);

  int get billsPerSwipe =>
      IncrementalUpgrades.billsPerSwipe.effectAt(billsPerSwipeUpgradeLevel);

  int get manualEarningsMultiplierBasisPoints =>
      IncrementalUpgrades.billEarnings.effectAt(billEarningsUpgradeLevel);

  int get stackCompletionBonusBasisPoints =>
      IncrementalUpgrades.stackBonus.effectAt(stackBonusUpgradeLevel);

  /// Base Auto Counter rate from upgrades (0 = off). Not Overdrive-scaled.
  int get baseAutoRateMilliBillsPerSecond =>
      IncrementalUpgrades.autoCounter.effectAt(autoCounterUpgradeLevel);

  /// Alias for [baseAutoRateMilliBillsPerSecond] (upgrade table / HUD base).
  int get autoRateMilliBillsPerSecond => baseAutoRateMilliBillsPerSecond;

  int get overdriveMultiplierBasisPoints => _overdrive.active
      ? OverdriveDefinition.activeMultiplierBasisPoints
      : OverdriveDefinition.normalMultiplierBasisPoints;

  /// Effective live Auto Counter rate after Overdrive multiplier.
  int get effectiveAutoRateMilliBillsPerSecond =>
      OverdriveDefinition.effectiveRateMilliBillsPerSecond(
        baseRateMilliBillsPerSecond: baseAutoRateMilliBillsPerSecond,
        multiplierBasisPoints: overdriveMultiplierBasisPoints,
      );

  bool get isOverdriveAvailable => autoCounterUpgradeLevel > 0;
  bool get isOverdriveActive => _overdrive.active;
  int get overdriveCharge => _overdrive.charge;
  int get overdriveRemainingActiveMs => _overdrive.remainingActiveMs;
  int get overdriveActivationsThisSession => _overdrive.activationsThisSession;

  OverdriveStateSnapshot get overdriveSnapshot => _overdrive.snapshot(
        baseRateMilliBillsPerSecond: baseAutoRateMilliBillsPerSecond,
      );

  int get readyContractCount =>
      activeContracts.where((c) => c.isReadyToClaim).length;

  ActiveContract? contractForSlot(ContractSlot slot) {
    for (final c in activeContracts) {
      if (c.slot == slot) return c;
    }
    return null;
  }

  ActiveContract? contractById(String id) {
    for (final c in activeContracts) {
      if (c.id == id) return c;
    }
    return null;
  }

  bool get allNormalUpgradesMaxed {
    for (final id in IncrementalUpgrades.dockOrder) {
      if (!statusFor(id).maxed) return false;
    }
    return true;
  }

  int? get cheapestNextUpgradeCostCents {
    int? cheapest;
    for (final id in IncrementalUpgrades.dockOrder) {
      final status = statusFor(id);
      if (status.maxed) continue;
      final cost = status.nextCostCents;
      if (cost == null) continue;
      if (cheapest == null || cost < cheapest) cheapest = cost;
    }
    return cheapest;
  }

  int get stackBaseValueCents =>
      currentStackStartingBills * currentBillValueCents;

  /// Newest-first view of completed branch history (informational only).
  List<BranchHistoryEntry> get branchHistoryNewestFirst =>
      List<BranchHistoryEntry>.unmodifiable(branchHistory.reversed);

  int get reputationEarningsMultiplierBasisPoints =>
      PrestigeDefinition.reputationEarningsMultiplierBasisPoints(
        reputationPoints,
      );

  PrestigePreview get prestigePreview {
    final hundredUnlocked = isDenominationUnlocked(DenominationId.hundred);
    final eligible = PrestigeDefinition.isEligible(
      branchLifetimeCashEarnedCents: branchLifetimeCashEarnedCents,
      hundredDenominationUnlocked: hundredUnlocked,
    );
    final gain = eligible
        ? PrestigeDefinition.reputationGainedFromBranchEarnings(
            branchLifetimeCashEarnedCents,
          )
        : 0;
    final missing = math.max(
      0,
      PrestigeDefinition.eligibilityBranchLifetimeCashCents -
          branchLifetimeCashEarnedCents,
    );
    return PrestigePreview(
      isEligible: eligible,
      currentBranchNumber: branchNumber,
      nextBranchNumber: branchNumber + 1,
      currentBranchLifetimeCashEarnedCents: branchLifetimeCashEarnedCents,
      requiredBranchLifetimeCashEarnedCents:
          PrestigeDefinition.eligibilityBranchLifetimeCashCents,
      currentReputationPoints: reputationPoints,
      reputationPointsToGain: gain,
      reputationPointsAfterPrestige: reputationPoints + gain,
      currentPermanentMultiplierBasisPoints:
          reputationEarningsMultiplierBasisPoints,
      nextPermanentMultiplierBasisPoints:
          PrestigeDefinition.reputationEarningsMultiplierBasisPoints(
            reputationPoints + gain,
          ),
      hundredDenominationUnlocked: hundredUnlocked,
      missingCashCents: missing,
    );
  }

  int get stackCompletionBonusCents =>
      PrestigeDefinition.stackCompletionBonusCents(
        stackStartingBills: currentStackStartingBills,
        baseDenominationValueCents: currentBillValueCents,
        stackBonusBasisPoints: stackCompletionBonusBasisPoints,
        reputationMultiplierBasisPoints:
            reputationEarningsMultiplierBasisPoints,
      );

  int earningsCentsPerBill() {
    return PrestigeDefinition.billEarningsCents(
      baseDenominationValueCents: currentBillValueCents,
      billEarningsMultiplierBasisPoints: manualEarningsMultiplierBasisPoints,
      reputationMultiplierBasisPoints: reputationEarningsMultiplierBasisPoints,
    );
  }

  UpgradeStatus statusFor(UpgradeId id) {
    final def = IncrementalUpgrades.definitionFor(id);
    final level = _levelFor(id);
    final maxed = def.isMaxed(level);
    final nextCost = def.costToReachNext(level);
    final nextEffect = maxed ? null : def.effectAt(level + 1);
    final cash = totalCashCents;

    if (maxed) {
      return UpgradeStatus(
        id: id,
        level: level,
        maxLevel: def.maxLevel,
        currentEffectValue: def.effectAt(level),
        nextEffectValue: nextEffect,
        nextCostCents: nextCost,
        affordable: false,
        maxed: true,
        needCents: 0,
        nearAffordable: false,
        affordPercent: 100,
      );
    }

    final cost = nextCost!;
    if (cash >= cost) {
      return UpgradeStatus(
        id: id,
        level: level,
        maxLevel: def.maxLevel,
        currentEffectValue: def.effectAt(level),
        nextEffectValue: nextEffect,
        nextCostCents: nextCost,
        affordable: true,
        maxed: false,
        needCents: 0,
        nearAffordable: false,
        affordPercent: 100,
      );
    }

    return UpgradeStatus(
      id: id,
      level: level,
      maxLevel: def.maxLevel,
      currentEffectValue: def.effectAt(level),
      nextEffectValue: nextEffect,
      nextCostCents: nextCost,
      affordable: false,
      maxed: false,
      needCents: cost - cash,
      nearAffordable: cash * 4 >= cost * 3,
      affordPercent: ((cash * 100) ~/ cost).clamp(0, 99),
    );
  }

  void markFirstAffordableUpgradeCueShown() {
    if (_disposed || firstAffordableUpgradeCueShown) return;
    firstAffordableUpgradeCueShown = true;
    _markDirty();
    _scheduleDebouncedSave();
  }

  int _levelFor(UpgradeId id) {
    switch (id) {
      case UpgradeId.billsPerSwipe:
        return billsPerSwipeUpgradeLevel;
      case UpgradeId.billEarnings:
        return billEarningsUpgradeLevel;
      case UpgradeId.stackBonus:
        return stackBonusUpgradeLevel;
      case UpgradeId.autoCounter:
        return autoCounterUpgradeLevel;
    }
  }

  void _setLevel(UpgradeId id, int level) {
    switch (id) {
      case UpgradeId.billsPerSwipe:
        billsPerSwipeUpgradeLevel = level;
      case UpgradeId.billEarnings:
        billEarningsUpgradeLevel = level;
      case UpgradeId.stackBonus:
        stackBonusUpgradeLevel = level;
      case UpgradeId.autoCounter:
        autoCounterUpgradeLevel = level;
    }
  }

  void _log(String message) {
    if (kDebugMode) debugPrint('[MONEY_SAVE] $message');
  }

  void _upgradeLog(String message) {
    if (kDebugMode) debugPrint('[MONEY_UPGRADE] $message');
  }

  /// Load once at startup. Safe defaults if missing/malformed.
  Future<void> load() async {
    if (_disposed) return;
    _log('Save load started');
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(saveKey);
      if (raw == null || raw.isEmpty) {
        _log('No save found');
        _applyDefaults();
        _loaded = true;
        syncAutoScheduler();
        notifyListeners();
        return;
      }

      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        _log('Save rejected as malformed (not a map)');
        _applyDefaults();
        _loaded = true;
        syncAutoScheduler();
        notifyListeners();
        return;
      }

      final map = Map<String, dynamic>.from(decoded);
      if (!_applyValidatedMap(map)) {
        _log('Save rejected as malformed (validation failed)');
        _applyDefaults();
      } else {
        _log(
          'Save loaded cash=$totalCashCents remaining=$currentStackRemainingBills '
          'stacks=$branchCompletedStacks v=$saveVersion auto=$autoCounterUpgradeLevel '
          'stackDenom=${currentStackDenominationId.name} '
          'historyLen=${branchHistory.length}',
        );
        if (currentStackRemainingBills <= 0) {
          _log('Recovered zero-remaining stack → startNextStack (no bonus)');
          startNextStack(notify: false);
        }
      }
    } catch (e, st) {
      _log('Save load failed: $e\n$st');
      _applyDefaults();
    }
    _loaded = true;
    syncAutoScheduler();
    if (!_disposed) notifyListeners();
  }

  void _applyDefaults() {
    saveVersion = currentSaveVersion;
    branchNumber = 1;
    reputationPoints = 0;
    totalBranchesOpened = 0;
    totalCashCents = 0;
    currentStackRemainingBills = defaultStackStartingBills;
    currentStackStartingBills = defaultStackStartingBills;
    branchCompletedStacks = 0;
    branchLifetimeCashEarnedCents = 0;
    allTimeCashEarnedCents = 0;
    allTimeStacksCompleted = 0;
    branchHistory = [];
    currentStackDenominationId = DenominationId.one;
    selectedDenominationId = DenominationId.one;
    highestAcknowledgedDenominationId = DenominationId.one;
    billsPerSwipeUpgradeLevel = 0;
    billEarningsUpgradeLevel = 0;
    stackBonusUpgradeLevel = 0;
    autoCounterUpgradeLevel = 0;
    firstAffordableUpgradeCueShown = false;
    _autoAccumulator.clear();
    _clearOverdrive(resetSessionActivations: true);
    activeContracts = _generateFreshContracts();
    lastActiveAtUtcMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    lastOfflineResult = null;
    _offlineSettledLastActiveStamp = null;
  }

  bool _applyValidatedMap(Map<String, dynamic> map) {
    int readInt(String key, {required int fallback}) {
      final v = map[key];
      if (v is int) return v;
      if (v is num) return v.toInt();
      return fallback;
    }

    bool readBool(String key, {required bool fallback}) {
      final v = map[key];
      if (v is bool) return v;
      if (v is int) return v != 0;
      if (v is num) return v.toInt() != 0;
      return fallback;
    }

    final version = readInt('saveVersion', fallback: -1);
    final cash = readInt('totalCashCents', fallback: -1);
    final remaining = readInt('currentStackRemainingBills', fallback: -1);
    final starting = readInt('currentStackStartingBills', fallback: -1);
    final billValue = readInt('currentBillValueCents', fallback: -1);
    // Old saves (v1-v5) used the ambiguous field names; v6 renamed them to
    // make clear they are branch-scoped (reset on prestige).
    final stacks = version >= 6
        ? readInt('branchCompletedStacks', fallback: -1)
        : readInt('completedStacks', fallback: -1);
    final lifetime = version >= 6
        ? readInt('branchLifetimeCashEarnedCents', fallback: -1)
        : readInt('lifetimeCashEarnedCents', fallback: -1);

    if (version < 1 || version > 9) {
      return false;
    }
    if (cash < 0 || starting <= 0 || stacks < 0 || lifetime < 0) {
      return false;
    }
    if (version < 4 && billValue <= 0) {
      return false;
    }
    if (remaining < 0 || remaining > starting) {
      return false;
    }

    if (version == 1) {
      final bonusBps = readInt('stackCompletionBonusBasisPoints', fallback: -1);
      if (bonusBps < 0) return false;
    }

    totalCashCents = cash;
    currentStackRemainingBills = remaining;
    currentStackStartingBills = starting;
    branchCompletedStacks = stacks;
    branchLifetimeCashEarnedCents = lifetime;
    _autoAccumulator.clear();

    if (version == 1) {
      billsPerSwipeUpgradeLevel = 0;
      billEarningsUpgradeLevel = 0;
      stackBonusUpgradeLevel = 0;
      autoCounterUpgradeLevel = 0;
      _log('migrated v1 → v2');
      _log('migrated v2 → v3');
      _log('migrated v3 → v4');
      _migrateDenominationsToV4(lifetime);
      _migrateCueToV5();
      _migratePrestigeToV6();
      _migrateHistoryToV7();
      _migrateContractsToV8();
      _migrateOfflineToV9();
    } else if (version == 2) {
      billsPerSwipeUpgradeLevel = _validatedUpgradeLevel(
        readInt('billsPerSwipeUpgradeLevel', fallback: 0),
        IncrementalUpgrades.billsPerSwipe,
      );
      billEarningsUpgradeLevel = _validatedUpgradeLevel(
        readInt('billEarningsUpgradeLevel', fallback: 0),
        IncrementalUpgrades.billEarnings,
      );
      stackBonusUpgradeLevel = _validatedUpgradeLevel(
        readInt('stackBonusUpgradeLevel', fallback: 0),
        IncrementalUpgrades.stackBonus,
      );
      autoCounterUpgradeLevel = 0;
      _log('migrated v2 → v3');
      _log('migrated v3 → v4');
      _migrateDenominationsToV4(lifetime);
      _migrateCueToV5();
      _migratePrestigeToV6();
      _migrateHistoryToV7();
      _migrateContractsToV8();
      _migrateOfflineToV9();
    } else if (version == 3) {
      billsPerSwipeUpgradeLevel = _validatedUpgradeLevel(
        readInt('billsPerSwipeUpgradeLevel', fallback: 0),
        IncrementalUpgrades.billsPerSwipe,
      );
      billEarningsUpgradeLevel = _validatedUpgradeLevel(
        readInt('billEarningsUpgradeLevel', fallback: 0),
        IncrementalUpgrades.billEarnings,
      );
      stackBonusUpgradeLevel = _validatedUpgradeLevel(
        readInt('stackBonusUpgradeLevel', fallback: 0),
        IncrementalUpgrades.stackBonus,
      );
      autoCounterUpgradeLevel = _validatedUpgradeLevel(
        readInt('autoCounterUpgradeLevel', fallback: 0),
        IncrementalUpgrades.autoCounter,
      );
      _log('migrated v3 → v4');
      _migrateDenominationsToV4(lifetime);
      _migrateCueToV5();
      _migratePrestigeToV6();
      _migrateHistoryToV7();
      _migrateContractsToV8();
      _migrateOfflineToV9();
    } else if (version == 4) {
      billsPerSwipeUpgradeLevel = _validatedUpgradeLevel(
        readInt('billsPerSwipeUpgradeLevel', fallback: 0),
        IncrementalUpgrades.billsPerSwipe,
      );
      billEarningsUpgradeLevel = _validatedUpgradeLevel(
        readInt('billEarningsUpgradeLevel', fallback: 0),
        IncrementalUpgrades.billEarnings,
      );
      stackBonusUpgradeLevel = _validatedUpgradeLevel(
        readInt('stackBonusUpgradeLevel', fallback: 0),
        IncrementalUpgrades.stackBonus,
      );
      autoCounterUpgradeLevel = _validatedUpgradeLevel(
        readInt('autoCounterUpgradeLevel', fallback: 0),
        IncrementalUpgrades.autoCounter,
      );
      currentStackDenominationId = _validatedDenominationId(
        map['currentStackDenominationId'],
        lifetime,
        mustBeUnlocked: true,
      );
      selectedDenominationId = _validatedDenominationId(
        map['selectedDenominationId'],
        lifetime,
        mustBeUnlocked: true,
      );
      highestAcknowledgedDenominationId = _validatedAcknowledgedDenominationId(
        map['highestAcknowledgedDenominationId'],
        lifetime,
      );
      _migrateCueToV5();
      _migratePrestigeToV6();
      _migrateHistoryToV7();
      _migrateContractsToV8();
      _migrateOfflineToV9();
    } else if (version == 5) {
      billsPerSwipeUpgradeLevel = _validatedUpgradeLevel(
        readInt('billsPerSwipeUpgradeLevel', fallback: 0),
        IncrementalUpgrades.billsPerSwipe,
      );
      billEarningsUpgradeLevel = _validatedUpgradeLevel(
        readInt('billEarningsUpgradeLevel', fallback: 0),
        IncrementalUpgrades.billEarnings,
      );
      stackBonusUpgradeLevel = _validatedUpgradeLevel(
        readInt('stackBonusUpgradeLevel', fallback: 0),
        IncrementalUpgrades.stackBonus,
      );
      autoCounterUpgradeLevel = _validatedUpgradeLevel(
        readInt('autoCounterUpgradeLevel', fallback: 0),
        IncrementalUpgrades.autoCounter,
      );
      currentStackDenominationId = _validatedDenominationId(
        map['currentStackDenominationId'],
        lifetime,
        mustBeUnlocked: true,
      );
      selectedDenominationId = _validatedDenominationId(
        map['selectedDenominationId'],
        lifetime,
        mustBeUnlocked: true,
      );
      highestAcknowledgedDenominationId = _validatedAcknowledgedDenominationId(
        map['highestAcknowledgedDenominationId'],
        lifetime,
      );
      firstAffordableUpgradeCueShown = readBool(
        'firstAffordableUpgradeCueShown',
        fallback: false,
      );
      _migratePrestigeToV6();
      _migrateHistoryToV7();
      _migrateContractsToV8();
      _migrateOfflineToV9();
    } else if (version == 6) {
      // version == 6
      billsPerSwipeUpgradeLevel = _validatedUpgradeLevel(
        readInt('billsPerSwipeUpgradeLevel', fallback: 0),
        IncrementalUpgrades.billsPerSwipe,
      );
      billEarningsUpgradeLevel = _validatedUpgradeLevel(
        readInt('billEarningsUpgradeLevel', fallback: 0),
        IncrementalUpgrades.billEarnings,
      );
      stackBonusUpgradeLevel = _validatedUpgradeLevel(
        readInt('stackBonusUpgradeLevel', fallback: 0),
        IncrementalUpgrades.stackBonus,
      );
      autoCounterUpgradeLevel = _validatedUpgradeLevel(
        readInt('autoCounterUpgradeLevel', fallback: 0),
        IncrementalUpgrades.autoCounter,
      );
      currentStackDenominationId = _validatedDenominationId(
        map['currentStackDenominationId'],
        lifetime,
        mustBeUnlocked: true,
      );
      selectedDenominationId = _validatedDenominationId(
        map['selectedDenominationId'],
        lifetime,
        mustBeUnlocked: true,
      );
      highestAcknowledgedDenominationId = _validatedAcknowledgedDenominationId(
        map['highestAcknowledgedDenominationId'],
        lifetime,
      );
      firstAffordableUpgradeCueShown = readBool(
        'firstAffordableUpgradeCueShown',
        fallback: false,
      );

      branchNumber = readInt('branchNumber', fallback: 1);
      reputationPoints = readInt('reputationPoints', fallback: 0);
      totalBranchesOpened = readInt('totalBranchesOpened', fallback: 0);
      allTimeCashEarnedCents = readInt(
        'allTimeCashEarnedCents',
        fallback: branchLifetimeCashEarnedCents,
      );
      allTimeStacksCompleted = readInt(
        'allTimeStacksCompleted',
        fallback: branchCompletedStacks,
      );

      if (branchNumber < 1) branchNumber = 1;
      if (reputationPoints < 0) reputationPoints = 0;
      if (totalBranchesOpened < 0) totalBranchesOpened = 0;
      if (allTimeCashEarnedCents < branchLifetimeCashEarnedCents) {
        allTimeCashEarnedCents = branchLifetimeCashEarnedCents;
      }
      if (allTimeStacksCompleted < branchCompletedStacks) {
        allTimeStacksCompleted = branchCompletedStacks;
      }
      // Consistency: totalBranchesOpened should equal branchNumber - 1.
      if (totalBranchesOpened != branchNumber - 1) {
        _log(
          'Recovered branch/totalBranchesOpened mismatch '
          '(branch=$branchNumber opened=$totalBranchesOpened)',
        );
        // Prefer branchNumber as source of truth for opened count. Does
        // not grant reputation.
        totalBranchesOpened = branchNumber - 1;
      }

      _migrateHistoryToV7();
      _migrateContractsToV8();
      _migrateOfflineToV9();
    } else if (version == 7) {
      // version == 7
      billsPerSwipeUpgradeLevel = _validatedUpgradeLevel(
        readInt('billsPerSwipeUpgradeLevel', fallback: 0),
        IncrementalUpgrades.billsPerSwipe,
      );
      billEarningsUpgradeLevel = _validatedUpgradeLevel(
        readInt('billEarningsUpgradeLevel', fallback: 0),
        IncrementalUpgrades.billEarnings,
      );
      stackBonusUpgradeLevel = _validatedUpgradeLevel(
        readInt('stackBonusUpgradeLevel', fallback: 0),
        IncrementalUpgrades.stackBonus,
      );
      autoCounterUpgradeLevel = _validatedUpgradeLevel(
        readInt('autoCounterUpgradeLevel', fallback: 0),
        IncrementalUpgrades.autoCounter,
      );
      currentStackDenominationId = _validatedDenominationId(
        map['currentStackDenominationId'],
        lifetime,
        mustBeUnlocked: true,
      );
      selectedDenominationId = _validatedDenominationId(
        map['selectedDenominationId'],
        lifetime,
        mustBeUnlocked: true,
      );
      highestAcknowledgedDenominationId = _validatedAcknowledgedDenominationId(
        map['highestAcknowledgedDenominationId'],
        lifetime,
      );
      firstAffordableUpgradeCueShown = readBool(
        'firstAffordableUpgradeCueShown',
        fallback: false,
      );

      branchNumber = readInt('branchNumber', fallback: 1);
      reputationPoints = readInt('reputationPoints', fallback: 0);
      totalBranchesOpened = readInt('totalBranchesOpened', fallback: 0);
      allTimeCashEarnedCents = readInt(
        'allTimeCashEarnedCents',
        fallback: branchLifetimeCashEarnedCents,
      );
      allTimeStacksCompleted = readInt(
        'allTimeStacksCompleted',
        fallback: branchCompletedStacks,
      );

      if (branchNumber < 1) branchNumber = 1;
      if (reputationPoints < 0) reputationPoints = 0;
      if (totalBranchesOpened < 0) totalBranchesOpened = 0;
      if (allTimeCashEarnedCents < branchLifetimeCashEarnedCents) {
        allTimeCashEarnedCents = branchLifetimeCashEarnedCents;
      }
      if (allTimeStacksCompleted < branchCompletedStacks) {
        allTimeStacksCompleted = branchCompletedStacks;
      }
      // Consistency: totalBranchesOpened should equal branchNumber - 1.
      if (totalBranchesOpened != branchNumber - 1) {
        _log(
          'Recovered branch/totalBranchesOpened mismatch '
          '(branch=$branchNumber opened=$totalBranchesOpened)',
        );
        // Prefer branchNumber as source of truth for opened count. Does
        // not grant reputation.
        totalBranchesOpened = branchNumber - 1;
      }

      branchHistory = _parseBranchHistory(map['branchHistory']);
      _migrateContractsToV8();
      _migrateOfflineToV9();
    } else if (version == 8) {
      // version == 8
      billsPerSwipeUpgradeLevel = _validatedUpgradeLevel(
        readInt('billsPerSwipeUpgradeLevel', fallback: 0),
        IncrementalUpgrades.billsPerSwipe,
      );
      billEarningsUpgradeLevel = _validatedUpgradeLevel(
        readInt('billEarningsUpgradeLevel', fallback: 0),
        IncrementalUpgrades.billEarnings,
      );
      stackBonusUpgradeLevel = _validatedUpgradeLevel(
        readInt('stackBonusUpgradeLevel', fallback: 0),
        IncrementalUpgrades.stackBonus,
      );
      autoCounterUpgradeLevel = _validatedUpgradeLevel(
        readInt('autoCounterUpgradeLevel', fallback: 0),
        IncrementalUpgrades.autoCounter,
      );
      currentStackDenominationId = _validatedDenominationId(
        map['currentStackDenominationId'],
        lifetime,
        mustBeUnlocked: true,
      );
      selectedDenominationId = _validatedDenominationId(
        map['selectedDenominationId'],
        lifetime,
        mustBeUnlocked: true,
      );
      highestAcknowledgedDenominationId = _validatedAcknowledgedDenominationId(
        map['highestAcknowledgedDenominationId'],
        lifetime,
      );
      firstAffordableUpgradeCueShown = readBool(
        'firstAffordableUpgradeCueShown',
        fallback: false,
      );

      branchNumber = readInt('branchNumber', fallback: 1);
      reputationPoints = readInt('reputationPoints', fallback: 0);
      totalBranchesOpened = readInt('totalBranchesOpened', fallback: 0);
      allTimeCashEarnedCents = readInt(
        'allTimeCashEarnedCents',
        fallback: branchLifetimeCashEarnedCents,
      );
      allTimeStacksCompleted = readInt(
        'allTimeStacksCompleted',
        fallback: branchCompletedStacks,
      );

      if (branchNumber < 1) branchNumber = 1;
      if (reputationPoints < 0) reputationPoints = 0;
      if (totalBranchesOpened < 0) totalBranchesOpened = 0;
      if (allTimeCashEarnedCents < branchLifetimeCashEarnedCents) {
        allTimeCashEarnedCents = branchLifetimeCashEarnedCents;
      }
      if (allTimeStacksCompleted < branchCompletedStacks) {
        allTimeStacksCompleted = branchCompletedStacks;
      }
      if (totalBranchesOpened != branchNumber - 1) {
        _log(
          'Recovered branch/totalBranchesOpened mismatch '
          '(branch=$branchNumber opened=$totalBranchesOpened)',
        );
        totalBranchesOpened = branchNumber - 1;
      }

      branchHistory = _parseBranchHistory(map['branchHistory']);
      activeContracts = _loadAndValidateContracts(map['activeContracts']);
      _clearOverdrive(resetSessionActivations: true);
      _migrateOfflineToV9();
    } else {
      // version == 9
      billsPerSwipeUpgradeLevel = _validatedUpgradeLevel(
        readInt('billsPerSwipeUpgradeLevel', fallback: 0),
        IncrementalUpgrades.billsPerSwipe,
      );
      billEarningsUpgradeLevel = _validatedUpgradeLevel(
        readInt('billEarningsUpgradeLevel', fallback: 0),
        IncrementalUpgrades.billEarnings,
      );
      stackBonusUpgradeLevel = _validatedUpgradeLevel(
        readInt('stackBonusUpgradeLevel', fallback: 0),
        IncrementalUpgrades.stackBonus,
      );
      autoCounterUpgradeLevel = _validatedUpgradeLevel(
        readInt('autoCounterUpgradeLevel', fallback: 0),
        IncrementalUpgrades.autoCounter,
      );
      currentStackDenominationId = _validatedDenominationId(
        map['currentStackDenominationId'],
        lifetime,
        mustBeUnlocked: true,
      );
      selectedDenominationId = _validatedDenominationId(
        map['selectedDenominationId'],
        lifetime,
        mustBeUnlocked: true,
      );
      highestAcknowledgedDenominationId = _validatedAcknowledgedDenominationId(
        map['highestAcknowledgedDenominationId'],
        lifetime,
      );
      firstAffordableUpgradeCueShown = readBool(
        'firstAffordableUpgradeCueShown',
        fallback: false,
      );

      branchNumber = readInt('branchNumber', fallback: 1);
      reputationPoints = readInt('reputationPoints', fallback: 0);
      totalBranchesOpened = readInt('totalBranchesOpened', fallback: 0);
      allTimeCashEarnedCents = readInt(
        'allTimeCashEarnedCents',
        fallback: branchLifetimeCashEarnedCents,
      );
      allTimeStacksCompleted = readInt(
        'allTimeStacksCompleted',
        fallback: branchCompletedStacks,
      );

      if (branchNumber < 1) branchNumber = 1;
      if (reputationPoints < 0) reputationPoints = 0;
      if (totalBranchesOpened < 0) totalBranchesOpened = 0;
      if (allTimeCashEarnedCents < branchLifetimeCashEarnedCents) {
        allTimeCashEarnedCents = branchLifetimeCashEarnedCents;
      }
      if (allTimeStacksCompleted < branchCompletedStacks) {
        allTimeStacksCompleted = branchCompletedStacks;
      }
      if (totalBranchesOpened != branchNumber - 1) {
        _log(
          'Recovered branch/totalBranchesOpened mismatch '
          '(branch=$branchNumber opened=$totalBranchesOpened)',
        );
        totalBranchesOpened = branchNumber - 1;
      }

      branchHistory = _parseBranchHistory(map['branchHistory']);
      activeContracts = _loadAndValidateContracts(map['activeContracts']);
      lastActiveAtUtcMs = readInt('lastActiveAtUtcMs', fallback: 0);
      if (lastActiveAtUtcMs <= 0) {
        lastActiveAtUtcMs = DateTime.now().toUtc().millisecondsSinceEpoch;
        _dirty = true;
      }
      saveVersion = currentSaveVersion;
      _clearOverdrive(resetSessionActivations: true);
    }
    return true;
  }

  List<BranchHistoryEntry> _parseBranchHistory(Object? raw) {
    if (raw is! List) return [];
    final out = <BranchHistoryEntry>[];
    for (final item in raw) {
      final entry = BranchHistoryEntry.tryParse(item);
      if (entry != null) out.add(entry);
    }
    // Keep at most maxBranchHistoryEntries; if more, keep newest (assume
    // chronological oldest-first ordering in storage).
    if (out.length > PrestigeDefinition.maxBranchHistoryEntries) {
      return out.sublist(out.length - PrestigeDefinition.maxBranchHistoryEntries);
    }
    return out;
  }

  void _migrateCueToV5() {
    final established =
        branchCompletedStacks > 0 ||
        branchLifetimeCashEarnedCents > 0 ||
        billsPerSwipeUpgradeLevel > 0 ||
        billEarningsUpgradeLevel > 0 ||
        stackBonusUpgradeLevel > 0 ||
        autoCounterUpgradeLevel > 0;
    firstAffordableUpgradeCueShown = established;
    _dirty = true;
    _log('migrated v4 → v5');
  }

  void _migrateDenominationsToV4(int lifetime) {
    currentStackDenominationId = DenominationId.one;
    selectedDenominationId = DenominationId.one;
    highestAcknowledgedDenominationId = Denominations.highestUnlockedByLifetime(
      lifetime,
    );
    _dirty = true;
  }

  /// Introduces branch/reputation prestige state for saves migrated from
  /// v5 or earlier. All prior lifetime earnings become the founding branch's
  /// history; no Reputation is retroactively granted.
  void _migratePrestigeToV6() {
    branchNumber = 1;
    reputationPoints = 0;
    totalBranchesOpened = 0;
    allTimeCashEarnedCents = branchLifetimeCashEarnedCents;
    allTimeStacksCompleted = branchCompletedStacks;
    _dirty = true;
    _log('migrated v5 → v6');
  }

  /// Introduces persisted branch history for saves migrated from v6 or
  /// earlier. No history entries exist yet for branches completed before
  /// this feature was added.
  void _migrateHistoryToV7() {
    branchHistory = [];
    _dirty = true;
    _log('migrated v6 → v7');
  }

  /// Introduces Branch Contracts for saves migrated from v7 or earlier.
  /// Progress starts at zero — historical play is not retroactively credited.
  void _migrateContractsToV8() {
    _clearOverdrive(resetSessionActivations: true);
    activeContracts = _generateFreshContracts();
    _dirty = true;
    _log('migrated v7 → v8');
  }

  /// Introduces offline last-active timestamp. No retroactive offline awards.
  void _migrateOfflineToV9() {
    lastActiveAtUtcMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    lastOfflineResult = null;
    _offlineSettledLastActiveStamp = lastActiveAtUtcMs;
    saveVersion = currentSaveVersion;
    _dirty = true;
    _log('migrated v8 → v9');
  }

  DenominationId _validatedDenominationId(
    Object? raw,
    int lifetime, {
    required bool mustBeUnlocked,
  }) {
    final parsed =
        Denominations.tryParseId(raw?.toString()) ?? DenominationId.one;
    if (mustBeUnlocked && !Denominations.isUnlocked(parsed, lifetime)) {
      return DenominationId.one;
    }
    return parsed;
  }

  DenominationId _validatedAcknowledgedDenominationId(
    Object? raw,
    int lifetime,
  ) {
    final parsed =
        Denominations.tryParseId(raw?.toString()) ?? DenominationId.one;
    if (parsed == DenominationId.one) return DenominationId.one;
    if (!Denominations.isUnlocked(parsed, lifetime)) {
      return Denominations.highestUnlockedByLifetime(lifetime);
    }
    return parsed;
  }

  int _validatedUpgradeLevel(int raw, UpgradeDefinition def) {
    if (raw < 0 || raw > def.maxLevel) {
      _log('Upgrade level out of range ($raw) → 0 for ${def.id.name}');
      return 0;
    }
    return raw;
  }

  /// Selects the denomination for the next untouched stack.
  ///
  /// Returns false if [id] is locked or this progress object is disposed.
  bool selectDenomination(DenominationId id) {
    if (_disposed || !isDenominationUnlocked(id)) {
      return false;
    }
    selectedDenominationId = id;
    if (isStackUntouched) {
      currentStackDenominationId = id;
    }
    _markDirty();
    if (!_disposed) notifyListeners();
    _scheduleDebouncedSave();
    return true;
  }

  List<DenominationId> _detectAndAcknowledgeUnlocks() {
    final currentHighest = Denominations.byId(
      highestAcknowledgedDenominationId,
    ).sortOrder;
    final newlyUnlocked = <DenominationId>[];

    for (final d in Denominations.ordered) {
      if (d.sortOrder > currentHighest &&
          Denominations.isUnlocked(d.id, branchLifetimeCashEarnedCents)) {
        newlyUnlocked.add(d.id);
      }
    }

    if (newlyUnlocked.isEmpty) {
      return newlyUnlocked;
    }

    var highest = highestAcknowledgedDenominationId;
    for (final id in newlyUnlocked) {
      if (Denominations.byId(id).sortOrder >
          Denominations.byId(highest).sortOrder) {
        highest = id;
      }
    }
    highestAcknowledgedDenominationId = highest;
    return newlyUnlocked;
  }

  void _clearOverdrive({required bool resetSessionActivations}) {
    _overdrive.clear();
    _overdriveUiNotifyAccumMs = 0;
    if (resetSessionActivations) {
      _overdrive.activationsThisSession = 0;
    }
  }

  List<ActiveContract> _generateFreshContracts() {
    return ContractCatalog.generateFreshBranch(
      branchNumber: branchNumber < 1 ? 1 : branchNumber,
      stackBaseValueCents: stackBaseValueCents,
      cheapestNextUpgradeCostCents: cheapestNextUpgradeCostCents,
      autoCounterOwned: autoCounterUpgradeLevel > 0,
      allUpgradesMaxed: allNormalUpgradesMaxed,
    );
  }

  List<ActiveContract> _loadAndValidateContracts(Object? raw) {
    final parsed = <ActiveContract?>[];
    if (raw is List) {
      for (final item in raw) {
        if (item is Map<String, dynamic>) {
          parsed.add(ActiveContract.tryFromJson(item));
        } else if (item is Map) {
          parsed.add(
            ActiveContract.tryFromJson(Map<String, dynamic>.from(item)),
          );
        } else {
          parsed.add(null);
        }
      }
    }
    return ContractCatalog.validateOrRepair(
      loaded: parsed,
      branchNumber: branchNumber,
      stackBaseValueCents: stackBaseValueCents,
      cheapestNextUpgradeCostCents: cheapestNextUpgradeCostCents,
      autoCounterOwned: autoCounterUpgradeLevel > 0,
      allUpgradesMaxed: allNormalUpgradesMaxed,
    );
  }

  /// Applies Overdrive charge/extend for one committed manual swipe.
  OverdriveSwipeResult _applyOverdriveOnManualSwipe() {
    if (!isOverdriveAvailable || _disposed) {
      return OverdriveSwipeResult.ignored;
    }

    if (_overdrive.active) {
      final before = _overdrive.remainingActiveMs;
      final next = math.min(
        OverdriveDefinition.maxActiveDurationMs,
        before + OverdriveDefinition.extensionPerSwipeMs,
      );
      _overdrive.remainingActiveMs = next;
      return OverdriveSwipeResult(
        chargeAdded: 0,
        activated: false,
        extended: next > before,
        chargeAfter: 0,
        remainingActiveMs: next,
        active: true,
      );
    }

    final charge = math.min(
      OverdriveDefinition.maxCharge,
      _overdrive.charge + OverdriveDefinition.chargePerManualSwipe,
    );
    _overdrive.charge = charge;
    if (charge < OverdriveDefinition.maxCharge) {
      return OverdriveSwipeResult(
        chargeAdded: OverdriveDefinition.chargePerManualSwipe,
        activated: false,
        extended: false,
        chargeAfter: charge,
        remainingActiveMs: 0,
        active: false,
      );
    }

    _overdrive.charge = 0;
    _overdrive.active = true;
    _overdrive.remainingActiveMs = OverdriveDefinition.baseActiveDurationMs;
    _overdrive.activationsThisSession += 1;
    _overdriveUiNotifyAccumMs = 0;
    return OverdriveSwipeResult(
      chargeAdded: OverdriveDefinition.chargePerManualSwipe,
      activated: true,
      extended: false,
      chargeAfter: 0,
      remainingActiveMs: _overdrive.remainingActiveMs,
      active: true,
    );
  }

  void _expireOverdrive() {
    if (!_overdrive.active) return;
    _overdrive.active = false;
    _overdrive.remainingActiveMs = 0;
    _overdrive.charge = 0;
    _overdriveUiNotifyAccumMs = 0;
  }

  /// Advances Overdrive remaining duration using capped elapsed ms.
  void _tickOverdrive(int elapsedMs) {
    if (!_overdrive.active || elapsedMs <= 0) return;
    final next = _overdrive.remainingActiveMs - elapsedMs;
    if (next <= 0) {
      _expireOverdrive();
      if (!_disposed) notifyListeners();
      return;
    }
    _overdrive.remainingActiveMs = next;
    _overdriveUiNotifyAccumMs += elapsedMs;
    if (_overdriveUiNotifyAccumMs >= 150) {
      _overdriveUiNotifyAccumMs = 0;
      if (!_disposed) notifyListeners();
    }
  }

  void _applyContractProgress({
    int manualSwipes = 0,
    int manualBills = 0,
    int automaticBills = 0,
    int completedStacks = 0,
    int upgradePurchases = 0,
    int overdriveActivations = 0,
  }) {
    if (activeContracts.isEmpty) return;
    var changed = false;
    final newlyReady = <ActiveContract>[];
    final next = <ActiveContract>[];

    for (final c in activeContracts) {
      var updated = c;
      final beforeComplete = c.isComplete;
      switch (c.type) {
        case ContractType.manualSwipes:
          updated = updated.withProgressDelta(manualSwipes);
        case ContractType.manualBills:
          updated = updated.withProgressDelta(manualBills);
        case ContractType.automaticBills:
          updated = updated.withProgressDelta(automaticBills);
        case ContractType.completedStacks:
          updated = updated.withProgressDelta(completedStacks);
        case ContractType.upgradePurchases:
          updated = updated.withProgressDelta(upgradePurchases);
        case ContractType.overdriveActivations:
          updated = updated.withProgressDelta(overdriveActivations);
      }
      if (!identical(updated, c) && updated.progress != c.progress) {
        changed = true;
      }
      if (!beforeComplete &&
          updated.isComplete &&
          !c.completionAcknowledged) {
        updated = updated.copyWith(completionAcknowledged: true);
        newlyReady.add(updated);
        changed = true;
      }
      next.add(updated);
    }

    if (!changed) return;
    activeContracts = next;
    _markDirty();
    for (final c in newlyReady) {
      onContractBecameReady?.call(c);
    }
  }

  /// Counts [amount] bills, spanning stack boundaries if needed.
  ///
  /// Manual swipes pass [billsPerSwipe]. Auto ticks pass accumulated bills.
  /// Earnings use the Bill Earnings multiplier; completion bonuses use base
  /// denomination only. Bills per Swipe is never applied here — callers pass
  /// the correct amount.
  CountBillsResult countBills(
    int amount, {
    CountingSource source = CountingSource.manual,
  }) {
    if (amount <= 0 || !_loaded || _disposed) {
      return CountBillsResult.empty.copyWith(
        remainingBillsAfterTransaction: currentStackRemainingBills,
        baseBillValueCents: currentBillValueCents,
        requestedBills: amount < 0 ? 0 : amount,
        source: source,
        startingDenominationId: currentStackDenominationId,
        endingDenominationId: currentStackDenominationId,
      );
    }

    final startingDenominationId = currentStackDenominationId;
    final multiplierBps = manualEarningsMultiplierBasisPoints;
    final bonusBps = stackCompletionBonusBasisPoints;
    final reputationMultiplierBps = reputationEarningsMultiplierBasisPoints;
    final startingBills = currentStackStartingBills;
    var remainingToCount = amount;
    var billsProcessed = 0;
    var manualEarnings = 0;
    var bonuses = 0;
    var stacksCompleted = 0;

    while (remainingToCount > 0) {
      if (currentStackRemainingBills <= 0) {
        startNextStack(notify: false);
      }

      final base = currentBillValueCents;
      final perBill = PrestigeDefinition.billEarningsCents(
        baseDenominationValueCents: base,
        billEarningsMultiplierBasisPoints: multiplierBps,
        reputationMultiplierBasisPoints: reputationMultiplierBps,
      );
      final take = math.min(remainingToCount, currentStackRemainingBills);
      if (take <= 0) break;

      final value = take * perBill;
      currentStackRemainingBills -= take;
      remainingToCount -= take;
      billsProcessed += take;
      manualEarnings += value;
      totalCashCents += value;
      branchLifetimeCashEarnedCents += value;
      allTimeCashEarnedCents += value;

      if (currentStackRemainingBills == 0) {
        final bonus = PrestigeDefinition.stackCompletionBonusCents(
          stackStartingBills: startingBills,
          baseDenominationValueCents: base,
          stackBonusBasisPoints: bonusBps,
          reputationMultiplierBasisPoints: reputationMultiplierBps,
        );
        totalCashCents += bonus;
        branchLifetimeCashEarnedCents += bonus;
        allTimeCashEarnedCents += bonus;
        bonuses += bonus;
        branchCompletedStacks += 1;
        allTimeStacksCompleted += 1;
        stacksCompleted += 1;
        startNextStack(notify: false);
      }
    }

    final endingDenominationId = currentStackDenominationId;
    final denominationChanged = startingDenominationId != endingDenominationId;

    final newlyUnlocked = _detectAndAcknowledgeUnlocks();
    if (newlyUnlocked.isNotEmpty) {
      onDenominationsUnlocked?.call(newlyUnlocked);
    }

    var overdriveActivated = false;
    if (!_applyingOffline) {
      if (source == CountingSource.manual && billsProcessed > 0) {
        final od = _applyOverdriveOnManualSwipe();
        overdriveActivated = od.activated;
        _applyContractProgress(
          manualSwipes: 1,
          manualBills: billsProcessed,
          completedStacks: stacksCompleted,
          overdriveActivations: od.activated ? 1 : 0,
        );
        if (od.activated) {
          onOverdriveActivated?.call();
        }
      } else if (source == CountingSource.automatic && billsProcessed > 0) {
        _applyContractProgress(
          automaticBills: billsProcessed,
          completedStacks: stacksCompleted,
        );
      }
    } else if (source == CountingSource.automatic && billsProcessed > 0) {
      // Offline: progress only automatic bills / stacks (no Overdrive / manual).
      _applyContractProgress(
        automaticBills: billsProcessed,
        completedStacks: stacksCompleted,
      );
    }

    _markDirty();
    if (!_applyingOffline) {
      if (stacksCompleted > 0 || overdriveActivated) {
        unawaited(saveNow());
      } else {
        _scheduleDebouncedSave();
      }
      if (!_disposed) notifyListeners();
    }

    return CountBillsResult(
      requestedBills: amount,
      billsProcessed: billsProcessed,
      baseBillValueCents: Denominations.byId(
        startingDenominationId,
      ).baseValueCents,
      manualEarningsCents: manualEarnings,
      completionBonusCents: bonuses,
      totalEarnedCents: manualEarnings + bonuses,
      completedStacks: stacksCompleted,
      remainingBillsAfterTransaction: currentStackRemainingBills,
      stackCompleted: stacksCompleted > 0,
      source: source,
      startingDenominationId: startingDenominationId,
      endingDenominationId: endingDenominationId,
      denominationChanged: denominationChanged,
    );
  }

  /// Advances Auto Counter by [elapsedMs] and processes whole bills.
  ///
  /// Returns null when no whole bill was produced (no listener notify).
  CountBillsResult? tickAutomatic(int elapsedMs) {
    if (!_loaded || _disposed || !_appActive) return null;
    final rate = effectiveAutoRateMilliBillsPerSecond;
    if (rate <= 0) return null;

    final bills = _autoAccumulator.advance(
      rateMilliBillsPerSecond: rate,
      elapsedMs: elapsedMs,
    );
    if (bills <= 0) return null;
    final result = countBills(bills, source: CountingSource.automatic);
    onAutomaticTransaction?.call(result);
    return result;
  }

  void startNextStack({bool notify = true}) {
    currentStackDenominationId = selectedDenominationId;
    currentStackRemainingBills = currentStackStartingBills;
    if (notify && !_disposed) notifyListeners();
  }

  UpgradePurchaseResult purchaseBillsPerSwipeUpgrade() =>
      _purchase(UpgradeId.billsPerSwipe);

  UpgradePurchaseResult purchaseBillEarningsUpgrade() =>
      _purchase(UpgradeId.billEarnings);

  UpgradePurchaseResult purchaseStackBonusUpgrade() =>
      _purchase(UpgradeId.stackBonus);

  UpgradePurchaseResult purchaseAutoCounterUpgrade() =>
      _purchase(UpgradeId.autoCounter);

  UpgradePurchaseResult _purchase(UpgradeId id) {
    if (!_loaded || _disposed) {
      return UpgradePurchaseResult.insufficientFunds;
    }

    final def = IncrementalUpgrades.definitionFor(id);
    final level = _levelFor(id);
    if (def.isMaxed(level)) {
      _upgradeLog('rejected type=${id.name} reason=maxLevel');
      return UpgradePurchaseResult.maxLevel;
    }

    final cost = def.costToReachNext(level)!;
    if (totalCashCents < cost) {
      _upgradeLog('rejected type=${id.name} reason=insufficientFunds');
      return UpgradePurchaseResult.insufficientFunds;
    }

    totalCashCents -= cost;
    _setLevel(id, level + 1);
    _applyContractProgress(upgradePurchases: 1);
    _markDirty();
    if (id == UpgradeId.autoCounter) {
      // Overdrive becomes available; start from empty charge.
      if (autoCounterUpgradeLevel == 1 && level == 0) {
        _clearOverdrive(resetSessionActivations: false);
      }
      syncAutoScheduler();
    }
    if (!_disposed) notifyListeners();
    _scheduleDebouncedSave();
    _upgradeLog('purchased type=${id.name} level=${level + 1} costCents=$cost');
    return UpgradePurchaseResult.purchased;
  }

  /// App foreground/background for live automation.
  ///
  /// Inactive: stop scheduler and stamp [lastActiveAtUtcMs].
  /// Active: resume live Auto Counter (offline settlement is separate).
  void setAppActive(bool active) {
    if (_disposed) return;
    if (_appActive == active) return;
    _appActive = active;
    if (!active) {
      _stopAutoScheduler(resetAnchor: true);
      touchLastActiveTimestamp();
    } else {
      syncAutoScheduler();
    }
  }

  /// Updates [lastActiveAtUtcMs] to now (or [nowUtcMs]) without awarding.
  void touchLastActiveTimestamp({int? nowUtcMs}) {
    if (_disposed) return;
    lastActiveAtUtcMs =
        nowUtcMs ?? DateTime.now().toUtc().millisecondsSinceEpoch;
    _markDirty();
  }

  /// Settles capped offline Auto Counter earnings at most once per away stamp.
  ///
  /// Must not be called from [build]. Earnings are authoritative before any UI.
  OfflineEarningsResult? applyOfflineEarningsIfDue({int? nowUtcMs}) {
    if (!_loaded || _disposed || _offlineApplyInFlight) return null;

    final now = nowUtcMs ?? DateTime.now().toUtc().millisecondsSinceEpoch;
    if (autoCounterUpgradeLevel <= 0 || baseAutoRateMilliBillsPerSecond <= 0) {
      lastActiveAtUtcMs = now;
      _offlineSettledLastActiveStamp = now;
      _markDirty();
      unawaited(saveNow());
      return null;
    }

    final last = lastActiveAtUtcMs;
    if (last <= 0) {
      lastActiveAtUtcMs = now;
      _offlineSettledLastActiveStamp = now;
      _markDirty();
      unawaited(saveNow());
      return null;
    }

    final settled = _offlineSettledLastActiveStamp;
    if (settled != null && last <= settled) {
      return null;
    }

    final preview = OfflineEarningsCalculator.preview(
      nowUtcMs: now,
      lastActiveAtUtcMs: last,
      baseAutoRateMilliBillsPerSecond: baseAutoRateMilliBillsPerSecond,
    );

    if (preview.clockInvalid) {
      _log('Recovered malformed offline timestamp');
      lastActiveAtUtcMs = now;
      _offlineSettledLastActiveStamp = now;
      _markDirty();
      unawaited(saveNow());
      return null;
    }

    if (!preview.hasBills) {
      lastActiveAtUtcMs = now;
      _offlineSettledLastActiveStamp = math.max(settled ?? 0, last);
      _markDirty();
      unawaited(saveNow());
      return null;
    }

    _offlineApplyInFlight = true;
    final prevUnlock = onDenominationsUnlocked;
    final prevContract = onContractBecameReady;
    final prevAuto = onAutomaticTransaction;
    final collectedUnlocks = <DenominationId>[];
    var newlyReady = 0;
    onDenominationsUnlocked = (ids) => collectedUnlocks.addAll(ids);
    onContractBecameReady = (_) => newlyReady += 1;
    onAutomaticTransaction = null;

    final prestigeBefore = prestigePreview.isEligible;
    final startingDenom = currentStackDenominationId;
    final cashBefore = totalCashCents;

    OfflineEarningsResult? result;
    try {
      _applyingOffline = true;
      final economy = countBills(
        preview.wholeBills,
        source: CountingSource.automatic,
      );
      final prestigeAfter = prestigePreview.isEligible;
      result = OfflineEarningsResult(
        awayDurationMs: preview.awayDurationMs,
        creditedDurationMs: preview.creditedDurationMs,
        wasCapped: preview.wasCapped,
        offlineRateMilliBillsPerSecond: preview.offlineRateMilliBillsPerSecond,
        billsProcessed: economy.billsProcessed,
        cashEarnedCents: totalCashCents - cashBefore,
        stacksCompleted: economy.completedStacks,
        startingDenominationId: startingDenom,
        endingDenominationId: currentStackDenominationId,
        newlyUnlocked: List<DenominationId>.unmodifiable(collectedUnlocks),
        newlyReadyContractCount: newlyReady,
        prestigeBecameEligible: !prestigeBefore && prestigeAfter,
        prestigeEligibleAfter: prestigeAfter,
      );
      lastOfflineResult = result;
      _log(
        'Offline settled awayMs=${preview.awayDurationMs} '
        'creditedMs=${preview.creditedDurationMs} '
        'bills=${economy.billsProcessed} '
        'cash=${result.cashEarnedCents} '
        'stacks=${economy.completedStacks}',
      );
    } finally {
      _applyingOffline = false;
      onDenominationsUnlocked = prevUnlock;
      onContractBecameReady = prevContract;
      onAutomaticTransaction = prevAuto;
      lastActiveAtUtcMs = now;
      _offlineSettledLastActiveStamp = math.max(settled ?? 0, last);
      _offlineApplyInFlight = false;
      _markDirty();
      if (!_disposed) notifyListeners();
      // Cancel stale debounce so pre-offline writes cannot win.
      _saveTimer?.cancel();
      _saveTimer = null;
      _maxSaveTimer?.cancel();
      _maxSaveTimer = null;
      unawaited(saveNow());
    }
    return result;
  }

  /// Stops/starts the live Auto Counter timer without touching last-active.
  void setLiveAutoPaused(bool paused) {
    if (_disposed || !_loaded) return;
    if (paused) {
      _stopAutoScheduler(resetAnchor: true);
    } else if (_appActive) {
      syncAutoScheduler();
    }
  }

  /// Starts/stops the single Auto Counter timer based on rate + lifecycle.
  void syncAutoScheduler() {
    if (_disposed ||
        !_loaded ||
        !_appActive ||
        baseAutoRateMilliBillsPerSecond <= 0) {
      _stopAutoScheduler(resetAnchor: false);
      return;
    }
    if (_autoTimer != null) return;

    _autoWatch
      ..reset()
      ..start();
    _autoLastElapsedMs = 0;
    _overdriveUiNotifyAccumMs = 0;
    _autoTimer = Timer.periodic(autoTickPeriod, (_) {
      if (_disposed || !_appActive) return;
      final now = _autoWatch.elapsedMilliseconds;
      var delta = now - _autoLastElapsedMs;
      _autoLastElapsedMs = now;
      if (delta <= 0) return;
      if (delta > maxAutoElapsedMsPerTick) {
        delta = maxAutoElapsedMsPerTick;
      }
      _tickOverdrive(delta);
      tickAutomatic(delta);
    });
  }

  void _stopAutoScheduler({required bool resetAnchor}) {
    _autoTimer?.cancel();
    _autoTimer = null;
    _autoWatch.stop();
    if (resetAnchor) {
      _autoLastElapsedMs = 0;
      _autoWatch.reset();
    }
  }

  /// Clears fractional auto progress (used by reset). Does not notify.
  void clearAutoProgress() {
    _autoAccumulator.clear();
  }

  /// Test-only: advance Overdrive remaining duration without auto bills.
  @visibleForTesting
  void debugTickOverdriveMs(int elapsedMs) {
    _tickOverdrive(elapsedMs);
  }

  /// Appends a completed-branch entry, trimming to the oldest-first cap.
  void _appendBranchHistory(BranchHistoryEntry entry) {
    branchHistory.add(entry);
    if (branchHistory.length > PrestigeDefinition.maxBranchHistoryEntries) {
      branchHistory = branchHistory.sublist(
        branchHistory.length - PrestigeDefinition.maxBranchHistoryEntries,
      );
    }
  }

  /// Attempts to prestige (Open New Branch): converts current-branch
  /// lifetime earnings into permanent Reputation, then resets branch
  /// progression while preserving all-time totals and Reputation.
  OpenNewBranchResult openNewBranch() {
    if (_disposed || !_loaded) return OpenNewBranchResult.notEligible;
    if (_openingNewBranch) return OpenNewBranchResult.alreadyProcessing;
    _openingNewBranch = true;
    try {
      final preview = prestigePreview;
      if (!preview.isEligible) {
        return OpenNewBranchResult.notEligible;
      }

      // Recalculate from live state (do not trust stale preview object).
      final hundredUnlocked = isDenominationUnlocked(DenominationId.hundred);
      if (!PrestigeDefinition.isEligible(
        branchLifetimeCashEarnedCents: branchLifetimeCashEarnedCents,
        hundredDenominationUnlocked: hundredUnlocked,
      )) {
        return OpenNewBranchResult.notEligible;
      }

      final gained = PrestigeDefinition.reputationGainedFromBranchEarnings(
        branchLifetimeCashEarnedCents,
      );
      final reputationBefore = reputationPoints;
      final branchBefore = branchNumber;
      final lifetimeBefore = branchLifetimeCashEarnedCents;
      final stacksBefore = branchCompletedStacks;

      // Cancel pending saves so stale pre-prestige write cannot win.
      _saveTimer?.cancel();
      _saveTimer = null;
      _maxSaveTimer?.cancel();
      _maxSaveTimer = null;
      _dirtySince = null;

      // Stop auto safely.
      _stopAutoScheduler(resetAnchor: true);
      clearAutoProgress();

      // Apply permanent gains.
      reputationPoints = reputationBefore + gained;
      branchNumber = branchBefore + 1;
      totalBranchesOpened = totalBranchesOpened + 1;

      _appendBranchHistory(
        BranchHistoryEntry(
          completedBranchNumber: branchBefore,
          newBranchNumber: branchNumber,
          reputationGained: gained,
          reputationTotalAfter: reputationPoints,
          branchEarningsCents: lifetimeBefore,
          branchCompletedStacks: stacksBefore,
          permanentMultiplierBasisPointsAfter:
              PrestigeDefinition.reputationEarningsMultiplierBasisPoints(
            reputationPoints,
          ),
          openedAtUtcMs: DateTime.now().toUtc().millisecondsSinceEpoch,
        ),
      );

      // Reset branch progression (NOT calling full _applyDefaults).
      totalCashCents = 0;
      branchLifetimeCashEarnedCents = 0;
      branchCompletedStacks = 0;
      currentStackStartingBills = defaultStackStartingBills;
      currentStackRemainingBills = defaultStackStartingBills;
      currentStackDenominationId = DenominationId.one;
      selectedDenominationId = DenominationId.one;
      highestAcknowledgedDenominationId = DenominationId.one;
      billsPerSwipeUpgradeLevel = 0;
      billEarningsUpgradeLevel = 0;
      stackBonusUpgradeLevel = 0;
      autoCounterUpgradeLevel = 0;
      // Eligible player is not a beginner.
      firstAffordableUpgradeCueShown = true;

      // Preserve: reputationPoints, branchNumber, totalBranchesOpened,
      // allTimeCashEarnedCents, allTimeStacksCompleted, branchHistory.

      _clearOverdrive(resetSessionActivations: true);
      activeContracts = _generateFreshContracts();
      lastActiveAtUtcMs = DateTime.now().toUtc().millisecondsSinceEpoch;
      lastOfflineResult = null;
      _offlineSettledLastActiveStamp = lastActiveAtUtcMs;

      _dirty = true;
      if (!_disposed) notifyListeners();
      unawaited(saveNow());

      return OpenNewBranchResult(
        outcome: OpenNewBranchOutcome.completed,
        reputationGained: gained,
        reputationBefore: reputationBefore,
        reputationAfter: reputationPoints,
        branchNumberBefore: branchBefore,
        branchNumberAfter: branchNumber,
        branchLifetimeBeforeCents: lifetimeBefore,
      );
    } finally {
      _openingNewBranch = false;
    }
  }

  Future<void> resetProgressForDebugging() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    _maxSaveTimer?.cancel();
    _maxSaveTimer = null;
    _dirtySince = null;
    _dirty = false;
    _stopAutoScheduler(resetAnchor: true);
    _applyDefaults();
    if (!_disposed) notifyListeners();
    await saveNow();
    _log('Progress reset');
  }

  /// Authoritative contract claim. UI must not invent rewards.
  ContractClaimResult claimContract(String contractId) {
    if (!_loaded || _disposed) return ContractClaimResult.notFound;
    if (_claimingContract) return ContractClaimResult.alreadyProcessing;
    _claimingContract = true;
    try {
      final index = activeContracts.indexWhere((c) => c.id == contractId);
      if (index < 0) return ContractClaimResult.notFound;
      final contract = activeContracts[index];
      if (!contract.isComplete) return ContractClaimResult.notComplete;

      final reward = contract.rewardCents;
      totalCashCents += reward;
      branchLifetimeCashEarnedCents += reward;
      allTimeCashEarnedCents += reward;

      final newlyUnlocked = _detectAndAcknowledgeUnlocks();
      if (newlyUnlocked.isNotEmpty) {
        onDenominationsUnlocked?.call(newlyUnlocked);
      }

      final replacement = ContractCatalog.nextAfterClaim(
        claimed: contract,
        branchNumber: branchNumber,
        stackBaseValueCents: stackBaseValueCents,
        cheapestNextUpgradeCostCents: cheapestNextUpgradeCostCents,
        autoCounterOwned: autoCounterUpgradeLevel > 0,
        allUpgradesMaxed: allNormalUpgradesMaxed,
      );

      final next = List<ActiveContract>.from(activeContracts);
      next[index] = replacement;
      activeContracts = next;

      _markDirty();
      if (!_disposed) notifyListeners();
      unawaited(saveNow());

      return ContractClaimResult(
        outcome: ContractClaimOutcome.claimed,
        rewardCents: reward,
        claimedContractId: contractId,
        replacement: replacement,
      );
    } finally {
      _claimingContract = false;
    }
  }

  void _markDirty() {
    _dirty = true;
    _dirtySince ??= DateTime.now();
    _ensureMaxSaveTimer();
  }

  void _ensureMaxSaveTimer() {
    if (_maxSaveTimer != null) return;
    _maxSaveTimer = Timer(maxDirtySaveInterval, () {
      _maxSaveTimer = null;
      if (_dirty && !_disposed) {
        unawaited(saveNow());
      }
    });
  }

  void _scheduleDebouncedSave() {
    _log('Save scheduled');
    _saveTimer?.cancel();
    _saveTimer = Timer(saveDebounce, () {
      unawaited(saveNow());
    });
  }

  Future<void> saveNow() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    _maxSaveTimer?.cancel();
    _maxSaveTimer = null;
    _dirtySince = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = <String, dynamic>{
        'saveVersion': currentSaveVersion,
        'branchNumber': branchNumber,
        'reputationPoints': reputationPoints,
        'totalBranchesOpened': totalBranchesOpened,
        'totalCashCents': totalCashCents,
        'currentStackRemainingBills': currentStackRemainingBills,
        'currentStackStartingBills': currentStackStartingBills,
        'currentBillValueCents': currentBillValueCents,
        'branchLifetimeCashEarnedCents': branchLifetimeCashEarnedCents,
        'allTimeCashEarnedCents': allTimeCashEarnedCents,
        'branchCompletedStacks': branchCompletedStacks,
        'allTimeStacksCompleted': allTimeStacksCompleted,
        'billsPerSwipeUpgradeLevel': billsPerSwipeUpgradeLevel,
        'billEarningsUpgradeLevel': billEarningsUpgradeLevel,
        'stackBonusUpgradeLevel': stackBonusUpgradeLevel,
        'autoCounterUpgradeLevel': autoCounterUpgradeLevel,
        'currentStackDenominationId': Denominations.idToStorage(
          currentStackDenominationId,
        ),
        'selectedDenominationId': Denominations.idToStorage(
          selectedDenominationId,
        ),
        'highestAcknowledgedDenominationId': Denominations.idToStorage(
          highestAcknowledgedDenominationId,
        ),
        'firstAffordableUpgradeCueShown': firstAffordableUpgradeCueShown,
        'branchHistory': [for (final e in branchHistory) e.toJson()],
        'activeContracts': [for (final c in activeContracts) c.toJson()],
        'lastActiveAtUtcMs': lastActiveAtUtcMs,
      };
      saveVersion = currentSaveVersion;
      await prefs.setString(saveKey, jsonEncode(payload));
      _dirty = false;
      _log('Save completed');
    } catch (e, st) {
      _log('Save failed: $e\n$st');
    }
  }

  Future<void> flushIfDirty() async {
    if (_dirty) await saveNow();
  }

  @override
  void dispose() {
    _stopAutoScheduler(resetAnchor: true);
    _saveTimer?.cancel();
    _saveTimer = null;
    _maxSaveTimer?.cancel();
    _maxSaveTimer = null;
    if (_dirty) {
      unawaited(saveNow());
    }
    _disposed = true;
    super.dispose();
  }
}

extension on CountBillsResult {
  CountBillsResult copyWith({
    int? requestedBills,
    int? billsProcessed,
    int? baseBillValueCents,
    int? manualEarningsCents,
    int? completionBonusCents,
    int? totalEarnedCents,
    int? completedStacks,
    int? remainingBillsAfterTransaction,
    bool? stackCompleted,
    CountingSource? source,
    DenominationId? startingDenominationId,
    DenominationId? endingDenominationId,
    bool? denominationChanged,
  }) {
    return CountBillsResult(
      requestedBills: requestedBills ?? this.requestedBills,
      billsProcessed: billsProcessed ?? this.billsProcessed,
      baseBillValueCents: baseBillValueCents ?? this.baseBillValueCents,
      manualEarningsCents: manualEarningsCents ?? this.manualEarningsCents,
      completionBonusCents: completionBonusCents ?? this.completionBonusCents,
      totalEarnedCents: totalEarnedCents ?? this.totalEarnedCents,
      completedStacks: completedStacks ?? this.completedStacks,
      remainingBillsAfterTransaction:
          remainingBillsAfterTransaction ?? this.remainingBillsAfterTransaction,
      stackCompleted: stackCompleted ?? this.stackCompleted,
      source: source ?? this.source,
      startingDenominationId:
          startingDenominationId ?? this.startingDenominationId,
      endingDenominationId: endingDenominationId ?? this.endingDenominationId,
      denominationChanged: denominationChanged ?? this.denominationChanged,
    );
  }
}
