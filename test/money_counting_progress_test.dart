import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_tycoon/money_counting/denominations.dart';
import 'package:money_tycoon/money_counting/incremental_upgrade_dock.dart';
import 'package:money_tycoon/money_counting/incremental_upgrades.dart';
import 'package:money_tycoon/money_counting/money_counting_progress.dart';
import 'package:money_tycoon/money_counting/money_formatter.dart';
import 'package:money_tycoon/money_counting/session_balance_metrics.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
  });

  Future<MoneyCountingProgress> loadedProgress() async {
    final p = MoneyCountingProgress();
    await p.load();
    return p;
  }

  group('MoneyFormatter', () {
    test('formats whole and fractional dollars', () {
      expect(MoneyFormatter.formatCents(0), r'$0');
      expect(MoneyFormatter.formatCents(100), r'$1');
      expect(MoneyFormatter.formatCents(125), r'$1.25');
      expect(MoneyFormatter.formatCents(250), r'$2.50');
      expect(MoneyFormatter.formatCents(300), r'$3');
      expect(MoneyFormatter.formatCents(6000), r'$60');
      expect(MoneyFormatter.formatCents(100000), r'$1,000');
      expect(MoneyFormatter.formatCents(1200000), r'$12,000');
      expect(MoneyFormatter.formatSignedCents(200), r'+$2');
    });

    test('formats compact K/M/B values', () {
      expect(MoneyFormatter.formatCentsCompact(99900), r'$999');
      expect(MoneyFormatter.formatCentsCompact(100000), r'$1K');
      expect(MoneyFormatter.formatCentsCompact(125000), r'$1.25K');
      expect(MoneyFormatter.formatCentsCompact(1250000), r'$12.5K');
      expect(MoneyFormatter.formatCentsCompact(12500000), r'$125K');
      expect(MoneyFormatter.formatCentsCompact(125000000), r'$1.25M');
      expect(MoneyFormatter.formatCentsCompact(250000000), r'$2.5M');
      expect(MoneyFormatter.formatCentsCompact(10000000000), r'$100M');
      expect(MoneyFormatter.formatCentsCompact(100000000000), r'$1B');
      expect(MoneyFormatter.formatCentsCompact(250000000000), r'$2.5B');
      expect(MoneyFormatter.formatCentsCompact(7500), r'$75');
    });
  });

  group('upgrade tables', () {
    test('bills per swipe level 1 costs exactly \$60', () async {
      final p = await loadedProgress();
      p.totalCashCents = 6000;
      expect(
        p.purchaseBillsPerSwipeUpgrade(),
        UpgradePurchaseResult.purchased,
      );
      expect(p.billsPerSwipeUpgradeLevel, 1);
      expect(p.billsPerSwipe, 2);
      expect(p.totalCashCents, 0);
      expect(p.branchLifetimeCashEarnedCents, 0);
    });

    test('rejects insufficient funds without changing state', () async {
      final p = await loadedProgress();
      p.totalCashCents = 5999;
      expect(
        p.purchaseBillsPerSwipeUpgrade(),
        UpgradePurchaseResult.insufficientFunds,
      );
      expect(p.billsPerSwipeUpgradeLevel, 0);
      expect(p.totalCashCents, 5999);
    });

    test('rejects past max level 6', () async {
      final p = await loadedProgress();
      p.billsPerSwipeUpgradeLevel = 6;
      p.totalCashCents = 99999999;
      expect(
        p.purchaseBillsPerSwipeUpgrade(),
        UpgradePurchaseResult.maxLevel,
      );
      expect(p.billsPerSwipeUpgradeLevel, 6);
      expect(p.billsPerSwipe, 20);
      expect(p.totalCashCents, 99999999);
    });

    test('level 6 effects match Prompt 6 tables', () {
      expect(IncrementalUpgrades.billsPerSwipe.effectAt(6), 20);
      expect(IncrementalUpgrades.billEarnings.effectAt(6), 80000);
      expect(IncrementalUpgrades.stackBonus.effectAt(6), 15000);
      expect(IncrementalUpgrades.autoCounter.effectAt(6), 15000);
      expect(IncrementalUpgrades.billsPerSwipe.costToReachNext(5), 6000000);
      expect(IncrementalUpgrades.billEarnings.costToReachNext(5), 16000000);
      expect(IncrementalUpgrades.stackBonus.costToReachNext(5), 20000000);
      expect(IncrementalUpgrades.autoCounter.costToReachNext(5), 45000000);
    });

    test('bill earnings uses integer cents and does not change denomination',
        () async {
      final p = await loadedProgress();
      p.totalCashCents = 14000;
      expect(p.purchaseBillEarningsUpgrade(), UpgradePurchaseResult.purchased);
      expect(p.currentBillValueCents, 100);
      expect(p.manualEarningsMultiplierBasisPoints, 12500);
      expect(p.earningsCentsPerBill(), 125);
    });

    test('stack bonus level 1 is 15% of base stack value', () async {
      final p = await loadedProgress();
      p.totalCashCents = 18000;
      expect(p.purchaseStackBonusUpgrade(), UpgradePurchaseResult.purchased);
      expect(p.stackCompletionBonusBasisPoints, 1500);
      expect(p.stackCompletionBonusCents, 1500); // $15
    });

    test('near-affordable is true at 75% of next cost', () async {
      final p = await loadedProgress();
      // Bills per Swipe L1 costs $60 → 75% = $45
      p.totalCashCents = 4500;
      final status = p.statusFor(UpgradeId.billsPerSwipe);
      expect(status.affordable, isFalse);
      expect(status.nearAffordable, isTrue);
      expect(status.affordPercent, 75);
      expect(status.needCents, 1500);

      p.totalCashCents = 4499;
      final below = p.statusFor(UpgradeId.billsPerSwipe);
      expect(below.nearAffordable, isFalse);
    });

    test('cheapest-next summary uses smallest needCents', () async {
      final p = await loadedProgress();
      // BPS needs $60; Bill Earnings needs $140; Stack $180; Auto $450
      p.totalCashCents = 2000; // $20 → closest to BPS ($40 more)
      final summary = AffordableUpgradeSummary.from(p);
      expect(summary.affordableCount, 0);
      expect(summary.label, r'Next: Bills per Swipe · $40 more');

      p.totalCashCents = 6000;
      final affordable = AffordableUpgradeSummary.from(p);
      expect(affordable.label, '1 upgrade available');
    });
  });

  group('countBills', () {
    test('multi-stack boundary: 5 bills with 2 remaining', () async {
      final p = await loadedProgress();
      p.currentStackRemainingBills = 2;
      p.billEarningsUpgradeLevel = 0;
      p.stackBonusUpgradeLevel = 0;

      final result = p.countBills(5);

      expect(result.requestedBills, 5);
      expect(result.billsProcessed, 5);
      expect(result.completedStacks, 1);
      expect(result.completionBonusCents, 1000); // $10
      expect(result.manualEarningsCents, 500); // 5 × $1
      expect(result.totalEarnedCents, 1500);
      expect(p.currentStackRemainingBills, 97);
      expect(p.branchCompletedStacks, 1);
      expect(p.totalCashCents, 1500);
      expect(p.branchLifetimeCashEarnedCents, 1500);
    });

    test('manual multiplier does not affect completion bonus', () async {
      final p = await loadedProgress();
      p.billEarningsUpgradeLevel = 1; // 1.25×
      p.currentStackRemainingBills = 1;

      final result = p.countBills(1);
      expect(result.manualEarningsCents, 125);
      expect(result.completionBonusCents, 1000); // still 10% of $100 base
      expect(result.totalEarnedCents, 1125);
    });
  });

  group('save migration', () {
    test('migrates v1 save without losing Prompt 1 progress', () async {
      final v1 = {
        'saveVersion': 1,
        'totalCashCents': 11000,
        'currentStackRemainingBills': 42,
        'currentStackStartingBills': 100,
        'currentBillValueCents': 100,
        'stackCompletionBonusBasisPoints': 1000,
        'completedStacks': 1,
        'lifetimeCashEarnedCents': 11000,
      };
      SharedPreferences.setMockInitialValues({
        MoneyCountingProgress.saveKey: jsonEncode(v1),
      });

      final p = MoneyCountingProgress();
      await p.load();

      expect(p.totalCashCents, 11000);
      expect(p.currentStackRemainingBills, 42);
      expect(p.branchCompletedStacks, 1);
      expect(p.branchLifetimeCashEarnedCents, 11000);
      expect(p.allTimeCashEarnedCents, 11000);
      expect(p.allTimeStacksCompleted, 1);
      expect(p.branchNumber, 1);
      expect(p.reputationPoints, 0);
      expect(p.billsPerSwipeUpgradeLevel, 0);
      expect(p.billEarningsUpgradeLevel, 0);
      expect(p.stackBonusUpgradeLevel, 0);
      expect(p.autoCounterUpgradeLevel, 0);
      expect(p.stackCompletionBonusBasisPoints, 1000);
      expect(p.saveVersion, 9);
      expect(p.firstAffordableUpgradeCueShown, isTrue);
      expect(p.currentStackDenominationId, DenominationId.one);
    });

    test('migrates v2 save and sets Auto Counter to 0', () async {
      final v2 = {
        'saveVersion': 2,
        'totalCashCents': 25000,
        'currentStackRemainingBills': 70,
        'currentStackStartingBills': 100,
        'currentBillValueCents': 100,
        'completedStacks': 2,
        'lifetimeCashEarnedCents': 30000,
        'billsPerSwipeUpgradeLevel': 1,
        'billEarningsUpgradeLevel': 2,
        'stackBonusUpgradeLevel': 1,
      };
      SharedPreferences.setMockInitialValues({
        MoneyCountingProgress.saveKey: jsonEncode(v2),
      });

      final p = MoneyCountingProgress();
      await p.load();

      expect(p.totalCashCents, 25000);
      expect(p.currentStackRemainingBills, 70);
      expect(p.billsPerSwipeUpgradeLevel, 1);
      expect(p.billEarningsUpgradeLevel, 2);
      expect(p.stackBonusUpgradeLevel, 1);
      expect(p.autoCounterUpgradeLevel, 0);
      expect(p.saveVersion, 9);
      expect(p.firstAffordableUpgradeCueShown, isTrue);
      expect(p.currentStackDenominationId, DenominationId.one);
    });

    test('migrates v4 → v5 and skips cue for established saves', () async {
      final v4 = {
        'saveVersion': 4,
        'totalCashCents': 5000,
        'currentStackRemainingBills': 80,
        'currentStackStartingBills': 100,
        'completedStacks': 1,
        'lifetimeCashEarnedCents': 12000,
        'billsPerSwipeUpgradeLevel': 0,
        'billEarningsUpgradeLevel': 0,
        'stackBonusUpgradeLevel': 0,
        'autoCounterUpgradeLevel': 0,
        'currentStackDenominationId': 'one',
        'selectedDenominationId': 'one',
        'highestAcknowledgedDenominationId': 'one',
      };
      SharedPreferences.setMockInitialValues({
        MoneyCountingProgress.saveKey: jsonEncode(v4),
      });

      final p = MoneyCountingProgress();
      await p.load();

      expect(p.saveVersion, 9);
      expect(p.firstAffordableUpgradeCueShown, isTrue);
      expect(p.totalCashCents, 5000);
      expect(p.branchCompletedStacks, 1);
      p.dispose();
    });

    test('fresh v5 save keeps first-affordable cue unset', () async {
      final p = await loadedProgress();
      expect(p.saveVersion, 9);
      expect(p.firstAffordableUpgradeCueShown, isFalse);
      p.markFirstAffordableUpgradeCueShown();
      expect(p.firstAffordableUpgradeCueShown, isTrue);
      p.dispose();
    });
  });

  group('auto counter', () {
    test('level 1 costs \$450 and yields 500 milli-bills/sec', () async {
      final p = await loadedProgress();
      p.totalCashCents = 45000;
      expect(p.purchaseAutoCounterUpgrade(), UpgradePurchaseResult.purchased);
      expect(p.autoCounterUpgradeLevel, 1);
      expect(p.autoRateMilliBillsPerSecond, 500);
      expect(p.totalCashCents, 0);
      p.setAppActive(false);
      await p.flushIfDirty();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      p.dispose();
    });

    test('auto tick uses earnings multiplier, not bills-per-swipe', () async {
      final p = await loadedProgress();
      p.billsPerSwipeUpgradeLevel = 3; // 5 bills/swipe — must not apply
      p.billEarningsUpgradeLevel = 2; // 1.50×
      p.autoCounterUpgradeLevel = 2;

      final result = p.tickAutomatic(1000); // 1000 milli-bills/sec × 1000ms → 1 bill
      expect(result, isNotNull);
      expect(result!.billsProcessed, 1);
      expect(result.source, CountingSource.automatic);
      expect(result.manualEarningsCents, 150); // $1.50
      expect(p.currentStackRemainingBills, 99);
      await Future<void>.delayed(const Duration(milliseconds: 700));
      p.dispose();
    });

    test('auto tick can complete a stack and award one bonus', () async {
      final p = await loadedProgress();
      p.currentStackRemainingBills = 1;
      p.autoCounterUpgradeLevel = 2; // 1 bill/sec
      final result = p.tickAutomatic(1000);
      expect(result, isNotNull);
      expect(result!.stackCompleted, isTrue);
      expect(result.completionBonusCents, 1000);
      expect(p.currentStackRemainingBills, 100);
      expect(p.branchCompletedStacks, 1);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      p.dispose();
    });
  });

  group('session metrics', () {
    test('manual and auto earnings estimates exclude stack bonus', () {
      expect(
        SessionBalanceMetrics.manualEarningsPerSwipeCents(
          billsPerSwipe: 2,
          billValueCents: 100,
          earningsMultiplierBasisPoints: 12500,
        ),
        250,
      );
      expect(
        SessionBalanceMetrics.autoEarningsPerSecondCents(
          rateMilliBillsPerSecond: 500,
          billValueCents: 500,
          earningsMultiplierBasisPoints: 10000,
        ),
        250, // 0.5 × $5
      );
    });
  });

  group('reset', () {
    test('clears upgrade levels including Auto Counter and cue flag', () async {
      final p = await loadedProgress();
      p.totalCashCents = 50000;
      p.billsPerSwipeUpgradeLevel = 2;
      p.billEarningsUpgradeLevel = 1;
      p.stackBonusUpgradeLevel = 3;
      p.autoCounterUpgradeLevel = 2;
      p.branchCompletedStacks = 4;
      p.branchLifetimeCashEarnedCents = 99999;
      p.firstAffordableUpgradeCueShown = true;
      // Simulate leftover fractional progress.
      p.tickAutomatic(100);
      expect(p.autoProgressUnits, greaterThan(0));

      await p.resetProgressForDebugging();

      expect(p.totalCashCents, 0);
      expect(p.billsPerSwipeUpgradeLevel, 0);
      expect(p.billEarningsUpgradeLevel, 0);
      expect(p.stackBonusUpgradeLevel, 0);
      expect(p.autoCounterUpgradeLevel, 0);
      expect(p.autoProgressUnits, 0);
      expect(p.branchCompletedStacks, 0);
      expect(p.branchLifetimeCashEarnedCents, 0);
      expect(p.allTimeCashEarnedCents, 0);
      expect(p.allTimeStacksCompleted, 0);
      expect(p.branchNumber, 1);
      expect(p.reputationPoints, 0);
      expect(p.totalBranchesOpened, 0);
      expect(p.firstAffordableUpgradeCueShown, isFalse);
      expect(p.saveVersion, 9);
      expect(p.isAutoSchedulerRunning, isFalse);
      p.dispose();
    });
  });
}
