import 'cutting_plan.dart';
import 'metal_item.dart';

enum WeldingCostMode {
  percentOfMetal,
  fixedEur;

  String get label => switch (this) {
        WeldingCostMode.percentOfMetal => '% nuo metalo kainos',
        WeldingCostMode.fixedEur => 'Fiksuota suma (€)',
      };

  String get shortLabel => switch (this) {
        WeldingCostMode.percentOfMetal => '% nuo metalo',
        WeldingCostMode.fixedEur => 'Fiksuota (€)',
      };

  static WeldingCostMode fromName(String? value) {
    for (final mode in values) {
      if (mode.name == value) {
        return mode;
      }
    }
    return WeldingCostMode.percentOfMetal;
  }
}

enum QuantityUnit {
  meters,
  squareMeters,
  pieces;

  String get label => switch (this) {
        QuantityUnit.meters => 'Metrais (m)',
        QuantityUnit.squareMeters => 'Kvadratiniais metrais (m²)',
        QuantityUnit.pieces => 'Vienetais (vnt.)',
      };

  String get shortLabel => switch (this) {
        QuantityUnit.meters => 'm',
        QuantityUnit.squareMeters => 'm²',
        QuantityUnit.pieces => 'vnt.',
      };

  static QuantityUnit fromName(String? value) {
    for (final unit in QuantityUnit.values) {
      if (unit.name == value) {
        return unit;
      }
    }
    return QuantityUnit.meters;
  }
}

class EstimateMetalLine {
  const EstimateMetalLine({
    required this.id,
    required this.metalId,
    required this.metalName,
    required this.weightPerUnit,
    required this.pricePerUnit,
    required this.unit,
    required this.quantity,
    this.metalUnit = MetalUnit.meter,
    this.pieceLengthMeters = 6.0,
  });

  final String id;
  final String metalId;
  final String metalName;
  final MetalUnit metalUnit;
  final double weightPerUnit;
  final double pricePerUnit;
  final QuantityUnit unit;
  final double quantity;
  final double pieceLengthMeters;

  bool get isMeterItemCountedInPieces =>
      metalUnit == MetalUnit.meter && unit == QuantityUnit.pieces;

  double get effectiveUnits =>
      isMeterItemCountedInPieces ? quantity * pieceLengthMeters : quantity;

  double get weightKg => effectiveUnits * weightPerUnit;

  double get costEur => effectiveUnits * pricePerUnit;

  EstimateMetalLine copyWith({
    String? id,
    String? metalId,
    String? metalName,
    MetalUnit? metalUnit,
    double? weightPerUnit,
    double? pricePerUnit,
    QuantityUnit? unit,
    double? quantity,
    double? pieceLengthMeters,
  }) {
    return EstimateMetalLine(
      id: id ?? this.id,
      metalId: metalId ?? this.metalId,
      metalName: metalName ?? this.metalName,
      metalUnit: metalUnit ?? this.metalUnit,
      weightPerUnit: weightPerUnit ?? this.weightPerUnit,
      pricePerUnit: pricePerUnit ?? this.pricePerUnit,
      unit: unit ?? this.unit,
      quantity: quantity ?? this.quantity,
      pieceLengthMeters: pieceLengthMeters ?? this.pieceLengthMeters,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'metalId': metalId,
      'metalName': metalName,
      'metalUnit': metalUnit.name,
      'weightPerUnit': weightPerUnit,
      'pricePerUnit': pricePerUnit,
      'unit': unit.name,
      'quantity': quantity,
      'pieceLengthMeters': pieceLengthMeters,
    };
  }

  factory EstimateMetalLine.fromJson(Map<String, dynamic> json) {
    final unit = QuantityUnit.fromName(json['unit'] as String?);
    final rawMetalUnit = json['metalUnit'] as String?;
    final metalUnit = rawMetalUnit != null
        ? MetalUnit.fromName(rawMetalUnit)
        : (unit == QuantityUnit.squareMeters
            ? MetalUnit.squareMeter
            : MetalUnit.meter);

    return EstimateMetalLine(
      id: (json['id'] as String?) ?? '',
      metalId: (json['metalId'] as String?) ?? '',
      metalName: (json['metalName'] as String?) ?? '',
      metalUnit: metalUnit,
      weightPerUnit: (json['weightPerUnit'] as num?)?.toDouble() ??
          (json['weightKgPerMeter'] as num?)?.toDouble() ??
          0.0,
      pricePerUnit: (json['pricePerUnit'] as num?)?.toDouble() ??
          (json['priceEurPerMeter'] as num?)?.toDouble() ??
          0.0,
      unit: unit,
      quantity: (json['quantity'] as num?)?.toDouble() ?? 0.0,
      pieceLengthMeters:
          (json['pieceLengthMeters'] as num?)?.toDouble() ?? 6.0,
    );
  }
}

class Estimate {
  const Estimate({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.updatedAt,
    required this.metals,
    this.wastePercent = 10.0,
    this.galvanizingEnabled = false,
    this.galvanizingPricePerKg = 1.50,
    this.paintPrimerCost = 0.0,
    this.weldingConsumablesCost = 0.0,
    this.weldingConsumablesEnabled = true,
    this.weldingCostMode = WeldingCostMode.fixedEur,
    this.weldingPercent = 5.0,
    this.laborCost = 0.0,
    this.cutParts = const [],
    this.ornamentSpecs = const [],
    this.cuttingSettings = const EstimateCuttingSettings(),
    this.aiVisualizationPath,
    this.blueprintImagePath,
    this.imageBase64,
    this.blueprintBase64,
  });

  final String id;
  final String title;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<EstimateMetalLine> metals;
  final double wastePercent;
  final bool galvanizingEnabled;
  final double galvanizingPricePerKg;
  final double paintPrimerCost;
  final double weldingConsumablesCost;
  final bool weldingConsumablesEnabled;
  final WeldingCostMode weldingCostMode;
  final double weldingPercent;
  final double laborCost;
  final List<CutPartSpec> cutParts;
  final List<EstimateOrnamentSpec> ornamentSpecs;
  final EstimateCuttingSettings cuttingSettings;
  final String? aiVisualizationPath;
  final String? blueprintImagePath;
  final String? imageBase64;
  final String? blueprintBase64;

  Estimate copyWith({
    String? id,
    String? title,
    DateTime? createdAt,
    DateTime? updatedAt,
    List<EstimateMetalLine>? metals,
    double? wastePercent,
    bool? galvanizingEnabled,
    double? galvanizingPricePerKg,
    double? paintPrimerCost,
    double? weldingConsumablesCost,
    bool? weldingConsumablesEnabled,
    WeldingCostMode? weldingCostMode,
    double? weldingPercent,
    double? laborCost,
    List<CutPartSpec>? cutParts,
    List<EstimateOrnamentSpec>? ornamentSpecs,
    EstimateCuttingSettings? cuttingSettings,
    String? aiVisualizationPath,
    String? blueprintImagePath,
    String? imageBase64,
    String? blueprintBase64,
  }) {
    return Estimate(
      id: id ?? this.id,
      title: title ?? this.title,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      metals: metals ?? this.metals,
      wastePercent: wastePercent ?? this.wastePercent,
      galvanizingEnabled: galvanizingEnabled ?? this.galvanizingEnabled,
      galvanizingPricePerKg:
          galvanizingPricePerKg ?? this.galvanizingPricePerKg,
      paintPrimerCost: paintPrimerCost ?? this.paintPrimerCost,
      weldingConsumablesCost:
          weldingConsumablesCost ?? this.weldingConsumablesCost,
      weldingConsumablesEnabled:
          weldingConsumablesEnabled ?? this.weldingConsumablesEnabled,
      weldingCostMode: weldingCostMode ?? this.weldingCostMode,
      weldingPercent: weldingPercent ?? this.weldingPercent,
      laborCost: laborCost ?? this.laborCost,
      cutParts: cutParts ?? this.cutParts,
      ornamentSpecs: ornamentSpecs ?? this.ornamentSpecs,
      cuttingSettings: cuttingSettings ?? this.cuttingSettings,
      aiVisualizationPath: aiVisualizationPath ?? this.aiVisualizationPath,
      blueprintImagePath: blueprintImagePath ?? this.blueprintImagePath,
      imageBase64: imageBase64 ?? this.imageBase64,
      blueprintBase64: blueprintBase64 ?? this.blueprintBase64,
    );
  }

  double get baseMetalWeightKg =>
      metals.fold(0.0, (sum, line) => sum + line.weightKg);

  double get baseMetalCostEur =>
      metals.fold(0.0, (sum, line) => sum + line.costEur);

  double get wasteFactor => (wastePercent < 0 ? 0.0 : wastePercent) / 100.0;

  double get wasteWeightKg => baseMetalWeightKg * wasteFactor;

  double get wasteCostEur => baseMetalCostEur * wasteFactor;

  double get totalWeightKg => baseMetalWeightKg + wasteWeightKg;

  double get totalMetalCostEur => baseMetalCostEur + wasteCostEur;

  double get galvanizingCostEur =>
      galvanizingEnabled ? totalWeightKg * galvanizingPricePerKg : 0.0;

  /// Effective welding & grinding consumables cost (discs, wire, gas):
  /// 0 when disabled, `% of metal cost` when in percent mode, or fixed €.
  double get effectiveWeldingConsumablesCostEur {
    if (!weldingConsumablesEnabled) {
      return 0.0;
    }
    if (weldingCostMode == WeldingCostMode.percentOfMetal) {
      final pct = weldingPercent.clamp(0.0, 100.0);
      return ((totalMetalCostEur * (pct / 100.0)) * 100).round() / 100.0;
    }
    return weldingConsumablesCost < 0 ? 0.0 : weldingConsumablesCost;
  }

  /// Client-facing manufacturing & labor cost for PDF proposals:
  /// welding consumables are folded here and never displayed as a separate line.
  double get clientManufacturingAndLaborCostEur =>
      laborCost + effectiveWeldingConsumablesCostEur;

  double get additionalCostsEur =>
      paintPrimerCost + effectiveWeldingConsumablesCostEur + laborCost;

  double get finalTotalEur =>
      totalMetalCostEur + galvanizingCostEur + additionalCostsEur;

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'metals': metals.map((line) => line.toJson()).toList(),
      'wastePercent': wastePercent,
      'galvanizingEnabled': galvanizingEnabled,
      'galvanizingPricePerKg': galvanizingPricePerKg,
      'paintPrimerCost': paintPrimerCost,
      'weldingConsumablesCost': weldingConsumablesCost,
      'weldingConsumablesEnabled': weldingConsumablesEnabled,
      'weldingCostMode': weldingCostMode.name,
      'weldingPercent': weldingPercent,
      'laborCost': laborCost,
      'cutParts': cutParts.map((p) => p.toJson()).toList(),
      'ornamentSpecs': ornamentSpecs.map((o) => o.toJson()).toList(),
      'cuttingSettings': cuttingSettings.toJson(),
      if (aiVisualizationPath != null)
        'aiVisualizationPath': aiVisualizationPath,
      if (blueprintImagePath != null) 'blueprintImagePath': blueprintImagePath,
      if (imageBase64 != null && imageBase64!.isNotEmpty)
        'imageBase64': imageBase64,
      if (blueprintBase64 != null && blueprintBase64!.isNotEmpty)
        'blueprintBase64': blueprintBase64,
    };
  }

  factory Estimate.fromJson(Map<String, dynamic> json) {
    final rawMetals = json['metals'] as List<dynamic>? ?? const [];
    final rawCutParts = json['cutParts'] as List<dynamic>? ?? const [];
    final rawOrnaments = json['ornamentSpecs'] as List<dynamic>? ?? const [];
    final now = DateTime.now();
    return Estimate(
      id: (json['id'] as String?) ?? '',
      title: (json['title'] as String?) ?? '',
      createdAt:
          DateTime.tryParse((json['createdAt'] as String?) ?? '') ?? now,
      updatedAt:
          DateTime.tryParse((json['updatedAt'] as String?) ?? '') ?? now,
      metals: rawMetals
          .whereType<Map<String, dynamic>>()
          .map(EstimateMetalLine.fromJson)
          .toList(),
      wastePercent: (json['wastePercent'] as num?)?.toDouble() ?? 10.0,
      galvanizingEnabled: (json['galvanizingEnabled'] as bool?) ?? false,
      galvanizingPricePerKg:
          (json['galvanizingPricePerKg'] as num?)?.toDouble() ?? 1.50,
      paintPrimerCost: (json['paintPrimerCost'] as num?)?.toDouble() ?? 0.0,
      weldingConsumablesCost:
          (json['weldingConsumablesCost'] as num?)?.toDouble() ?? 0.0,
      weldingConsumablesEnabled:
          (json['weldingConsumablesEnabled'] as bool?) ?? true,
      weldingCostMode: json['weldingCostMode'] != null
          ? WeldingCostMode.fromName(json['weldingCostMode'] as String?)
          : WeldingCostMode.fixedEur,
      weldingPercent: (json['weldingPercent'] as num?)?.toDouble() ?? 5.0,
      laborCost: (json['laborCost'] as num?)?.toDouble() ?? 0.0,
      cutParts: rawCutParts
          .whereType<Map<String, dynamic>>()
          .map(CutPartSpec.fromJson)
          .toList(),
      ornamentSpecs: rawOrnaments
          .whereType<Map<String, dynamic>>()
          .map(EstimateOrnamentSpec.fromJson)
          .toList(),
      cuttingSettings: EstimateCuttingSettings.fromJson(
        json['cuttingSettings'] as Map<String, dynamic>?,
      ),
      aiVisualizationPath: json['aiVisualizationPath'] as String?,
      blueprintImagePath: json['blueprintImagePath'] as String?,
      imageBase64: (json['imageBase64'] as String?)?.isNotEmpty == true
          ? json['imageBase64'] as String
          : null,
      blueprintBase64: (json['blueprintBase64'] as String?)?.isNotEmpty == true
          ? json['blueprintBase64'] as String
          : null,
    );
  }
}
