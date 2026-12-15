import 'dart:math' as math;

enum DesignTemplate {
  doubleGate,
  slidingGate,
  wicketGate,
  fenceSegment,
  balconyRailing,
  blankSheet;

  String get label => switch (this) {
        DesignTemplate.doubleGate => 'Dvivėriai vartai',
        DesignTemplate.slidingGate => 'Stumdomi (gembiniai) vartai',
        DesignTemplate.wicketGate => 'Varteliai',
        DesignTemplate.fenceSegment => 'Tvoros segmentas',
        DesignTemplate.balconyRailing => 'Balkono turėklas',
        DesignTemplate.blankSheet => 'Tuščias lapas',
      };

  String get estimateBaseTitle => switch (this) {
        DesignTemplate.doubleGate => 'Dvivėriai vartai',
        DesignTemplate.slidingGate => 'Stumdomi vartai',
        DesignTemplate.wicketGate => 'Varteliai',
        DesignTemplate.fenceSegment => 'Tvoros segmentas',
        DesignTemplate.balconyRailing => 'Balkono turėklas',
        DesignTemplate.blankSheet => 'Individualus gaminys',
      };

  double get defaultWidthMeters => switch (this) {
        DesignTemplate.doubleGate => 4.0,
        DesignTemplate.slidingGate => 4.0,
        DesignTemplate.wicketGate => 1.0,
        DesignTemplate.fenceSegment => 2.5,
        DesignTemplate.balconyRailing => 3.0,
        DesignTemplate.blankSheet => 3.0,
      };

  double get defaultHeightMeters => switch (this) {
        DesignTemplate.doubleGate => 1.8,
        DesignTemplate.slidingGate => 1.8,
        DesignTemplate.wicketGate => 1.8,
        DesignTemplate.fenceSegment => 1.5,
        DesignTemplate.balconyRailing => 1.0,
        DesignTemplate.blankSheet => 2.0,
      };

  bool get hasTwoLeaves => this == DesignTemplate.doubleGate;
  bool get isSlidingGate => this == DesignTemplate.slidingGate;
  bool get isBlankSheet => this == DesignTemplate.blankSheet;
}

enum TopShape {
  straight,
  arch,
  concave;

  String get label => switch (this) {
        TopShape.straight => 'Tiesus',
        TopShape.arch => 'Arka (išgaubtas)',
        TopShape.concave => 'Įgaubtas',
      };
}

class TopControlPoint {
  const TopControlPoint({
    required this.id,
    required this.t,
    required this.offsetMeters,
  });

  final String id;

  /// Normalized horizontal position along main opening width in (0.06 .. 0.94).
  final double t;

  /// Vertical bend offset from base [DesignConfig.heightMeters] (positive = up, negative = down).
  final double offsetMeters;

  TopControlPoint copyWith({
    String? id,
    double? t,
    double? offsetMeters,
  }) {
    return TopControlPoint(
      id: id ?? this.id,
      t: t ?? this.t,
      offsetMeters: offsetMeters ?? this.offsetMeters,
    );
  }
}

class VerticalBarSegment {
  const VerticalBarSegment({
    required this.xMeters,
    required this.bottomY,
    required this.topY,
  });

  final double xMeters;
  final double bottomY;
  final double topY;

  double get lengthMeters => math.max(0.0, topY - bottomY);
}

class NamedCutSegment {
  const NamedCutSegment({
    required this.label,
    required this.lengthMeters,
  });

  final String label;
  final double lengthMeters;
}

class DesignSummary {
  const DesignSummary({
    required this.frameLengthMeters,
    required this.frameTubeOnlyLengthMeters,
    required this.cantileverRailLengthMeters,
    required this.underArchStripLengthMeters,
    required this.verticalBars,
    required this.verticalBarsTotalLengthMeters,
    required this.edgeHeightMeters,
    required this.centerHeightMeters,
    required this.totalStructureWidthMeters,
    this.frameSegments = const [],
    this.underArchStripSegments = const [],
  });

  final double frameLengthMeters;
  final double frameTubeOnlyLengthMeters;
  final double cantileverRailLengthMeters;
  final double underArchStripLengthMeters;
  final List<VerticalBarSegment> verticalBars;
  final double verticalBarsTotalLengthMeters;
  final double edgeHeightMeters;
  final double centerHeightMeters;
  final double totalStructureWidthMeters;
  final List<NamedCutSegment> frameSegments;
  final List<NamedCutSegment> underArchStripSegments;

  int get verticalBarCount => verticalBars.length;
}

class DesignConfig {
  const DesignConfig({
    this.template = DesignTemplate.doubleGate,
    this.widthMeters = 4.0,
    this.heightMeters = 1.8,
    this.tailLengthMeters = 1.6,
    this.barSpacingCm = 12.0,
    this.topShape = TopShape.straight,
    this.archOffsetMeters = 0.30,
    this.topControlPoints = const [],
    this.hasUnderArchStrip = false,
    this.underArchOffsetMeters = 0.18,
  });

  static const double minWidthMeters = 0.6;
  static const double maxWidthMeters = 6.0;
  static const double minHeightMeters = 0.6;
  static const double maxHeightMeters = 2.5;
  static const double minTailLengthMeters = 0.8;
  static const double maxTailLengthMeters = 3.0;
  static const double minSpacingCm = 8.0;
  static const double maxSpacingCm = 20.0;
  static const double minArchOffsetMeters = 0.05;
  static const double maxArchOffsetMeters = 0.60;
  static const double minUnderArchOffsetMeters = 0.06;

  static const double frameProfileThicknessMeters = 0.04;
  static const double doubleGateCenterGapMeters = 0.02;

  final DesignTemplate template;
  final double widthMeters;
  final double heightMeters;
  final double tailLengthMeters;
  final double barSpacingCm;
  final TopShape topShape;
  final double archOffsetMeters;

  /// Custom freeform bend control points along the top rail (spline interpolation).
  /// When non-empty, overrides the simple [topShape] curve.
  final List<TopControlPoint> topControlPoints;

  /// Whether a parallel strip ("Juosta po arka") follows the top rail underneath.
  final bool hasUnderArchStrip;

  /// Vertical gap (meters) between top rail and the parallel strip underneath (default 0.18 m = 18 cm).
  final double underArchOffsetMeters;

  bool get hasCustomTopBends => topControlPoints.isNotEmpty;

  bool get isTopCurved =>
      hasCustomTopBends || topShape != TopShape.straight;

  double get totalStructureWidthMeters =>
      template.isSlidingGate ? widthMeters + tailLengthMeters : widthMeters;

  double get effectiveArchOffsetMeters =>
      archOffsetMeters.clamp(minArchOffsetMeters, maxArchOffsetMeters);

  double get maxUnderArchOffsetMeters =>
      math.max(minUnderArchOffsetMeters, heightMeters - 0.25);

  double get effectiveUnderArchOffsetMeters => underArchOffsetMeters.clamp(
        minUnderArchOffsetMeters,
        maxUnderArchOffsetMeters,
      );

  double get maxArchHeadroomMeters {
    if (topShape == TopShape.arch || hasCustomTopBends) {
      return maxArchOffsetMeters;
    }
    return 0.0;
  }

  DesignConfig copyWith({
    DesignTemplate? template,
    double? widthMeters,
    double? heightMeters,
    double? tailLengthMeters,
    double? barSpacingCm,
    TopShape? topShape,
    double? archOffsetMeters,
    List<TopControlPoint>? topControlPoints,
    bool? hasUnderArchStrip,
    double? underArchOffsetMeters,
  }) {
    return DesignConfig(
      template: template ?? this.template,
      widthMeters: widthMeters ?? this.widthMeters,
      heightMeters: heightMeters ?? this.heightMeters,
      tailLengthMeters: tailLengthMeters ?? this.tailLengthMeters,
      barSpacingCm: barSpacingCm ?? this.barSpacingCm,
      topShape: topShape ?? this.topShape,
      archOffsetMeters: archOffsetMeters ?? this.archOffsetMeters,
      topControlPoints: topControlPoints ?? this.topControlPoints,
      hasUnderArchStrip: hasUnderArchStrip ?? this.hasUnderArchStrip,
      underArchOffsetMeters:
          underArchOffsetMeters ?? this.underArchOffsetMeters,
    );
  }

  DesignConfig selectTemplate(DesignTemplate nextTemplate) {
    final nextWidth = nextTemplate.defaultWidthMeters;
    final nextTail = ((nextWidth * 0.40) * 10).round() / 10.0;
    return DesignConfig(
      template: nextTemplate,
      widthMeters: nextWidth,
      heightMeters: nextTemplate.defaultHeightMeters,
      tailLengthMeters:
          nextTail.clamp(minTailLengthMeters, maxTailLengthMeters),
      barSpacingCm: barSpacingCm,
      topShape: nextTemplate == DesignTemplate.balconyRailing ||
              nextTemplate == DesignTemplate.blankSheet
          ? TopShape.straight
          : topShape,
      archOffsetMeters: archOffsetMeters,
      topControlPoints:
          nextTemplate.isBlankSheet ? const [] : topControlPoints,
      hasUnderArchStrip:
          nextTemplate.isBlankSheet ? false : hasUnderArchStrip,
      underArchOffsetMeters: underArchOffsetMeters,
    );
  }

  DesignConfig straightenTop() {
    return copyWith(
      topShape: TopShape.straight,
      topControlPoints: const [],
    );
  }

  /// Height from bottom (y = 0) to top frame profile at horizontal position
  /// [xMeters] within the main opening [0, widthMeters].
  double topHeightAt(double xMeters) {
    final safeW = widthMeters <= 0 ? 1.0 : widthMeters;
    final clampedX = xMeters.clamp(0.0, safeW);
    final t = clampedX / safeW; // 0 at left edge, 0.5 at center, 1 at right edge

    if (topControlPoints.isNotEmpty) {
      final sorted = List<TopControlPoint>.from(topControlPoints)
        ..sort((a, b) => a.t.compareTo(b.t));

      final knots = <({double t, double y})>[
        (t: 0.0, y: heightMeters),
        for (final pt in sorted)
          (
            t: pt.t.clamp(0.04, 0.96),
            y: (heightMeters + pt.offsetMeters).clamp(
              0.35,
              heightMeters + maxArchOffsetMeters,
            ),
          ),
        (t: 1.0, y: heightMeters),
      ];

      final evalY = _evaluateSmoothSpline(knots, t);
      return evalY.clamp(0.32, heightMeters + maxArchOffsetMeters + 0.08);
    }

    final u = (2.0 * t) - 1.0; // -1 at edges, 0 at center
    switch (topShape) {
      case TopShape.straight:
        return heightMeters;
      case TopShape.arch:
        final offset = effectiveArchOffsetMeters;
        return heightMeters + offset * (1.0 - u * u);
      case TopShape.concave:
        final maxAllowedDip = math.min(
          effectiveArchOffsetMeters,
          math.max(0.05, heightMeters - 0.35),
        );
        return heightMeters - maxAllowedDip * (1.0 - u * u);
    }
  }

  /// Height of the parallel strip ("Juosta po arka") at [xMeters].
  double underArchStripHeightAt(double xMeters) {
    return math.max(
      frameProfileThicknessMeters + 0.04,
      topHeightAt(xMeters) - effectiveUnderArchOffsetMeters,
    );
  }

  /// Smooth cubic Hermite spline passing exactly through every knot.
  static double _evaluateSmoothSpline(
    List<({double t, double y})> knots,
    double u,
  ) {
    if (knots.isEmpty) {
      return 0.0;
    }
    if (u <= knots.first.t) {
      return knots.first.y;
    }
    if (u >= knots.last.t) {
      return knots.last.y;
    }

    final n = knots.length;
    final slopes = List<double>.filled(n, 0.0);

    for (int i = 0; i < n; i++) {
      if (i == 0) {
        final dt = math.max(0.0001, knots[1].t - knots[0].t);
        slopes[i] = ((knots[1].y - knots[0].y) / dt) * 0.9;
      } else if (i == n - 1) {
        final dt = math.max(0.0001, knots[n - 1].t - knots[n - 2].t);
        slopes[i] = ((knots[n - 1].y - knots[n - 2].y) / dt) * 0.9;
      } else {
        final dt = math.max(0.0001, knots[i + 1].t - knots[i - 1].t);
        final secantLeft = (knots[i].y - knots[i - 1].y) /
            math.max(0.0001, knots[i].t - knots[i - 1].t);
        final secantRight = (knots[i + 1].y - knots[i].y) /
            math.max(0.0001, knots[i + 1].t - knots[i].t);
        // Zero slope at local peaks/valleys prevents spline ringing/overshoot
        if (secantLeft * secantRight <= 0) {
          slopes[i] = 0.0;
        } else {
          slopes[i] = (knots[i + 1].y - knots[i - 1].y) / dt;
        }
      }
    }

    int seg = 0;
    for (int i = 0; i < n - 1; i++) {
      if (u >= knots[i].t && u <= knots[i + 1].t) {
        seg = i;
        break;
      }
    }

    final h = math.max(0.0001, knots[seg + 1].t - knots[seg].t);
    final s = ((u - knots[seg].t) / h).clamp(0.0, 1.0);
    final s2 = s * s;
    final s3 = s2 * s;

    final h00 = 2.0 * s3 - 3.0 * s2 + 1.0;
    final h10 = s3 - 2.0 * s2 + s;
    final h01 = -2.0 * s3 + 3.0 * s2;
    final h11 = s3 - s2;

    return h00 * knots[seg].y +
        h10 * h * slopes[seg] +
        h01 * knots[seg + 1].y +
        h11 * h * slopes[seg + 1];
  }

  double _computeCurveArcLength(
    double startX,
    double endX,
    double Function(double x) heightFn, {
    int steps = 96,
  }) {
    if (endX <= startX) {
      return 0.0;
    }
    double total = 0.0;
    double prevX = startX;
    double prevY = heightFn(startX);
    final dx = (endX - startX) / steps;

    for (int i = 1; i <= steps; i++) {
      final currX = startX + dx * i;
      final currY = heightFn(currX);
      final segDx = currX - prevX;
      final segDy = currY - prevY;
      total += math.sqrt(segDx * segDx + segDy * segDy);
      prevX = currX;
      prevY = currY;
    }
    return total;
  }

  DesignSummary calculateSummary() {
    if (template.isBlankSheet) {
      return DesignSummary(
        frameLengthMeters: 0.0,
        frameTubeOnlyLengthMeters: 0.0,
        cantileverRailLengthMeters: 0.0,
        underArchStripLengthMeters: 0.0,
        verticalBars: const [],
        verticalBarsTotalLengthMeters: 0.0,
        edgeHeightMeters: heightMeters,
        centerHeightMeters: heightMeters,
        totalStructureWidthMeters: widthMeters,
      );
    }

    final spacingMeters =
        (barSpacingCm.clamp(minSpacingCm, maxSpacingCm)) / 100.0;
    final edgeHeight = topHeightAt(0.0);
    final centerHeight = topHeightAt(widthMeters / 2.0);
    final bars = <VerticalBarSegment>[];

    double frameLength = 0.0;
    double cantileverRailLength = 0.0;
    double underArchStripLength = 0.0;
    final frameSegments = <NamedCutSegment>[];
    final underArchStripSegments = <NamedCutSegment>[];

    if (template.hasTwoLeaves) {
      final halfGap = doubleGateCenterGapMeters / 2.0;
      final leftEnd = (widthMeters / 2.0) - halfGap;
      final rightStart = (widthMeters / 2.0) + halfGap;

      final leftTopArc = _computeCurveArcLength(0.0, leftEnd, topHeightAt);
      final rightTopArc =
          _computeCurveArcLength(rightStart, widthMeters, topHeightAt);
      final leftBottom = math.max(0.0, leftEnd);
      final rightBottom = math.max(0.0, widthMeters - rightStart);
      final rightEdgeH = topHeightAt(widthMeters);
      final topSuffix = isTopCurved ? ' (arka)' : '';

      frameSegments.addAll([
        NamedCutSegment(label: 'Rėmo apačia (kairė)', lengthMeters: leftBottom),
        NamedCutSegment(label: 'Rėmo apačia (dešinė)', lengthMeters: rightBottom),
        NamedCutSegment(
          label: 'Rėmo viršus (kairė$topSuffix)',
          lengthMeters: leftTopArc,
        ),
        NamedCutSegment(
          label: 'Rėmo viršus (dešinė$topSuffix)',
          lengthMeters: rightTopArc,
        ),
        NamedCutSegment(label: 'Kairys kraštas', lengthMeters: edgeHeight),
        NamedCutSegment(label: 'Dešinys kraštas', lengthMeters: rightEdgeH),
        NamedCutSegment(label: 'Vidurio statramstis (k.)', lengthMeters: centerHeight),
        NamedCutSegment(label: 'Vidurio statramstis (d.)', lengthMeters: centerHeight),
      ]);

      frameLength = leftBottom +
          rightBottom +
          leftTopArc +
          rightTopArc +
          edgeHeight +
          rightEdgeH +
          (2.0 * centerHeight);

      if (hasUnderArchStrip) {
        final leftStrip = _computeCurveArcLength(
          frameProfileThicknessMeters,
          leftEnd - frameProfileThicknessMeters,
          underArchStripHeightAt,
        );
        final rightStrip = _computeCurveArcLength(
          rightStart + frameProfileThicknessMeters,
          widthMeters - frameProfileThicknessMeters,
          underArchStripHeightAt,
        );
        underArchStripLength = leftStrip + rightStrip;
        if (leftStrip > 0.01) {
          underArchStripSegments.add(
            NamedCutSegment(label: 'Juosta po arka (k.)', lengthMeters: leftStrip),
          );
        }
        if (rightStrip > 0.01) {
          underArchStripSegments.add(
            NamedCutSegment(label: 'Juosta po arka (d.)', lengthMeters: rightStrip),
          );
        }
      }

      _populateBarsInSpan(
        bars: bars,
        startX: frameProfileThicknessMeters,
        endX: leftEnd - frameProfileThicknessMeters,
        spacingMeters: spacingMeters,
      );
      _populateBarsInSpan(
        bars: bars,
        startX: rightStart + frameProfileThicknessMeters,
        endX: widthMeters - frameProfileThicknessMeters,
        spacingMeters: spacingMeters,
      );
    } else if (template.isSlidingGate) {
      final topArc = _computeCurveArcLength(0.0, widthMeters, topHeightAt);
      final rightPostHeight = topHeightAt(widthMeters);
      final diagonalBrace = math.sqrt(
        tailLengthMeters * tailLengthMeters +
            rightPostHeight * rightPostHeight,
      );
      final tailMidStrut = rightPostHeight * 0.5;
      cantileverRailLength = widthMeters + tailLengthMeters;
      final topSuffix = isTopCurved ? ' (arka)' : '';

      frameSegments.addAll([
        NamedCutSegment(label: 'Rėmo viršus$topSuffix', lengthMeters: topArc),
        NamedCutSegment(label: 'Kairys statramstis', lengthMeters: edgeHeight),
        NamedCutSegment(label: 'Dešinys statramstis', lengthMeters: rightPostHeight),
        NamedCutSegment(label: 'Atsvaros įstrižainė', lengthMeters: diagonalBrace),
        NamedCutSegment(label: 'Atsvaros statramstis', lengthMeters: tailMidStrut),
      ]);

      frameLength = cantileverRailLength +
          topArc +
          edgeHeight +
          rightPostHeight +
          diagonalBrace +
          tailMidStrut;

      if (hasUnderArchStrip) {
        underArchStripLength = _computeCurveArcLength(
          frameProfileThicknessMeters,
          widthMeters - frameProfileThicknessMeters,
          underArchStripHeightAt,
        );
        if (underArchStripLength > 0.01) {
          underArchStripSegments.add(
            NamedCutSegment(
              label: 'Juosta po arka',
              lengthMeters: underArchStripLength,
            ),
          );
        }
      }

      _populateBarsInSpan(
        bars: bars,
        startX: frameProfileThicknessMeters,
        endX: widthMeters - frameProfileThicknessMeters,
        spacingMeters: spacingMeters,
      );
    } else {
      final topArc = _computeCurveArcLength(0.0, widthMeters, topHeightAt);
      final rightEdgeH = topHeightAt(widthMeters);
      final topSuffix = isTopCurved ? ' (arka)' : '';

      frameSegments.addAll([
        NamedCutSegment(label: 'Rėmo apačia', lengthMeters: widthMeters),
        NamedCutSegment(label: 'Rėmo viršus$topSuffix', lengthMeters: topArc),
        NamedCutSegment(label: 'Kairys statramstis', lengthMeters: edgeHeight),
        NamedCutSegment(label: 'Dešinys statramstis', lengthMeters: rightEdgeH),
      ]);

      frameLength = widthMeters + topArc + edgeHeight + rightEdgeH;

      if (hasUnderArchStrip) {
        underArchStripLength = _computeCurveArcLength(
          frameProfileThicknessMeters,
          widthMeters - frameProfileThicknessMeters,
          underArchStripHeightAt,
        );
        if (underArchStripLength > 0.01) {
          underArchStripSegments.add(
            NamedCutSegment(
              label: 'Juosta po arka',
              lengthMeters: underArchStripLength,
            ),
          );
        }
      }

      _populateBarsInSpan(
        bars: bars,
        startX: frameProfileThicknessMeters,
        endX: widthMeters - frameProfileThicknessMeters,
        spacingMeters: spacingMeters,
      );
    }

    final totalBarsLength = bars.fold<double>(
      0.0,
      (sum, bar) => sum + bar.lengthMeters,
    );

    return DesignSummary(
      frameLengthMeters: frameLength,
      frameTubeOnlyLengthMeters:
          math.max(0.0, frameLength - cantileverRailLength),
      cantileverRailLengthMeters: cantileverRailLength,
      underArchStripLengthMeters: underArchStripLength,
      verticalBars: bars,
      verticalBarsTotalLengthMeters: totalBarsLength,
      edgeHeightMeters: edgeHeight,
      centerHeightMeters: centerHeight,
      totalStructureWidthMeters: totalStructureWidthMeters,
      frameSegments: frameSegments,
      underArchStripSegments: underArchStripSegments,
    );
  }

  void _populateBarsInSpan({
    required List<VerticalBarSegment> bars,
    required double startX,
    required double endX,
    required double spacingMeters,
  }) {
    final innerWidth = endX - startX;
    if (innerWidth <= spacingMeters * 0.6) {
      return;
    }

    final spaces = math.max(1, (innerWidth / spacingMeters).round());
    if (spaces <= 1) {
      return;
    }

    for (int i = 1; i < spaces; i++) {
      final x = startX + (innerWidth * i / spaces);
      final topY = math.max(
        frameProfileThicknessMeters,
        topHeightAt(x) - frameProfileThicknessMeters,
      );
      const bottomY = frameProfileThicknessMeters;
      if (topY > bottomY) {
        bars.add(
          VerticalBarSegment(
            xMeters: x,
            bottomY: bottomY,
            topY: topY,
          ),
        );
      }
    }
  }
}
