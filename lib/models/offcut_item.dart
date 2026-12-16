/// A reusable leftover metal offcut stored in the blacksmith's "Atraižų sandėliukas".
class OffcutItem {
  const OffcutItem({
    required this.id,
    required this.metalId,
    required this.metalName,
    required this.lengthMeters,
    required this.createdAt,
    this.quantity = 1,
  });

  final String id;
  final String metalId;
  final String metalName;
  final double lengthMeters;
  final int quantity;
  final DateTime createdAt;

  double get lengthMm => lengthMeters * 1000.0;

  double get totalLengthMeters => lengthMeters * quantity;

  OffcutItem copyWith({
    String? id,
    String? metalId,
    String? metalName,
    double? lengthMeters,
    int? quantity,
    DateTime? createdAt,
  }) {
    return OffcutItem(
      id: id ?? this.id,
      metalId: metalId ?? this.metalId,
      metalName: metalName ?? this.metalName,
      lengthMeters: lengthMeters ?? this.lengthMeters,
      quantity: quantity ?? this.quantity,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'metalId': metalId,
      'metalName': metalName,
      'lengthMeters': lengthMeters,
      'quantity': quantity,
      'createdAt': createdAt.toIso8601String(),
    };
  }

  factory OffcutItem.fromJson(Map<String, dynamic> json) {
    return OffcutItem(
      id: (json['id'] as String?) ?? '',
      metalId: (json['metalId'] as String?) ?? '',
      metalName: (json['metalName'] as String?) ?? 'Metalas',
      lengthMeters: ((json['lengthMeters'] as num?)?.toDouble() ?? 0.0)
          .clamp(0.01, 24.0),
      quantity: ((json['quantity'] as num?)?.toInt() ?? 1).clamp(1, 999),
      createdAt: DateTime.tryParse((json['createdAt'] as String?) ?? '') ??
          DateTime.now(),
    );
  }
}
