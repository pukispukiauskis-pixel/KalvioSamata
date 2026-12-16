/// A single component inside a reusable hardware kit ("Furnitūros komplektas").
class HardwareKitItem {
  const HardwareKitItem({
    required this.id,
    required this.name,
    required this.quantity,
    required this.unitLabel,
    required this.unitPriceEur,
    this.weightPerUnitKg = 0.5,
  });

  final String id;
  final String name;
  final double quantity;
  final String unitLabel;
  final double unitPriceEur;
  final double weightPerUnitKg;

  double get totalPriceEur => quantity * unitPriceEur;

  double get totalWeightKg => quantity * weightPerUnitKg;

  HardwareKitItem copyWith({
    String? id,
    String? name,
    double? quantity,
    String? unitLabel,
    double? unitPriceEur,
    double? weightPerUnitKg,
  }) {
    return HardwareKitItem(
      id: id ?? this.id,
      name: name ?? this.name,
      quantity: quantity ?? this.quantity,
      unitLabel: unitLabel ?? this.unitLabel,
      unitPriceEur: unitPriceEur ?? this.unitPriceEur,
      weightPerUnitKg: weightPerUnitKg ?? this.weightPerUnitKg,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'quantity': quantity,
      'unitLabel': unitLabel,
      'unitPriceEur': unitPriceEur,
      'weightPerUnitKg': weightPerUnitKg,
    };
  }

  factory HardwareKitItem.fromJson(Map<String, dynamic> json) {
    return HardwareKitItem(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? 'Detalė',
      quantity: ((json['quantity'] as num?)?.toDouble() ?? 1.0).clamp(0.1, 999),
      unitLabel: (json['unitLabel'] as String?) ?? 'vnt.',
      unitPriceEur:
          ((json['unitPriceEur'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 99999),
      weightPerUnitKg: ((json['weightPerUnitKg'] as num?)?.toDouble() ?? 0.5)
          .clamp(0.0, 999),
    );
  }
}

/// Reusable hardware kit template (e.g., Double gate kit, Wicket kit, Sliding gate kit).
class HardwareKit {
  const HardwareKit({
    required this.id,
    required this.name,
    required this.items,
  });

  final String id;
  final String name;
  final List<HardwareKitItem> items;

  double get totalPriceEur =>
      items.fold<double>(0.0, (sum, item) => sum + item.totalPriceEur);

  double get totalWeightKg =>
      items.fold<double>(0.0, (sum, item) => sum + item.totalWeightKg);

  HardwareKit copyWith({
    String? id,
    String? name,
    List<HardwareKitItem>? items,
  }) {
    return HardwareKit(
      id: id ?? this.id,
      name: name ?? this.name,
      items: items ?? this.items,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'items': items.map((item) => item.toJson()).toList(),
    };
  }

  factory HardwareKit.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'] as List<dynamic>? ?? const [];
    return HardwareKit(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? 'Furnitūros komplektas',
      items: rawItems
          .whereType<Map<String, dynamic>>()
          .map(HardwareKitItem.fromJson)
          .toList(),
    );
  }
}
