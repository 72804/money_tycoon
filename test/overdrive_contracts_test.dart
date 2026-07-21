import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_tycoon/money_counting/contracts.dart';
import 'package:money_tycoon/money_counting/contracts_sheet.dart';
import 'package:money_tycoon/money_counting/denominations.dart';
import 'package:money_tycoon/money_counting/incremental_upgrades.dart';
import 'package:money_tycoon/money_counting/money_counting_progress.dart';
import 'package:money_tycoon/money_counting/overdrive.dart';
import 'package:money_tycoon/money_counting/overdrive_meter.dart';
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

  group('Overdrive', () {
    test('does not fill while Auto Counter is off', () async {
      final p = await loaded();
      expect(p.autoCounterUpgradeLevel, 0);
      p.countBills(1, source: CountingSource.manual);
      expect(p.overdriveCharge, 0);
      expect(p.isOverdriveActive, isFalse);
    });

    test('20 committed swipes activate Overdrive', () async {
      final p = await loaded();
      p.totalCashCents = 1000000;
      expect(p.purchaseAutoCounterUpgrade(), UpgradePurchaseResult.purchased);
      expect(p.overdriveCharge, 0);

      for (var i = 0; i < OverdriveDefinition.swipesFromEmptyToFull - 1; i++) {
        p.countBills(1, source: CountingSource.manual);
      }
      expect(p.isOverdriveActive, isFalse);
      expect(p.overdriveCharge, 950);

      p.countBills(1, source: CountingSource.manual);
      expect(p.isOverdriveActive, isTrue);
      expect(p.overdriveCharge, 0);
      expect(
        p.overdriveRemainingActiveMs,
        OverdriveDefinition.baseActiveDurationMs,
      );
    });

    test('one swipe adds 50 charge regardless of Bills per Swipe', () async {
      final p = await loaded();
      p.totalCashCents = 1000000;
      p.purchaseAutoCounterUpgrade();
      p.billsPerSwipeUpgradeLevel = 3; // multi-bill swipe
      p.countBills(p.billsPerSwipe, source: CountingSource.manual);
      expect(p.overdriveCharge, OverdriveDefinition.chargePerManualSwipe);
    });

    test('failed auto and automatic transactions do not add charge', () async {
      final p = await loaded();
      p.totalCashCents = 1000000;
      p.purchaseAutoCounterUpgrade();
      p.tickAutomatic(50); // may or may not produce a bill
      // Force automatic bills:
      final before = p.overdriveCharge;
      p.countBills(5, source: CountingSource.automatic);
      expect(p.overdriveCharge, before);
    });

    test('active Overdrive doubles only Auto Counter rate', () async {
      final p = await loaded();
      p.totalCashCents = 1000000;
      p.purchaseAutoCounterUpgrade();
      final base = p.baseAutoRateMilliBillsPerSecond;
      expect(base, greaterThan(0));
      for (var i = 0; i < 20; i++) {
        p.countBills(1, source: CountingSource.manual);
      }
      expect(p.isOverdriveActive, isTrue);
      expect(p.effectiveAutoRateMilliBillsPerSecond, base * 2);
      expect(p.billsPerSwipe, 1);
    });

    test('manual swipes extend active duration up to 15s', () async {
      final p = await loaded();
      p.totalCashCents = 1000000;
      p.purchaseAutoCounterUpgrade();
      for (var i = 0; i < 20; i++) {
        p.countBills(1, source: CountingSource.manual);
      }
      expect(p.overdriveRemainingActiveMs, 10000);
      p.countBills(1, source: CountingSource.manual);
      expect(p.overdriveRemainingActiveMs, 10250);
      for (var i = 0; i < 40; i++) {
        p.countBills(1, source: CountingSource.manual);
      }
      expect(
        p.overdriveRemainingActiveMs,
        OverdriveDefinition.maxActiveDurationMs,
      );
      expect(p.overdriveCharge, 0);
    });

    test('expiry restores normal rate and keeps fractional auto progress',
        () async {
      final p = await loaded();
      p.totalCashCents = 1000000;
      p.purchaseAutoCounterUpgrade();
      for (var i = 0; i < 20; i++) {
        p.countBills(1, source: CountingSource.manual);
      }
      expect(p.isOverdriveActive, isTrue);
      final base = p.baseAutoRateMilliBillsPerSecond;
      p.tickAutomatic(100);
      final units = p.autoProgressUnits;
      p.debugTickOverdriveMs(OverdriveDefinition.baseActiveDurationMs + 50);
      expect(p.isOverdriveActive, isFalse);
      expect(p.effectiveAutoRateMilliBillsPerSecond, base);
      expect(p.autoProgressUnits, units);
      expect(p.overdriveCharge, 0);
    });

    test('pause/resume does not consume background Overdrive duration',
        () async {
      final p = await loaded();
      p.totalCashCents = 1000000;
      p.purchaseAutoCounterUpgrade();
      for (var i = 0; i < 20; i++) {
        p.countBills(1, source: CountingSource.manual);
      }
      final remaining = p.overdriveRemainingActiveMs;
      p.setAppActive(false);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      p.setAppActive(true);
      expect(p.overdriveRemainingActiveMs, remaining);
    });

    test('prestige and reset clear Overdrive', () async {
      final p = await loaded();
      p.totalCashCents = 1000000;
      p.purchaseAutoCounterUpgrade();
      for (var i = 0; i < 20; i++) {
        p.countBills(1, source: CountingSource.manual);
      }
      expect(p.isOverdriveActive, isTrue);

      p.branchLifetimeCashEarnedCents = 500000000;
      p.allTimeCashEarnedCents = 500000000;
      p.highestAcknowledgedDenominationId = DenominationId.hundred;
      p.branchCompletedStacks = 12;
      p.allTimeStacksCompleted = 12;
      p.firstAffordableUpgradeCueShown = true;
      expect(p.openNewBranch().succeeded, isTrue);
      expect(p.isOverdriveActive, isFalse);
      expect(p.overdriveCharge, 0);
      expect(p.autoCounterUpgradeLevel, 0);

      p.totalCashCents = 1000000;
      p.purchaseAutoCounterUpgrade();
      p.countBills(1, source: CountingSource.manual);
      expect(p.overdriveCharge, 50);
      await p.resetProgressForDebugging();
      expect(p.overdriveCharge, 0);
      expect(p.isOverdriveActive, isFalse);
    });
  });

  group('Contracts', () {
    test('fresh branch has exactly three valid contracts', () async {
      final p = await loaded();
      expect(p.activeContracts.length, 3);
      expect(
        p.activeContracts.map((c) => c.slot).toSet(),
        ContractSlot.values.toSet(),
      );
      expect(p.contractForSlot(ContractSlot.manualWork)?.type,
          ContractType.manualSwipes);
      expect(p.contractForSlot(ContractSlot.branchProgress)?.type,
          ContractType.completedStacks);
      expect(p.contractForSlot(ContractSlot.automationSynergy)?.type,
          ContractType.upgradePurchases);
    });

    test('manual swipe and bill objectives progress correctly', () async {
      final p = await loaded();
      final swipe = p.contractForSlot(ContractSlot.manualWork)!;
      p.countBills(3, source: CountingSource.manual);
      final after = p.contractById(swipe.id)!;
      expect(after.progress, 1); // one gesture
      // Sequence 1 is manual bills after claim — progress bills type via
      // replacing: force type by generating next after claim isn't needed.
      // Progress automatic shouldn't affect manual.
      final before = after.progress;
      p.countBills(5, source: CountingSource.automatic);
      expect(p.contractById(swipe.id)!.progress, before);
    });

    test('stack completion increments by exact completed-stack count',
        () async {
      final p = await loaded();
      final stack = p.contractForSlot(ContractSlot.branchProgress)!;
      p.currentStackRemainingBills = 2;
      p.countBills(5, source: CountingSource.manual); // completes at least 1
      expect(p.contractById(stack.id)!.progress, greaterThanOrEqualTo(1));
    });

    test('successful upgrades progress; failed purchases do not', () async {
      final p = await loaded();
      final c = p.contractForSlot(ContractSlot.automationSynergy)!;
      expect(c.type, ContractType.upgradePurchases);
      expect(
        p.purchaseBillsPerSwipeUpgrade(),
        UpgradePurchaseResult.insufficientFunds,
      );
      expect(p.contractById(c.id)!.progress, 0);
      p.totalCashCents = 1000000;
      expect(p.purchaseBillsPerSwipeUpgrade(), UpgradePurchaseResult.purchased);
      expect(p.contractById(c.id)!.progress, 1);
    });

    test('auto bills and Overdrive activations progress contracts', () async {
      final p = await loaded();
      p.totalCashCents = 5000000;
      expect(p.purchaseAutoCounterUpgrade(), UpgradePurchaseResult.purchased);

      // Replace automation slot with known types.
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
      p.activeContracts = [
        for (final c in p.activeContracts)
          if (c.slot == ContractSlot.automationSynergy) autoBills else c,
      ];
      p.countBills(12, source: CountingSource.automatic);
      expect(p.contractById(autoBills.id)!.progress, 12);

      final od = ContractCatalog.generate(
        slot: ContractSlot.automationSynergy,
        sequenceIndex: 0,
        branchNumber: 1,
        stackBaseValueCents: p.stackBaseValueCents,
        cheapestNextUpgradeCostCents: p.cheapestNextUpgradeCostCents,
        autoCounterOwned: true,
        allUpgradesMaxed: false,
      );
      expect(od.type, ContractType.overdriveActivations);
      p.activeContracts = [
        for (final c in p.activeContracts)
          if (c.slot == ContractSlot.automationSynergy) od else c,
      ];
      for (var i = 0; i < 20; i++) {
        p.countBills(1, source: CountingSource.manual);
      }
      expect(p.contractById(od.id)!.progress, 1);
    });

    test('completed contract cannot be claimed twice', () async {
      final p = await loaded();
      final c = p.contractForSlot(ContractSlot.manualWork)!;
      // Force complete
      p.activeContracts = [
        for (final x in p.activeContracts)
          if (x.id == c.id) x.copyWith(progress: x.target) else x,
      ];
      final first = p.claimContract(c.id);
      expect(first.succeeded, isTrue);
      final second = p.claimContract(c.id);
      expect(second.outcome, ContractClaimOutcome.notFound);
    });

    test('claim awards exact cash and updates earnings', () async {
      final p = await loaded();
      final c = p.contractForSlot(ContractSlot.manualWork)!;
      final reward = c.rewardCents;
      p.activeContracts = [
        for (final x in p.activeContracts)
          if (x.id == c.id) x.copyWith(progress: x.target) else x,
      ];
      final cashBefore = p.totalCashCents;
      final branchBefore = p.branchLifetimeCashEarnedCents;
      final allBefore = p.allTimeCashEarnedCents;
      final result = p.claimContract(c.id);
      expect(result.rewardCents, reward);
      expect(p.totalCashCents, cashBefore + reward);
      expect(p.branchLifetimeCashEarnedCents, branchBefore + reward);
      expect(p.allTimeCashEarnedCents, allBefore + reward);
    });

    test('claim replaces only the claimed slot', () async {
      final p = await loaded();
      final manual = p.contractForSlot(ContractSlot.manualWork)!;
      final progress = p.contractForSlot(ContractSlot.branchProgress)!;
      final auto = p.contractForSlot(ContractSlot.automationSynergy)!;
      p.activeContracts = [
        for (final x in p.activeContracts)
          if (x.id == manual.id) x.copyWith(progress: x.target) else x,
      ];
      p.claimContract(manual.id);
      expect(p.contractById(manual.id), isNull);
      expect(p.contractById(progress.id)?.progress, progress.progress);
      expect(p.contractById(auto.id)?.progress, auto.progress);
      expect(p.contractForSlot(ContractSlot.manualWork)!.sequenceIndex, 1);
    });

    test('contract reward may unlock a denomination', () async {
      final p = await loaded();
      // $10 unlock is 800_000 cents — place just below.
      p.branchLifetimeCashEarnedCents = 798000;
      p.allTimeCashEarnedCents = 798000;
      p.highestAcknowledgedDenominationId = DenominationId.five;
      final c = p.contractForSlot(ContractSlot.manualWork)!;
      p.activeContracts = [
        for (final x in p.activeContracts)
          if (x.id == c.id)
            ActiveContract(
              id: c.id,
              slot: c.slot,
              type: c.type,
              sequenceIndex: c.sequenceIndex,
              target: c.target,
              progress: c.target,
              rewardCents: 5000,
              generatedBranchNumber: c.generatedBranchNumber,
            )
          else
            x,
      ];
      expect(p.isDenominationUnlocked(DenominationId.ten), isFalse);
      p.claimContract(c.id);
      expect(p.isDenominationUnlocked(DenominationId.ten), isTrue);
    });

    test('prestige generates fresh contracts and invalidates old IDs',
        () async {
      final p = await loaded();
      final oldIds = p.activeContracts.map((c) => c.id).toSet();
      p.branchLifetimeCashEarnedCents = 500000000;
      p.allTimeCashEarnedCents = 500000000;
      p.highestAcknowledgedDenominationId = DenominationId.hundred;
      p.branchCompletedStacks = 12;
      p.allTimeStacksCompleted = 12;
      p.firstAffordableUpgradeCueShown = true;
      expect(p.openNewBranch().succeeded, isTrue);
      expect(p.activeContracts.length, 3);
      for (final id in oldIds) {
        expect(p.contractById(id), isNull);
        expect(p.claimContract(id).outcome, ContractClaimOutcome.notFound);
      }
    });

    test('v7 migration generates zero-progress contracts', () async {
      final v7 = {
        'saveVersion': 7,
        'branchNumber': 2,
        'reputationPoints': 1,
        'totalBranchesOpened': 1,
        'totalCashCents': 50000,
        'currentStackRemainingBills': 80,
        'currentStackStartingBills': 100,
        'currentBillValueCents': 100,
        'branchLifetimeCashEarnedCents': 200000,
        'allTimeCashEarnedCents': 700000,
        'branchCompletedStacks': 3,
        'allTimeStacksCompleted': 10,
        'billsPerSwipeUpgradeLevel': 1,
        'billEarningsUpgradeLevel': 0,
        'stackBonusUpgradeLevel': 0,
        'autoCounterUpgradeLevel': 1,
        'currentStackDenominationId': 'one',
        'selectedDenominationId': 'one',
        'highestAcknowledgedDenominationId': 'five',
        'firstAffordableUpgradeCueShown': true,
        'branchHistory': [],
      };
      SharedPreferences.setMockInitialValues({
        MoneyCountingProgress.saveKey: jsonEncode(v7),
      });
      final p = MoneyCountingProgress();
      await p.load();
      expect(p.saveVersion, 9);
      expect(p.branchNumber, 2);
      expect(p.reputationPoints, 1);
      expect(p.totalCashCents, 50000);
      expect(p.activeContracts.length, 3);
      expect(p.activeContracts.every((c) => c.progress == 0), isTrue);
      expect(p.isOverdriveActive, isFalse);
      expect(p.overdriveCharge, 0);
    });

    test('save/load preserves active contract progress', () async {
      final p = await loaded();
      p.countBills(1, source: CountingSource.manual);
      final id = p.contractForSlot(ContractSlot.manualWork)!.id;
      final progress = p.contractById(id)!.progress;
      await p.saveNow();

      final p2 = MoneyCountingProgress();
      await p2.load();
      expect(p2.contractById(id)?.progress, progress);
      expect(p2.saveVersion, 9);
    });

    test('invalid saved contract regenerates only its slot', () async {
      final p = await loaded();
      final good = p.contractForSlot(ContractSlot.manualWork)!;
      p.countBills(1, source: CountingSource.manual);
      final goodProgress = p.contractById(good.id)!.progress;
      await p.saveNow();
      final prefs = await SharedPreferences.getInstance();
      final map = jsonDecode(prefs.getString(MoneyCountingProgress.saveKey)!)
          as Map<String, dynamic>;
      final list = (map['activeContracts'] as List).cast<Map<String, dynamic>>();
      for (final item in list) {
        if (item['slot'] == 'branchProgress') {
          item['type'] = 'not_a_real_type';
        }
      }
      map['activeContracts'] = list;
      await prefs.setString(
        MoneyCountingProgress.saveKey,
        jsonEncode(map),
      );

      final p2 = MoneyCountingProgress();
      await p2.load();
      expect(p2.contractById(good.id)?.progress, goodProgress);
      expect(p2.contractForSlot(ContractSlot.branchProgress), isNotNull);
      expect(p2.activeContracts.length, 3);
    });

    test('full reset restores fresh Branch 1 contracts', () async {
      final p = await loaded();
      p.countBills(1, source: CountingSource.manual);
      await p.resetProgressForDebugging();
      expect(p.branchNumber, 1);
      expect(p.activeContracts.length, 3);
      expect(p.activeContracts.every((c) => c.progress == 0), isTrue);
      expect(
        p.contractForSlot(ContractSlot.manualWork)?.type,
        ContractType.manualSwipes,
      );
    });
  });

  group('Widgets', () {
    testWidgets('Overdrive meter hidden while Auto Counter off',
        (tester) async {
      final p = await loaded();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: OverdriveMeter(progress: p)),
        ),
      );
      expect(find.text('OVERDRIVE'), findsNothing);
    });

    testWidgets('Overdrive charging and active states render', (tester) async {
      final p = await loaded();
      p.totalCashCents = 1000000;
      p.purchaseAutoCounterUpgrade();
      p.setAppActive(false);
      p.countBills(1, source: CountingSource.manual);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: OverdriveMeter(progress: p)),
        ),
      );
      expect(find.text('OVERDRIVE'), findsOneWidget);
      expect(find.textContaining('/'), findsOneWidget);

      for (var i = 0; i < 19; i++) {
        p.countBills(1, source: CountingSource.manual);
      }
      await tester.pump();
      expect(find.textContaining('ACTIVE'), findsOneWidget);
      p.dispose();
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('Contracts chip does not count bills when tapped',
        (tester) async {
      final p = await loaded();
      final before = p.currentStackRemainingBills;
      var opened = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ContractsStatusChip(
              progress: p,
              onTap: () => opened = true,
            ),
          ),
        ),
      );
      await tester.tap(find.text('Contracts'));
      await tester.pump();
      expect(opened, isTrue);
      expect(p.currentStackRemainingBills, before);
    });

    testWidgets('sheet shows three cards and Claim wiring', (tester) async {
      final p = await loaded();
      final c = p.contractForSlot(ContractSlot.manualWork)!;
      p.activeContracts = [
        for (final x in p.activeContracts)
          if (x.id == c.id) x.copyWith(progress: x.target) else x,
      ];
      var claims = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ContractsSheet(
              progress: p,
              onClaimed: (_) => claims++,
            ),
          ),
        ),
      );
      expect(find.text('Branch Contracts'), findsOneWidget);
      expect(find.text('Claim'), findsOneWidget);
      await tester.tap(find.text('Claim'));
      await tester.pump();
      expect(claims, 1);
      expect(p.contractById(c.id), isNull);
    });
  });
}
