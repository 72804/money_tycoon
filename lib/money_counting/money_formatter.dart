/// Formats integer minor-unit currency (cents) for display.
class MoneyFormatter {
  MoneyFormatter._();

  /// Formats a plain integer count with thousands separators.
  static String formatCount(int value) {
    return _groupThousands(value.abs());
  }

  /// Formats cents without trailing `.00`.
  ///
  /// Examples:
  /// - `0` → `$0`
  /// - `100` → `$1`
  /// - `125` → `$1.25`
  /// - `250` → `$2.50`
  /// - `11000` → `$110`
  /// - `123400` → `$1,234`
  static String formatCents(int cents) {
    final negative = cents < 0;
    final abs = cents.abs();
    final dollars = abs ~/ 100;
    final rem = abs % 100;
    final dollarPart = _groupThousands(dollars);
    final sign = negative ? '-' : '';
    if (rem == 0) {
      return '$sign\$$dollarPart';
    }
    final centsPart = rem.toString().padLeft(2, '0');
    return '$sign\$$dollarPart.$centsPart';
  }

  /// Compact HUD formatting for larger balances.
  ///
  /// Examples:
  /// - `125000` ($1,250) → `$1.25K`
  /// - `1250000` ($12,500) → `$12.5K`
  /// - `12500000` ($125,000) → `$125K`
  /// - `125000000` ($1,250,000) → `$1.25M`
  ///
  /// Values under $1,000 use [formatCents]. No trailing `.00` before K/M.
  static String formatCentsCompact(int cents) {
    final negative = cents < 0;
    final abs = cents.abs();
    final dollars = abs ~/ 100;
    final sign = negative ? '-' : '';

    if (dollars < 1000) {
      return formatCents(cents);
    }

    if (dollars < 1000000) {
      // Hundredths of a thousand dollars: $1,250 → 125 → 1.25K
      final hundredthsK = dollars ~/ 10;
      return '$sign\$${_formatScaledUnit(hundredthsK, 'K')}';
    }

    if (dollars < 1000000000) {
      // Hundredths of a million dollars: $1,250,000 → 125 → 1.25M
      final hundredthsM = dollars ~/ 10000;
      return '$sign\$${_formatScaledUnit(hundredthsM, 'M')}';
    }

    // Hundredths of a billion dollars: $1,250,000,000 → 125 → 1.25B
    final hundredthsB = dollars ~/ 10000000;
    return '$sign\$${_formatScaledUnit(hundredthsB, 'B')}';
  }

  /// Prefer compact notation once the exact string would crowd a header.
  static String formatCentsForHud(int cents) {
    final exact = formatCents(cents);
    // Rough crowding threshold: long grouped strings.
    if (exact.length >= 7) {
      return formatCentsCompact(cents);
    }
    return exact;
  }

  /// Formats a positive earnings delta like `+$1.25`.
  static String formatSignedCents(int cents) {
    if (cents < 0) return formatCents(cents);
    return '+${formatCents(cents)}';
  }

  /// Formats a whole-dollar integer (already in dollars, not cents).
  static String formatDollars(int dollars) => '\$${_groupThousands(dollars)}';

  /// Formats a multiplier stored as basis points (10,000 = 1.00×).
  static String formatMultiplierBasisPoints(int basisPoints) {
    final whole = basisPoints ~/ 10000;
    final frac = basisPoints % 10000;
    if (frac == 0) return '$whole.00×';
    final hundredths = (frac / 100).round();
    final carry = hundredths ~/ 100;
    final rem = hundredths % 100;
    final w = whole + carry;
    return '$w.${rem.toString().padLeft(2, '0')}×';
  }

  /// Formats Auto Counter rate from milli-bills/sec.
  ///
  /// Examples: `0` → `Off`, `500` → `0.5 bills/sec`, `1000` → `1 bill/sec`.
  static String formatAutoRateMilliBillsPerSec(int milliBillsPerSec) {
    if (milliBillsPerSec <= 0) return 'Off';
    final whole = milliBillsPerSec ~/ 1000;
    final frac = milliBillsPerSec % 1000;
    final String rate;
    if (frac == 0) {
      rate = '$whole';
    } else if (frac % 100 == 0) {
      rate = '$whole.${frac ~/ 100}';
    } else if (frac % 10 == 0) {
      rate = '$whole.${(frac ~/ 10).toString().padLeft(2, '0')}';
    } else {
      rate = '$whole.${frac.toString().padLeft(3, '0')}';
    }
    final singular = whole == 1 && frac == 0;
    return singular ? '$rate bill/sec' : '$rate bills/sec';
  }

  /// Compact Overdrive remaining time, e.g. `8.4s`.
  static String formatOverdriveRemainingMs(int remainingMs) {
    final clamped = remainingMs < 0 ? 0 : remainingMs;
    final whole = clamped ~/ 1000;
    final tenths = (clamped % 1000) ~/ 100;
    return '$whole.${tenths}s';
  }

  /// HUD auto line while Overdrive is active.
  static String formatAutoHudWithOverdrive({
    required int baseMilliBillsPerSec,
    required int effectiveMilliBillsPerSec,
    required bool overdriveActive,
  }) {
    if (baseMilliBillsPerSec <= 0) return 'AUTO · Off';
    if (!overdriveActive) {
      return 'AUTO · ${formatAutoRateMilliBillsPerSec(baseMilliBillsPerSec)}';
    }
    return 'AUTO · ${formatAutoRateMilliBillsPerSec(effectiveMilliBillsPerSec)} · OVERDRIVE';
  }

  /// Automatic earnings label, e.g. `AUTO +$4.50`.
  static String formatAutoEarningsLabel(int cents) {
    return 'AUTO ${formatSignedCents(cents)}';
  }

  /// Formats bonus basis points as a percent (1,000 = 10%).
  static String formatBonusBasisPoints(int basisPoints) {
    final whole = basisPoints ~/ 100;
    final rem = basisPoints % 100;
    if (rem == 0) return '$whole%';
    final tenths = (rem / 10).round();
    if (tenths % 10 == 0) {
      return '${whole + tenths ~/ 10}%';
    }
    return '$whole.${tenths ~/ 10}%';
  }

  /// [scaledHundredths] is value×100 (125 → `1.25`).
  static String _formatScaledUnit(int scaledHundredths, String suffix) {
    final whole = scaledHundredths ~/ 100;
    final frac = scaledHundredths % 100;
    if (frac == 0) {
      return '${_groupThousands(whole)}$suffix';
    }
    if (frac % 10 == 0) {
      return '$whole.${frac ~/ 10}$suffix';
    }
    return '$whole.${frac.toString().padLeft(2, '0')}$suffix';
  }

  static String _groupThousands(int n) {
    final negative = n < 0;
    final s = n.abs().toString();
    final buf = StringBuffer();
    if (negative) buf.write('-');
    for (var i = 0; i < s.length; i++) {
      final fromEnd = s.length - i;
      buf.write(s[i]);
      if (fromEnd > 1 && fromEnd % 3 == 1) buf.write(',');
    }
    return buf.toString();
  }
}
