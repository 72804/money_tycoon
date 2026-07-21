import 'package:flutter_test/flutter_test.dart';
import 'package:money_tycoon/money_counting/auto_counter_accumulator.dart';
import 'package:money_tycoon/money_counting/money_formatter.dart';

void main() {
  group('AutoCounterAccumulator', () {
    test('500 milli-bills/sec over 2000 ms → 1 bill with no remainder', () {
      final acc = AutoCounterAccumulator();
      expect(
        acc.advance(rateMilliBillsPerSecond: 500, elapsedMs: 2000),
        1,
      );
      expect(acc.progressUnits, 0);
    });

    test('2000 milli-bills/sec over 500 ms → 1 bill', () {
      final acc = AutoCounterAccumulator();
      expect(
        acc.advance(rateMilliBillsPerSecond: 2000, elapsedMs: 500),
        1,
      );
      expect(acc.progressUnits, 0);
    });

    test('retains fractional remainder across ticks', () {
      final acc = AutoCounterAccumulator();
      expect(
        acc.advance(rateMilliBillsPerSecond: 500, elapsedMs: 1000),
        0,
      );
      expect(acc.progressUnits, 500 * 1000);
      expect(
        acc.advance(rateMilliBillsPerSecond: 500, elapsedMs: 1000),
        1,
      );
      expect(acc.progressUnits, 0);
    });

    test('caps are applied by the live scheduler, not the accumulator', () {
      final acc = AutoCounterAccumulator();
      // Uncapped: 8000 milli-bills/sec × 5000ms → 40 bills.
      expect(
        acc.advance(rateMilliBillsPerSecond: 8000, elapsedMs: 5000),
        40,
      );
    });
  });

  group('auto rate formatting', () {
    test('formats singular and plural rates', () {
      expect(MoneyFormatter.formatAutoRateMilliBillsPerSec(0), 'Off');
      expect(
        MoneyFormatter.formatAutoRateMilliBillsPerSec(500),
        '0.5 bills/sec',
      );
      expect(
        MoneyFormatter.formatAutoRateMilliBillsPerSec(1000),
        '1 bill/sec',
      );
      expect(
        MoneyFormatter.formatAutoRateMilliBillsPerSec(2000),
        '2 bills/sec',
      );
      expect(
        MoneyFormatter.formatAutoEarningsLabel(450),
        r'AUTO +$4.50',
      );
    });
  });
}
