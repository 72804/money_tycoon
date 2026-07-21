import 'package:flutter/material.dart';

import 'money_counting/money_counting_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MoneyTycoonApp());
}

/// Prototype entry — money-counting swipe only.
class MoneyTycoonApp extends StatelessWidget {
  const MoneyTycoonApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Money Counting Prototype',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF5A7549),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
      ),
      home: const MoneyCountingScreen(),
    );
  }
}
