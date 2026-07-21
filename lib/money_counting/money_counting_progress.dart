import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auto_counter_accumulator.dart';
import 'denominations.dart';
import 'incremental_upgrades.dart';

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
  static const currentSaveVersion = 5;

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
  int completedStacks = 0;
  int lifetimeCashEarnedCents = 0;

  DenominationId currentStackDenominationId = DenominationId.one;
  DenominationId selectedDenominationId = DenominationId.one;
  DenominationId highestAcknowledgedDenominationId = DenominationId.one;

  int billsPerSwipeUpgradeLevel = 0;
  int billEarningsUpgradeLevel = 0;
  int stackBonusUpgradeLevel = 0;
  int autoCounterUpgradeLevel = 0;
  bool firstAffordableUpgradeCueShown = false;

  bool _loaded = false;
  bool _dirty = false;
  bool _disposed = false;
  bool _appActive = true;
  Timer? _saveTimer;
  Timer? _maxSaveTimer;
  DateTime? _dirtySince;

  Timer? _autoTimer;
  final Stopwatch _autoWatch = Stopwatch();
  int _autoLastElapsedMs = 0;
  final AutoCounterAccumulator _autoAccumulator = AutoCounterAccumulator();

  /// Optional UI hook for automatic transactions (visual feedback only).
  void Function(CountBillsResult result)? onAutomaticTransaction;

  /// Optional UI hook when new denominations unlock during counting.
  void Function(List<DenominationId> newlyUnlocked)? onDenominationsUnlocked;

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
      Denominations.isUnlocked(id, lifetimeCashEarnedCents);

  int get billsPerSwipe =>
      IncrementalUpgrades.billsPerSwipe.effectAt(billsPerSwipeUpgradeLevel);

  int get manualEarningsMultiplierBasisPoints =>
      IncrementalUpgrades.billEarnings.effectAt(billEarningsUpgradeLevel);

  int get stackCompletionBonusBasisPoints =>
      IncrementalUpgrades.stackBonus.effectAt(stackBonusUpgradeLevel);

  /// Milli-bills per second (0 = off).
  int get autoRateMilliBillsPerSecond =>
      IncrementalUpgrades.autoCounter.effectAt(autoCounterUpgradeLevel);

  int get stackBaseValueCents =>
      currentStackStartingBills * currentBillValueCents;

  int get stackCompletionBonusCents =>
      (stackBaseValueCents * stackCompletionBonusBasisPoints) ~/ 10000;

  int earningsCentsPerBill() {
    return (currentBillValueCents * manualEarningsMultiplierBasisPoints) ~/
        10000;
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
          'stacks=$completedStacks v=$saveVersion auto=$autoCounterUpgradeLevel '
          'stackDenom=${currentStackDenominationId.name}',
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
    totalCashCents = 0;
    currentStackRemainingBills = defaultStackStartingBills;
    currentStackStartingBills = defaultStackStartingBills;
    completedStacks = 0;
    lifetimeCashEarnedCents = 0;
    currentStackDenominationId = DenominationId.one;
    selectedDenominationId = DenominationId.one;
    highestAcknowledgedDenominationId = DenominationId.one;
    billsPerSwipeUpgradeLevel = 0;
    billEarningsUpgradeLevel = 0;
    stackBonusUpgradeLevel = 0;
    autoCounterUpgradeLevel = 0;
    firstAffordableUpgradeCueShown = false;
    _autoAccumulator.clear();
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
    final stacks = readInt('completedStacks', fallback: -1);
    final lifetime = readInt('lifetimeCashEarnedCents', fallback: -1);

    if (version < 1 || version > 5) {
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
    completedStacks = stacks;
    lifetimeCashEarnedCents = lifetime;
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
    } else {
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
      saveVersion = currentSaveVersion;
    }
    return true;
  }

  void _migrateCueToV5() {
    final established = completedStacks > 0 ||
        lifetimeCashEarnedCents > 0 ||
        billsPerSwipeUpgradeLevel > 0 ||
        billEarningsUpgradeLevel > 0 ||
        stackBonusUpgradeLevel > 0 ||
        autoCounterUpgradeLevel > 0;
    firstAffordableUpgradeCueShown = established;
    saveVersion = currentSaveVersion;
    _dirty = true;
    _log('migrated v4 → v5');
  }

  void _migrateDenominationsToV4(int lifetime) {
    currentStackDenominationId = DenominationId.one;
    selectedDenominationId = DenominationId.one;
    highestAcknowledgedDenominationId =
        Denominations.highestUnlockedByLifetime(lifetime);
    saveVersion = currentSaveVersion;
    _dirty = true;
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
    final currentHighest =
        Denominations.byId(highestAcknowledgedDenominationId).sortOrder;
    final newlyUnlocked = <DenominationId>[];

    for (final d in Denominations.ordered) {
      if (d.sortOrder > currentHighest &&
          Denominations.isUnlocked(d.id, lifetimeCashEarnedCents)) {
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
      final perBill = (base * multiplierBps) ~/ 10000;
      final take = math.min(remainingToCount, currentStackRemainingBills);
      if (take <= 0) break;

      final value = take * perBill;
      currentStackRemainingBills -= take;
      remainingToCount -= take;
      billsProcessed += take;
      manualEarnings += value;
      totalCashCents += value;
      lifetimeCashEarnedCents += value;

      if (currentStackRemainingBills == 0) {
        final bonus = (startingBills * base * bonusBps) ~/ 10000;
        totalCashCents += bonus;
        lifetimeCashEarnedCents += bonus;
        bonuses += bonus;
        completedStacks += 1;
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

    _markDirty();
    if (stacksCompleted > 0) {
      unawaited(saveNow());
    } else {
      _scheduleDebouncedSave();
    }
    if (!_disposed) notifyListeners();

    return CountBillsResult(
      requestedBills: amount,
      billsProcessed: billsProcessed,
      baseBillValueCents:
          Denominations.byId(startingDenominationId).baseValueCents,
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
    final rate = autoRateMilliBillsPerSecond;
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
    _markDirty();
    if (id == UpgradeId.autoCounter) {
      syncAutoScheduler();
    }
    if (!_disposed) notifyListeners();
    _scheduleDebouncedSave();
    _upgradeLog(
      'purchased type=${id.name} level=${level + 1} costCents=$cost',
    );
    return UpgradePurchaseResult.purchased;
  }

  /// App foreground/background for live automation only (no offline earnings).
  void setAppActive(bool active) {
    if (_disposed) return;
    if (_appActive == active) return;
    _appActive = active;
    if (!active) {
      _stopAutoScheduler(resetAnchor: true);
    } else {
      syncAutoScheduler();
    }
  }

  /// Starts/stops the single Auto Counter timer based on rate + lifecycle.
  void syncAutoScheduler() {
    if (_disposed || !_loaded || !_appActive || autoRateMilliBillsPerSecond <= 0) {
      _stopAutoScheduler(resetAnchor: false);
      return;
    }
    if (_autoTimer != null) return;

    _autoWatch
      ..reset()
      ..start();
    _autoLastElapsedMs = 0;
    _autoTimer = Timer.periodic(autoTickPeriod, (_) {
      if (_disposed || !_appActive) return;
      final now = _autoWatch.elapsedMilliseconds;
      var delta = now - _autoLastElapsedMs;
      _autoLastElapsedMs = now;
      if (delta <= 0) return;
      if (delta > maxAutoElapsedMsPerTick) {
        delta = maxAutoElapsedMsPerTick;
      }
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
        'totalCashCents': totalCashCents,
        'currentStackRemainingBills': currentStackRemainingBills,
        'currentStackStartingBills': currentStackStartingBills,
        'currentBillValueCents': currentBillValueCents,
        'completedStacks': completedStacks,
        'lifetimeCashEarnedCents': lifetimeCashEarnedCents,
        'billsPerSwipeUpgradeLevel': billsPerSwipeUpgradeLevel,
        'billEarningsUpgradeLevel': billEarningsUpgradeLevel,
        'stackBonusUpgradeLevel': stackBonusUpgradeLevel,
        'autoCounterUpgradeLevel': autoCounterUpgradeLevel,
        'currentStackDenominationId':
            Denominations.idToStorage(currentStackDenominationId),
        'selectedDenominationId':
            Denominations.idToStorage(selectedDenominationId),
        'highestAcknowledgedDenominationId':
            Denominations.idToStorage(highestAcknowledgedDenominationId),
        'firstAffordableUpgradeCueShown': firstAffordableUpgradeCueShown,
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
      remainingBillsAfterTransaction: remainingBillsAfterTransaction ??
          this.remainingBillsAfterTransaction,
      stackCompleted: stackCompleted ?? this.stackCompleted,
      source: source ?? this.source,
      startingDenominationId:
          startingDenominationId ?? this.startingDenominationId,
      endingDenominationId: endingDenominationId ?? this.endingDenominationId,
      denominationChanged: denominationChanged ?? this.denominationChanged,
    );
  }
}
