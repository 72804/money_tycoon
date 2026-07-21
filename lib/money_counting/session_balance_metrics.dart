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
  int overdriveActivationsThisSession = 0;
  int contractClaimsThisSession = 0;
  int contractCashEarnedThisSessionCents = 0;
  int offlineReturnsThisSession = 0;
  int lastOfflineAwayDurationMs = 0;
  int lastOfflineCreditedDurationMs = 0;
  int lastOfflineBills = 0;
  int lastOfflineEarningsCents = 0;
  int lastOfflineStacks = 0;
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
    overdriveActivationsThisSession = 0;
    contractClaimsThisSession = 0;
    contractCashEarnedThisSessionCents = 0;
    offlineReturnsThisSession = 0;
    lastOfflineAwayDurationMs = 0;
    lastOfflineCreditedDurationMs = 0;
    lastOfflineBills = 0;
    lastOfflineEarningsCents = 0;
    lastOfflineStacks = 0;
    fiveUnlockedAt = null;
    tenUnlockedAt = null;
  }

  void noteOffline(OfflineSessionSnapshot snap) {
    ensureStarted();
    offlineReturnsThisSession += 1;
    lastOfflineAwayDurationMs = snap.awayDurationMs;
    lastOfflineCreditedDurationMs = snap.creditedDurationMs;
    lastOfflineBills = snap.billsProcessed;
    lastOfflineEarningsCents = snap.cashEarnedCents;
    lastOfflineStacks = snap.stacksCompleted;
    cashEarnedThisSessionCents += snap.cashEarnedCents;
    automaticBillsProcessed += snap.billsProcessed;
    stacksCompletedThisSession += snap.stacksCompleted;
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
    int reputationMultiplierBasisPoints = 10000,
  }) {
    final afterBill =
        (billValueCents * earningsMultiplierBasisPoints) ~/ 10000;
    final perBill =
        (afterBill * reputationMultiplierBasisPoints) ~/ 10000;
    return perBill * billsPerSwipe;
  }

  /// Automatic earnings per second (no completion bonus).
  static int autoEarningsPerSecondCents({
    required int rateMilliBillsPerSecond,
    required int billValueCents,
    required int earningsMultiplierBasisPoints,
    int reputationMultiplierBasisPoints = 10000,
  }) {
    final afterBill =
        (billValueCents * earningsMultiplierBasisPoints) ~/ 10000;
    final perBill =
        (afterBill * reputationMultiplierBasisPoints) ~/ 10000;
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

/// Session snapshot of one offline settlement (not persisted).
class OfflineSessionSnapshot {
  const OfflineSessionSnapshot({
    required this.awayDurationMs,
    required this.creditedDurationMs,
    required this.billsProcessed,
    required this.cashEarnedCents,
    required this.stacksCompleted,
  });

  final int awayDurationMs;
  final int creditedDurationMs;
  final int billsProcessed;
  final int cashEarnedCents;
  final int stacksCompleted;
}
