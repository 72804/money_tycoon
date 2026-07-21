/// Fixed-point accumulator for live Auto Counter progress.
///
/// Units:
/// - Rate: milli-bills per second (1,000 = 1 bill/sec)
/// - Elapsed: milliseconds
/// - Progress: `rate * elapsedMs`
/// - One complete bill = 1,000,000 progress units
///
/// Because 1,000 milli-bills × 1,000 ms = 1,000,000 = 1 bill.
///
/// Elapsed-time capping for stalled callbacks belongs in the live scheduler,
/// not here, so unit tests can advance arbitrary windows.
class AutoCounterAccumulator {
  AutoCounterAccumulator({this.progressUnits = 0});

  static const unitsPerBill = 1000000;

  int progressUnits;

  /// Advances by [elapsedMs] at [rateMilliBillsPerSecond].
  ///
  /// Returns the number of whole bills ready to process. Remainder stays in
  /// [progressUnits].
  int advance({
    required int rateMilliBillsPerSecond,
    required int elapsedMs,
  }) {
    if (rateMilliBillsPerSecond <= 0 || elapsedMs <= 0) return 0;
    progressUnits += rateMilliBillsPerSecond * elapsedMs;
    final bills = progressUnits ~/ unitsPerBill;
    progressUnits -= bills * unitsPerBill;
    return bills;
  }

  void clear() {
    progressUnits = 0;
  }
}
