import 'package:flutter/material.dart';

enum MetalCategory {
  pipes,
  bars,
  flatsAndAngles,
  cantileverRails,
  sheets,
  forgedElements,
  hardware;

  String get label => switch (this) {
        MetalCategory.pipes => 'Vamzdžiai',
        MetalCategory.bars => 'Strypai',
        MetalCategory.flatsAndAngles => 'Juostos ir kampuočiai',
        MetalCategory.cantileverRails => 'Gembiniai profiliai',
        MetalCategory.sheets => 'Lakštai / skarda',
        MetalCategory.forgedElements => 'Kaltiniai elementai',
        MetalCategory.hardware => 'Furnitūra',
      };

  IconData get icon => switch (this) {
        MetalCategory.pipes => Icons.crop_landscape_rounded,
        MetalCategory.bars => Icons.square_rounded,
        MetalCategory.flatsAndAngles => Icons.architecture_rounded,
        MetalCategory.cantileverRails => Icons.linear_scale_rounded,
        MetalCategory.sheets => Icons.layers_outlined,
        MetalCategory.forgedElements => Icons.auto_awesome_outlined,
        MetalCategory.hardware => Icons.build_outlined,
      };

  static MetalCategory fromName(String? value) {
    for (final category in MetalCategory.values) {
      if (category.name == value) {
        return category;
      }
    }
    return MetalCategory.pipes;
  }
}

enum MetalUnit {
  meter,
  squareMeter,
  piece;

  String get shortLabel => switch (this) {
        MetalUnit.meter => 'm',
        MetalUnit.squareMeter => 'm²',
        MetalUnit.piece => 'vnt.',
      };

  String get weightUnitLabel => switch (this) {
        MetalUnit.meter => 'kg/m',
        MetalUnit.squareMeter => 'kg/m²',
        MetalUnit.piece => 'kg/vnt.',
      };

  String get priceUnitLabel => switch (this) {
        MetalUnit.meter => '€/m',
        MetalUnit.squareMeter => '€/m²',
        MetalUnit.piece => '€/vnt.',
      };

  static MetalUnit fromName(String? value) {
    for (final unit in MetalUnit.values) {
      if (unit.name == value) {
        return unit;
      }
    }
    return MetalUnit.meter;
  }
}

enum MetalPricingMode {
  perKg,
  fixed;

  String get label => switch (this) {
        MetalPricingMode.perKg => 'Pagal kg',
        MetalPricingMode.fixed => 'Fiksuota kaina',
      };

  static MetalPricingMode fromName(String? value) {
    if (value == MetalPricingMode.fixed.name) {
      return MetalPricingMode.fixed;
    }
    return MetalPricingMode.perKg;
  }
}

class MetalItem {
  const MetalItem({
    required this.id,
    required this.name,
    required this.category,
    required this.unit,
    required this.weightPerUnit,
    required this.pricingMode,
    this.customPricePerKg,
    this.fixedUnitPrice = 0.0,
    this.standardLengthMeters = 6.0,
  });

  final String id;
  final String name;
  final MetalCategory category;
  final MetalUnit unit;
  final double weightPerUnit;
  final MetalPricingMode pricingMode;
  final double? customPricePerKg;
  final double fixedUnitPrice;
  final double standardLengthMeters;

  IconData get icon => category.icon;

  double effectiveUnitPrice(double basePricePerKg) {
    if (pricingMode == MetalPricingMode.perKg) {
      final rate = customPricePerKg ?? basePricePerKg;
      return weightPerUnit * rate;
    }
    return fixedUnitPrice;
  }

  double effectivePricePerKg(double basePricePerKg) {
    if (pricingMode == MetalPricingMode.perKg) {
      return customPricePerKg ?? basePricePerKg;
    }
    if (weightPerUnit <= 0) {
      return 0.0;
    }
    return fixedUnitPrice / weightPerUnit;
  }

  MetalItem copyWith({
    String? id,
    String? name,
    MetalCategory? category,
    MetalUnit? unit,
    double? weightPerUnit,
    MetalPricingMode? pricingMode,
    double? customPricePerKg,
    bool clearCustomPricePerKg = false,
    double? fixedUnitPrice,
    double? standardLengthMeters,
  }) {
    return MetalItem(
      id: id ?? this.id,
      name: name ?? this.name,
      category: category ?? this.category,
      unit: unit ?? this.unit,
      weightPerUnit: weightPerUnit ?? this.weightPerUnit,
      pricingMode: pricingMode ?? this.pricingMode,
      customPricePerKg: clearCustomPricePerKg
          ? null
          : (customPricePerKg ?? this.customPricePerKg),
      fixedUnitPrice: fixedUnitPrice ?? this.fixedUnitPrice,
      standardLengthMeters: standardLengthMeters ?? this.standardLengthMeters,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'category': category.name,
      'unit': unit.name,
      'weightPerUnit': weightPerUnit,
      'pricingMode': pricingMode.name,
      'customPricePerKg': customPricePerKg,
      'fixedUnitPrice': fixedUnitPrice,
      'standardLengthMeters': standardLengthMeters,
    };
  }

  factory MetalItem.fromJson(Map<String, dynamic> json) {
    return MetalItem(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      category: MetalCategory.fromName(json['category'] as String?),
      unit: MetalUnit.fromName(json['unit'] as String?),
      weightPerUnit: (json['weightPerUnit'] as num?)?.toDouble() ??
          (json['weightKgPerMeter'] as num?)?.toDouble() ??
          0.0,
      pricingMode: MetalPricingMode.fromName(json['pricingMode'] as String?),
      customPricePerKg: (json['customPricePerKg'] as num?)?.toDouble(),
      fixedUnitPrice: (json['fixedUnitPrice'] as num?)?.toDouble() ??
          (json['priceEurPerMeter'] as num?)?.toDouble() ??
          0.0,
      standardLengthMeters:
          (json['standardLengthMeters'] as num?)?.toDouble() ?? 6.0,
    );
  }
}
