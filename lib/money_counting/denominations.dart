import 'package:flutter/material.dart';

/// Fictional banknote denomination identifiers.
enum DenominationId {
  one,
  five,
  ten,
  twenty,
  fifty,
  hundred,
}

/// Visual theme for a fictional banknote (not real currency).
class DenominationTheme {
  const DenominationTheme({
    required this.fillTop,
    required this.fillMid,
    required this.fillBottom,
    required this.ink,
    required this.inkMuted,
    required this.border,
    required this.wordLabel,
  });

  final Color fillTop;
  final Color fillMid;
  final Color fillBottom;
  final Color ink;
  final Color inkMuted;
  final Color border;
  final String wordLabel;
}

/// Central definition for one fictional denomination.
class DenominationDefinition {
  const DenominationDefinition({
    required this.id,
    required this.displayLabel,
    required this.baseValueCents,
    required this.unlockLifetimeCashCents,
    required this.sortOrder,
    required this.theme,
  });

  final DenominationId id;

  /// Short HUD label such as `$20`.
  final String displayLabel;

  /// Exact integer cents for one bill of this denomination.
  final int baseValueCents;

  /// Lifetime cash required to unlock (0 = starting unlocked).
  final int unlockLifetimeCashCents;

  final int sortOrder;
  final DenominationTheme theme;

  bool get isStartingUnlocked => unlockLifetimeCashCents <= 0;
}

/// Centralized denomination table and helpers.
class Denominations {
  Denominations._();

  static const DenominationDefinition one = DenominationDefinition(
    id: DenominationId.one,
    displayLabel: r'$1',
    baseValueCents: 100,
    unlockLifetimeCashCents: 0,
    sortOrder: 0,
    theme: DenominationTheme(
      fillTop: Color(0xFFB8D4A8),
      fillMid: Color(0xFF9FBF8E),
      fillBottom: Color(0xFF8FB07E),
      ink: Color(0xFF2F4528),
      inkMuted: Color(0xFF4A6B3C),
      border: Color(0xFF3D5A32),
      wordLabel: 'ONE',
    ),
  );

  static const DenominationDefinition five = DenominationDefinition(
    id: DenominationId.five,
    displayLabel: r'$5',
    baseValueCents: 500,
    unlockLifetimeCashCents: 80000, // $800
    sortOrder: 1,
    theme: DenominationTheme(
      fillTop: Color(0xFFC5D4B8),
      fillMid: Color(0xFFA8BC96),
      fillBottom: Color(0xFF91A67E),
      ink: Color(0xFF2A3F24),
      inkMuted: Color(0xFF455C3A),
      border: Color(0xFF364D2E),
      wordLabel: 'FIVE',
    ),
  );

  static const DenominationDefinition ten = DenominationDefinition(
    id: DenominationId.ten,
    displayLabel: r'$10',
    baseValueCents: 1000,
    unlockLifetimeCashCents: 800000, // $8,000
    sortOrder: 2,
    theme: DenominationTheme(
      fillTop: Color(0xFFB8CFC8),
      fillMid: Color(0xFF96B5AB),
      fillBottom: Color(0xFF7D9C92),
      ink: Color(0xFF243832),
      inkMuted: Color(0xFF3D564E),
      border: Color(0xFF2F4740),
      wordLabel: 'TEN',
    ),
  );

  static const DenominationDefinition twenty = DenominationDefinition(
    id: DenominationId.twenty,
    displayLabel: r'$20',
    baseValueCents: 2000,
    unlockLifetimeCashCents: 6000000, // $60,000
    sortOrder: 3,
    theme: DenominationTheme(
      fillTop: Color(0xFFC8D0C0),
      fillMid: Color(0xFFA9B5A0),
      fillBottom: Color(0xFF8F9C84),
      ink: Color(0xFF2C3826),
      inkMuted: Color(0xFF46563C),
      border: Color(0xFF36442E),
      wordLabel: 'TWENTY',
    ),
  );

  static const DenominationDefinition fifty = DenominationDefinition(
    id: DenominationId.fifty,
    displayLabel: r'$50',
    baseValueCents: 5000,
    unlockLifetimeCashCents: 40000000, // $400,000
    sortOrder: 4,
    theme: DenominationTheme(
      fillTop: Color(0xFFD0C8B8),
      fillMid: Color(0xFFB8A890),
      fillBottom: Color(0xFF9E8E74),
      ink: Color(0xFF3A3224),
      inkMuted: Color(0xFF5A4E3A),
      border: Color(0xFF473E2E),
      wordLabel: 'FIFTY',
    ),
  );

  static const DenominationDefinition hundred = DenominationDefinition(
    id: DenominationId.hundred,
    displayLabel: r'$100',
    baseValueCents: 10000,
    unlockLifetimeCashCents: 250000000, // $2,500,000
    sortOrder: 5,
    theme: DenominationTheme(
      fillTop: Color(0xFFC4CFC0),
      fillMid: Color(0xFF9FB39A),
      fillBottom: Color(0xFF839A7C),
      ink: Color(0xFF1F3320),
      inkMuted: Color(0xFF3A5238),
      border: Color(0xFF2A402A),
      wordLabel: 'HUNDRED',
    ),
  );

  static const List<DenominationDefinition> ordered = [
    one,
    five,
    ten,
    twenty,
    fifty,
    hundred,
  ];

  static DenominationDefinition byId(DenominationId id) {
    switch (id) {
      case DenominationId.one:
        return one;
      case DenominationId.five:
        return five;
      case DenominationId.ten:
        return ten;
      case DenominationId.twenty:
        return twenty;
      case DenominationId.fifty:
        return fifty;
      case DenominationId.hundred:
        return hundred;
    }
  }

  static DenominationId? tryParseId(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    for (final d in ordered) {
      if (d.id.name == raw) return d.id;
    }
    return null;
  }

  static String idToStorage(DenominationId id) => id.name;

  /// Highest denomination unlocked by [lifetimeCashCents], or `$1`.
  static DenominationId highestUnlockedByLifetime(int lifetimeCashCents) {
    var best = DenominationId.one;
    for (final d in ordered) {
      if (lifetimeCashCents >= d.unlockLifetimeCashCents) {
        best = d.id;
      }
    }
    return best;
  }

  static bool isUnlocked(DenominationId id, int lifetimeCashCents) {
    return lifetimeCashCents >= byId(id).unlockLifetimeCashCents;
  }

  /// Next locked denomination after those unlocked by [lifetimeCashCents].
  static DenominationDefinition? nextLocked(int lifetimeCashCents) {
    for (final d in ordered) {
      if (lifetimeCashCents < d.unlockLifetimeCashCents) return d;
    }
    return null;
  }
}
