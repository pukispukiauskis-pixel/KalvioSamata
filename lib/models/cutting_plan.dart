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

enum FrameJointType {
  butt90,
  miter45;

  String get label => switch (this) {
        FrameJointType.butt90 => '90° (įstatomas)',
        FrameJointType.miter45 => '45° (įstrižas pjūvis)',
      };

  String get shortLabel => switch (this) {
        FrameJointType.butt90 => '90°',
        FrameJointType.miter45 => '45°',
      };

  static FrameJointType fromName(String? raw) {
    for (final v in values) {
      if (v.name == raw) {
        return v;
      }
    }
    return FrameJointType.butt90;
  }
}

enum GateCuttingType {
  doubleGate,
  wicketGate,
  slidingGate;

  String get label => switch (this) {
        GateCuttingType.doubleGate => 'Dvivėriai',
        GateCuttingType.wicketGate => 'Varteliai',
        GateCuttingType.slidingGate => 'Stumdomi',
      };

  static GateCuttingType fromName(String? raw) {
    for (final v in values) {
      if (v.name == raw) {
        return v;
      }
    }
    return GateCuttingType.doubleGate;
  }

  static GateCuttingType inferFromTitle(String title) {
    final lower = title.toLowerCase();
    if (lower.contains('stumdom') || lower.contains('gembin')) {
      return GateCuttingType.slidingGate;
    }
    if (lower.contains('vartel')) {
      return GateCuttingType.wicketGate;
    }
    return GateCuttingType.doubleGate;
  }
}

/// Structural role of a linear cut part so exact millimeter clearance and
/// 90°/45° profile deductions can be recalculated automatically in code.
enum CutPartRole {
  none,
  frameHorizontal,
  frameVertical,
  crossbar,
  arch,
  verticalBar,
  rail;

  String get defaultWorkshopLabel => switch (this) {
        CutPartRole.frameHorizontal => 'Rėmo apačia',
        CutPartRole.frameVertical => 'Rėmo šonas',
        CutPartRole.crossbar => 'Skersinė juosta',
        CutPartRole.arch => 'Viršutinė arka',
        CutPartRole.verticalBar => 'Strypas',
        CutPartRole.rail => 'Gembinis bėgis',
        CutPartRole.none => 'Detalė',
      };

  static CutPartRole fromApiOrName(String? raw) {
    final clean = (raw ?? '')
        .trim()
        .toLowerCase()
        .replaceAll('ė', 'e')
        .replaceAll('š', 's')
        .replaceAll('ū', 'u')
        .replaceAll('-', '_');
    switch (clean) {
      case 'remo_horizontali':
      case 'framehorizontal':
        return CutPartRole.frameHorizontal;
      case 'remo_vertikali':
      case 'framevertical':
        return CutPartRole.frameVertical;
      case 'skersine':
      case 'crossbar':
        return CutPartRole.crossbar;
      case 'arka':
      case 'arch':
        return CutPartRole.arch;
      case 'strypas':
      case 'verticalbar':
        return CutPartRole.verticalBar;
      case 'begis':
      case 'rail':
        return CutPartRole.rail;
      default:
        return CutPartRole.none;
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
    this.role = CutPartRole.none,
    this.archRiseFactor = 1.0,
  });

  final String id;
  final String metalId;
  final String metalName;
  final double lengthMeters;
  final String label;
  final int quantity;
  final CutPartCategory category;
  final CutPartRole role;

  /// Ratio of curved arc length to horizontal span (>= 1.0) for arched top rails / strips.
  final double archRiseFactor;

  CutPartSpec copyWith({
    String? id,
    String? metalId,
    String? metalName,
    double? lengthMeters,
    String? label,
    int? quantity,
    CutPartCategory? category,
    CutPartRole? role,
    double? archRiseFactor,
  }) {
    return CutPartSpec(
      id: id ?? this.id,
      metalId: metalId ?? this.metalId,
      metalName: metalName ?? this.metalName,
      lengthMeters: lengthMeters ?? this.lengthMeters,
      label: label ?? this.label,
      quantity: quantity ?? this.quantity,
      category: category ?? this.category,
      role: role ?? this.role,
      archRiseFactor: archRiseFactor ?? this.archRiseFactor,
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
      if (role != CutPartRole.none) 'role': role.name,
      if ((archRiseFactor - 1.0).abs() > 0.001)
        'archRiseFactor': archRiseFactor,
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
      role: CutPartRole.fromApiOrName(json['role'] as String?),
      archRiseFactor: (json['archRiseFactor'] as num?)?.toDouble() ?? 1.0,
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
    this.gateType,
    this.jointType = FrameJointType.butt90,
    this.hingeGapMm = 25.0,
    this.centerGapMm = 20.0,
    this.openingWidthMeters,
    this.openingHeightMeters,
    this.tailLengthMeters,
    this.hasCustomWorkshopOverrides = false,
    this.useWarehouseOffcuts = false,
    this.savedRemainderBarKeys = const [],
  });

  final double stockLengthMeters;
  final double kerfMm;
  final List<String> completedBarKeys;

  /// Gate structure type for exact clearance & leaf-width formulas.
  final GateCuttingType? gateType;

  /// 90° butt-welded (subtracts 2×profile from horizontal frame & crossbars) vs 45° miter.
  final FrameJointType jointType;

  /// Hinge clearance per side in mm (default 25 mm).
  final double hingeGapMm;

  /// Center / lock clearance in mm (default 20 mm).
  final double centerGapMm;

  /// Clear opening width between columns (meters).
  final double? openingWidthMeters;

  /// Gate / fence height (meters).
  final double? openingHeightMeters;

  /// Sliding gate counterweight tail length (meters), if applicable.
  final double? tailLengthMeters;

  /// True once the estimate has explicitly saved per-order clearance/joint settings.
  final bool hasCustomWorkshopOverrides;

  /// When true, the 1D cutting optimizer prioritizes offcuts from "Atraižų sandėliukas".
  final bool useWarehouseOffcuts;

  /// Bar keys whose >= 0.50 m remainders have already been saved to "Atraižų sandėliukas".
  final List<String> savedRemainderBarKeys;

  EstimateCuttingSettings copyWith({
    double? stockLengthMeters,
    double? kerfMm,
    List<String>? completedBarKeys,
    GateCuttingType? gateType,
    FrameJointType? jointType,
    double? hingeGapMm,
    double? centerGapMm,
    double? openingWidthMeters,
    double? openingHeightMeters,
    double? tailLengthMeters,
    bool? hasCustomWorkshopOverrides,
    bool? useWarehouseOffcuts,
    List<String>? savedRemainderBarKeys,
  }) {
    return EstimateCuttingSettings(
      stockLengthMeters: stockLengthMeters ?? this.stockLengthMeters,
      kerfMm: kerfMm ?? this.kerfMm,
      completedBarKeys: completedBarKeys ?? this.completedBarKeys,
      gateType: gateType ?? this.gateType,
      jointType: jointType ?? this.jointType,
      hingeGapMm: hingeGapMm ?? this.hingeGapMm,
      centerGapMm: centerGapMm ?? this.centerGapMm,
      openingWidthMeters: openingWidthMeters ?? this.openingWidthMeters,
      openingHeightMeters: openingHeightMeters ?? this.openingHeightMeters,
      tailLengthMeters: tailLengthMeters ?? this.tailLengthMeters,
      hasCustomWorkshopOverrides:
          hasCustomWorkshopOverrides ?? this.hasCustomWorkshopOverrides,
      useWarehouseOffcuts: useWarehouseOffcuts ?? this.useWarehouseOffcuts,
      savedRemainderBarKeys:
          savedRemainderBarKeys ?? this.savedRemainderBarKeys,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'stockLengthMeters': stockLengthMeters,
      'kerfMm': kerfMm,
      'completedBarKeys': completedBarKeys,
      if (gateType != null) 'gateType': gateType!.name,
      'jointType': jointType.name,
      'hingeGapMm': hingeGapMm,
      'centerGapMm': centerGapMm,
      if (openingWidthMeters != null) 'openingWidthMeters': openingWidthMeters,
      if (openingHeightMeters != null)
        'openingHeightMeters': openingHeightMeters,
      if (tailLengthMeters != null) 'tailLengthMeters': tailLengthMeters,
      'hasCustomWorkshopOverrides': hasCustomWorkshopOverrides,
      'useWarehouseOffcuts': useWarehouseOffcuts,
      'savedRemainderBarKeys': savedRemainderBarKeys,
    };
  }

  factory EstimateCuttingSettings.fromJson(Map<String, dynamic>? json) {
    if (json == null) {
      return const EstimateCuttingSettings();
    }
    final rawKeys = json['completedBarKeys'] as List<dynamic>? ?? const [];
    final rawSavedRemainders =
        json['savedRemainderBarKeys'] as List<dynamic>? ?? const [];
    final rawGateType = json['gateType'] as String?;
    return EstimateCuttingSettings(
      stockLengthMeters:
          ((json['stockLengthMeters'] as num?)?.toDouble() ?? 6.0)
              .clamp(0.5, 24.0),
      kerfMm: ((json['kerfMm'] as num?)?.toDouble() ?? 3.0).clamp(0.0, 20.0),
      completedBarKeys: rawKeys.whereType<String>().toList(),
      gateType: rawGateType != null
          ? GateCuttingType.fromName(rawGateType)
          : null,
      jointType: FrameJointType.fromName(json['jointType'] as String?),
      hingeGapMm:
          ((json['hingeGapMm'] as num?)?.toDouble() ?? 25.0).clamp(0.0, 150.0),
      centerGapMm:
          ((json['centerGapMm'] as num?)?.toDouble() ?? 20.0).clamp(0.0, 150.0),
      openingWidthMeters: (json['openingWidthMeters'] as num?)?.toDouble(),
      openingHeightMeters: (json['openingHeightMeters'] as num?)?.toDouble(),
      tailLengthMeters: (json['tailLengthMeters'] as num?)?.toDouble(),
      hasCustomWorkshopOverrides:
          (json['hasCustomWorkshopOverrides'] as bool?) ?? false,
      useWarehouseOffcuts: (json['useWarehouseOffcuts'] as bool?) ?? false,
      savedRemainderBarKeys: rawSavedRemainders.whereType<String>().toList(),
    );
  }
}
