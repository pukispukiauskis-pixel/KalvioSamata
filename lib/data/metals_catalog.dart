import 'package:flutter/material.dart';

import '../models/metal_item.dart';

class MetalsCatalog {
  static const List<MetalItem> items = [
    MetalItem(
      id: 'pipe_60x40x2',
      name: '60x40x2 vamzdis',
      category: 'Stačiakampis profilinis vamzdis',
      weightKgPerMeter: 2.96,
      priceEurPerMeter: 4.80,
      icon: Icons.crop_landscape_rounded,
      standardLengthMeters: 6.0,
    ),
    MetalItem(
      id: 'pipe_40x40x2',
      name: '40x40x2 vamzdis',
      category: 'Kvadratinis profilinis vamzdis',
      weightKgPerMeter: 2.33,
      priceEurPerMeter: 3.70,
      icon: Icons.crop_square_rounded,
      standardLengthMeters: 6.0,
    ),
    MetalItem(
      id: 'solid_bar_12x12',
      name: '12x12 pilnaviduris strypas',
      category: 'Pilnaviduris kvadratinis plienas',
      weightKgPerMeter: 1.13,
      priceEurPerMeter: 2.20,
      icon: Icons.square_rounded,
      standardLengthMeters: 6.0,
    ),
  ];

  static MetalItem? findById(String id) {
    for (final item in items) {
      if (item.id == id) {
        return item;
      }
    }
    return null;
  }
}
