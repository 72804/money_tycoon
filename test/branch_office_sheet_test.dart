import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_tycoon/money_counting/branch_office_sheet.dart';
import 'package:money_tycoon/money_counting/branch_opening_overlay.dart';
import 'package:money_tycoon/money_counting/debug_balance_panel.dart';
import 'package:money_tycoon/money_counting/denominations.dart';
import 'package:money_tycoon/money_counting/money_counting_progress.dart';
import 'package:money_tycoon/money_counting/prestige.dart';
import 'package:money_tycoon/money_counting/session_balance_metrics.dart';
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

  void makeEligible(MoneyCountingProgress p) {
    p.branchLifetimeCashEarnedCents = 500000000;
    p.allTimeCashEarnedCents = 500000000;
    p.highestAcknowledgedDenominationId = DenominationId.hundred;
    p.branchCompletedStacks = 12;
    p.allTimeStacksCompleted = 12;
    p.firstAffordableUpgradeCueShown = true;
  }

  testWidgets('branch chip displays branch and Reputation', (tester) async {
    final progress = await loaded();
    progress.reputationPoints = 1;
    progress.branchNumber = 2;
    progress.notifyListeners();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BranchStatusChip(
            progress: progress,
            onTap: () {},
          ),
        ),
      ),
    );

    expect(find.textContaining('Branch 2'), findsWidgets);
    expect(find.textContaining('Rep 1'), findsOneWidget);
    expect(find.textContaining('1.25×'), findsOneWidget);
    expect(find.textContaining('Small Shop Office'), findsOneWidget);
  });

  testWidgets('ineligible Branch Office shows missing requirements',
      (tester) async {
    final progress = await loaded();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BranchOfficeSheet(progress: progress),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Branch Office'), findsOneWidget);
    expect(find.text('Branch not ready'), findsOneWidget);
    expect(find.textContaining('Current workspace'), findsOneWidget);
    expect(find.textContaining('Bedroom Desk'), findsOneWidget);
    expect(find.textContaining('Earn'), findsWidgets);
    expect(find.textContaining(r'$100'), findsWidgets);
    await tester.scrollUntilVisible(
      find.text('Your completed branches will appear here.'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.text('Your completed branches will appear here.'),
      findsOneWidget,
    );
  });

  testWidgets('eligible panel shows gain and confirmation calls once',
      (tester) async {
    final progress = await loaded();
    makeEligible(progress);
    progress.notifyListeners();

    OpenNewBranchResult? captured;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            return Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () async {
                    final result = await showBranchOfficeSheet(
                      context: context,
                      progress: progress,
                    );
                    captured = result;
                  },
                  child: const Text('Open office'),
                ),
              ),
            );
          },
        ),
      ),
    );

    await tester.tap(find.text('Open office'));
    await tester.pumpAndSettle();

    final action = find.textContaining('Open Branch 2 · Gain +1 Rep');
    expect(action, findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('1.00× → 1.25×'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('1.00× → 1.25×'), findsOneWidget);
    expect(find.textContaining('Gain +1 Reputation'), findsWidgets);

    await tester.tap(action);
    await tester.pumpAndSettle();

    expect(find.text('Open Branch 2?'), findsOneWidget);
    await tester.tap(find.text('Open New Branch'));
    await tester.pumpAndSettle();

    expect(captured?.succeeded, isTrue);
    expect(progress.branchNumber, 2);
    expect(progress.reputationPoints, 1);
    expect(progress.branchHistory.length, 1);
    expect(progress.totalBranchesOpened, 1);

    // Ensure no debug execution button remains on the closed sheet.
    expect(find.text('Open New Branch'), findsNothing);
  });

  testWidgets('history populated state renders completed branch row',
      (tester) async {
    final progress = await loaded();
    makeEligible(progress);
    expect(progress.openNewBranch().succeeded, isTrue);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BranchOfficeSheet(progress: progress),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.textContaining('Branch 1 → 2'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('Branch 1 → 2'), findsOneWidget);
    expect(find.textContaining('+1 Rep'), findsWidgets);
  });

  testWidgets('branch opening overlay presents result phases', (tester) async {
    var completed = false;
    const result = OpenNewBranchResult(
      outcome: OpenNewBranchOutcome.completed,
      reputationGained: 1,
      reputationBefore: 0,
      reputationAfter: 1,
      branchNumberBefore: 1,
      branchNumberAfter: 2,
      branchLifetimeBeforeCents: 500000000,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BranchOpeningOverlay(
            result: result,
            onCompleted: () => completed = true,
          ),
        ),
      ),
    );

    expect(find.text('Branch 1 complete'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('+1 Reputation'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Branch 2 open'), findsOneWidget);
    expect(find.text('Small Shop Office'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));
    expect(completed, isTrue);
  });

  testWidgets('debug panel has no prestige execution button', (tester) async {
    final progress = await loaded();
    makeEligible(progress);
    progress.notifyListeners();
    final metrics = SessionBalanceMetrics()..reset();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DebugBalancePanel(progress: progress, metrics: metrics),
        ),
      ),
    );
    await tester.tap(find.text('Balance debug'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Eligible'), findsOneWidget);
    expect(find.text('Open New Branch'), findsNothing);
    expect(find.textContaining('Branch Office'), findsOneWidget);
  });
}
