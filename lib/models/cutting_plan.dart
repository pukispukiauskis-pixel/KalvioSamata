import 'dart:math' as math;

import 'ornament.dart';

enum OrnamentProductionMode {
  selfForged,
  bought;

  String get label => switch (this) {
        OrnamentProductionMode.selfForged => 'Lankstau pats',
        OrnamentProductionMode.bought => 'Perku gatavą',
      };

  static OrnamentProductionMode defaultFor(OrnamentType type) => switch (type) {
        OrnamentType.cScroll ||
        OrnamentType.sScroll ||
        OrnamentType.doubleSWave ||
        OrnamentType.circleRing =>
          OrnamentProductionMode.selfForged,
        OrnamentType.rosette ||
        OrnamentType.spearhead ||
        OrnamentType.basket ||
        OrnamentType.forgedLeaf =>
          OrnamentProductionMode.bought,
      };

  static OrnamentProductionMode fromName(
    String? raw, {
    required OrnamentType fallbackType,
  }) {
    for (final v in values) {
      if (v.name == raw) {
        return v;
      }
    }
    return defaultFor(fallbackType);
  }
}

/// Computes realistic straightened steel blank length ("išklotinė") in meters
/// directly from an ornament's actual 2D canvas dimensions [widthMeters] x [heightMeters].
class OrnamentUnfoldedMath {
  OrnamentUnfoldedMath._();

  static double _cubicArcLength(
    double x0,
    double y0,
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3, {
    int samples = 36,
  }) {
    double total = 0.0;
    double px = x0;
    double py = y0;
    for (int i = 1; i <= samples; i++) {
      final t = i / samples;
      final omt = 1.0 - t;
      final omt2 = omt * omt;
      final omt3 = omt2 * omt;
      final t2 = t * t;
      final t3 = t2 * t;
      final x = omt3 * x0 + 3 * omt2 * t * x1 + 3 * omt * t2 * x2 + t3 * x3;
      final y = omt3 * y0 + 3 * omt2 * t * y1 + 3 * omt * t2 * y2 + t3 * y3;
      final dx = x - px;
      final dy = y - py;
      total += math.sqrt(dx * dx + dy * dy);
      px = x;
      py = y;
    }
    return total;
  }

  /// Exact straightened blank length (meters) for forging this ornament on the anvil.
  static double unfoldedLengthMeters(
    OrnamentType type,
    double widthMeters,
    double heightMeters,
  ) {
    final w = math.max(0.04, widthMeters);
    final h = math.max(0.04, heightMeters);

    switch (type) {
      case OrnamentType.circleRing:
        // Exact circumference: pi * d for a circle, Ramanujan ellipse approximation if stretched.
        final a = w / 2.0;
        final b = h / 2.0;
        final hh = math.pow(a - b, 2) / math.pow(a + b, 2);
        return math.pi * (a + b) * (1.0 + (3.0 * hh) / (10.0 + math.sqrt(4.0 - 3.0 * hh)));

      case OrnamentType.cScroll:
        // Integrates the exact C-scroll cubic Bezier path geometry used by OrnamentPainter
        final hw = w / 2.0;
        final hh = h / 2.0;
        final seg1 = _cubicArcLength(
          0.18 * hw, -0.58 * hh,
          0.35 * hw, -0.78 * hh,
          0.62 * hw, -0.72 * hh,
          0.55 * hw, -0.92 * hh,
        );
        final seg2 = _cubicArcLength(
          0.55 * hw, -0.92 * hh,
          0.42 * hw, -1.06 * hh,
          -0.25 * hw, -1.04 * hh,
          -0.58 * hw, -0.56 * hh,
        );
        final seg3 = _cubicArcLength(
          -0.58 * hw, -0.56 * hh,
          -0.90 * hw, -0.10 * hh,
          -0.90 * hw, 0.10 * hh,
          -0.58 * hw, 0.56 * hh,
        );
        final seg4 = _cubicArcLength(
          -0.58 * hw, 0.56 * hh,
          -0.25 * hw, 1.04 * hh,
          0.42 * hw, 1.06 * hh,
          0.55 * hw, 0.92 * hh,
        );
        final seg5 = _cubicArcLength(
          0.55 * hw, 0.92 * hh,
          0.62 * hw, 0.72 * hh,
          0.35 * hw, 0.78 * hh,
          0.18 * hw, 0.58 * hh,
        );
        return seg1 + seg2 + seg3 + seg4 + seg5;

      case OrnamentType.sScroll:
        // Integrates the exact S-scroll cubic Bezier double-volute path
        final hw = w / 2.0;
        final hh = h / 2.0;
        final seg1 = _cubicArcLength(
          0.16 * hw, -0.60 * hh,
          0.38 * hw, -0.74 * hh,
          0.58 * hw, -0.58 * hh,
          0.46 * hw, -0.84 * hh,
        );
        final seg2 = _cubicArcLength(
          0.46 * hw, -0.84 * hh,
          0.30 * hw, -1.06 * hh,
          -0.46 * hw, -1.02 * hh,
          -0.52 * hw, -0.42 * hh,
        );
        final seg3 = _cubicArcLength(
          -0.52 * hw, -0.42 * hh,
          -0.58 * hw, 0.06 * hh,
          0.58 * hw, -0.06 * hh,
          0.52 * hw, 0.42 * hh,
        );
        final seg4 = _cubicArcLength(
          0.52 * hw, 0.42 * hh,
          0.46 * hw, 1.02 * hh,
          -0.30 * hw, 1.06 * hh,
          -0.46 * hw, 0.84 * hh,
        );
        final seg5 = _cubicArcLength(
          -0.46 * hw, 0.84 * hh,
          -0.58 * hw, 0.58 * hh,
          -0.38 * hw, 0.74 * hh,
          -0.16 * hw, 0.60 * hh,
        );
        return seg1 + seg2 + seg3 + seg4 + seg5;

      case OrnamentType.doubleSWave:
        final hw = w / 2.0;
        final hh = h / 2.0;
        final s1 = _cubicArcLength(
          -0.88 * hw, 0.34 * hh,
          -0.96 * hw, -0.08 * hh,
          -0.68 * hw, -0.82 * hh,
          -0.32 * hw, -0.52 * hh,
        );
        final s2 = _cubicArcLength(
          -0.32 * hw, -0.52 * hh,
          -0.06 * hw, -0.30 * hh,
          0.06 * hw, 0.30 * hh,
          0.32 * hw, 0.52 * hh,
        );
        final s3 = _cubicArcLength(
          0.32 * hw, 0.52 * hh,
          0.68 * hw, 0.82 * hh,
          0.96 * hw, 0.08 * hh,
          0.88 * hw, -0.34 * hh,
        );
        // Include inner scroll curl allowances on both ends
        return (s1 + s2 + s3) * 1.18;

      case OrnamentType.rosette:
        // 4-petal forged rosette + central ring blank allowance
        return (w + h) * 1.65;

      case OrnamentType.basket:
        // 4 twisted bars of height h with bulge allowance
        return 4.0 * h * 1.12;

      case OrnamentType.spearhead:
        return h * 1.10;

      case OrnamentType.forgedLeaf:
        return math.sqrt(w * w + h * h) * 1.15;
    }
  }
}

enum CutPartCategory {
  frame,
  verticalBar,
  underArchStrip,
  rail,
  custom,
  ornamentBlank,
  manual;

  static CutPartCategory fromName(String? raw) {
    for (final v in values) {
      if (v.name == raw) {
        return v;
      }
    }
    return CutPartCategory.manual;
  }
}

/// An individual linear steel cut segment saved on an Estimate.
class CutPartSpec {
  const CutPartSpec({
    required this.id,
    required this.metalId,
    required this.metalName,
    required this.lengthMeters,
    required this.label,
    this.quantity = 1,
    this.category = CutPartCategory.manual,
  });

  final String id;
  final String metalId;
  final String metalName;
  final double lengthMeters;
  final String label;
  final int quantity;
  final CutPartCategory category;

  CutPartSpec copyWith({
    String? id,
    String? metalId,
    String? metalName,
    double? lengthMeters,
    String? label,
    int? quantity,
    CutPartCategory? category,
  }) {
    return CutPartSpec(
      id: id ?? this.id,
      metalId: metalId ?? this.metalId,
      metalName: metalName ?? this.metalName,
      lengthMeters: lengthMeters ?? this.lengthMeters,
      label: label ?? this.label,
      quantity: quantity ?? this.quantity,
      category: category ?? this.category,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'metalId': metalId,
      'metalName': metalName,
      'lengthMeters': lengthMeters,
      'label': label,
      'quantity': quantity,
      'category': category.name,
    };
  }

  factory CutPartSpec.fromJson(Map<String, dynamic> json) {
    return CutPartSpec(
      id: (json['id'] as String?) ?? '',
      metalId: (json['metalId'] as String?) ?? '',
      metalName: (json['metalName'] as String?) ?? '',
      lengthMeters: (json['lengthMeters'] as num?)?.toDouble() ?? 0.0,
      label: (json['label'] as String?) ?? 'Detalė',
      quantity: (json['quantity'] as num?)?.toInt() ?? 1,
      category: CutPartCategory.fromName(json['category'] as String?),
    );
  }
}

/// Ornament specification preserved from the 2D Design (with actual size & production mode).
class EstimateOrnamentSpec {
  const EstimateOrnamentSpec({
    required this.id,
    required this.type,
    required this.widthMeters,
    required this.heightMeters,
    this.quantity = 1,
    required this.mode,
    this.forgedMetalId = 'solid_bar_12x12',
    this.forgedMetalName = 'Kvadratas 12x12',
  });

  final String id;
  final OrnamentType type;
  final double widthMeters;
  final double heightMeters;
  final int quantity;
  final OrnamentProductionMode mode;
  final String forgedMetalId;
  final String forgedMetalName;

  double get unfoldedLengthMeters =>
      OrnamentUnfoldedMath.unfoldedLengthMeters(type, widthMeters, heightMeters);

  String get shortCutLabel => switch (type) {
        OrnamentType.cScroll => 'C-elementas',
        OrnamentType.sScroll => 'S-ruošinys',
        OrnamentType.doubleSWave => 'Dvigubas S',
        OrnamentType.circleRing => 'Žiedas',
        OrnamentType.rosette => 'Rozetė',
        OrnamentType.spearhead => 'Ietigalis',
        OrnamentType.basket => 'Krepšelis',
        OrnamentType.forgedLeaf => 'Lapelis',
      };

  EstimateOrnamentSpec copyWith({
    String? id,
    OrnamentType? type,
    double? widthMeters,
    double? heightMeters,
    int? quantity,
    OrnamentProductionMode? mode,
    String? forgedMetalId,
    String? forgedMetalName,
  }) {
    return EstimateOrnamentSpec(
      id: id ?? this.id,
      type: type ?? this.type,
      widthMeters: widthMeters ?? this.widthMeters,
      heightMeters: heightMeters ?? this.heightMeters,
      quantity: quantity ?? this.quantity,
      mode: mode ?? this.mode,
      forgedMetalId: forgedMetalId ?? this.forgedMetalId,
      forgedMetalName: forgedMetalName ?? this.forgedMetalName,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'type': type.name,
      'widthMeters': widthMeters,
      'heightMeters': heightMeters,
      'quantity': quantity,
      'mode': mode.name,
      'forgedMetalId': forgedMetalId,
      'forgedMetalName': forgedMetalName,
    };
  }

  factory EstimateOrnamentSpec.fromJson(Map<String, dynamic> json) {
    final typeName = (json['type'] as String?) ?? '';
    final type = OrnamentType.values.firstWhere(
      (t) => t.name == typeName,
      orElse: () => OrnamentType.cScroll,
    );
    return EstimateOrnamentSpec(
      id: (json['id'] as String?) ?? '',
      type: type,
      widthMeters: (json['widthMeters'] as num?)?.toDouble() ??
          type.defaultWidthMeters,
      heightMeters: (json['heightMeters'] as num?)?.toDouble() ??
          type.defaultHeightMeters,
      quantity: (json['quantity'] as num?)?.toInt() ?? 1,
      mode: OrnamentProductionMode.fromName(
        json['mode'] as String?,
        fallbackType: type,
      ),
      forgedMetalId: (json['forgedMetalId'] as String?) ?? 'solid_bar_12x12',
      forgedMetalName: (json['forgedMetalName'] as String?) ?? 'Kvadratas 12x12',
    );
  }
}

class EstimateCuttingSettings {
  const EstimateCuttingSettings({
    this.stockLengthMeters = 6.0,
    this.kerfMm = 3.0,
    this.completedBarKeys = const [],
  });

  final double stockLengthMeters;
  final double kerfMm;
  final List<String> completedBarKeys;

  EstimateCuttingSettings copyWith({
    double? stockLengthMeters,
    double? kerfMm,
    List<String>? completedBarKeys,
  }) {
    return EstimateCuttingSettings(
      stockLengthMeters: stockLengthMeters ?? this.stockLengthMeters,
      kerfMm: kerfMm ?? this.kerfMm,
      completedBarKeys: completedBarKeys ?? this.completedBarKeys,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'stockLengthMeters': stockLengthMeters,
      'kerfMm': kerfMm,
      'completedBarKeys': completedBarKeys,
    };
  }

  factory EstimateCuttingSettings.fromJson(Map<String, dynamic>? json) {
    if (json == null) {
      return const EstimateCuttingSettings();
    }
    final rawKeys = json['completedBarKeys'] as List<dynamic>? ?? const [];
    return EstimateCuttingSettings(
      stockLengthMeters:
          ((json['stockLengthMeters'] as num?)?.toDouble() ?? 6.0)
              .clamp(0.5, 24.0),
      kerfMm: ((json['kerfMm'] as num?)?.toDouble() ?? 3.0).clamp(0.0, 20.0),
      completedBarKeys: rawKeys.whereType<String>().toList(),
    );
  }
}
