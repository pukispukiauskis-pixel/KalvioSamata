import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

class MetalItem {
  const MetalItem({
    required this.name,
    required this.category,
    required this.weightKgPerMeter,
    required this.priceEurPerMeter,
    required this.icon,
  });

  final String name;
  final String category;
  final double weightKgPerMeter;
  final double priceEurPerMeter;
  final IconData icon;
}

class MetalaiScreen extends StatelessWidget {
  const MetalaiScreen({super.key});

  static const List<MetalItem> _sampleMetals = [
    MetalItem(
      name: '60x40x2 vamzdis',
      category: 'Stačiakampis profilinis vamzdis',
      weightKgPerMeter: 2.96,
      priceEurPerMeter: 4.80,
      icon: Icons.crop_landscape_rounded,
    ),
    MetalItem(
      name: '40x40x2 vamzdis',
      category: 'Kvadratinis profilinis vamzdis',
      weightKgPerMeter: 2.33,
      priceEurPerMeter: 3.70,
      icon: Icons.crop_square_rounded,
    ),
    MetalItem(
      name: '12x12 pilnaviduris strypas',
      category: 'Pilnaviduris kvadratinis plienas',
      weightKgPerMeter: 1.13,
      priceEurPerMeter: 2.20,
      icon: Icons.square_rounded,
    ),
  ];

  String _formatDecimal(double value) {
    return value.toStringAsFixed(2).replaceAll('.', ',');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Metalai'),
      ),
      body: SafeArea(
        child: ListView.separated(
          padding: const EdgeInsets.all(20),
          itemCount: _sampleMetals.length + 1,
          separatorBuilder: (context, index) => const SizedBox(height: 14),
          itemBuilder: (context, index) {
            if (index == 0) {
              return const Padding(
                padding: EdgeInsets.only(bottom: 4),
                child: Text(
                  'Pavyzdinis metalų katalogas su svoriu ir kaina už metrą.',
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                  ),
                ),
              );
            }

            final metal = _sampleMetals[index - 1];
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: AppColors.accentSoft,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            metal.icon,
                            color: AppColors.accent,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                metal.name,
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                metal.category,
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: _MetricTile(
                            label: 'Svoris',
                            value: '${_formatDecimal(metal.weightKgPerMeter)} kg/m',
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _MetricTile(
                            label: 'Kaina',
                            value: '${_formatDecimal(metal.priceEurPerMeter)} €/m',
                            highlight: true,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  final String label;
  final String value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: highlight ? AppColors.accentSoft : AppColors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: highlight ? AppColors.accent : AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
