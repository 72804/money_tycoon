import 'package:flutter_test/flutter_test.dart';
import 'package:money_tycoon/main.dart';
import 'package:money_tycoon/money_counting/counting_feel.dart';
import 'package:money_tycoon/money_counting/money_counting_screen.dart';

void main() {
  testWidgets('MoneyCountingScreen boots with starting HUD', (tester) async {
    await tester.pumpWidget(const MoneyTycoonApp());

    expect(find.byType(MoneyCountingScreen), findsOneWidget);
    expect(find.text(r'$0 counted'), findsOneWidget);
    expect(find.text('1,000 bills remaining'), findsOneWidget);
    expect(find.text('Swipe up to count'), findsOneWidget);
    expect(find.text('Reset'), findsOneWidget);
    expect(CountingFeel.initialBillCount, 1000);
  });
}
