import 'dart:math' as math;

import '../models/cutting_plan.dart';
import '../models/design_config.dart';
import '../models/estimate.dart';
import '../models/metal_item.dart';
import '../models/ornament.dart';
import '../models/placed_metal.dart';
import '../services/metals_store.dart';
import '../services/settings_service.dart';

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
    final cutParts = <CutPartSpec>[];
    final ornamentSpecs = <EstimateOrnamentSpec>[];
    int seq = 0;
    int cutSeq = 0;

    void addCutPart({
      required String metalId,
      required String metalName,
      required double lengthMeters,
      required String label,
      required CutPartCategory category,
      int quantity = 1,
      CutPartRole role = CutPartRole.none,
      double archRiseFactor = 1.0,
    }) {
      final rounded = (lengthMeters * 1000).round() / 1000.0;
      if (rounded <= 0.005 || quantity <= 0) {
        return;
      }
      cutSeq++;
      cutParts.add(
        CutPartSpec(
          id: 'cut_${baseTs}_$cutSeq',
          metalId: metalId,
          metalName: metalName,
          lengthMeters: rounded,
          label: label,
          quantity: quantity,
          category: category,
          role: role,
          archRiseFactor: archRiseFactor,
        ),
      );
    }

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

        final rawLeafSpan = config.template.hasTwoLeaves
            ? math.max(0.2, (config.widthMeters - DesignConfig.doubleGateCenterGapMeters) / 2.0)
            : math.max(0.2, config.widthMeters);

        for (final seg in summary.frameSegments) {
          final lowerLabel = seg.label.toLowerCase();
          CutPartRole segRole = CutPartRole.none;
          double riseFactor = 1.0;
          String cleanLabel = seg.label;

          if (lowerLabel.contains('apačia')) {
            segRole = CutPartRole.frameHorizontal;
          } else if (lowerLabel.contains('viršus')) {
            if (config.isTopCurved) {
              segRole = CutPartRole.arch;
              riseFactor =
                  math.max(1.0, seg.lengthMeters / rawLeafSpan);
              cleanLabel = lowerLabel.contains('kairė')
                  ? 'Viršutinė arka (kairė)'
                  : lowerLabel.contains('dešinė')
                      ? 'Viršutinė arka (dešinė)'
                      : 'Viršutinė arka';
            } else {
              segRole = CutPartRole.frameHorizontal;
            }
          } else if (lowerLabel.contains('atsvaros')) {
            segRole = CutPartRole.none;
          } else if (lowerLabel.contains('kraštas') ||
              lowerLabel.contains('statramstis')) {
            segRole = CutPartRole.frameVertical;
            if (lowerLabel.contains('kairys')) {
              cleanLabel = 'Rėmo šonas (kairė)';
            } else if (lowerLabel.contains('dešinys')) {
              cleanLabel = 'Rėmo šonas (dešinė)';
            }
          }

          addCutPart(
            metalId: frameMetal.id,
            metalName: frameMetal.name,
            lengthMeters: seg.lengthMeters,
            label: cleanLabel,
            category: CutPartCategory.frame,
            role: segRole,
            archRiseFactor: riseFactor,
          );
        }
        if (config.template.isSlidingGate &&
            cantileverRailMetal == null &&
            summary.cantileverRailLengthMeters > 0) {
          addCutPart(
            metalId: frameMetal.id,
            metalName: frameMetal.name,
            lengthMeters: summary.cantileverRailLengthMeters,
            label: 'Apatinis bėgis',
            category: CutPartCategory.rail,
            role: CutPartRole.rail,
          );
        }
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

        for (int i = 0; i < summary.verticalBars.length; i++) {
          addCutPart(
            metalId: barMetal.id,
            metalName: barMetal.name,
            lengthMeters: summary.verticalBars[i].lengthMeters,
            label: 'Strypas #${i + 1}',
            category: CutPartCategory.verticalBar,
            role: CutPartRole.verticalBar,
          );
        }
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
          addCutPart(
            metalId: cantileverRailMetal.id,
            metalName: cantileverRailMetal.name,
            lengthMeters: summary.cantileverRailLengthMeters,
            label: 'Gembinis bėgis',
            category: CutPartCategory.rail,
            role: CutPartRole.rail,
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
        final stripId = stripItem?.id ?? 'flat_40x4';
        final stripName = stripItem?.name ?? 'Juosta 40x4';
        addOrMergeMeterLine(
          metalId: stripId,
          metalName: stripName,
          weightPerUnit: stripItem?.weightPerUnit ?? 1.26,
          pricePerUnit:
              stripItem != null ? store.unitPriceOf(stripItem) : 1.64,
          meters: summary.underArchStripLengthMeters,
          standardLengthMeters: stripItem?.standardLengthMeters ?? 6.0,
        );
        final straightStripSpan = config.template.hasTwoLeaves
            ? math.max(
                0.2,
                (config.widthMeters - DesignConfig.doubleGateCenterGapMeters) /
                        2.0 -
                    (2.0 * DesignConfig.frameProfileThicknessMeters),
              )
            : math.max(
                0.2,
                config.widthMeters -
                    (2.0 * DesignConfig.frameProfileThicknessMeters),
              );
        for (final seg in summary.underArchStripSegments) {
          final riseFactor =
              math.max(1.0, seg.lengthMeters / straightStripSpan);
          addCutPart(
            metalId: stripId,
            metalName: stripName,
            lengthMeters: seg.lengthMeters,
            label: seg.label.replaceFirst('Juosta', 'Skersinė juosta'),
            category: CutPartCategory.underArchStrip,
            role: CutPartRole.crossbar,
            archRiseFactor: riseFactor,
          );
        }
      }
    }

    // 4. All custom placed metals from the canvas (grouped for Estimate lines + exact individual cuts!)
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
    for (int i = 0; i < placedMetals.length; i++) {
      final pm = placedMetals[i];
      final catalogItem = store.findById(pm.metalId);
      addCutPart(
        metalId: catalogItem?.id ?? pm.metalId,
        metalName: catalogItem?.name ?? pm.metalName,
        lengthMeters: pm.lengthMeters,
        label: pm.isBent
            ? 'Pridėtas lankas #${i + 1}'
            : 'Pridėta detalė #${i + 1}',
        category: CutPartCategory.custom,
      );
    }

    // 5. All canvas ornaments grouped by OrnamentType (for Estimate lines) AND grouped by type+size for exact blank cutting specs
    final defaultForgedBar = store.findById('solid_bar_12x12') ??
        store.findById('flat_20x4') ??
        store.items.firstWhere(
          (i) => i.unit == MetalUnit.meter,
          orElse: () => store.items.first,
        );
    final groupedOrnaments = <String, ({OrnamentType type, double w, double h, int count})>{};
    for (final orn in ornaments) {
      final rw = (orn.widthMeters * 100).round() / 100.0;
      final rh = (orn.heightMeters * 100).round() / 100.0;
      final key = '${orn.type.name}_${rw}_$rh';
      final prev = groupedOrnaments[key];
      if (prev != null) {
        groupedOrnaments[key] = (
          type: prev.type,
          w: prev.w,
          h: prev.h,
          count: prev.count + 1,
        );
      } else {
        groupedOrnaments[key] = (type: orn.type, w: rw, h: rh, count: 1);
      }
    }
    int ornSeq = 0;
    for (final entry in groupedOrnaments.values) {
      ornSeq++;
      ornamentSpecs.add(
        EstimateOrnamentSpec(
          id: 'ospec_${baseTs}_$ornSeq',
          type: entry.type,
          widthMeters: entry.w,
          heightMeters: entry.h,
          quantity: entry.count,
          mode: OrnamentProductionMode.defaultFor(entry.type),
          forgedMetalId: defaultForgedBar.id,
          forgedMetalName: defaultForgedBar.name,
        ),
      );
    }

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

    final workshopDefaults = SettingsService.settingsNotifier.value;
    final inferredGateType = switch (config.template) {
      DesignTemplate.doubleGate => GateCuttingType.doubleGate,
      DesignTemplate.slidingGate => GateCuttingType.slidingGate,
      DesignTemplate.wicketGate ||
      DesignTemplate.fenceSegment ||
      DesignTemplate.balconyRailing =>
        GateCuttingType.wicketGate,
      DesignTemplate.blankSheet => null,
    };

    return Estimate(
      id: 'est_$baseTs',
      title: buildTitle(config),
      createdAt: now,
      updatedAt: now,
      metals: lines,
      wastePercent: 10.0,
      weldingConsumablesEnabled: true,
      weldingCostMode: workshopDefaults.defaultWeldingCostMode,
      weldingPercent: workshopDefaults.defaultWeldingPercent,
      weldingConsumablesCost:
          workshopDefaults.defaultWeldingCostMode == WeldingCostMode.fixedEur
              ? workshopDefaults.defaultWeldingFixedEur
              : 0.0,
      cutParts: cutParts,
      ornamentSpecs: ornamentSpecs,
      cuttingSettings: EstimateCuttingSettings(
        gateType: inferredGateType,
        jointType: workshopDefaults.defaultJointType,
        hingeGapMm: workshopDefaults.defaultHingeGapMm,
        centerGapMm: workshopDefaults.defaultCenterGapMm,
        openingWidthMeters:
            config.template.isBlankSheet ? null : config.widthMeters,
        openingHeightMeters:
            config.template.isBlankSheet ? null : config.heightMeters,
        tailLengthMeters:
            config.template.isSlidingGate ? config.tailLengthMeters : null,
      ),
    );
  }
}
