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

class DesignSummary {
  const DesignSummary({
    required this.frameLengthMeters,
    required this.frameTubeOnlyLengthMeters,
    required this.cantileverRailLengthMeters,
    required this.verticalBars,
    required this.verticalBarsTotalLengthMeters,
    required this.edgeHeightMeters,
    required this.centerHeightMeters,
    required this.totalStructureWidthMeters,
  });

  final double frameLengthMeters;
  final double frameTubeOnlyLengthMeters;
  final double cantileverRailLengthMeters;
  final List<VerticalBarSegment> verticalBars;
  final double verticalBarsTotalLengthMeters;
  final double edgeHeightMeters;
  final double centerHeightMeters;
  final double totalStructureWidthMeters;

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

  static const double frameProfileThicknessMeters = 0.04;
  static const double doubleGateCenterGapMeters = 0.02;

  final DesignTemplate template;
  final double widthMeters;
  final double heightMeters;
  final double tailLengthMeters;
  final double barSpacingCm;
  final TopShape topShape;
  final double archOffsetMeters;

  double get totalStructureWidthMeters =>
      template.isSlidingGate ? widthMeters + tailLengthMeters : widthMeters;

  double get effectiveArchOffsetMeters =>
      archOffsetMeters.clamp(minArchOffsetMeters, maxArchOffsetMeters);

  double get maxArchHeadroomMeters =>
      topShape == TopShape.arch ? maxArchOffsetMeters : 0.0;

  DesignConfig copyWith({
    DesignTemplate? template,
    double? widthMeters,
    double? heightMeters,
    double? tailLengthMeters,
    double? barSpacingCm,
    TopShape? topShape,
    double? archOffsetMeters,
  }) {
    return DesignConfig(
      template: template ?? this.template,
      widthMeters: widthMeters ?? this.widthMeters,
      heightMeters: heightMeters ?? this.heightMeters,
      tailLengthMeters: tailLengthMeters ?? this.tailLengthMeters,
      barSpacingCm: barSpacingCm ?? this.barSpacingCm,
      topShape: topShape ?? this.topShape,
      archOffsetMeters: archOffsetMeters ?? this.archOffsetMeters,
    );
  }

  DesignConfig selectTemplate(DesignTemplate nextTemplate) {
    final nextWidth = nextTemplate.defaultWidthMeters;
    final nextTail = ((nextWidth * 0.40) * 10).round() / 10.0;
    return DesignConfig(
      template: nextTemplate,
      widthMeters: nextWidth,
      heightMeters: nextTemplate.defaultHeightMeters,
      tailLengthMeters: nextTail.clamp(minTailLengthMeters, maxTailLengthMeters),
      barSpacingCm: barSpacingCm,
      topShape: nextTemplate == DesignTemplate.balconyRailing ||
              nextTemplate == DesignTemplate.blankSheet
          ? TopShape.straight
          : topShape,
      archOffsetMeters: archOffsetMeters,
    );
  }

  /// Height from bottom (y = 0) to top frame profile at horizontal position
  /// [xMeters] within the main opening [0, widthMeters].
  /// Side height stays anchored at [heightMeters], while [archOffsetMeters]
  /// smoothly raises the center (for arch) or dips the center (for concave).
  double topHeightAt(double xMeters) {
    final safeW = widthMeters <= 0 ? 1.0 : widthMeters;
    final clampedX = xMeters.clamp(0.0, safeW);
    final u = (2.0 * clampedX / safeW) - 1.0; // -1 at edges, 0 at center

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

  double _computeTopArcLength(double startX, double endX, {int steps = 64}) {
    if (endX <= startX) {
      return 0.0;
    }
    double total = 0.0;
    double prevX = startX;
    double prevY = topHeightAt(startX);
    final dx = (endX - startX) / steps;

    for (int i = 1; i <= steps; i++) {
      final currX = startX + dx * i;
      final currY = topHeightAt(currX);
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

    if (template.hasTwoLeaves) {
      final halfGap = doubleGateCenterGapMeters / 2.0;
      final leftEnd = (widthMeters / 2.0) - halfGap;
      final rightStart = (widthMeters / 2.0) + halfGap;

      final leftTopArc = _computeTopArcLength(0.0, leftEnd);
      final rightTopArc = _computeTopArcLength(rightStart, widthMeters);
      final leftBottom = math.max(0.0, leftEnd);
      final rightBottom = math.max(0.0, widthMeters - rightStart);

      frameLength = leftBottom +
          rightBottom +
          leftTopArc +
          rightTopArc +
          (2.0 * edgeHeight) +
          (2.0 * centerHeight);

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
      final topArc = _computeTopArcLength(0.0, widthMeters);
      final rightPostHeight = topHeightAt(widthMeters);
      final diagonalBrace = math.sqrt(
        tailLengthMeters * tailLengthMeters +
            rightPostHeight * rightPostHeight,
      );
      final tailMidStrut = rightPostHeight * 0.5;
      cantileverRailLength = widthMeters + tailLengthMeters;

      // Full-length bottom cantilever rail + main leaf top & posts + diagonal tail brace + mid strut
      frameLength = cantileverRailLength +
          topArc +
          edgeHeight +
          rightPostHeight +
          diagonalBrace +
          tailMidStrut;

      _populateBarsInSpan(
        bars: bars,
        startX: frameProfileThicknessMeters,
        endX: widthMeters - frameProfileThicknessMeters,
        spacingMeters: spacingMeters,
      );
    } else {
      final topArc = _computeTopArcLength(0.0, widthMeters);
      frameLength = widthMeters + topArc + (2.0 * edgeHeight);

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
      frameTubeOnlyLengthMeters: math.max(0.0, frameLength - cantileverRailLength),
      cantileverRailLengthMeters: cantileverRailLength,
      verticalBars: bars,
      verticalBarsTotalLengthMeters: totalBarsLength,
      edgeHeightMeters: edgeHeight,
      centerHeightMeters: centerHeight,
      totalStructureWidthMeters: totalStructureWidthMeters,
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
