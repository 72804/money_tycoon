import 'package:flutter/foundation.dart';

/// Centralized Manual Overdrive constants and pure helpers.
class OverdriveDefinition {
  OverdriveDefinition._();

  static const int maxCharge = 1000;
  static const int chargePerManualSwipe = 50;
  static const int baseActiveDurationMs = 10000;
  static const int extensionPerSwipeMs = 250;
  static const int maxActiveDurationMs = 15000;

  /// Normal Auto Counter multiplier (1.00×).
  static const int normalMultiplierBasisPoints = 10000;

  /// Active Overdrive Auto Counter multiplier (2.00×).
  static const int activeMultiplierBasisPoints = 20000;

  static const int swipesFromEmptyToFull =
      maxCharge ~/ chargePerManualSwipe; // 20

  static int effectiveRateMilliBillsPerSecond({
    required int baseRateMilliBillsPerSecond,
    required int multiplierBasisPoints,
  }) {
    if (baseRateMilliBillsPerSecond <= 0) return 0;
    return (baseRateMilliBillsPerSecond * multiplierBasisPoints) ~/ 10000;
  }
}

/// Session-only Overdrive runtime state (not persisted).
class OverdriveRuntimeState {
  int charge = 0;
  bool active = false;
  int remainingActiveMs = 0;

  /// Session counter for contracts / debug (not persisted).
  int activationsThisSession = 0;

  void clear() {
    charge = 0;
    active = false;
    remainingActiveMs = 0;
  }

  OverdriveStateSnapshot snapshot({
    required int baseRateMilliBillsPerSecond,
  }) {
    final mult = active
        ? OverdriveDefinition.activeMultiplierBasisPoints
        : OverdriveDefinition.normalMultiplierBasisPoints;
    return OverdriveStateSnapshot(
      charge: charge,
      active: active,
      remainingActiveMs: remainingActiveMs,
      multiplierBasisPoints: mult,
      baseRateMilliBillsPerSecond: baseRateMilliBillsPerSecond,
      effectiveRateMilliBillsPerSecond:
          OverdriveDefinition.effectiveRateMilliBillsPerSecond(
        baseRateMilliBillsPerSecond: baseRateMilliBillsPerSecond,
        multiplierBasisPoints: mult,
      ),
      activationsThisSession: activationsThisSession,
    );
  }
}

@immutable
class OverdriveStateSnapshot {
  const OverdriveStateSnapshot({
    required this.charge,
    required this.active,
    required this.remainingActiveMs,
    required this.multiplierBasisPoints,
    required this.baseRateMilliBillsPerSecond,
    required this.effectiveRateMilliBillsPerSecond,
    required this.activationsThisSession,
  });

  final int charge;
  final bool active;
  final int remainingActiveMs;
  final int multiplierBasisPoints;
  final int baseRateMilliBillsPerSecond;
  final int effectiveRateMilliBillsPerSecond;
  final int activationsThisSession;

  double get remainingSeconds => remainingActiveMs / 1000.0;
}

/// Result of applying one committed manual swipe to Overdrive.
@immutable
class OverdriveSwipeResult {
  const OverdriveSwipeResult({
    required this.chargeAdded,
    required this.activated,
    required this.extended,
    required this.chargeAfter,
    required this.remainingActiveMs,
    required this.active,
  });

  final int chargeAdded;
  final bool activated;
  final bool extended;
  final int chargeAfter;
  final int remainingActiveMs;
  final bool active;

  static const ignored = OverdriveSwipeResult(
    chargeAdded: 0,
    activated: false,
    extended: false,
    chargeAfter: 0,
    remainingActiveMs: 0,
    active: false,
  );
}
