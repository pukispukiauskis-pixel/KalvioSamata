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

/// Result of the stair railing slope calculator ("Laiptų turėklų skaičiuoklė").
class StairRailingResult {
  const StairRailingResult({
    required this.totalRiseMm,
    required this.totalRunMm,
    required this.slopeAngleDeg,
    required this.handrailLengthMm,
    required this.verticalPostCutAngleDeg,
  });

  final double totalRiseMm;
  final double totalRunMm;

  /// Exact stair slope angle in degrees: `atan(H / L)`.
  final double slopeAngleDeg;

  /// Exact handrail length in mm: `sqrt(H^2 + L^2)`.
  final double handrailLengthMm;

  /// Top cut angle for vertical posts: `90° - slopeAngleDeg`.
  final double verticalPostCutAngleDeg;

  double get handrailLengthMeters => handrailLengthMm / 1000.0;
}

/// Result of the cantilever sliding gate geometry calculator
/// ("Stumdomų (gembinių) vartų geometrijos skaičiuoklė").
class SlidingGateGeometryResult {
  const SlidingGateGeometryResult({
    required this.openingWidthMm,
    required this.tailPercent,
    required this.gateHeightMm,
    required this.tailLengthMm,
    required this.totalRailLengthMm,
    required this.recommendedRollerSpacingMm,
    required this.tailDiagonalLengthMm,
    required this.diagonalBottomAngleDeg,
    required this.diagonalTopAngleDeg,
  });

  final double openingWidthMm;
  final double tailPercent;
  final double gateHeightMm;

  /// Counterweight tail length (mm): `openingWidthMm * tailPercent / 100`.
  final double tailLengthMm;

  /// Total cantilever C-rail length (mm): `openingWidthMm + tailLengthMm`.
  final double totalRailLengthMm;

  /// Recommended center-to-center distance between roller carriages (mm).
  final double recommendedRollerSpacingMm;

  /// Diagonal brace cutting length (mm): `sqrt(tailLengthMm^2 + gateHeightMm^2)`.
  final double tailDiagonalLengthMm;

  /// Angle of diagonal brace relative to the bottom rail (degrees).
  final double diagonalBottomAngleDeg;

  /// Complementary angle of diagonal brace relative to the vertical post (`90° - bottom`).
  final double diagonalTopAngleDeg;

  double get totalRailLengthMeters => totalRailLengthMm / 1000.0;
  double get tailDiagonalLengthMeters => tailDiagonalLengthMm / 1000.0;
}

/// Result of the horizontal slats / louver infill calculator
/// ("Horizontalių profilių užpildo skaičiuoklė").
class HorizontalSlatsResult {
  const HorizontalSlatsResult({
    required this.innerFrameHeightMm,
    required this.innerFrameWidthMm,
    required this.slatWidthMm,
    required this.desiredGapMm,
    required this.slatCount,
    required this.spaceCount,
    required this.exactGapMm,
    required this.totalLinearMeters,
  });

  final double innerFrameHeightMm;
  final double innerFrameWidthMm;
  final double slatWidthMm;
  final double desiredGapMm;
  final int slatCount;
  final int spaceCount;

  /// Exact clear gap between slats in mm (shown to 1 decimal place).
  final double exactGapMm;

  /// Total linear meters of profile needed: `slatCount * innerFrameWidthMm / 1000`.
  final double totalLinearMeters;

  double get slatLengthMeters => innerFrameWidthMm / 1000.0;
}

enum RingDiameterMode {
  outer,
  inner;

  String get label => switch (this) {
        RingDiameterMode.outer => 'Išorinis D',
        RingDiameterMode.inner => 'Vidinis D',
      };
}

/// Result of the ring & bent steel blank calculator ("Žiedų ir ruošinių skaičiuoklė").
class RingBlankResult {
  const RingBlankResult({
    required this.diameterMm,
    required this.diameterMode,
    required this.materialThicknessMm,
    required this.neutralDiameterMm,
    required this.cutLengthMm,
  });

  final double diameterMm;
  final RingDiameterMode diameterMode;
  final double materialThicknessMm;

  /// Neutral-axis (centerline) diameter: `D - S` for outer D, `D + S` for inner D.
  final double neutralDiameterMm;

  /// Exact straight steel blank cut length (mm): `pi * neutralDiameterMm`.
  final double cutLengthMm;

  double get cutLengthMeters => cutLengthMm / 1000.0;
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

  /// Calculates stair railing slope angle (`atan(H / L)`), exact handrail length
  /// (`sqrt(H^2 + L^2)`), and vertical post cut angle (`90° - slope`).
  static StairRailingResult? calculateStairRailing({
    required double totalRiseMm,
    required double totalRunMm,
  }) {
    if (totalRiseMm <= 0 || totalRunMm <= 0) {
      return null;
    }
    final slopeDeg = math.atan2(totalRiseMm, totalRunMm) * 180.0 / math.pi;
    final handrailMm =
        math.sqrt((totalRiseMm * totalRiseMm) + (totalRunMm * totalRunMm));
    final postCutDeg = math.max(0.0, 90.0 - slopeDeg);

    return StairRailingResult(
      totalRiseMm: totalRiseMm,
      totalRunMm: totalRunMm,
      slopeAngleDeg: slopeDeg,
      handrailLengthMm: handrailMm,
      verticalPostCutAngleDeg: postCutDeg,
    );
  }

  /// Calculates cantilever sliding gate geometry:
  /// - counterweight tail length (`opening * tailPercent / 100`)
  /// - total cantilever C-rail length (`opening + tail`)
  /// - recommended center-to-center distance between roller carriages
  /// - counterweight diagonal brace length (`sqrt(tail^2 + height^2)`) & cut angles
  static SlidingGateGeometryResult? calculateSlidingGateGeometry({
    required double openingWidthMm,
    required double tailPercent,
    required double gateHeightMm,
  }) {
    if (openingWidthMm <= 0 || tailPercent <= 0 || gateHeightMm <= 0) {
      return null;
    }
    final tailMm = openingWidthMm * (tailPercent / 100.0);
    final totalRailMm = openingWidthMm + tailMm;
    // Standard roller carriage inset (~150 mm on each side of the tail)
    final rollerInsetTotal = math.min(300.0, tailMm * 0.25);
    final rollerSpacingMm = math.max(200.0, tailMm - rollerInsetTotal);
    final diagMm =
        math.sqrt((tailMm * tailMm) + (gateHeightMm * gateHeightMm));
    final bottomAngleDeg = math.atan2(gateHeightMm, tailMm) * 180.0 / math.pi;
    final topAngleDeg = math.max(0.0, 90.0 - bottomAngleDeg);

    return SlidingGateGeometryResult(
      openingWidthMm: openingWidthMm,
      tailPercent: tailPercent,
      gateHeightMm: gateHeightMm,
      tailLengthMm: tailMm,
      totalRailLengthMm: totalRailMm,
      recommendedRollerSpacingMm: rollerSpacingMm,
      tailDiagonalLengthMm: diagMm,
      diagonalBottomAngleDeg: bottomAngleDeg,
      diagonalTopAngleDeg: topAngleDeg,
    );
  }

  /// Calculates horizontal slats / louver infill:
  /// optimal slat count, exact clear gap between slats (`0.1 mm`), and total linear meters.
  static HorizontalSlatsResult? calculateHorizontalSlats({
    required double innerFrameHeightMm,
    required double innerFrameWidthMm,
    required double slatWidthMm,
    required double desiredGapMm,
  }) {
    if (innerFrameHeightMm <= 0 ||
        innerFrameWidthMm <= 0 ||
        slatWidthMm <= 0 ||
        desiredGapMm < 0) {
      return null;
    }
    final pitchTarget = slatWidthMm + desiredGapMm;
    if (pitchTarget <= 0) {
      return null;
    }

    final idealSpaces = (innerFrameHeightMm + slatWidthMm) / pitchTarget;
    final candidates = <int>{
      math.max(2, idealSpaces.floor()),
      math.max(2, idealSpaces.ceil()),
    };

    int bestSpaces = 2;
    double bestDiff = double.infinity;

    for (final spaces in candidates) {
      final slats = spaces - 1;
      final remaining = innerFrameHeightMm - (slats * slatWidthMm);
      if (remaining < 0) {
        continue;
      }
      final gap = remaining / spaces;
      final diff = (gap - desiredGapMm).abs();
      if (diff < bestDiff) {
        bestDiff = diff;
        bestSpaces = spaces;
      }
    }

    final slatCount = math.max(0, bestSpaces - 1);
    final remaining = innerFrameHeightMm - (slatCount * slatWidthMm);
    if (remaining < 0 || slatCount == 0) {
      return null;
    }
    final exactGap = remaining / bestSpaces;
    final totalMeters = (slatCount * innerFrameWidthMm) / 1000.0;

    return HorizontalSlatsResult(
      innerFrameHeightMm: innerFrameHeightMm,
      innerFrameWidthMm: innerFrameWidthMm,
      slatWidthMm: slatWidthMm,
      desiredGapMm: desiredGapMm,
      slatCount: slatCount,
      spaceCount: bestSpaces,
      exactGapMm: exactGap,
      totalLinearMeters: totalMeters,
    );
  }

  /// Calculates straight blank cutting length (mm) for a bent steel ring using
  /// the neutral axis (centerline):
  /// - Outer diameter D: `pi * (D - S)`
  /// - Inner diameter D: `pi * (D + S)`
  static RingBlankResult? calculateRingBlank({
    required double diameterMm,
    required RingDiameterMode diameterMode,
    required double materialThicknessMm,
  }) {
    if (diameterMm <= 0 || materialThicknessMm < 0) {
      return null;
    }
    final neutralD = diameterMode == RingDiameterMode.outer
        ? diameterMm - materialThicknessMm
        : diameterMm + materialThicknessMm;
    if (neutralD <= 0) {
      return null;
    }
    final cutLength = math.pi * neutralD;

    return RingBlankResult(
      diameterMm: diameterMm,
      diameterMode: diameterMode,
      materialThicknessMm: materialThicknessMm,
      neutralDiameterMm: neutralD,
      cutLengthMm: cutLength,
    );
  }
}
