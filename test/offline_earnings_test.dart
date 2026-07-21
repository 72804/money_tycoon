import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_tycoon/money_counting/contracts.dart';
import 'package:money_tycoon/money_counting/denominations.dart';
import 'package:money_tycoon/money_counting/money_counting_progress.dart';
import 'package:money_tycoon/money_counting/offline_earnings.dart';
import 'package:money_tycoon/money_counting/prestige.dart';
import 'package:money_tycoon/money_counting/welcome_back_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ContractCatalog.resetIdSequenceForTests();
  });

  Future<MoneyCountingProgress> loaded() async {
    final p = MoneyCountingProgress();
    await p.load();
    return p;
  }

  group('OfflineEarningsCalculator', () {
    test('50% efficiency: 4/sec becomes 2/sec', () {
      expect(
        OfflineEarningsDefinition.offlineRateMilliBillsPerSecond(4000),
        2000,
      );
    });

    test('exactly 30 seconds at 2 bills/sec yields 60 bills', () {
      final preview = OfflineEarningsCalculator.preview(
        nowUtcMs: 1_000_000 + OfflineEarningsDefinition.minimumAwayDurationMs,
        lastActiveAtUtcMs: 1_000_000,
        baseAutoRateMilliBillsPerSecond: 4000,
      );
      expect(preview.wholeBills, 60);
      expect(preview.wasCapped, isFalse);
    });

    test('two-hour cap clamps longer away time', () {
      final threeHours = 3 * 60 * 60 * 1000;
      final preview = OfflineEarningsCalculator.preview(
        nowUtcMs: 1_000_000 + threeHours,
        lastActiveAtUtcMs: 1_000_000,
        baseAutoRateMilliBillsPerSecond: 4000,
      );
      expect(
        preview.creditedDurationMs,
        OfflineEarningsDefinition.maxCreditedDurationMs,
      );
      expect(preview.wasCapped, isTrue);
      expect(preview.awayDurationMs, threeHours);
      // 2 bills/sec × 7200s = 14_400
      expect(preview.wholeBills, 14400);
    });

    test('below 30 seconds awards nothing', () {
      final preview = OfflineEarningsCalculator.preview(
        nowUtcMs: 1_000_000 + 29_999,
        lastActiveAtUtcMs: 1_000_000,
        baseAutoRateMilliBillsPerSecond: 15000,
      );
      expect(preview.wholeBills, 0);
    });

    test('negative clock yields invalid preview', () {
      final preview = OfflineEarningsCalculator.preview(
        nowUtcMs: 500,
        lastActiveAtUtcMs: 1000,
        baseAutoRateMilliBillsPerSecond: 4000,
      );
      expect(preview.clockInvalid, isTrue);
      expect(preview.wholeBills, 0);
    });
  });

  group('applyOfflineEarningsIfDue', () {
    test('Auto Counter off awards nothing', () async {
      final p = await loaded();
      p.lastActiveAtUtcMs = 1_000_000;
      final result = p.applyOfflineEarningsIfDue(nowUtcMs: 1_000_000 + 60_000);
      expect(result, isNull);
      expect(p.totalCashCents, 0);
      p.dispose();
    });

    test('below 30 seconds awards nothing', () async {
      final p = await loaded();
      p.autoCounterUpgradeLevel = 4; // 4 bills/sec
      p.lastActiveAtUtcMs = 1_000_000;
      final cash = p.totalCashCents;
      final result = p.applyOfflineEarningsIfDue(nowUtcMs: 1_000_000 + 20_000);
      expect(result, isNull);
      expect(p.totalCashCents, cash);
      p.dispose();
    });

    test('applies 50% rate without Overdrive', () async {
      final p = await loaded();
      p.autoCounterUpgradeLevel = 4; // 4/sec base
      // Force active overdrive — must not affect offline.
      for (var i = 0; i < 20; i++) {
        p.countBills(1);
      }
      expect(p.isOverdriveActive, isTrue);
      final before = p.totalCashCents;
      p.lastActiveAtUtcMs = 2_000_000;
      final result = p.applyOfflineEarningsIfDue(
        nowUtcMs: 2_000_000 + 30_000,
      );
      expect(result, isNotNull);
      expect(result!.billsProcessed, 60); // 2/sec × 30s
      expect(result.offlineRateMilliBillsPerSecond, 2000);
      expect(p.totalCashCents, greaterThan(before));
      // Overdrive cleared on load paths; session overdrive may still be active
      // but offline must not have used 2× (60 bills not 120).
      expect(result.billsProcessed, isNot(120));
      p.dispose();
    });

    test('partial stack and mixed denomination boundaries', () async {
      final p = await loaded();
      p.autoCounterUpgradeLevel = 4;
      p.currentStackDenominationId = DenominationId.five;
      p.selectedDenominationId = DenominationId.ten;
      p.currentStackRemainingBills = 20;
      p.highestAcknowledgedDenominationId = DenominationId.ten;
      p.branchLifetimeCashEarnedCents = 1_000_000;
      p.allTimeCashEarnedCents = 1_000_000;

      p.lastActiveAtUtcMs = 3_000_000;
      // Need 250 bills: offline rate 2/sec → 125 seconds credited
      final result = p.applyOfflineEarningsIfDue(
        nowUtcMs: 3_000_000 + 125_000,
      );
      expect(result, isNotNull);
      expect(result!.billsProcessed, 250);
      expect(result.stacksCompleted, 3); // finish $5 + 2 full $10
      expect(result.startingDenominationId, DenominationId.five);
      expect(result.endingDenominationId, DenominationId.ten);
      expect(p.currentStackRemainingBills, 70);
      expect(p.currentStackDenominationId, DenominationId.ten);
      expect(p.selectedDenominationId, DenominationId.ten);
      p.dispose();
    });

    test('contracts: auto bills and stacks progress; manual/OD do not',
        () async {
      final p = await loaded();
      p.autoCounterUpgradeLevel = 4;
      final manual = p.contractForSlot(ContractSlot.manualWork)!;
      final stacks = ContractCatalog.generate(
        slot: ContractSlot.branchProgress,
        sequenceIndex: 0,
        branchNumber: 1,
        stackBaseValueCents: p.stackBaseValueCents,
        cheapestNextUpgradeCostCents: p.cheapestNextUpgradeCostCents,
        autoCounterOwned: true,
        allUpgradesMaxed: false,
      );
      expect(stacks.type, ContractType.completedStacks);
      final autoBills = ContractCatalog.generate(
        slot: ContractSlot.automationSynergy,
        sequenceIndex: 1,
        branchNumber: 1,
        stackBaseValueCents: p.stackBaseValueCents,
        cheapestNextUpgradeCostCents: p.cheapestNextUpgradeCostCents,
        autoCounterOwned: true,
        allUpgradesMaxed: false,
      );
      expect(autoBills.type, ContractType.automaticBills);
      final od = ContractCatalog.generate(
        slot: ContractSlot.automationSynergy,
        sequenceIndex: 0,
        branchNumber: 1,
        stackBaseValueCents: p.stackBaseValueCents,
        cheapestNextUpgradeCostCents: p.cheapestNextUpgradeCostCents,
        autoCounterOwned: true,
        allUpgradesMaxed: false,
      );
      // Keep manual + stacks; use auto bills for slot 3
      p.activeContracts = [manual, stacks, autoBills];

      p.currentStackRemainingBills = 5;
      p.lastActiveAtUtcMs = 4_000_000;
      final result = p.applyOfflineEarningsIfDue(
        nowUtcMs: 4_000_000 + 60_000, // 120 bills at 2/sec
      );
      expect(result, isNotNull);
      expect(p.contractById(manual.id)!.progress, 0);
      expect(p.contractById(autoBills.id)!.progress, result!.billsProcessed);
      expect(p.contractById(stacks.id)!.progress, greaterThan(0));

      // Overdrive activation contract would not progress offline.
      p.activeContracts = [
        for (final c in p.activeContracts)
          if (c.slot == ContractSlot.automationSynergy) od else c,
      ];
      p.lastActiveAtUtcMs = 5_000_000;
      p.applyOfflineEarningsIfDue(nowUtcMs: 5_000_000 + 60_000);
      expect(p.contractById(od.id)!.progress, 0);
      p.dispose();
    });

    test('may unlock denomination without selecting it', () async {
      final p = await loaded();
      p.autoCounterUpgradeLevel = 6; // 15/sec → offline 7.5/sec
      p.branchLifetimeCashEarnedCents = 790_000;
      p.allTimeCashEarnedCents = 790_000;
      p.highestAcknowledgedDenominationId = DenominationId.five;
      p.selectedDenominationId = DenominationId.one;
      p.currentStackDenominationId = DenominationId.one;
      expect(p.isDenominationUnlocked(DenominationId.ten), isFalse);

      p.lastActiveAtUtcMs = 6_000_000;
      final result = p.applyOfflineEarningsIfDue(
        nowUtcMs: 6_000_000 + 120_000,
      );
      expect(result, isNotNull);
      expect(p.isDenominationUnlocked(DenominationId.ten), isTrue);
      expect(p.selectedDenominationId, DenominationId.one);
      expect(result!.newlyUnlocked, contains(DenominationId.ten));
      p.dispose();
    });

    test('may become prestige-eligible without opening branch', () async {
      final p = await loaded();
      p.autoCounterUpgradeLevel = 6;
      p.branchLifetimeCashEarnedCents = 499_000_000;
      p.allTimeCashEarnedCents = 499_000_000;
      p.highestAcknowledgedDenominationId = DenominationId.hundred;
      p.selectedDenominationId = DenominationId.hundred;
      p.currentStackDenominationId = DenominationId.hundred;
      expect(p.prestigePreview.isEligible, isFalse);

      p.lastActiveAtUtcMs = 7_000_000;
      final result = p.applyOfflineEarningsIfDue(
        nowUtcMs: 7_000_000 + OfflineEarningsDefinition.maxCreditedDurationMs,
      );
      expect(result, isNotNull);
      expect(p.branchNumber, 1);
      expect(p.prestigePreview.isEligible, isTrue);
      expect(result!.prestigeBecameEligible || result.prestigeEligibleAfter,
          isTrue);
      p.dispose();
    });

    test('exact-once guard blocks duplicate settlement', () async {
      final p = await loaded();
      p.autoCounterUpgradeLevel = 4;
      p.lastActiveAtUtcMs = 8_000_000;
      const now = 8_000_000 + 60_000;
      final first = p.applyOfflineEarningsIfDue(nowUtcMs: now);
      expect(first, isNotNull);
      final cash = p.totalCashCents;
      // Same resume instant must not award again.
      final second = p.applyOfflineEarningsIfDue(nowUtcMs: now);
      expect(second, isNull);
      expect(p.totalCashCents, cash);
      // Replaying the original away stamp must also not award again.
      p.lastActiveAtUtcMs = 8_000_000;
      final third = p.applyOfflineEarningsIfDue(nowUtcMs: now);
      expect(third, isNull);
      expect(p.totalCashCents, cash);
      p.dispose();
    });

    test('v8 migration sets timestamp without historical earnings', () async {
      final v8 = {
        'saveVersion': 8,
        'branchNumber': 1,
        'reputationPoints': 0,
        'totalBranchesOpened': 0,
        'totalCashCents': 1000,
        'currentStackRemainingBills': 90,
        'currentStackStartingBills': 100,
        'currentBillValueCents': 100,
        'branchLifetimeCashEarnedCents': 5000,
        'allTimeCashEarnedCents': 5000,
        'branchCompletedStacks': 0,
        'allTimeStacksCompleted': 0,
        'billsPerSwipeUpgradeLevel': 0,
        'billEarningsUpgradeLevel': 0,
        'stackBonusUpgradeLevel': 0,
        'autoCounterUpgradeLevel': 2,
        'currentStackDenominationId': 'one',
        'selectedDenominationId': 'one',
        'highestAcknowledgedDenominationId': 'one',
        'firstAffordableUpgradeCueShown': true,
        'branchHistory': [],
        'activeContracts': [],
      };
      SharedPreferences.setMockInitialValues({
        MoneyCountingProgress.saveKey: jsonEncode(v8),
      });
      final before = DateTime.now().toUtc().millisecondsSinceEpoch;
      final p = MoneyCountingProgress();
      await p.load();
      expect(p.saveVersion, 9);
      expect(p.totalCashCents, 1000);
      expect(p.lastActiveAtUtcMs, greaterThanOrEqualTo(before));
      final afterLoad = p.totalCashCents;
      final result = p.applyOfflineEarningsIfDue(
        nowUtcMs: p.lastActiveAtUtcMs + 60_000,
      );
      // Settled-from migration stamp blocks? Migration sets settled = lastActive.
      // So first apply with future now should work unless settled equals last.
      // _migrateOfflineToV9 sets _offlineSettledFromLastActive = lastActiveAtUtcMs
      // which blocks apply for that stamp — intentional: no retroactive on migrate.
      // Using now = last + 60s means last stamp differs from settled? settled == last,
      // so apply returns null immediately due to exact-once on migration stamp.
      expect(result, isNull);
      expect(p.totalCashCents, afterLoad);
      p.dispose();
    });

    test('save/load persists lastActiveAtUtcMs', () async {
      final p = await loaded();
      p.lastActiveAtUtcMs = 9_123_456;
      await p.saveNow();
      final p2 = MoneyCountingProgress();
      await p2.load();
      expect(p2.lastActiveAtUtcMs, 9_123_456);
      expect(p2.saveVersion, 9);
      p.dispose();
      p2.dispose();
    });

    test('reset clears old away-time eligibility', () async {
      final p = await loaded();
      p.autoCounterUpgradeLevel = 4;
      p.lastActiveAtUtcMs = 1_000_000;
      await p.resetProgressForDebugging();
      expect(p.autoCounterUpgradeLevel, 0);
      expect(p.lastActiveAtUtcMs, greaterThan(1_000_000));
      final result = p.applyOfflineEarningsIfDue(
        nowUtcMs: p.lastActiveAtUtcMs + 3_600_000,
      );
      expect(result, isNull);
      p.dispose();
    });

    test('prestige clears old branch away time', () async {
      final p = await loaded();
      p.autoCounterUpgradeLevel = 4;
      p.branchLifetimeCashEarnedCents = 500000000;
      p.allTimeCashEarnedCents = 500000000;
      p.highestAcknowledgedDenominationId = DenominationId.hundred;
      p.branchCompletedStacks = 12;
      p.allTimeStacksCompleted = 12;
      p.firstAffordableUpgradeCueShown = true;
      p.lastActiveAtUtcMs = 1_000_000;
      expect(p.openNewBranch().succeeded, isTrue);
      expect(p.autoCounterUpgradeLevel, 0);
      expect(p.lastActiveAtUtcMs, greaterThan(1_000_000));
      final result = p.applyOfflineEarningsIfDue(
        nowUtcMs: p.lastActiveAtUtcMs + 3_600_000,
      );
      expect(result, isNull);
      p.dispose();
    });
  });

  group('Reputation balance', () {
    test('+25% per Reputation point', () {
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
        PrestigeDefinition.reputationEarningsMultiplierBasisPoints(10),
        35000,
      );
    });

    test('prestige threshold unchanged', () {
      expect(
        PrestigeDefinition.eligibilityBranchLifetimeCashCents,
        500000000,
      );
      expect(
        PrestigeDefinition.reputationGainedFromBranchEarnings(500000000),
        1,
      );
      expect(
        PrestigeDefinition.reputationGainedFromBranchEarnings(2000000000),
        2,
      );
    });
  });

  group('WelcomeBackSheet widgets', () {
    testWidgets('renders result values and capped copy', (tester) async {
      const result = OfflineEarningsResult(
        awayDurationMs: 3 * 60 * 60 * 1000,
        creditedDurationMs: OfflineEarningsDefinition.maxCreditedDurationMs,
        wasCapped: true,
        offlineRateMilliBillsPerSecond: 2000,
        billsProcessed: 3060,
        cashEarnedCents: 1840000,
        stacksCompleted: 30,
        startingDenominationId: DenominationId.twenty,
        endingDenominationId: DenominationId.fifty,
        newlyUnlocked: [DenominationId.fifty],
        newlyReadyContractCount: 2,
        prestigeBecameEligible: true,
        prestigeEligibleAfter: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WelcomeBackSheet(result: result, onContinue: () {}),
          ),
        ),
      );

      expect(find.text('Welcome back'), findsOneWidget);
      expect(find.textContaining('2h offline limit'), findsOneWidget);
      expect(find.textContaining('bills processed'), findsOneWidget);
      expect(find.textContaining('contracts ready'), findsOneWidget);
      expect(find.textContaining('Branch ready to expand'), findsOneWidget);
      expect(find.text('Continue'), findsOneWidget);
    });

    testWidgets('Continue dismisses without re-granting', (tester) async {
      final p = await loaded();
      p.autoCounterUpgradeLevel = 4;
      p.lastActiveAtUtcMs = 10_000_000;
      final result = p.applyOfflineEarningsIfDue(
        nowUtcMs: 10_000_000 + 60_000,
      )!;
      final cash = p.totalCashCents;
      var continued = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WelcomeBackSheet(
              result: result,
              onContinue: () => continued++,
            ),
          ),
        ),
      );
      await tester.tap(find.text('Continue'));
      await tester.pump();
      expect(continued, 1);
      expect(p.totalCashCents, cash);
      p.dispose();
    });
  });
}
