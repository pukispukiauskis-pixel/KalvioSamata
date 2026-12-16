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

enum ArchType {
  simple,
  sCurve;

  String get label => switch (this) {
        ArchType.simple => 'Paprasta arka',
        ArchType.sCurve => 'S formos arka (dvigubo linkio)',
      };

  String get shortLabel => switch (this) {
        ArchType.simple => 'Paprasta arka',
        ArchType.sCurve => 'S formos arka',
      };
}

/// Result of the circular-arc / S-curve rolling calculator ("Arkos ilgio skaičiuoklė").
class ArchRollResult {
  const ArchRollResult({
    required this.chordMm,
    required this.riseMm,
    required this.bendAllowanceMm,
    required this.radiusMm,
    required this.netArcLengthMm,
    required this.fullCutLengthMm,
    this.archType = ArchType.simple,
    this.inflectionPointXmm,
    this.rollerFlipMarkMm,
  });

  final double chordMm;
  final double riseMm;
  final double bendAllowanceMm;
  final ArchType archType;

  /// Circular rolling radius R (mm) for simple arch, or each half-curve radius R_S (mm)
  /// for S-curve arch. Null when arch rise is 0 (straight bar).
  final double? radiusMm;

  /// Pure curved arc length between endpoints (mm).
  final double netArcLengthMm;

  /// Full cutting length including rolling end allowance (`netArcLengthMm + bendAllowanceMm`).
  final double fullCutLengthMm;

  /// Horizontal transition/inflection coordinate `W / 2` (mm) for S-curve arches.
  final double? inflectionPointXmm;

  /// Exact marking point along the tube from one end (including half end allowance)
  /// where the blacksmith flips the profile in the rollers (`fullCutLengthMm / 2`).
  final double? rollerFlipMarkMm;

  double get fullCutLengthMeters => fullCutLengthMm / 1000.0;
}

/// Single vertical bar specification under a simple or S-curve arch.
class ArchBarSpec {
  const ArchBarSpec({
    required this.index,
    required this.centerXmm,
    required this.archRiseAtXmm,
    required this.cutLengthMm,
    required this.quantity,
  });

  /// 1-based bar number starting from the side frame (`#1`, `#2`, ...).
  final int index;

  /// Exact horizontal center distance from the side frame (mm).
  final double centerXmm;

  /// Exact vertical arch rise Y(X) above the lowest arch point (mm).
  final double archRiseAtXmm;

  /// Exact bar cut length (mm): `baseBarHeightMm + Y(X) + trimAllowanceMm`.
  final double cutLengthMm;

  /// Quantity of identical bars (`1` for single leaf, `2` for 2 symmetrical leaves).
  final int quantity;

  int get roundedCutLengthMm => cutLengthMm.round();
  double get cutLengthMeters => roundedCutLengthMm / 1000.0;
}

/// Complete vertical bar schedule under a simple or S-curve arch.
class ArchBarsResult {
  const ArchBarsResult({
    required this.archType,
    required this.innerWidthMm,
    required this.archRiseMm,
    required this.barThicknessMm,
    required this.desiredGapMm,
    required this.baseBarHeightMm,
    required this.trimAllowanceMm,
    required this.leafCount,
    required this.barsPerLeaf,
    required this.exactGapMm,
    required this.centerToCenterMm,
    required this.bars,
    required this.totalBarCount,
    required this.totalLinearMeters,
  });

  final ArchType archType;
  final double innerWidthMm;
  final double archRiseMm;
  final double barThicknessMm;
  final double desiredGapMm;
  final double baseBarHeightMm;
  final double trimAllowanceMm;
  final int leafCount;
  final int barsPerLeaf;
  final double exactGapMm;
  final double centerToCenterMm;
  final List<ArchBarSpec> bars;
  final int totalBarCount;
  final double totalLinearMeters;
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

  /// Calculates exact rolling radius (mm), pure curved arc length (mm),
  /// and full cutting length with rolling end allowance (mm) for either:
  /// - **Paprasta arka** (`ArchType.simple`): single circular arc spanning chord `W` with rise `H`:
  ///   - `R = H / 2 + W^2 / (8 * H)`
  ///   - `theta = 4 * atan(2 * H / W)`
  ///   - `L_net = R * theta`
  /// - **S formos arka** (`ArchType.sCurve`): two tangent-continuous identical circular arcs
  ///   meeting at the midpoint inflection/flip point `(W / 2, H / 2)`:
  ///   - `R_S = (W^2 + H^2) / (4 * H)` (exact circular radius for each half)
  ///   - `alpha = 2 * atan(H / W)` (sweep angle of each half)
  ///   - `L_net = 2 * R_S * alpha`
  ///   - Flip point in rollers at `X = W / 2` (tube center mark `L_full / 2`).
  static ArchRollResult? calculateArchRoll({
    required double chordMm,
    required double riseMm,
    double bendAllowanceMm = 100.0,
    ArchType archType = ArchType.simple,
  }) {
    if (chordMm <= 0 || riseMm < 0) {
      return null;
    }
    final allowance = math.max(0.0, bendAllowanceMm);

    if (riseMm == 0) {
      final fullCut = chordMm + allowance;
      return ArchRollResult(
        chordMm: chordMm,
        riseMm: 0.0,
        bendAllowanceMm: allowance,
        archType: archType,
        radiusMm: null,
        netArcLengthMm: chordMm,
        fullCutLengthMm: fullCut,
        inflectionPointXmm:
            archType == ArchType.sCurve ? chordMm / 2.0 : null,
        rollerFlipMarkMm: archType == ArchType.sCurve ? fullCut / 2.0 : null,
      );
    }

    if (archType == ArchType.sCurve) {
      final radiusS = ((chordMm * chordMm) + (riseMm * riseMm)) / (4.0 * riseMm);
      final halfAngle = 2.0 * math.atan2(riseMm, chordMm);
      final netArc = 2.0 * radiusS * halfAngle;
      final fullCut = netArc + allowance;

      return ArchRollResult(
        chordMm: chordMm,
        riseMm: riseMm,
        bendAllowanceMm: allowance,
        archType: ArchType.sCurve,
        radiusMm: radiusS,
        netArcLengthMm: netArc,
        fullCutLengthMm: fullCut,
        inflectionPointXmm: chordMm / 2.0,
        rollerFlipMarkMm: fullCut / 2.0,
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
      archType: ArchType.simple,
      radiusMm: radius,
      netArcLengthMm: netArc,
      fullCutLengthMm: fullCut,
    );
  }

  /// Exact vertical arch rise `Y(x)` (mm) above the lowest point at horizontal coordinate
  /// `xMm` in `[0, widthMm]`:
  /// - `ArchType.simple`: symmetric circular arch `Y(0) = 0`, `Y(W/2) = H`, `Y(W) = 0`.
  /// - `ArchType.sCurve`: tangent-continuous S-curve `Y(0) = 0`, `Y(W/2) = H/2`, `Y(W) = H`.
  static double archRiseAtX({
    required ArchType archType,
    required double widthMm,
    required double riseMm,
    required double xMm,
  }) {
    if (widthMm <= 0 || riseMm <= 0) {
      return 0.0;
    }
    final x = xMm.clamp(0.0, widthMm);

    if (archType == ArchType.simple) {
      final dx = x - (widthMm / 2.0);
      if (riseMm <= widthMm / 2.0) {
        final r = (riseMm / 2.0) + ((widthMm * widthMm) / (8.0 * riseMm));
        final underSqrt = math.max(0.0, (r * r) - (dx * dx));
        return math.max(0.0, (riseMm - r) + math.sqrt(underSqrt));
      }
      // Graceful elliptical fallback for extreme H > W/2
      final u = (2.0 * dx / widthMm).clamp(-1.0, 1.0);
      return riseMm * math.sqrt(math.max(0.0, 1.0 - (u * u)));
    }

    // S-curve (two identical tangent circular arcs flipped at W / 2)
    final halfW = widthMm / 2.0;
    if (riseMm <= widthMm) {
      final rS = ((widthMm * widthMm) + (riseMm * riseMm)) / (4.0 * riseMm);
      if (x <= halfW) {
        final underSqrt = math.max(0.0, (rS * rS) - (x * x));
        return (rS - math.sqrt(underSqrt)).clamp(0.0, riseMm);
      } else {
        final dxRight = widthMm - x;
        final underSqrt = math.max(0.0, (rS * rS) - (dxRight * dxRight));
        return ((riseMm - rS) + math.sqrt(underSqrt)).clamp(0.0, riseMm);
      }
    }

    // Smooth cosine fallback if H > W
    return (riseMm / 2.0) * (1.0 - math.cos(math.pi * (x / widthMm)));
  }

  /// Calculates equal-spaced variable-length vertical bars beneath a simple or S-curve arch.
  ///
  /// For each bar `i = 1..N`:
  /// - `X_i = gap + barThickness / 2 + (i - 1) * (gap + barThickness)`
  /// - `Length_i = baseBarHeightMm + Y(X_i) + trimAllowanceMm`
  static ArchBarsResult? calculateArchVerticalBars({
    required ArchType archType,
    required double innerWidthMm,
    required double archRiseMm,
    required double barThicknessMm,
    required double desiredGapMm,
    required double baseBarHeightMm,
    double trimAllowanceMm = 0.0,
    int leafCount = 2,
  }) {
    if (innerWidthMm <= 0 ||
        archRiseMm < 0 ||
        barThicknessMm < 0 ||
        desiredGapMm <= 0 ||
        baseBarHeightMm <= 0) {
      return null;
    }

    final spacing = calculateBarSpacing(
      innerFrameWidthMm: innerWidthMm,
      barThicknessMm: barThicknessMm,
      desiredGapMm: desiredGapMm,
    );
    if (spacing == null || spacing.barCount <= 0) {
      return null;
    }

    final safeLeafCount = leafCount <= 1 ? 1 : 2;
    final allowance = math.max(0.0, trimAllowanceMm);
    final bars = <ArchBarSpec>[];
    double totalMmAllLeaves = 0.0;

    for (int i = 1; i <= spacing.barCount; i++) {
      final centerX = spacing.exactGapMm +
          (barThicknessMm / 2.0) +
          ((i - 1) * spacing.centerToCenterMm);
      final riseAtX = archRiseAtX(
        archType: archType,
        widthMm: innerWidthMm,
        riseMm: archRiseMm,
        xMm: centerX,
      );
      final cutLengthMm = baseBarHeightMm + riseAtX + allowance;
      totalMmAllLeaves += cutLengthMm.round() * safeLeafCount;

      bars.add(
        ArchBarSpec(
          index: i,
          centerXmm: centerX,
          archRiseAtXmm: riseAtX,
          cutLengthMm: cutLengthMm,
          quantity: safeLeafCount,
        ),
      );
    }

    return ArchBarsResult(
      archType: archType,
      innerWidthMm: innerWidthMm,
      archRiseMm: archRiseMm,
      barThicknessMm: barThicknessMm,
      desiredGapMm: desiredGapMm,
      baseBarHeightMm: baseBarHeightMm,
      trimAllowanceMm: allowance,
      leafCount: safeLeafCount,
      barsPerLeaf: spacing.barCount,
      exactGapMm: spacing.exactGapMm,
      centerToCenterMm: spacing.centerToCenterMm,
      bars: bars,
      totalBarCount: spacing.barCount * safeLeafCount,
      totalLinearMeters: totalMmAllLeaves / 1000.0,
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
