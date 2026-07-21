import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_tycoon/money_counting/denominations.dart';
import 'package:money_tycoon/money_counting/incremental_upgrades.dart';
import 'package:money_tycoon/money_counting/money_counting_progress.dart';
import 'package:money_tycoon/money_counting/prestige.dart';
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

  /// Eligible completed branch: $5M branch earnings + $100 unlocked.
  void makeEligible(MoneyCountingProgress p, {int branchCents = 500000000}) {
    p.branchLifetimeCashEarnedCents = branchCents;
    p.allTimeCashEarnedCents = branchCents;
    p.highestAcknowledgedDenominationId = DenominationId.hundred;
    p.currentStackDenominationId = DenominationId.hundred;
    p.selectedDenominationId = DenominationId.hundred;
    p.totalCashCents = 1000000;
    p.billsPerSwipeUpgradeLevel = 2;
    p.billEarningsUpgradeLevel = 1;
    p.stackBonusUpgradeLevel = 1;
    p.autoCounterUpgradeLevel = 2;
    p.branchCompletedStacks = 10;
    p.allTimeStacksCompleted = 10;
    p.firstAffordableUpgradeCueShown = true;
  }

  group('PrestigeDefinition', () {
    test('reputation thresholds', () {
      expect(
        PrestigeDefinition.reputationGainedFromBranchEarnings(499999999),
        0,
      );
      expect(
        PrestigeDefinition.reputationGainedFromBranchEarnings(500000000),
        1,
      );
      expect(
        PrestigeDefinition.reputationGainedFromBranchEarnings(1999999999),
        1,
      );
      expect(
        PrestigeDefinition.reputationGainedFromBranchEarnings(2000000000),
        2,
      );
      expect(
        PrestigeDefinition.reputationGainedFromBranchEarnings(4500000000),
        3,
      );
      expect(
        PrestigeDefinition.reputationGainedFromBranchEarnings(8000000000),
        4,
      );
      expect(
        PrestigeDefinition.reputationGainedFromBranchEarnings(12500000000),
        5,
      );
    });

    test('permanent multiplier basis points', () {
      expect(
        PrestigeDefinition.reputationEarningsMultiplierBasisPoints(0),
        10000,
      );
      expect(
        PrestigeDefinition.reputationEarningsMultiplierBasisPoints(1),
        12500,
      );
      expect(
        PrestigeDefinition.reputationEarningsMultiplierBasisPoints(2),
        15000,
      );
      expect(
        PrestigeDefinition.reputationEarningsMultiplierBasisPoints(5),
        22500,
      );
      expect(
        PrestigeDefinition.reputationEarningsMultiplierBasisPoints(10),
        35000,
      );
    });

    test('eligibility requires cash and \$100 unlock flag', () {
      expect(
        PrestigeDefinition.isEligible(
          branchLifetimeCashEarnedCents: 500000000,
          hundredDenominationUnlocked: false,
        ),
        isFalse,
      );
      expect(
        PrestigeDefinition.isEligible(
          branchLifetimeCashEarnedCents: 499999999,
          hundredDenominationUnlocked: true,
        ),
        isFalse,
      );
      expect(
        PrestigeDefinition.isEligible(
          branchLifetimeCashEarnedCents: 500000000,
          hundredDenominationUnlocked: true,
        ),
        isTrue,
      );
    });

    test('integerSqrt is deterministic at perfect squares', () {
      expect(PrestigeDefinition.integerSqrt(0), 0);
      expect(PrestigeDefinition.integerSqrt(1), 1);
      expect(PrestigeDefinition.integerSqrt(3), 1);
      expect(PrestigeDefinition.integerSqrt(4), 2);
      expect(PrestigeDefinition.integerSqrt(8), 2);
      expect(PrestigeDefinition.integerSqrt(9), 3);
    });
  });

  group('eligibility on progress', () {
    test('not eligible below \$5M', () async {
      final p = await loaded();
      makeEligible(p, branchCents: 499999999);
      expect(p.prestigePreview.isEligible, isFalse);
      expect(p.openNewBranch().outcome, OpenNewBranchOutcome.notEligible);
      p.dispose();
    });

    test('eligible at exactly \$5M with \$100 unlocked', () async {
      final p = await loaded();
      makeEligible(p);
      expect(p.isDenominationUnlocked(DenominationId.hundred), isTrue);
      final preview = p.prestigePreview;
      expect(preview.isEligible, isTrue);
      expect(preview.reputationPointsToGain, 1);
      expect(preview.nextBranchNumber, 2);
      p.dispose();
    });
  });

  group('reputation earnings', () {
    test('affects manual earnings, not upgrade costs', () async {
      final p = await loaded();
      p.reputationPoints = 1; // 1.25×
      expect(p.earningsCentsPerBill(), 125); // $1.25
      final result = p.countBills(1);
      expect(result.manualEarningsCents, 125);
      expect(p.totalCashCents, 125);
      expect(p.branchLifetimeCashEarnedCents, 125);
      expect(p.allTimeCashEarnedCents, 125);

      // BPS L1 still costs $60
      p.totalCashCents = 6000;
      expect(p.statusFor(UpgradeId.billsPerSwipe).nextCostCents, 6000);
      expect(p.purchaseBillsPerSwipeUpgrade(), UpgradePurchaseResult.purchased);
      expect(p.totalCashCents, 0);
      p.dispose();
    });

    test('affects automatic earnings', () async {
      final p = await loaded();
      p.reputationPoints = 1;
      p.autoCounterUpgradeLevel = 2; // 1 bill/sec
      final result = p.tickAutomatic(1000);
      expect(result, isNotNull);
      expect(result!.manualEarningsCents, 125);
      expect(result.source, CountingSource.automatic);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      p.dispose();
    });

    test('affects stack bonuses without Bill Earnings', () async {
      final p = await loaded();
      p.reputationPoints = 1; // 1.25×
      p.billEarningsUpgradeLevel = 1; // 1.25× — must NOT apply to bonus
      p.currentStackRemainingBills = 1;
      final result = p.countBills(1);
      // Bill: $1 × 1.25 × 1.25 = 125 then ×1.25 = 156 (floor)
      expect(result.manualEarningsCents, 156);
      // Bonus: $100 × 10% × 1.25 = $12.50 → 1250 cents
      expect(result.completionBonusCents, 1250);
      expect(p.branchCompletedStacks, 1);
      expect(p.allTimeStacksCompleted, 1);
      p.dispose();
    });
  });

  group('openNewBranch', () {
    test('grants reputation once and resets branch progression', () async {
      final p = await loaded();
      makeEligible(p, branchCents: 2000000000); // 2 Rep
      final allTimeBefore = p.allTimeCashEarnedCents;
      final stacksBefore = p.allTimeStacksCompleted;

      final result = p.openNewBranch();
      expect(result.succeeded, isTrue);
      expect(result.reputationGained, 2);
      expect(result.reputationAfter, 2);
      expect(result.branchNumberAfter, 2);
      expect(p.totalBranchesOpened, 1);
      expect(p.branchHistory.length, 1);
      expect(p.branchHistoryNewestFirst.first.completedBranchNumber, 1);
      expect(p.branchHistoryNewestFirst.first.newBranchNumber, 2);
      expect(p.branchHistoryNewestFirst.first.reputationGained, 2);
      expect(p.branchHistoryNewestFirst.first.branchEarningsCents, 2000000000);
      expect(p.branchHistoryNewestFirst.first.branchCompletedStacks, 10);
      expect(p.totalCashCents, 0);
      expect(p.branchLifetimeCashEarnedCents, 0);
      expect(p.branchCompletedStacks, 0);
      expect(p.allTimeCashEarnedCents, allTimeBefore);
      expect(p.allTimeStacksCompleted, stacksBefore);
      expect(p.billsPerSwipeUpgradeLevel, 0);
      expect(p.billEarningsUpgradeLevel, 0);
      expect(p.stackBonusUpgradeLevel, 0);
      expect(p.autoCounterUpgradeLevel, 0);
      expect(p.isAutoSchedulerRunning, isFalse);
      expect(p.autoProgressUnits, 0);
      expect(p.currentStackDenominationId, DenominationId.one);
      expect(p.selectedDenominationId, DenominationId.one);
      expect(p.highestAcknowledgedDenominationId, DenominationId.one);
      expect(p.firstAffordableUpgradeCueShown, isTrue);
      expect(p.earningsCentsPerBill(), 150); // 2 Rep → 1.50×

      // Second call must not grant again.
      final second = p.openNewBranch();
      expect(second.outcome, OpenNewBranchOutcome.notEligible);
      expect(p.reputationPoints, 2);
      expect(p.branchNumber, 2);
      expect(p.branchHistory.length, 1);

      await Future<void>.delayed(const Duration(milliseconds: 50));
      p.dispose();
    });

    test('stops Auto Counter and blocks stale ticks', () async {
      final p = await loaded();
      makeEligible(p);
      p.autoCounterUpgradeLevel = 3;
      p.syncAutoScheduler();
      expect(p.isAutoSchedulerRunning, isTrue);
      // Leave fractional progress.
      p.tickAutomatic(100);
      expect(p.autoProgressUnits, greaterThan(0));

      final result = p.openNewBranch();
      expect(result.succeeded, isTrue);
      expect(p.isAutoSchedulerRunning, isFalse);
      expect(p.autoCounterUpgradeLevel, 0);
      expect(p.autoProgressUnits, 0);
      expect(p.tickAutomatic(1000), isNull);
      expect(p.totalCashCents, 0);
      p.dispose();
    });

    test('persists reputation and branch across save/load', () async {
      final p = await loaded();
      makeEligible(p);
      expect(p.openNewBranch().succeeded, isTrue);
      await p.flushIfDirty();

      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(MoneyCountingProgress.saveKey)!;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      expect(map['saveVersion'], 9);
      expect(map['branchNumber'], 2);
      expect(map['reputationPoints'], 1);
      expect(map['totalBranchesOpened'], 1);
      expect(map['branchHistory'], isA<List>());
      expect((map['branchHistory'] as List).length, 1);
      expect(map.containsKey('lifetimeCashEarnedCents'), isFalse);
      expect(map.containsKey('completedStacks'), isFalse);

      final p2 = MoneyCountingProgress();
      await p2.load();
      expect(p2.saveVersion, 9);
      expect(p2.branchNumber, 2);
      expect(p2.reputationPoints, 1);
      expect(p2.totalBranchesOpened, 1);
      expect(p2.branchHistory.length, 1);
      expect(p2.branchLifetimeCashEarnedCents, 0);
      expect(p2.allTimeCashEarnedCents, greaterThan(0));
      p.dispose();
      p2.dispose();
    });
  });

  group('branch history', () {
    test('bounds history to 20 entries newest retained', () async {
      final p = await loaded();
      for (var i = 0; i < 22; i++) {
        makeEligible(p, branchCents: 500000000);
        p.branchCompletedStacks = i + 1;
        p.allTimeStacksCompleted = i + 1;
        expect(p.openNewBranch().succeeded, isTrue);
      }
      expect(p.branchHistory.length, 20);
      expect(p.branchHistoryNewestFirst.first.completedBranchNumber, 22);
      expect(p.branchHistory.first.completedBranchNumber, 3);
      p.dispose();
    });

    test('skips invalid history entries without losing valid ones', () async {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final v7 = {
        'saveVersion': 7,
        'branchNumber': 2,
        'reputationPoints': 1,
        'totalBranchesOpened': 1,
        'totalCashCents': 0,
        'currentStackRemainingBills': 100,
        'currentStackStartingBills': 100,
        'branchLifetimeCashEarnedCents': 0,
        'allTimeCashEarnedCents': 500000000,
        'branchCompletedStacks': 0,
        'allTimeStacksCompleted': 10,
        'billsPerSwipeUpgradeLevel': 0,
        'billEarningsUpgradeLevel': 0,
        'stackBonusUpgradeLevel': 0,
        'autoCounterUpgradeLevel': 0,
        'currentStackDenominationId': 'one',
        'selectedDenominationId': 'one',
        'highestAcknowledgedDenominationId': 'one',
        'firstAffordableUpgradeCueShown': true,
        'branchHistory': [
          {
            'completedBranchNumber': -1,
            'newBranchNumber': 0,
            'reputationGained': 1,
            'reputationTotalAfter': 1,
            'branchEarningsCents': 500000000,
            'branchCompletedStacks': 1,
            'permanentMultiplierBasisPointsAfter': 12500,
            'openedAtUtcMs': now,
          },
          {
            'completedBranchNumber': 1,
            'newBranchNumber': 2,
            'reputationGained': 1,
            'reputationTotalAfter': 1,
            'branchEarningsCents': 500000000,
            'branchCompletedStacks': 10,
            'permanentMultiplierBasisPointsAfter': 12500,
            'openedAtUtcMs': now,
          },
        ],
      };
      SharedPreferences.setMockInitialValues({
        MoneyCountingProgress.saveKey: jsonEncode(v7),
      });
      final p = MoneyCountingProgress();
      await p.load();
      expect(p.branchNumber, 2);
      expect(p.reputationPoints, 1);
      expect(p.branchHistory.length, 1);
      expect(p.branchHistory.first.completedBranchNumber, 1);
      p.dispose();
    });

    test('threshold helpers match reputation formula', () {
      expect(PrestigeDefinition.earningsRequiredForReputation(1), 500000000);
      expect(PrestigeDefinition.earningsRequiredForReputation(2), 2000000000);
      expect(PrestigeDefinition.earningsRequiredForReputation(3), 4500000000);
      expect(
        PrestigeDefinition.nextReputationThresholdCents(500000000),
        2000000000,
      );
      expect(
        PrestigeDefinition.nextReputationThresholdCents(0),
        500000000,
      );
    });
  });

  group('v5 migration', () {
    test('preserves progress and allows first prestige when eligible', () async {
      final v5 = {
        'saveVersion': 5,
        'totalCashCents': 250000000,
        'currentStackRemainingBills': 40,
        'currentStackStartingBills': 100,
        'completedStacks': 50,
        'lifetimeCashEarnedCents': 500000000,
        'billsPerSwipeUpgradeLevel': 3,
        'billEarningsUpgradeLevel': 2,
        'stackBonusUpgradeLevel': 2,
        'autoCounterUpgradeLevel': 1,
        'currentStackDenominationId': 'hundred',
        'selectedDenominationId': 'hundred',
        'highestAcknowledgedDenominationId': 'hundred',
        'firstAffordableUpgradeCueShown': true,
      };
      SharedPreferences.setMockInitialValues({
        MoneyCountingProgress.saveKey: jsonEncode(v5),
      });

      final p = MoneyCountingProgress();
      await p.load();

      expect(p.saveVersion, 9);
      expect(p.branchNumber, 1);
      expect(p.reputationPoints, 0);
      expect(p.totalBranchesOpened, 0);
      expect(p.branchHistory, isEmpty);
      expect(p.branchLifetimeCashEarnedCents, 500000000);
      expect(p.allTimeCashEarnedCents, 500000000);
      expect(p.branchCompletedStacks, 50);
      expect(p.allTimeStacksCompleted, 50);
      expect(p.totalCashCents, 250000000);
      expect(p.billsPerSwipeUpgradeLevel, 3);
      expect(p.autoCounterUpgradeLevel, 1);
      expect(p.currentStackDenominationId, DenominationId.hundred);
      expect(p.firstAffordableUpgradeCueShown, isTrue);
      expect(p.prestigePreview.isEligible, isTrue);

      final result = p.openNewBranch();
      expect(result.succeeded, isTrue);
      expect(result.reputationGained, 1);
      expect(p.branchNumber, 2);
      expect(p.allTimeCashEarnedCents, 500000000);
      expect(p.branchHistory.length, 1);
      p.dispose();
    });

    test('migrates v6 → v7 with empty history', () async {
      final v6 = {
        'saveVersion': 6,
        'branchNumber': 3,
        'reputationPoints': 2,
        'totalBranchesOpened': 2,
        'totalCashCents': 1000,
        'currentStackRemainingBills': 90,
        'currentStackStartingBills': 100,
        'branchLifetimeCashEarnedCents': 5000,
        'allTimeCashEarnedCents': 9000000000,
        'branchCompletedStacks': 1,
        'allTimeStacksCompleted': 40,
        'billsPerSwipeUpgradeLevel': 1,
        'billEarningsUpgradeLevel': 0,
        'stackBonusUpgradeLevel': 0,
        'autoCounterUpgradeLevel': 0,
        'currentStackDenominationId': 'one',
        'selectedDenominationId': 'one',
        'highestAcknowledgedDenominationId': 'one',
        'firstAffordableUpgradeCueShown': true,
      };
      SharedPreferences.setMockInitialValues({
        MoneyCountingProgress.saveKey: jsonEncode(v6),
      });
      final p = MoneyCountingProgress();
      await p.load();
      expect(p.saveVersion, 9);
      expect(p.branchNumber, 3);
      expect(p.reputationPoints, 2);
      expect(p.totalBranchesOpened, 2);
      expect(p.branchHistory, isEmpty);
      expect(p.branchLifetimeCashEarnedCents, 5000);
      expect(p.allTimeCashEarnedCents, 9000000000);
      p.dispose();
    });
  });

  group('debug Reset Progress', () {
    test('erases permanent and branch prestige state', () async {
      final p = await loaded();
      makeEligible(p);
      expect(p.openNewBranch().succeeded, isTrue);
      expect(p.reputationPoints, 1);
      expect(p.branchNumber, 2);
      expect(p.branchHistory, isNotEmpty);
      expect(p.allTimeCashEarnedCents, greaterThan(0));

      await p.resetProgressForDebugging();

      expect(p.branchNumber, 1);
      expect(p.reputationPoints, 0);
      expect(p.totalBranchesOpened, 0);
      expect(p.branchHistory, isEmpty);
      expect(p.totalCashCents, 0);
      expect(p.branchLifetimeCashEarnedCents, 0);
      expect(p.allTimeCashEarnedCents, 0);
      expect(p.branchCompletedStacks, 0);
      expect(p.allTimeStacksCompleted, 0);
      expect(p.firstAffordableUpgradeCueShown, isFalse);
      expect(p.saveVersion, 9);
      p.dispose();
    });
  });
}
