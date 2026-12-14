enum QuantityUnit {
  meters,
  pieces;

  String get label => switch (this) {
        QuantityUnit.meters => 'Metrais (m)',
        QuantityUnit.pieces => 'Vienetais (vnt.)',
      };

  String get shortLabel => switch (this) {
        QuantityUnit.meters => 'm',
        QuantityUnit.pieces => 'vnt.',
      };

  static QuantityUnit fromName(String? value) {
    if (value == QuantityUnit.pieces.name) {
      return QuantityUnit.pieces;
    }
    return QuantityUnit.meters;
  }
}

class EstimateMetalLine {
  const EstimateMetalLine({
    required this.id,
    required this.metalId,
    required this.metalName,
    required this.weightKgPerMeter,
    required this.priceEurPerMeter,
    required this.unit,
    required this.quantity,
    this.pieceLengthMeters = 6.0,
  });

  final String id;
  final String metalId;
  final String metalName;
  final double weightKgPerMeter;
  final double priceEurPerMeter;
  final QuantityUnit unit;
  final double quantity;
  final double pieceLengthMeters;

  double get totalMeters =>
      unit == QuantityUnit.meters ? quantity : quantity * pieceLengthMeters;

  double get weightKg => totalMeters * weightKgPerMeter;

  double get costEur => totalMeters * priceEurPerMeter;

  EstimateMetalLine copyWith({
    String? id,
    String? metalId,
    String? metalName,
    double? weightKgPerMeter,
    double? priceEurPerMeter,
    QuantityUnit? unit,
    double? quantity,
    double? pieceLengthMeters,
  }) {
    return EstimateMetalLine(
      id: id ?? this.id,
      metalId: metalId ?? this.metalId,
      metalName: metalName ?? this.metalName,
      weightKgPerMeter: weightKgPerMeter ?? this.weightKgPerMeter,
      priceEurPerMeter: priceEurPerMeter ?? this.priceEurPerMeter,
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
      'weightKgPerMeter': weightKgPerMeter,
      'priceEurPerMeter': priceEurPerMeter,
      'unit': unit.name,
      'quantity': quantity,
      'pieceLengthMeters': pieceLengthMeters,
    };
  }

  factory EstimateMetalLine.fromJson(Map<String, dynamic> json) {
    return EstimateMetalLine(
      id: (json['id'] as String?) ?? '',
      metalId: (json['metalId'] as String?) ?? '',
      metalName: (json['metalName'] as String?) ?? '',
      weightKgPerMeter: (json['weightKgPerMeter'] as num?)?.toDouble() ?? 0.0,
      priceEurPerMeter: (json['priceEurPerMeter'] as num?)?.toDouble() ?? 0.0,
      unit: QuantityUnit.fromName(json['unit'] as String?),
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
    this.laborCost = 0.0,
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
  final double laborCost;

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

  double get additionalCostsEur =>
      paintPrimerCost + weldingConsumablesCost + laborCost;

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
      'laborCost': laborCost,
    };
  }

  factory Estimate.fromJson(Map<String, dynamic> json) {
    final rawMetals = json['metals'] as List<dynamic>? ?? const [];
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
      laborCost: (json['laborCost'] as num?)?.toDouble() ?? 0.0,
    );
  }
}
