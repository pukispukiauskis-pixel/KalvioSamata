import 'package:flutter/material.dart';

class MetalItem {
  const MetalItem({
    required this.id,
    required this.name,
    required this.category,
    required this.weightKgPerMeter,
    required this.priceEurPerMeter,
    required this.icon,
    this.standardLengthMeters = 6.0,
  });

  final String id;
  final String name;
  final String category;
  final double weightKgPerMeter;
  final double priceEurPerMeter;
  final IconData icon;
  final double standardLengthMeters;
}
