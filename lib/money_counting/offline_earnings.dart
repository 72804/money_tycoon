import 'package:flutter/foundation.dart';

import 'auto_counter_accumulator.dart';
import 'denominations.dart';

/// Centralized offline Auto Counter earnings constants and pure helpers.
///
/// Offline fractional sub-bill remainder is discarded after each settlement
/// and is never merged into the live Auto Counter accumulator.
class OfflineEarningsDefinition {
  OfflineEarningsDefinition._();

  /// Minimum away time before any offline bills are credited.
  static const int minimumAwayDurationMs = 30000;

  /// Maximum credited offline processing window.
  static const int maxCreditedDurationMs = 2 * 60 * 60 * 1000; // 2 hours

  /// Offline Auto Counter efficiency (50%).
  static const int offlineEfficiencyBasisPoints = 5000;

  static int offlineRateMilliBillsPerSecond(int baseAutoRateMilliBillsPerSecond) {
    if (baseAutoRateMilliBillsPerSecond <= 0) return 0;
    return (baseAutoRateMilliBillsPerSecond * offlineEfficiencyBasisPoints) ~/
        10000;
  }

  /// Whole bills from offline rate × credited ms. Remainder discarded.
  static int wholeBillsFor({
    required int baseAutoRateMilliBillsPerSecond,
    required int creditedDurationMs,
  }) {
    final rate = offlineRateMilliBillsPerSecond(baseAutoRateMilliBillsPerSecond);
    if (rate <= 0 || creditedDurationMs <= 0) return 0;
    final units = rate * creditedDurationMs;
    return units ~/ AutoCounterAccumulator.unitsPerBill;
  }
}

/// Pure duration / rate preview before economic application.
@immutable
class OfflineEarningsPreview {
  const OfflineEarningsPreview({
    required this.awayDurationMs,
    required this.creditedDurationMs,
    required this.wasCapped,
    required this.clockInvalid,
    required this.offlineRateMilliBillsPerSecond,
    required this.wholeBills,
  });

  final int awayDurationMs;
  final int creditedDurationMs;
  final bool wasCapped;
  final bool clockInvalid;
  final int offlineRateMilliBillsPerSecond;
  final int wholeBills;

  bool get hasBills => wholeBills > 0;

  static const none = OfflineEarningsPreview(
    awayDurationMs: 0,
    creditedDurationMs: 0,
    wasCapped: false,
    clockInvalid: false,
    offlineRateMilliBillsPerSecond: 0,
    wholeBills: 0,
  );
}

/// Authoritative result after offline earnings are applied.
@immutable
class OfflineEarningsResult {
  const OfflineEarningsResult({
    required this.awayDurationMs,
    required this.creditedDurationMs,
    required this.wasCapped,
    required this.offlineRateMilliBillsPerSecond,
    required this.billsProcessed,
    required this.cashEarnedCents,
    required this.stacksCompleted,
    required this.startingDenominationId,
    required this.endingDenominationId,
    required this.newlyUnlocked,
    required this.newlyReadyContractCount,
    required this.prestigeBecameEligible,
    required this.prestigeEligibleAfter,
  });

  final int awayDurationMs;
  final int creditedDurationMs;
  final bool wasCapped;
  final int offlineRateMilliBillsPerSecond;
  final int billsProcessed;
  final int cashEarnedCents;
  final int stacksCompleted;
  final DenominationId startingDenominationId;
  final DenominationId endingDenominationId;
  final List<DenominationId> newlyUnlocked;
  final int newlyReadyContractCount;
  final bool prestigeBecameEligible;
  final bool prestigeEligibleAfter;

  bool get shouldShowSummary =>
      billsProcessed > 0 && cashEarnedCents >= 0;

  bool get denominationChanged =>
      startingDenominationId != endingDenominationId;
}

/// Pure offline duration / bill-count calculator (no economy mutation).
class OfflineEarningsCalculator {
  OfflineEarningsCalculator._();

  static OfflineEarningsPreview preview({
    required int nowUtcMs,
    required int lastActiveAtUtcMs,
    required int baseAutoRateMilliBillsPerSecond,
  }) {
    if (baseAutoRateMilliBillsPerSecond <= 0) {
      return OfflineEarningsPreview.none;
    }
    if (lastActiveAtUtcMs <= 0) {
      return OfflineEarningsPreview.none;
    }
    if (nowUtcMs < lastActiveAtUtcMs) {
      return const OfflineEarningsPreview(
        awayDurationMs: 0,
        creditedDurationMs: 0,
        wasCapped: false,
        clockInvalid: true,
        offlineRateMilliBillsPerSecond: 0,
        wholeBills: 0,
      );
    }

    final away = nowUtcMs - lastActiveAtUtcMs;
    if (away < OfflineEarningsDefinition.minimumAwayDurationMs) {
      return OfflineEarningsPreview(
        awayDurationMs: away,
        creditedDurationMs: 0,
        wasCapped: false,
        clockInvalid: false,
        offlineRateMilliBillsPerSecond:
            OfflineEarningsDefinition.offlineRateMilliBillsPerSecond(
          baseAutoRateMilliBillsPerSecond,
        ),
        wholeBills: 0,
      );
    }

    final capped = away > OfflineEarningsDefinition.maxCreditedDurationMs;
    final credited = capped
        ? OfflineEarningsDefinition.maxCreditedDurationMs
        : away;
    final rate = OfflineEarningsDefinition.offlineRateMilliBillsPerSecond(
      baseAutoRateMilliBillsPerSecond,
    );
    final bills = OfflineEarningsDefinition.wholeBillsFor(
      baseAutoRateMilliBillsPerSecond: baseAutoRateMilliBillsPerSecond,
      creditedDurationMs: credited,
    );

    return OfflineEarningsPreview(
      awayDurationMs: away,
      creditedDurationMs: credited,
      wasCapped: capped,
      clockInvalid: false,
      offlineRateMilliBillsPerSecond: rate,
      wholeBills: bills,
    );
  }

  /// Formats away duration for UI, e.g. `1h 42m` or `45s`.
  static String formatAwayDuration(int durationMs) {
    final totalSec = durationMs ~/ 1000;
    if (totalSec < 60) return '${totalSec}s';
    final hours = totalSec ~/ 3600;
    final minutes = (totalSec % 3600) ~/ 60;
    final seconds = totalSec % 60;
    if (hours > 0) {
      if (minutes == 0) return '${hours}h';
      return '${hours}h ${minutes}m';
    }
    if (seconds == 0) return '${minutes}m';
    return '${minutes}m ${seconds}s';
  }

  /// Spoken-friendly duration for accessibility.
  static String formatAwayDurationSpoken(int durationMs) {
    final totalSec = durationMs ~/ 1000;
    if (totalSec < 60) {
      return totalSec == 1 ? '1 second' : '$totalSec seconds';
    }
    final hours = totalSec ~/ 3600;
    final minutes = (totalSec % 3600) ~/ 60;
    if (hours > 0) {
      final h = hours == 1 ? '1 hour' : '$hours hours';
      if (minutes == 0) return h;
      final m = minutes == 1 ? '1 minute' : '$minutes minutes';
      return '$h $m';
    }
    return minutes == 1 ? '1 minute' : '$minutes minutes';
  }
}
