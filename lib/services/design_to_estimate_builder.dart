import '../models/design_config.dart';
import '../models/estimate.dart';
import '../models/metal_item.dart';
import '../models/ornament.dart';
import '../models/placed_metal.dart';
import '../services/metals_store.dart';

class GroupedPlacedMetal {
  const GroupedPlacedMetal({
    required this.metalId,
    required this.metalName,
    required this.pieceCount,
    required this.totalLengthMeters,
  });

  final String metalId;
  final String metalName;
  final int pieceCount;
  final double totalLengthMeters;
}

class DesignToEstimateBuilder {
  DesignToEstimateBuilder._();

  static String buildTitle(DesignConfig config) {
    if (config.template.isBlankSheet) {
      return config.template.estimateBaseTitle;
    }
    final w = config.widthMeters.toStringAsFixed(1);
    final h = config.heightMeters.toStringAsFixed(1);
    return '${config.template.estimateBaseTitle} $w x $h m';
  }

  static Map<OrnamentType, int> countOrnamentsByType(
    List<PlacedOrnament> ornaments,
  ) {
    final counts = <OrnamentType, int>{};
    for (final ornament in ornaments) {
      counts[ornament.type] = (counts[ornament.type] ?? 0) + 1;
    }
    return counts;
  }

  static List<GroupedPlacedMetal> groupPlacedMetals(
    List<PlacedMetal> placedMetals,
  ) {
    final map = <String, ({String name, int count, double length})>{};
    for (final segment in placedMetals) {
      final existing = map[segment.metalId];
      if (existing != null) {
        map[segment.metalId] = (
          name: existing.name,
          count: existing.count + 1,
          length: existing.length + segment.lengthMeters,
        );
      } else {
        map[segment.metalId] = (
          name: segment.metalName,
          count: 1,
          length: segment.lengthMeters,
        );
      }
    }
    return map.entries
        .map(
          (e) => GroupedPlacedMetal(
            metalId: e.key,
            metalName: e.value.name,
            pieceCount: e.value.count,
            totalLengthMeters: e.value.length,
          ),
        )
        .toList();
  }

  static double _round2(double value) => (value * 100).round() / 100.0;

  static Estimate buildEstimate({
    required DesignConfig config,
    required DesignSummary summary,
    required List<PlacedOrnament> ornaments,
    required MetalsStore store,
    MetalItem? frameMetal,
    MetalItem? barMetal,
    MetalItem? cantileverRailMetal,
    MetalItem? underArchStripMetal,
    bool includeSlidingRollers = false,
    List<PlacedMetal> placedMetals = const [],
  }) {
    final now = DateTime.now();
    final baseTs = now.microsecondsSinceEpoch;
    final lines = <EstimateMetalLine>[];
    int seq = 0;

    void addOrMergeMeterLine({
      required String metalId,
      required String metalName,
      required double weightPerUnit,
      required double pricePerUnit,
      required double meters,
      double standardLengthMeters = 6.0,
    }) {
      if (meters <= 0) {
        return;
      }
      final existingIndex = lines.indexWhere(
        (l) => l.metalId == metalId && l.unit == QuantityUnit.meters,
      );
      if (existingIndex >= 0) {
        final existing = lines[existingIndex];
        lines[existingIndex] = existing.copyWith(
          quantity: _round2(existing.quantity + meters),
        );
        return;
      }

      seq++;
      lines.add(
        EstimateMetalLine(
          id: 'line_${baseTs}_$seq',
          metalId: metalId,
          metalName: metalName,
          metalUnit: MetalUnit.meter,
          weightPerUnit: weightPerUnit,
          pricePerUnit: pricePerUnit,
          unit: QuantityUnit.meters,
          quantity: _round2(meters),
          pieceLengthMeters: standardLengthMeters,
        ),
      );
    }

    // 1-3. Template structural metals (skipped on blank sheet)
    if (!config.template.isBlankSheet) {
      if (frameMetal != null) {
        final frameMeters =
            config.template.isSlidingGate && cantileverRailMetal != null
                ? summary.frameTubeOnlyLengthMeters
                : summary.frameLengthMeters;
        addOrMergeMeterLine(
          metalId: frameMetal.id,
          metalName: frameMetal.name,
          weightPerUnit: frameMetal.weightPerUnit,
          pricePerUnit: store.unitPriceOf(frameMetal),
          meters: frameMeters,
          standardLengthMeters: frameMetal.standardLengthMeters,
        );
      }

      if (barMetal != null && summary.verticalBarsTotalLengthMeters > 0) {
        addOrMergeMeterLine(
          metalId: barMetal.id,
          metalName: barMetal.name,
          weightPerUnit: barMetal.weightPerUnit,
          pricePerUnit: store.unitPriceOf(barMetal),
          meters: summary.verticalBarsTotalLengthMeters,
          standardLengthMeters: barMetal.standardLengthMeters,
        );
      }

      if (config.template.isSlidingGate) {
        if (cantileverRailMetal != null &&
            summary.cantileverRailLengthMeters > 0) {
          addOrMergeMeterLine(
            metalId: cantileverRailMetal.id,
            metalName: cantileverRailMetal.name,
            weightPerUnit: cantileverRailMetal.weightPerUnit,
            pricePerUnit: store.unitPriceOf(cantileverRailMetal),
            meters: summary.cantileverRailLengthMeters,
            standardLengthMeters: cantileverRailMetal.standardLengthMeters,
          );
        }

        if (includeSlidingRollers) {
          final rollerKit = store.findById('hw_sliding_gate_rollers');
          seq++;
          lines.add(
            EstimateMetalLine(
              id: 'line_${baseTs}_$seq',
              metalId: rollerKit?.id ?? 'hw_sliding_gate_rollers',
              metalName:
                  rollerKit?.name ?? 'Slenkančių vartų ratukų komplektas',
              metalUnit: MetalUnit.piece,
              weightPerUnit: rollerKit?.weightPerUnit ?? 12.0,
              pricePerUnit:
                  rollerKit != null ? store.unitPriceOf(rollerKit) : 145.0,
              unit: QuantityUnit.pieces,
              quantity: 1.0,
            ),
          );
        }
      }

      if (config.hasUnderArchStrip && summary.underArchStripLengthMeters > 0) {
        final stripItem = underArchStripMetal ?? store.findById('flat_40x4');
        addOrMergeMeterLine(
          metalId: stripItem?.id ?? 'flat_40x4',
          metalName: stripItem?.name ?? 'Juosta 40x4',
          weightPerUnit: stripItem?.weightPerUnit ?? 1.26,
          pricePerUnit:
              stripItem != null ? store.unitPriceOf(stripItem) : 1.64,
          meters: summary.underArchStripLengthMeters,
          standardLengthMeters: stripItem?.standardLengthMeters ?? 6.0,
        );
      }
    }

    // 4. All custom placed metals from the canvas (grouped & merged by metalId!)
    final groupedPlaced = groupPlacedMetals(placedMetals);
    for (final group in groupedPlaced) {
      final catalogItem = store.findById(group.metalId);
      addOrMergeMeterLine(
        metalId: catalogItem?.id ?? group.metalId,
        metalName: catalogItem?.name ?? group.metalName,
        weightPerUnit: catalogItem?.weightPerUnit ?? 2.0,
        pricePerUnit: catalogItem != null ? store.unitPriceOf(catalogItem) : 3.0,
        meters: group.totalLengthMeters,
        standardLengthMeters: catalogItem?.standardLengthMeters ?? 6.0,
      );
    }

    // 5. All canvas ornaments grouped by OrnamentType
    final ornamentCounts = countOrnamentsByType(ornaments);
    for (final entry in ornamentCounts.entries) {
      final type = entry.key;
      final count = entry.value;
      if (count <= 0) {
        continue;
      }

      final catalogItem = store.findById(type.catalogMetalId);
      seq++;
      lines.add(
        EstimateMetalLine(
          id: 'line_${baseTs}_$seq',
          metalId: catalogItem?.id ?? type.catalogMetalId,
          metalName: catalogItem?.name ?? type.label,
          metalUnit: MetalUnit.piece,
          weightPerUnit: catalogItem?.weightPerUnit ?? type.fallbackWeightKg,
          pricePerUnit: catalogItem != null
              ? store.unitPriceOf(catalogItem)
              : type.fallbackPriceEur,
          unit: QuantityUnit.pieces,
          quantity: count.toDouble(),
        ),
      );
    }

    return Estimate(
      id: 'est_$baseTs',
      title: buildTitle(config),
      createdAt: now,
      updatedAt: now,
      metals: lines,
      wastePercent: 10.0,
    );
  }
}
