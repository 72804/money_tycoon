import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_tycoon/money_counting/denominations.dart';
import 'package:money_tycoon/money_counting/incremental_upgrades.dart';
import 'package:money_tycoon/money_counting/money_counting_progress.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<MoneyCountingProgress> loaded() async {
    final p = MoneyCountingProgress();
    await p.load();
    return p;
  }

  group('denominations', () {
    test('fresh save starts on \$1 current and selected', () async {
      final p = await loaded();
      expect(p.currentStackDenominationId, DenominationId.one);
      expect(p.selectedDenominationId, DenominationId.one);
      expect(p.highestAcknowledgedDenominationId, DenominationId.one);
      expect(p.currentBillValueCents, 100);
      expect(p.saveVersion, 9);
      p.dispose();
    });

    test('\$5 unlocks at exactly \$800 lifetime, not \$799.99', () async {
      expect(Denominations.isUnlocked(DenominationId.five, 79999), isFalse);
      expect(Denominations.isUnlocked(DenominationId.five, 80000), isTrue);
    });

    test('\$10 unlocks at exactly \$8,000 lifetime', () {
      expect(Denominations.isUnlocked(DenominationId.ten, 799999), isFalse);
      expect(Denominations.isUnlocked(DenominationId.ten, 800000), isTrue);
    });

    test('spending does not relock denominations', () async {
      final p = await loaded();
      p.branchLifetimeCashEarnedCents = 100000;
      expect(p.isDenominationUnlocked(DenominationId.five), isTrue);
      p.totalCashCents = 0;
      expect(p.isDenominationUnlocked(DenominationId.five), isTrue);
      p.dispose();
    });

    test('partial stack keeps current denom and sets next selected', () async {
      final p = await loaded();
      p.branchLifetimeCashEarnedCents = 100000;
      p.currentStackRemainingBills = 90;
      expect(p.isStackUntouched, isFalse);
      expect(p.selectDenomination(DenominationId.five), isTrue);
      expect(p.currentStackDenominationId, DenominationId.one);
      expect(p.selectedDenominationId, DenominationId.five);
      p.setAppActive(false);
      await Future<void>.delayed(const Duration(milliseconds: 700));
      p.dispose();
    });

    test('untouched stack switches immediately', () async {
      final p = await loaded();
      p.branchLifetimeCashEarnedCents = 100000;
      expect(p.isStackUntouched, isTrue);
      expect(p.selectDenomination(DenominationId.five), isTrue);
      expect(p.currentStackDenominationId, DenominationId.five);
      expect(p.selectedDenominationId, DenominationId.five);
      expect(p.currentBillValueCents, 500);
      expect(p.stackBaseValueCents, 50000);
      p.setAppActive(false);
      await Future<void>.delayed(const Duration(milliseconds: 700));
      p.dispose();
    });

    test('stack completion applies selected denomination', () async {
      final p = await loaded();
      p.branchLifetimeCashEarnedCents = 100000;
      p.currentStackRemainingBills = 1;
      p.selectedDenominationId = DenominationId.five;
      final result = p.countBills(1);
      expect(result.stackCompleted, isTrue);
      expect(p.currentStackDenominationId, DenominationId.five);
      expect(p.currentStackRemainingBills, 100);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      p.dispose();
    });

    test('boundary crossing mixes \$5 and \$10 earnings exactly', () async {
      final p = await loaded();
      p.branchLifetimeCashEarnedCents = 1000000;
      p.currentStackDenominationId = DenominationId.five;
      p.selectedDenominationId = DenominationId.ten;
      p.currentStackRemainingBills = 2;
      p.billEarningsUpgradeLevel = 0;
      p.stackBonusUpgradeLevel = 0;

      final result = p.countBills(5);

      // 2 × $5 = $10, bonus 10% of $500 = $50, 3 × $10 = $30 → $90
      expect(result.billsProcessed, 5);
      expect(result.manualEarningsCents, 4000); // $40
      expect(result.completionBonusCents, 5000); // $50
      expect(result.totalEarnedCents, 9000); // $90
      expect(result.completedStacks, 1);
      expect(result.startingDenominationId, DenominationId.five);
      expect(result.endingDenominationId, DenominationId.ten);
      expect(result.denominationChanged, isTrue);
      expect(p.currentStackRemainingBills, 97);
      expect(p.currentStackDenominationId, DenominationId.ten);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      p.dispose();
    });

    test('auto counting uses current denomination', () async {
      final p = await loaded();
      p.currentStackDenominationId = DenominationId.five;
      p.selectedDenominationId = DenominationId.five;
      p.autoCounterUpgradeLevel = 2; // 1 bill/sec
      p.billEarningsUpgradeLevel = 0;
      final result = p.tickAutomatic(1000);
      expect(result, isNotNull);
      expect(result!.manualEarningsCents, 500);
      expect(result.source, CountingSource.automatic);
      await Future<void>.delayed(const Duration(milliseconds: 700));
      p.dispose();
    });

    test('migrates v3 without replaying historical unlocks', () async {
      final v3 = {
        'saveVersion': 3,
        'totalCashCents': 50000,
        'currentStackRemainingBills': 55,
        'currentStackStartingBills': 100,
        'currentBillValueCents': 100,
        'completedStacks': 3,
        'lifetimeCashEarnedCents': 150000, // unlocks $5
        'billsPerSwipeUpgradeLevel': 1,
        'billEarningsUpgradeLevel': 0,
        'stackBonusUpgradeLevel': 0,
        'autoCounterUpgradeLevel': 1,
      };
      SharedPreferences.setMockInitialValues({
        MoneyCountingProgress.saveKey: jsonEncode(v3),
      });

      final unlocked = <List<DenominationId>>[];
      final p = MoneyCountingProgress();
      p.onDenominationsUnlocked = unlocked.add;
      await p.load();

      expect(p.saveVersion, 9);
      expect(p.firstAffordableUpgradeCueShown, isTrue);
      expect(p.branchNumber, 1);
      expect(p.reputationPoints, 0);
      expect(p.allTimeCashEarnedCents, 150000);
      expect(p.totalCashCents, 50000);
      expect(p.autoCounterUpgradeLevel, 1);
      expect(p.billsPerSwipeUpgradeLevel, 1);
      expect(p.currentStackDenominationId, DenominationId.one);
      expect(p.selectedDenominationId, DenominationId.one);
      expect(p.highestAcknowledgedDenominationId, DenominationId.five);
      expect(unlocked, isEmpty);
      p.setAppActive(false);
      p.dispose();
    });

    test('reset returns denomination state to \$1', () async {
      final p = await loaded();
      p.branchLifetimeCashEarnedCents = 1000000;
      p.selectDenomination(DenominationId.ten);
      p.highestAcknowledgedDenominationId = DenominationId.ten;
      p.autoCounterUpgradeLevel = 2;

      await p.resetProgressForDebugging();

      expect(p.currentStackDenominationId, DenominationId.one);
      expect(p.selectedDenominationId, DenominationId.one);
      expect(p.highestAcknowledgedDenominationId, DenominationId.one);
      expect(p.branchLifetimeCashEarnedCents, 0);
      expect(p.autoCounterUpgradeLevel, 0);
      expect(p.saveVersion, 9);
      p.dispose();
    });
  });
}
