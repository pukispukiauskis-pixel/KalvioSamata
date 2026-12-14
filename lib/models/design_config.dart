import 'dart:math' as math;

enum DesignTemplate {
  doubleGate,
  wicketGate,
  fenceSegment,
  balconyRailing;

  String get label => switch (this) {
        DesignTemplate.doubleGate => 'Dvivėriai vartai',
        DesignTemplate.wicketGate => 'Varteliai',
        DesignTemplate.fenceSegment => 'Tvoros segmentas',
        DesignTemplate.balconyRailing => 'Balkono turėklas',
      };

  double get defaultWidthMeters => switch (this) {
        DesignTemplate.doubleGate => 4.0,
        DesignTemplate.wicketGate => 1.0,
        DesignTemplate.fenceSegment => 2.5,
        DesignTemplate.balconyRailing => 3.0,
      };

  double get defaultHeightMeters => switch (this) {
        DesignTemplate.doubleGate => 1.8,
        DesignTemplate.wicketGate => 1.8,
        DesignTemplate.fenceSegment => 1.5,
        DesignTemplate.balconyRailing => 1.0,
      };

  bool get hasTwoLeaves => this == DesignTemplate.doubleGate;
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
    required this.verticalBars,
    required this.verticalBarsTotalLengthMeters,
    required this.edgeHeightMeters,
    required this.centerHeightMeters,
  });

  final double frameLengthMeters;
  final List<VerticalBarSegment> verticalBars;
  final double verticalBarsTotalLengthMeters;
  final double edgeHeightMeters;
  final double centerHeightMeters;

  int get verticalBarCount => verticalBars.length;
}

class DesignConfig {
  const DesignConfig({
    this.template = DesignTemplate.doubleGate,
    this.widthMeters = 4.0,
    this.heightMeters = 1.8,
    this.barSpacingCm = 12.0,
    this.topShape = TopShape.straight,
  });

  static const double minWidthMeters = 0.6;
  static const double maxWidthMeters = 6.0;
  static const double minHeightMeters = 0.6;
  static const double maxHeightMeters = 2.5;
  static const double minSpacingCm = 8.0;
  static const double maxSpacingCm = 20.0;

  // Typical outer frame profile thickness (~4 cm) used to compute inner bar length.
  static const double frameProfileThicknessMeters = 0.04;
  static const double doubleGateCenterGapMeters = 0.02;

  final DesignTemplate template;
  final double widthMeters;
  final double heightMeters;
  final double barSpacingCm;
  final TopShape topShape;

  DesignConfig copyWith({
    DesignTemplate? template,
    double? widthMeters,
    double? heightMeters,
    double? barSpacingCm,
    TopShape? topShape,
  }) {
    return DesignConfig(
      template: template ?? this.template,
      widthMeters: widthMeters ?? this.widthMeters,
      heightMeters: heightMeters ?? this.heightMeters,
      barSpacingCm: barSpacingCm ?? this.barSpacingCm,
      topShape: topShape ?? this.topShape,
    );
  }

  DesignConfig selectTemplate(DesignTemplate nextTemplate) {
    return DesignConfig(
      template: nextTemplate,
      widthMeters: nextTemplate.defaultWidthMeters,
      heightMeters: nextTemplate.defaultHeightMeters,
      barSpacingCm: barSpacingCm,
      topShape: nextTemplate == DesignTemplate.balconyRailing
          ? TopShape.straight
          : topShape,
    );
  }

  /// Height from bottom (y = 0) to top frame profile at horizontal position [xMeters] in [0, widthMeters].
  double topHeightAt(double xMeters) {
    final safeW = widthMeters <= 0 ? 1.0 : widthMeters;
    final clampedX = xMeters.clamp(0.0, safeW);
    final u = (2.0 * clampedX / safeW) - 1.0; // -1 at left edge, 0 at center, +1 at right edge

    switch (topShape) {
      case TopShape.straight:
        return heightMeters;
      case TopShape.arch:
        final rise = (heightMeters * 0.18).clamp(0.10, 0.40);
        return heightMeters - (rise * u * u);
      case TopShape.concave:
        final dip = (heightMeters * 0.16).clamp(0.08, 0.35);
        return (heightMeters - dip) + (dip * u * u);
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
    final spacingMeters = (barSpacingCm.clamp(minSpacingCm, maxSpacingCm)) / 100.0;
    final edgeHeight = topHeightAt(0.0);
    final centerHeight = topHeightAt(widthMeters / 2.0);
    final bars = <VerticalBarSegment>[];

    double frameLength = 0.0;

    if (template.hasTwoLeaves) {
      final halfGap = doubleGateCenterGapMeters / 2.0;
      final leftEnd = (widthMeters / 2.0) - halfGap;
      final rightStart = (widthMeters / 2.0) + halfGap;

      final leftTopArc = _computeTopArcLength(0.0, leftEnd);
      final rightTopArc = _computeTopArcLength(rightStart, widthMeters);
      final leftBottom = math.max(0.0, leftEnd);
      final rightBottom = math.max(0.0, widthMeters - rightStart);

      // 2 outer stiles + 2 center meeting stiles + 2 bottom rails + 2 top rails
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
    } else {
      final topArc = _computeTopArcLength(0.0, widthMeters);
      // 2 side stiles + bottom rail + top rail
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
      verticalBars: bars,
      verticalBarsTotalLengthMeters: totalBarsLength,
      edgeHeightMeters: edgeHeight,
      centerHeightMeters: centerHeight,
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
