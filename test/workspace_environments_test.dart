import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_tycoon/money_counting/auto_counter_machine.dart';
import 'package:money_tycoon/money_counting/denominations.dart';
import 'package:money_tycoon/money_counting/money_counting_progress.dart';
import 'package:money_tycoon/money_counting/workspace_environment_background.dart';
import 'package:money_tycoon/money_counting/workspace_environments.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('WorkspaceEnvironmentResolver', () {
    test('maps branches 1–6+ to expected environments', () {
      expect(
        WorkspaceEnvironmentResolver.forBranch(1).id,
        WorkspaceEnvironmentId.bedroomDesk,
      );
      expect(
        WorkspaceEnvironmentResolver.forBranch(2).id,
        WorkspaceEnvironmentId.smallShopOffice,
      );
      expect(
        WorkspaceEnvironmentResolver.forBranch(3).id,
        WorkspaceEnvironmentId.currencyExchange,
      );
      expect(
        WorkspaceEnvironmentResolver.forBranch(4).id,
        WorkspaceEnvironmentId.bankCountingRoom,
      );
      expect(
        WorkspaceEnvironmentResolver.forBranch(5).id,
        WorkspaceEnvironmentId.secureCashFacility,
      );
      expect(
        WorkspaceEnvironmentResolver.forBranch(6).id,
        WorkspaceEnvironmentId.privateVault,
      );
      expect(
        WorkspaceEnvironmentResolver.forBranch(20).id,
        WorkspaceEnvironmentId.privateVault,
      );
    });

    test('display names match prompt mapping', () {
      expect(
        WorkspaceEnvironmentResolver.forBranch(1).displayName,
        'Bedroom Desk',
      );
      expect(
        WorkspaceEnvironmentResolver.forBranch(2).displayName,
        'Small Shop Office',
      );
      expect(
        WorkspaceEnvironmentResolver.forBranch(3).displayName,
        'Currency Exchange',
      );
      expect(
        WorkspaceEnvironmentResolver.forBranch(6).displayName,
        'Private Vault',
      );
    });

    test('reputation markers are capped', () {
      expect(WorkspaceEnvironmentResolver.reputationMarkerCount(0), 0);
      expect(WorkspaceEnvironmentResolver.reputationMarkerCount(1), 1);
      expect(WorkspaceEnvironmentResolver.reputationMarkerCount(2), 1);
      expect(WorkspaceEnvironmentResolver.reputationMarkerCount(3), 2);
      expect(WorkspaceEnvironmentResolver.reputationMarkerCount(5), 2);
      expect(WorkspaceEnvironmentResolver.reputationMarkerCount(6), 3);
      expect(WorkspaceEnvironmentResolver.reputationMarkerCount(9), 3);
      expect(WorkspaceEnvironmentResolver.reputationMarkerCount(10), 4);
      expect(WorkspaceEnvironmentResolver.reputationMarkerCount(99), 4);
    });
  });

  group('environment vs progression', () {
    Future<MoneyCountingProgress> loaded() async {
      final p = MoneyCountingProgress();
      await p.load();
      return p;
    }

    test('prestige advances environment with branch number', () async {
      final p = await loaded();
      expect(
        WorkspaceEnvironmentResolver.forBranch(p.branchNumber).id,
        WorkspaceEnvironmentId.bedroomDesk,
      );

      p.branchLifetimeCashEarnedCents = 500000000;
      p.allTimeCashEarnedCents = 500000000;
      p.highestAcknowledgedDenominationId = DenominationId.hundred;
      p.branchCompletedStacks = 12;
      p.allTimeStacksCompleted = 12;
      p.firstAffordableUpgradeCueShown = true;

      final cashBefore = p.totalCashCents;
      final result = p.openNewBranch();
      expect(result.succeeded, isTrue);
      expect(p.branchNumber, 2);
      expect(
        WorkspaceEnvironmentResolver.forBranch(p.branchNumber).id,
        WorkspaceEnvironmentId.smallShopOffice,
      );
      // Rendering environments must not mutate economy.
      expect(p.totalCashCents, cashBefore);
    });

    test('reset returns Bedroom Desk', () async {
      final p = await loaded();
      p.branchNumber = 5;
      p.reputationPoints = 4;
      p.autoCounterUpgradeLevel = 3;
      await p.resetProgressForDebugging();
      expect(p.branchNumber, 1);
      expect(p.autoCounterUpgradeLevel, 0);
      expect(
        WorkspaceEnvironmentResolver.forBranch(p.branchNumber).id,
        WorkspaceEnvironmentId.bedroomDesk,
      );
    });
  });

  testWidgets('background and machine do not consume pointer events',
      (tester) async {
    var taps = 0;
    final env = WorkspaceEnvironmentResolver.bedroomDesk;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => taps++,
                  child: const ColoredBox(color: Color(0x00000000)),
                ),
              ),
              WorkspaceEnvironmentBackground(
                environment: env,
                reputationPoints: 2,
              ),
              Positioned(
                left: 40,
                top: 120,
                child: AutoCounterMachine(
                  autoLevel: 3,
                  rateMilliBillsPerSecond: 2000,
                  denominationId: DenominationId.one,
                  environment: env,
                  active: true,
                  width: 72,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    // Tap through the IgnorePointer machine onto the detector beneath.
    await tester.tapAt(const Offset(76, 150));
    await tester.pump();
    expect(taps, 1);
  });

  testWidgets('machine reflects level and denomination semantics',
      (tester) async {
    final env = WorkspaceEnvironmentResolver.forBranch(4);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AutoCounterMachine(
            autoLevel: 0,
            rateMilliBillsPerSecond: 0,
            denominationId: DenominationId.one,
            environment: env,
            active: false,
            width: 72,
          ),
        ),
      ),
    );
    expect(find.bySemanticsLabel('Auto Counter off'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AutoCounterMachine(
            autoLevel: 6,
            rateMilliBillsPerSecond: 15000,
            denominationId: DenominationId.hundred,
            environment: WorkspaceEnvironmentResolver.privateVault,
            active: true,
            width: 88,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(
      find.bySemanticsLabel(RegExp(r'Auto Counter active')),
      findsOneWidget,
    );

    final painterFinder = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is AutoCounterMachinePainter,
    );
    expect(painterFinder, findsOneWidget);
    final paint = tester.widget<CustomPaint>(painterFinder);
    final painter = paint.painter! as AutoCounterMachinePainter;
    expect(painter.level, 6);
    expect(painter.displayLabel, r'$100');
    expect(painter.housing, MachineHousingStyle.premium);
  });

  testWidgets('rendering environment does not mutate progress', (tester) async {
    final p = MoneyCountingProgress();
    await p.load();
    final cash = p.totalCashCents;
    final branch = p.branchNumber;
    final auto = p.autoCounterUpgradeLevel;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              WorkspaceEnvironmentBackground(
                environment: WorkspaceEnvironmentResolver.forBranch(branch),
                reputationPoints: p.reputationPoints,
              ),
              AutoCounterMachine(
                autoLevel: auto,
                rateMilliBillsPerSecond: p.autoRateMilliBillsPerSecond,
                denominationId: p.currentStackDenominationId,
                environment: WorkspaceEnvironmentResolver.forBranch(branch),
                active: false,
                width: 64,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    expect(p.totalCashCents, cash);
    expect(p.branchNumber, branch);
    expect(p.autoCounterUpgradeLevel, auto);
  });
}
