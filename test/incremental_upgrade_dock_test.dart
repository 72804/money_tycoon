import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:money_tycoon/money_counting/incremental_upgrade_dock.dart';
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

  testWidgets('dock starts collapsed and expands to show upgrade cards',
      (tester) async {
    final progress = await loaded();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: IncrementalUpgradeDock(
            progress: progress,
            onPurchase: (_) => UpgradePurchaseResult.insufficientFunds,
          ),
        ),
      ),
    );

    expect(find.text('Upgrades'), findsOneWidget);
    expect(find.text(r'Next: Bills per Swipe · $60 more'), findsOneWidget);
    expect(find.text('Bills per Swipe'), findsNothing);

    await tester.tap(find.text('Upgrades'));
    await tester.pumpAndSettle();

    expect(find.text('Bills per Swipe'), findsOneWidget);
    expect(find.text('Bill Earnings'), findsOneWidget);
    expect(find.text('Stack Bonus'), findsOneWidget);
    expect(find.text('Auto Counter'), findsOneWidget);
    expect(find.textContaining('Need'), findsWidgets);
  });

  testWidgets('affordable purchase button calls callback once', (tester) async {
    final progress = await loaded();
    progress.totalCashCents = 6000;
    progress.notifyListeners();

    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: IncrementalUpgradeDock(
            progress: progress,
            onPurchase: (id) {
              calls += 1;
              expect(id, UpgradeId.billsPerSwipe);
              return progress.purchaseBillsPerSwipeUpgrade();
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('Upgrades'));
    await tester.pumpAndSettle();

    final buy = find.text(r'Upgrade · $60');
    expect(buy, findsOneWidget);
    await tester.tap(buy);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(calls, 1);
    expect(progress.billsPerSwipeUpgradeLevel, 1);
    expect(progress.totalCashCents, 0);

    // Flush upgrade feedback + debounced save timers.
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('maxed upgrade shows MAX and is not tappable', (tester) async {
    final progress = await loaded();
    progress.billsPerSwipeUpgradeLevel = 6;
    progress.totalCashCents = 99999999;
    progress.notifyListeners();

    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: IncrementalUpgradeDock(
            progress: progress,
            onPurchase: (_) {
              calls += 1;
              return UpgradePurchaseResult.maxLevel;
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('Upgrades'));
    await tester.pumpAndSettle();

    expect(find.text('MAX'), findsOneWidget);
    // Three remaining upgrade buttons (earnings, stack, auto).
    expect(find.textContaining('Upgrade ·'), findsNWidgets(3));
    await tester.tap(find.text('MAX'));
    await tester.pump();
    expect(calls, 0);
  });

  testWidgets('first affordable cue marks acknowledgment once', (tester) async {
    final progress = await loaded();
    expect(progress.firstAffordableUpgradeCueShown, isFalse);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: IncrementalUpgradeDock(
            progress: progress,
            onPurchase: (_) => UpgradePurchaseResult.insufficientFunds,
          ),
        ),
      ),
    );
    await tester.pump();

    progress.totalCashCents = 6000;
    progress.notifyListeners();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(progress.firstAffordableUpgradeCueShown, isTrue);
    expect(find.text('1 upgrade available'), findsOneWidget);

    // Second affordability wave must not clear the flag.
    progress.totalCashCents = 0;
    progress.notifyListeners();
    await tester.pump();
    progress.totalCashCents = 6000;
    progress.notifyListeners();
    await tester.pump();
    expect(progress.firstAffordableUpgradeCueShown, isTrue);

    await tester.pump(const Duration(seconds: 1));
  });
}
