import '../models/design_config.dart';
import '../models/estimate.dart';
import '../models/metal_item.dart';
import '../models/ornament.dart';
import '../services/metals_store.dart';

class DesignToEstimateBuilder {
  DesignToEstimateBuilder._();

  static String buildTitle(DesignConfig config) {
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

  static double _round2(double value) => (value * 100).round() / 100.0;

  static Estimate buildEstimate({
    required DesignConfig config,
    required DesignSummary summary,
    required List<PlacedOrnament> ornaments,
    required MetalsStore store,
    required MetalItem frameMetal,
    required MetalItem barMetal,
    MetalItem? cantileverRailMetal,
    bool includeSlidingRollers = false,
  }) {
    final now = DateTime.now();
    final baseTs = now.microsecondsSinceEpoch;
    final lines = <EstimateMetalLine>[];
    int seq = 0;

    EstimateMetalLine makeLine({
      required String metalId,
      required String metalName,
      required MetalUnit metalUnit,
      required double weightPerUnit,
      required double pricePerUnit,
      required QuantityUnit unit,
      required double quantity,
      double pieceLengthMeters = 6.0,
    }) {
      seq++;
      return EstimateMetalLine(
        id: 'line_${baseTs}_$seq',
        metalId: metalId,
        metalName: metalName,
        metalUnit: metalUnit,
        weightPerUnit: weightPerUnit,
        pricePerUnit: pricePerUnit,
        unit: unit,
        quantity: quantity,
        pieceLengthMeters: pieceLengthMeters,
      );
    }

    // 1. Frame tube length (for sliding gate, excludes bottom C-rail to avoid double counting)
    final frameMeters = _round2(
      config.template.isSlidingGate && cantileverRailMetal != null
          ? summary.frameTubeOnlyLengthMeters
          : summary.frameLengthMeters,
    );
    if (frameMeters > 0) {
      lines.add(
        makeLine(
          metalId: frameMetal.id,
          metalName: frameMetal.name,
          metalUnit: frameMetal.unit,
          weightPerUnit: frameMetal.weightPerUnit,
          pricePerUnit: store.unitPriceOf(frameMetal),
          unit: QuantityUnit.meters,
          quantity: frameMeters,
          pieceLengthMeters: frameMetal.standardLengthMeters,
        ),
      );
    }

    // 2. Vertical bars total length
    final barsMeters = _round2(summary.verticalBarsTotalLengthMeters);
    if (barsMeters > 0) {
      lines.add(
        makeLine(
          metalId: barMetal.id,
          metalName: barMetal.name,
          metalUnit: barMetal.unit,
          weightPerUnit: barMetal.weightPerUnit,
          pricePerUnit: store.unitPriceOf(barMetal),
          unit: QuantityUnit.meters,
          quantity: barsMeters,
          pieceLengthMeters: barMetal.standardLengthMeters,
        ),
      );
    }

    // 3. Sliding gate cantilever C-rail (opening + tail) & optional roller kit (1 vnt.)
    if (config.template.isSlidingGate) {
      final railMeters = _round2(summary.cantileverRailLengthMeters);
      if (cantileverRailMetal != null && railMeters > 0) {
        lines.add(
          makeLine(
            metalId: cantileverRailMetal.id,
            metalName: cantileverRailMetal.name,
            metalUnit: cantileverRailMetal.unit,
            weightPerUnit: cantileverRailMetal.weightPerUnit,
            pricePerUnit: store.unitPriceOf(cantileverRailMetal),
            unit: QuantityUnit.meters,
            quantity: railMeters,
            pieceLengthMeters: cantileverRailMetal.standardLengthMeters,
          ),
        );
      }

      if (includeSlidingRollers) {
        final rollerKit = store.findById('hw_sliding_gate_rollers');
        lines.add(
          makeLine(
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

    // 4. All canvas ornaments grouped by OrnamentType and linked to Metalai catalog
    final ornamentCounts = countOrnamentsByType(ornaments);
    for (final entry in ornamentCounts.entries) {
      final type = entry.key;
      final count = entry.value;
      if (count <= 0) {
        continue;
      }

      final catalogItem = store.findById(type.catalogMetalId);
      lines.add(
        makeLine(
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
