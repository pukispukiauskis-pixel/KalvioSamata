import 'dart:math' as math;

/// Result of the vertical bar spacing calculator ("Strypų tarpų skaičiuoklė").
class BarSpacingResult {
  const BarSpacingResult({
    required this.innerFrameWidthMm,
    required this.barThicknessMm,
    required this.desiredGapMm,
    required this.barCount,
    required this.spaceCount,
    required this.exactGapMm,
    required this.centerToCenterMm,
  });

  final double innerFrameWidthMm;
  final double barThicknessMm;
  final double desiredGapMm;

  /// Exact number of vertical bars (vnt.) inside the frame.
  final int barCount;

  /// Number of equal gaps between frame posts and bars (`barCount + 1`).
  final int spaceCount;

  /// Exact clear gap between bars in mm (to be shown to 1 decimal place, e.g. `103,5 mm`).
  final double exactGapMm;

  /// Center-to-center pitch in mm (`exactGapMm + barThicknessMm`).
  final double centerToCenterMm;
}

/// Result of the gate leaf diagonal calculator ("Įstrižainės skaičiuoklė").
class DiagonalResult {
  const DiagonalResult({
    required this.widthMm,
    required this.heightMm,
    required this.diagonalMm,
  });

  final double widthMm;
  final double heightMm;
  final double diagonalMm;
}

/// Result of the circular-arc rolling calculator ("Arkos ilgio skaičiuoklė").
class ArchRollResult {
  const ArchRollResult({
    required this.chordMm,
    required this.riseMm,
    required this.bendAllowanceMm,
    required this.radiusMm,
    required this.netArcLengthMm,
    required this.fullCutLengthMm,
  });

  final double chordMm;
  final double riseMm;
  final double bendAllowanceMm;

  /// Circular rolling radius R (mm). Null when arch rise is 0 (straight bar).
  final double? radiusMm;

  /// Pure curved arc length between chord endpoints (mm).
  final double netArcLengthMm;

  /// Full cutting length including rolling end allowance (`netArcLengthMm + bendAllowanceMm`).
  final double fullCutLengthMm;

  double get fullCutLengthMeters => fullCutLengthMm / 1000.0;
}

class WorkshopCalculators {
  WorkshopCalculators._();

  /// Calculates optimal vertical bar count, exact gap (mm), and center-to-center pitch (mm)
  /// for a given [innerFrameWidthMm], [barThicknessMm], and target [desiredGapMm].
  ///
  /// Equation: `W = N * t + (N + 1) * gap`  =>  `gap = (W - N * t) / (N + 1)`.
  static BarSpacingResult? calculateBarSpacing({
    required double innerFrameWidthMm,
    required double barThicknessMm,
    required double desiredGapMm,
  }) {
    if (innerFrameWidthMm <= 0 || barThicknessMm < 0 || desiredGapMm <= 0) {
      return null;
    }

    final pitchTarget = desiredGapMm + barThicknessMm;
    if (pitchTarget <= 0) {
      return null;
    }

    final idealSpaces = (innerFrameWidthMm + barThicknessMm) / pitchTarget;
    final candidates = <int>{
      math.max(1, idealSpaces.floor()),
      math.max(1, idealSpaces.ceil()),
    };

    int bestSpaces = 1;
    double bestDiff = double.infinity;

    for (final spaces in candidates) {
      final bars = spaces - 1;
      final remaining = innerFrameWidthMm - (bars * barThicknessMm);
      if (remaining <= 0) {
        continue;
      }
      final gap = remaining / spaces;
      final diff = (gap - desiredGapMm).abs();
      if (diff < bestDiff) {
        bestDiff = diff;
        bestSpaces = spaces;
      }
    }

    final barCount = math.max(0, bestSpaces - 1);
    final exactGap =
        math.max(0.0, (innerFrameWidthMm - barCount * barThicknessMm) / bestSpaces);
    final centerToCenter = exactGap + barThicknessMm;

    return BarSpacingResult(
      innerFrameWidthMm: innerFrameWidthMm,
      barThicknessMm: barThicknessMm,
      desiredGapMm: desiredGapMm,
      barCount: barCount,
      spaceCount: bestSpaces,
      exactGapMm: exactGap,
      centerToCenterMm: centerToCenter,
    );
  }

  /// Calculates exact diagonal length in mm: `sqrt(widthMm^2 + heightMm^2)`.
  static DiagonalResult? calculateDiagonal({
    required double widthMm,
    required double heightMm,
  }) {
    if (widthMm <= 0 || heightMm <= 0) {
      return null;
    }
    final diag = math.sqrt((widthMm * widthMm) + (heightMm * heightMm));
    return DiagonalResult(
      widthMm: widthMm,
      heightMm: heightMm,
      diagonalMm: diag,
    );
  }

  /// Calculates exact rolling radius R (mm), pure circular arc length (mm),
  /// and full cutting length with rolling end allowance (mm).
  ///
  /// For chord `c` and rise `h > 0`:
  /// - `R = h / 2 + c^2 / (8 * h)`
  /// - `theta = 4 * atan(2 * h / c)` (exact for any circular arc)
  /// - `L_net = R * theta`
  /// - `L_full = L_net + bendAllowanceMm`
  static ArchRollResult? calculateArchRoll({
    required double chordMm,
    required double riseMm,
    double bendAllowanceMm = 100.0,
  }) {
    if (chordMm <= 0 || riseMm < 0) {
      return null;
    }
    final allowance = math.max(0.0, bendAllowanceMm);

    if (riseMm == 0) {
      return ArchRollResult(
        chordMm: chordMm,
        riseMm: 0.0,
        bendAllowanceMm: allowance,
        radiusMm: null,
        netArcLengthMm: chordMm,
        fullCutLengthMm: chordMm + allowance,
      );
    }

    final radius = (riseMm / 2.0) + ((chordMm * chordMm) / (8.0 * riseMm));
    final theta = 4.0 * math.atan((2.0 * riseMm) / chordMm);
    final netArc = radius * theta;
    final fullCut = netArc + allowance;

    return ArchRollResult(
      chordMm: chordMm,
      riseMm: riseMm,
      bendAllowanceMm: allowance,
      radiusMm: radius,
      netArcLengthMm: netArc,
      fullCutLengthMm: fullCut,
    );
  }
}
