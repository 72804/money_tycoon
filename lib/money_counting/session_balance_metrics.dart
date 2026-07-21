import 'dart:math' as math;

/// Session-only pacing metrics for debug evaluation (not persisted).
class SessionBalanceMetrics {
  DateTime? sessionStartedAt;
  int manualSwipesCommitted = 0;
  int manualBillsProcessed = 0;
  int automaticBillsProcessed = 0;
  int stacksCompletedThisSession = 0;
  int cashEarnedThisSessionCents = 0;
  int cashSpentThisSessionCents = 0;
  Duration? fiveUnlockedAt;
  Duration? tenUnlockedAt;

  void reset() {
    sessionStartedAt = DateTime.now();
    manualSwipesCommitted = 0;
    manualBillsProcessed = 0;
    automaticBillsProcessed = 0;
    stacksCompletedThisSession = 0;
    cashEarnedThisSessionCents = 0;
    cashSpentThisSessionCents = 0;
    fiveUnlockedAt = null;
    tenUnlockedAt = null;
  }

  void ensureStarted() {
    sessionStartedAt ??= DateTime.now();
  }

  Duration get elapsed {
    final start = sessionStartedAt;
    if (start == null) return Duration.zero;
    return DateTime.now().difference(start);
  }

  /// Manual earnings for one swipe (no completion bonus).
  static int manualEarningsPerSwipeCents({
    required int billsPerSwipe,
    required int billValueCents,
    required int earningsMultiplierBasisPoints,
  }) {
    final perBill =
        (billValueCents * earningsMultiplierBasisPoints) ~/ 10000;
    return perBill * billsPerSwipe;
  }

  /// Automatic earnings per second (no completion bonus).
  static int autoEarningsPerSecondCents({
    required int rateMilliBillsPerSecond,
    required int billValueCents,
    required int earningsMultiplierBasisPoints,
  }) {
    final perBill =
        (billValueCents * earningsMultiplierBasisPoints) ~/ 10000;
    // milli-bills/sec * cents/bill / 1000
    return (rateMilliBillsPerSecond * perBill) ~/ 1000;
  }

  void noteUnlock(String denominationName) {
    ensureStarted();
    final at = elapsed;
    if (denominationName == 'five' && fiveUnlockedAt == null) {
      fiveUnlockedAt = at;
    } else if (denominationName == 'ten' && tenUnlockedAt == null) {
      tenUnlockedAt = at;
    }
  }

  String formatDuration(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '${m}m ${s.toString().padLeft(2, '0')}s';
  }

  int percentOf(int part, int whole) {
    if (whole <= 0) return 0;
    return math.min(100, (part * 100) ~/ whole);
  }
}
