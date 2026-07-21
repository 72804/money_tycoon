import 'package:flutter_test/flutter_test.dart';
import 'package:money_tycoon/main.dart';
import 'package:money_tycoon/money_counting/counting_feel.dart';
import 'package:money_tycoon/money_counting/money_counting_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('MoneyCountingScreen boots with starting HUD', (tester) async {
    await tester.pumpWidget(const MoneyTycoonApp());
    // Allow progress load to finish.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byType(MoneyCountingScreen), findsOneWidget);
    expect(find.text(r'$0'), findsOneWidget);
    expect(find.text('Total cash'), findsOneWidget);
    expect(find.text('100 bills remaining'), findsOneWidget);
    expect(find.text('Swipe up to count'), findsOneWidget);
    expect(find.text('Upgrades'), findsOneWidget);
    expect(CountingFeel.initialBillCount, 100);
  });
}
