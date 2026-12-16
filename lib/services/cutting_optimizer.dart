import 'dart:math' as math;

import '../models/cutting_plan.dart';
import '../models/estimate.dart';
import '../models/metal_item.dart';
import '../models/offcut_item.dart';
import '../models/ornament.dart';
import '../utils/formatters.dart';
import 'metals_store.dart';
import 'offcuts_store.dart';
import 'workshop_calculators.dart';

class PlacedCutPiece {
  const PlacedCutPiece({
    required this.label,
    required this.lengthMeters,
    required this.category,
    this.requiresSplice = false,
    this.originalTotalLengthMeters,
  });

  final String label;
  final double lengthMeters;
  final CutPartCategory category;
  final bool requiresSplice;
  final double? originalTotalLengthMeters;
}

class StockBarPlan {
  const StockBarPlan({
    required this.barIndex,
    required this.barKey,
    required this.stockLengthMeters,
    required this.cuts,
    required this.usefulMeters,
    required this.kerfMeters,
    required this.remainderMeters,
    required this.hasSplicedPiece,
    this.isWarehouseOffcut = false,
    this.sourceOffcutId,
  });

  final int barIndex;
  final String barKey;
  final double stockLengthMeters;
  final List<PlacedCutPiece> cuts;
  final double usefulMeters;
  final double kerfMeters;
  final double remainderMeters;
  final bool hasSplicedPiece;
  final bool isWarehouseOffcut;
  final String? sourceOffcutId;
}

class ProfileCuttingPlan {
  const ProfileCuttingPlan({
    required this.metalId,
    required this.metalName,
    required this.stockLengthMeters,
    required this.bars,
    required this.totalUsefulMeters,
    required this.totalKerfMeters,
    required this.totalWasteMeters,
    required this.wastePercent,
    required this.unitPricePerMeter,
    required this.totalPurchaseCostEur,
    required this.hasSplicedParts,
    required this.splicedPartLabels,
    this.newBarsToBuy,
    this.warehouseOffcutsUsed = 0,
  });

  final String metalId;
  final String metalName;
  final double stockLengthMeters;
  final List<StockBarPlan> bars;
  final double totalUsefulMeters;
  final double totalKerfMeters;
  final double totalWasteMeters;
  final double wastePercent;
  final double unitPricePerMeter;
  final double totalPurchaseCostEur;
  final bool hasSplicedParts;
  final List<String> splicedPartLabels;
  final int? newBarsToBuy;
  final int warehouseOffcutsUsed;

  /// Number of brand-new stock bars to buy (excludes reused warehouse offcuts).
  int get barsToBuy => newBarsToBuy ?? bars.length;

  /// Total length (m) of brand-new stock bars to buy.
  double get totalStockMeters => barsToBuy * stockLengthMeters;
}

class BoughtElementItem {
  const BoughtElementItem({
    required this.metalId,
    required this.name,
    required this.quantity,
    required this.unitLabel,
    required this.unitPriceEur,
  });

  final String metalId;
  final String name;
  final double quantity;
  final String unitLabel;
  final double unitPriceEur;

  double get totalCostEur => quantity * unitPriceEur;
}

class CuttingOptimizationResult {
  const CuttingOptimizationResult({
    required this.stockLengthMeters,
    required this.kerfMm,
    required this.profiles,
    required this.boughtElements,
    required this.totalStockMeters,
    required this.totalUsefulMeters,
    required this.totalWasteMeters,
    required this.overallWastePercent,
    required this.totalLinearPurchaseCostEur,
    required this.totalBoughtElementsCostEur,
    this.gateType = GateCuttingType.doubleGate,
    this.jointType = FrameJointType.butt90,
    this.hingeGapMm = 25.0,
    this.centerGapMm = 20.0,
    this.frameProfileWidthMm = 40.0,
    this.openingWidthMeters,
    this.openingHeightMeters,
    this.leafOuterWidthMm,
    this.leafDiagonalMm,
  });

  final double stockLengthMeters;
  final double kerfMm;
  final List<ProfileCuttingPlan> profiles;
  final List<BoughtElementItem> boughtElements;
  final double totalStockMeters;
  final double totalUsefulMeters;
  final double totalWasteMeters;
  final double overallWastePercent;
  final double totalLinearPurchaseCostEur;
  final double totalBoughtElementsCostEur;
  final GateCuttingType gateType;
  final FrameJointType jointType;
  final double hingeGapMm;
  final double centerGapMm;
  final double frameProfileWidthMm;
  final double? openingWidthMeters;
  final double? openingHeightMeters;
  final double? leafOuterWidthMm;

  /// Exact gate leaf diagonal in mm (`sqrt(leafWidthMm^2 + leafHeightMm^2)`) for squaring check.
  final double? leafDiagonalMm;

  double get totalPurchaseCostEur =>
      totalLinearPurchaseCostEur + totalBoughtElementsCostEur;

  int get totalBarsToBuy =>
      profiles.fold<int>(0, (sum, p) => sum + p.barsToBuy);

  int get totalWarehouseOffcutsUsed =>
      profiles.fold<int>(0, (sum, p) => sum + p.warehouseOffcutsUsed);
}

class _MutableBar {
  _MutableBar(
    this.stockLengthMeters, {
    this.isWarehouseOffcut = false,
    this.sourceOffcutId,
    this.offcutCopyIndex = 0,
  });

  final double stockLengthMeters;
  final bool isWarehouseOffcut;
  final String? sourceOffcutId;
  final int offcutCopyIndex;
  final List<PlacedCutPiece> cuts = [];
  double usedMeters = 0.0;
  double kerfMeters = 0.0;

  bool canFit(double pieceLength, double kerfM) {
    final extraKerf = cuts.isEmpty ? 0.0 : kerfM;
    return usedMeters + kerfMeters + extraKerf + pieceLength <=
        stockLengthMeters + 1e-6;
  }

  void add(PlacedCutPiece piece, double kerfM) {
    if (cuts.isNotEmpty) {
      kerfMeters += kerfM;
    }
    cuts.add(piece);
    usedMeters += piece.lengthMeters;
  }
}

class CuttingOptimizer {
  CuttingOptimizer._();

  /// Parses frame profile face width in millimeters from catalog metal names
  /// (e.g., `50x50x2` -> `50 mm`, `60x40x2` -> `40 mm`, `80x80x3` -> `80 mm`).
  static double extractProfileWidthMm(
    String metalName, {
    double fallbackMm = 40.0,
  }) {
    final match = RegExp(
      r'(\d+(?:[.,]\d+)?)\s*[x×]\s*(\d+(?:[.,]\d+)?)',
      caseSensitive: false,
    ).firstMatch(metalName);
    if (match != null) {
      final a = double.tryParse(match.group(1)!.replaceAll(',', '.'));
      final b = double.tryParse(match.group(2)!.replaceAll(',', '.'));
      if (a != null && b != null) {
        if (a >= 15.0 && b >= 15.0) {
          // For rectangular tubes (e.g. 60x40x2), the narrow face (40 mm) is the
          // standard front-elevation frame width; for square tubes (50x50x2), both match.
          return math.min(a, b);
        }
        if (a >= 10.0) {
          return a;
        }
      }
    }
    return fallbackMm;
  }

  /// Infers clear opening width & height (meters) from saved cutting settings or estimate title.
  static ({double? widthMeters, double? heightMeters}) inferOpeningDimensions(
    Estimate estimate,
  ) {
    double? w = estimate.cuttingSettings.openingWidthMeters;
    double? h = estimate.cuttingSettings.openingHeightMeters;
    if (w == null || h == null) {
      final match = RegExp(
        r'(\d+(?:[.,]\d+)?)\s*[x×]\s*(\d+(?:[.,]\d+)?)',
        caseSensitive: false,
      ).firstMatch(estimate.title);
      if (match != null) {
        final parsedW = double.tryParse(match.group(1)!.replaceAll(',', '.'));
        final parsedH = double.tryParse(match.group(2)!.replaceAll(',', '.'));
        if (w == null && parsedW != null && parsedW >= 0.4 && parsedW <= 15.0) {
          w = parsedW;
        }
        if (h == null && parsedH != null && parsedH >= 0.4 && parsedH <= 4.0) {
          h = parsedH;
        }
      }
    }
    return (widthMeters: w, heightMeters: h);
  }

  /// Exact leaf outer width (mm) from clear opening between columns (`Anga_mm`):
  /// - Dvivėriai: `(Anga_mm - 2 * Vyriai_mm - Vidurys_mm) / 2`
  /// - Varteliai: `Anga_mm - Vyriai_mm - Vidurys_mm`
  /// - Stumdomi: `Anga_mm`
  static double computeLeafOuterWidthMm({
    required double openingWidthMm,
    required GateCuttingType gateType,
    required double hingeGapMm,
    required double centerGapMm,
  }) {
    switch (gateType) {
      case GateCuttingType.doubleGate:
        return math.max(
          100.0,
          (openingWidthMm - (2.0 * hingeGapMm) - centerGapMm) / 2.0,
        );
      case GateCuttingType.wicketGate:
        return math.max(
          100.0,
          openingWidthMm - hingeGapMm - centerGapMm,
        );
      case GateCuttingType.slidingGate:
        return math.max(100.0, openingWidthMm);
    }
  }

  /// Detects the main frame profile width (mm) used in [estimate] & [cutParts].
  static double detectFrameProfileWidthMm({
    required Estimate estimate,
    required List<CutPartSpec> cutParts,
    required MetalsStore store,
  }) {
    for (final part in cutParts) {
      if (part.role == CutPartRole.frameHorizontal ||
          part.role == CutPartRole.frameVertical ||
          part.role == CutPartRole.arch ||
          part.category == CutPartCategory.frame) {
        final name = store.findById(part.metalId)?.name ?? part.metalName;
        return extractProfileWidthMm(name);
      }
    }
    for (final line in estimate.metals) {
      if (line.metalUnit == MetalUnit.meter) {
        final name = store.findById(line.metalId)?.name ?? line.metalName;
        final lower = name.toLowerCase();
        if (lower.contains('vamzd') || lower.contains('profil')) {
          return extractProfileWidthMm(name);
        }
      }
    }
    return 40.0;
  }

  /// Computes exact millimeter cut length (returned in meters, rounded to 0.001 m)
  /// for a structural [CutPartSpec] based on opening width, clearances, profile width,
  /// and 90° vs 45° welding joint.
  static double resolvePartLengthMeters({
    required CutPartSpec part,
    required GateCuttingType gateType,
    required FrameJointType jointType,
    required double hingeGapMm,
    required double centerGapMm,
    required double frameProfileWidthMm,
    double? openingWidthMeters,
    double? openingHeightMeters,
  }) {
    if (part.role == CutPartRole.none ||
        openingWidthMeters == null ||
        openingWidthMeters <= 0.05) {
      return part.lengthMeters;
    }

    final leafMm = computeLeafOuterWidthMm(
      openingWidthMm: openingWidthMeters * 1000.0,
      gateType: gateType,
      hingeGapMm: hingeGapMm,
      centerGapMm: centerGapMm,
    );
    final innerSpanMm = math.max(50.0, leafMm - (2.0 * frameProfileWidthMm));
    final factor = part.archRiseFactor.clamp(1.0, 1.8);

    double roundMm(double mm) => mm.round() / 1000.0;

    switch (part.role) {
      case CutPartRole.frameHorizontal:
        final mm = jointType == FrameJointType.butt90 ? innerSpanMm : leafMm;
        return roundMm(mm);
      case CutPartRole.arch:
        final baseMm =
            jointType == FrameJointType.butt90 ? innerSpanMm : leafMm;
        return roundMm(baseMm * factor);
      case CutPartRole.crossbar:
        // Internal crossbars sit between the vertical frame posts, so
        // 2 * frameProfileWidthMm is always subtracted for both 90° and 45°.
        return roundMm(innerSpanMm * factor);
      case CutPartRole.frameVertical:
        if (part.lengthMeters > 0.05) {
          return (part.lengthMeters * 1000).round() / 1000.0;
        }
        if (openingHeightMeters != null && openingHeightMeters > 0.05) {
          return (openingHeightMeters * 1000).round() / 1000.0;
        }
        return part.lengthMeters;
      case CutPartRole.verticalBar:
        if (part.lengthMeters > 0.05) {
          return (part.lengthMeters * 1000).round() / 1000.0;
        }
        if (openingHeightMeters != null && openingHeightMeters > 0.05) {
          final hMm = math.max(
            50.0,
            openingHeightMeters * 1000.0 - (2.0 * frameProfileWidthMm),
          );
          return roundMm(hMm);
        }
        return part.lengthMeters;
      case CutPartRole.rail:
      case CutPartRole.none:
        return part.lengthMeters;
    }
  }

  static OrnamentType? matchOrnamentType(String metalId, String metalName) {
    for (final t in OrnamentType.values) {
      if (t.catalogMetalId == metalId) {
        return t;
      }
    }
    final lower = metalName.toLowerCase();
    if (lower.contains('c-element')) return OrnamentType.cScroll;
    if (lower.contains('dvigub') && lower.contains('s')) {
      return OrnamentType.doubleSWave;
    }
    if (lower.contains('s-element')) return OrnamentType.sScroll;
    if (lower.contains('žied') ||
        lower.contains('zied') ||
        lower.contains('apskrit')) {
      return OrnamentType.circleRing;
    }
    if (lower.contains('rozet')) return OrnamentType.rosette;
    if (lower.contains('ietigal')) return OrnamentType.spearhead;
    if (lower.contains('krepš') ||
        lower.contains('kreps') ||
        lower.contains('kankor')) {
      return OrnamentType.basket;
    }
    if (lower.contains('lapel')) return OrnamentType.forgedLeaf;
    return null;
  }

  /// Extracts a sensible default cut chunk length (in meters) from an estimate's title
  /// (e.g. "Dvivėriai vartai 4.0 x 1.8 m" -> 1.8 m), falling back to 2.0 m.
  static double inferDefaultChunkMeters(
    String title, {
    required double stockLengthMeters,
  }) {
    final match = RegExp(
      r'(\d+(?:[.,]\d+)?)\s*[x×]\s*(\d+(?:[.,]\d+)?)',
      caseSensitive: false,
    ).firstMatch(title);
    double chunk = 2.0;
    if (match != null) {
      final h = double.tryParse(match.group(2)!.replaceAll(',', '.'));
      if (h != null && h >= 0.6 && h <= 2.5) {
        chunk = h;
      }
    }
    return math.min(chunk, math.max(0.5, stockLengthMeters - 0.05));
  }

  /// Failsafe hydration: guarantees every linear metal in [estimate.metals] has
  /// concrete editable [CutPartSpec] entries (never 0 cuts!) and every ornament in
  /// [estimate.metals] has an [EstimateOrnamentSpec] so the "Lankstau pats / Perku"
  /// toggle works on manual, legacy, and DI Foto estimates alike.
  static ({
    List<CutPartSpec> cutParts,
    List<EstimateOrnamentSpec> ornamentSpecs,
  }) hydrateMissingCutsAndOrnaments({
    required Estimate estimate,
    required MetalsStore store,
    double? stockLengthMeters,
  }) {
    final stockLen =
        (stockLengthMeters ?? estimate.cuttingSettings.stockLengthMeters)
            .clamp(0.5, 24.0);
    final cutParts = List<CutPartSpec>.from(estimate.cutParts);
    final ornamentSpecs = List<EstimateOrnamentSpec>.from(
      estimate.ornamentSpecs,
    );

    final coveredLinearIds = cutParts.map((p) => p.metalId).toSet();
    final coveredOrnamentTypes = ornamentSpecs.map((o) => o.type).toSet();

    final defaultForgedBar = store.findById('solid_bar_12x12') ??
        store.findById('flat_20x4') ??
        (store.items.any((i) => i.unit == MetalUnit.meter)
            ? store.items.firstWhere((i) => i.unit == MetalUnit.meter)
            : null);

    // Aggregate linear meters by metalId for any metal not yet in cutParts
    final missingLinearTotals = <String, ({String name, double meters})>{};
    for (final line in estimate.metals) {
      if (line.metalUnit == MetalUnit.meter && line.effectiveUnits > 0.01) {
        if (!coveredLinearIds.contains(line.metalId)) {
          final prev = missingLinearTotals[line.metalId];
          missingLinearTotals[line.metalId] = (
            name: store.findById(line.metalId)?.name ?? line.metalName,
            meters: (prev?.meters ?? 0.0) + line.effectiveUnits,
          );
        }
      } else if (line.metalUnit == MetalUnit.piece && line.quantity >= 1) {
        final ornType = matchOrnamentType(line.metalId, line.metalName);
        if (ornType != null && !coveredOrnamentTypes.contains(ornType)) {
          coveredOrnamentTypes.add(ornType);
          ornamentSpecs.add(
            EstimateOrnamentSpec(
              id: 'auto_orn_${ornType.name}',
              type: ornType,
              widthMeters: ornType.defaultWidthMeters,
              heightMeters: ornType.defaultHeightMeters,
              quantity: line.quantity.round(),
              mode: OrnamentProductionMode.defaultFor(ornType),
              forgedMetalId: defaultForgedBar?.id ?? 'solid_bar_12x12',
              forgedMetalName: defaultForgedBar?.name ?? 'Kvadratas 12x12',
            ),
          );
        }
      }
    }

    final chunkLen = (inferDefaultChunkMeters(
              estimate.title,
              stockLengthMeters: stockLen,
            ) *
            100)
        .round() /
        100.0;

    int autoSeq = 0;
    for (final entry in missingLinearTotals.entries) {
      final totalM = entry.value.meters;
      final fullCount = (totalM / chunkLen).floor();
      final rem = ((totalM - fullCount * chunkLen) * 100).round() / 100.0;

      if (fullCount > 0) {
        autoSeq++;
        cutParts.add(
          CutPartSpec(
            id: 'auto_cut_${entry.key}_$autoSeq',
            metalId: entry.key,
            metalName: entry.value.name,
            lengthMeters: chunkLen,
            quantity: fullCount,
            label: 'Sąmatos atkarpa',
            category: CutPartCategory.manual,
          ),
        );
      }
      if (rem > 0.02) {
        autoSeq++;
        cutParts.add(
          CutPartSpec(
            id: 'auto_cut_${entry.key}_$autoSeq',
            metalId: entry.key,
            metalName: entry.value.name,
            lengthMeters: rem,
            quantity: 1,
            label: 'Sąmatos likutis',
            category: CutPartCategory.manual,
          ),
        );
      }
    }

    return (cutParts: cutParts, ornamentSpecs: ornamentSpecs);
  }

  static CuttingOptimizationResult optimize({
    required Estimate estimate,
    required MetalsStore store,
    double? stockLengthMeters,
    double? kerfMm,
    GateCuttingType? gateType,
    FrameJointType? jointType,
    double? hingeGapMm,
    double? centerGapMm,
    bool? useWarehouseOffcuts,
    List<OffcutItem>? warehouseOffcuts,
  }) {
    final stockLen =
        (stockLengthMeters ?? estimate.cuttingSettings.stockLengthMeters)
            .clamp(0.5, 24.0);
    final kerf = (kerfMm ?? estimate.cuttingSettings.kerfMm).clamp(0.0, 20.0);
    final kerfM = kerf / 1000.0;

    final effectiveUseOffcuts =
        useWarehouseOffcuts ?? estimate.cuttingSettings.useWarehouseOffcuts;
    final availableOffcuts = effectiveUseOffcuts
        ? (warehouseOffcuts ?? OffcutsStore.instance.items)
        : const <OffcutItem>[];

    final effectiveGateType = gateType ??
        estimate.cuttingSettings.gateType ??
        GateCuttingType.inferFromTitle(estimate.title);
    final effectiveJointType = jointType ?? estimate.cuttingSettings.jointType;
    final effectiveHingeGapMm =
        (hingeGapMm ?? estimate.cuttingSettings.hingeGapMm).clamp(0.0, 150.0);
    final effectiveCenterGapMm =
        (centerGapMm ?? estimate.cuttingSettings.centerGapMm).clamp(0.0, 150.0);

    // Failsafe: ensure every linear metal and ornament in estimate.metals is represented!
    final hydrated = hydrateMissingCutsAndOrnaments(
      estimate: estimate,
      store: store,
      stockLengthMeters: stockLen,
    );

    final dims = inferOpeningDimensions(estimate);
    final frameProfileMm = detectFrameProfileWidthMm(
      estimate: estimate,
      cutParts: hydrated.cutParts,
      store: store,
    );
    final leafOuterWidthMm = dims.widthMeters != null
        ? computeLeafOuterWidthMm(
            openingWidthMm: dims.widthMeters! * 1000.0,
            gateType: effectiveGateType,
            hingeGapMm: effectiveHingeGapMm,
            centerGapMm: effectiveCenterGapMm,
          )
        : null;
    final leafDiagonalMm = (leafOuterWidthMm != null &&
            dims.heightMeters != null &&
            dims.heightMeters! > 0.05)
        ? WorkshopCalculators.calculateDiagonal(
            widthMm: leafOuterWidthMm,
            heightMm: dims.heightMeters! * 1000.0,
          )?.diagonalMm
        : null;

    // Group all linear cuts by metalId
    final groupedCuts = <String, List<PlacedCutPiece>>{};
    final metalNames = <String, String>{};

    void addRawCut({
      required String metalId,
      required String metalName,
      required PlacedCutPiece piece,
    }) {
      if (piece.lengthMeters <= 0.005) {
        return;
      }
      final resolvedCatalog = store.findById(metalId);
      metalNames[metalId] = resolvedCatalog?.name ?? metalName;
      groupedCuts.putIfAbsent(metalId, () => []).add(piece);
    }

    // 1. Structural, DI Foto, & failsafe cut parts (with live mm clearance & 90°/45° deduction!)
    for (final part in hydrated.cutParts) {
      final qty = math.max(1, part.quantity);
      final resolvedLen = resolvePartLengthMeters(
        part: part,
        gateType: effectiveGateType,
        jointType: effectiveJointType,
        hingeGapMm: effectiveHingeGapMm,
        centerGapMm: effectiveCenterGapMm,
        frameProfileWidthMm: frameProfileMm,
        openingWidthMeters: dims.widthMeters,
        openingHeightMeters: dims.heightMeters,
      );
      for (int i = 0; i < qty; i++) {
        addRawCut(
          metalId: part.metalId,
          metalName: part.metalName,
          piece: PlacedCutPiece(
            label: part.label,
            lengthMeters: resolvedLen,
            category: part.category,
          ),
        );
      }
    }

    // 2. Self-forged ornament blanks ("Lankstau pats") -> unfolded lengths included in FFD!
    final ornamentControlledMetalIds = <String>{};
    final boughtByKey = <String, BoughtElementItem>{};

    for (final spec in hydrated.ornamentSpecs) {
      ornamentControlledMetalIds.add(spec.type.catalogMetalId);
      final qty = math.max(1, spec.quantity);

      if (spec.mode == OrnamentProductionMode.selfForged) {
        final blankLen = (spec.unfoldedLengthMeters * 1000).round() / 1000.0;
        final catalogMetal = store.findById(spec.forgedMetalId);
        final metalName = catalogMetal?.name ?? spec.forgedMetalName;
        for (int i = 0; i < qty; i++) {
          addRawCut(
            metalId: spec.forgedMetalId,
            metalName: metalName,
            piece: PlacedCutPiece(
              label: spec.shortCutLabel,
              lengthMeters: blankLen,
              category: CutPartCategory.ornamentBlank,
            ),
          );
        }
      } else {
        final catalogId = spec.type.catalogMetalId;
        final catalogItem = store.findById(catalogId);
        final price = catalogItem != null
            ? store.unitPriceOf(catalogItem)
            : spec.type.fallbackPriceEur;
        final name = catalogItem?.name ?? spec.type.label;
        final existing = boughtByKey[catalogId];
        if (existing != null) {
          boughtByKey[catalogId] = BoughtElementItem(
            metalId: catalogId,
            name: existing.name,
            quantity: existing.quantity + qty,
            unitLabel: existing.unitLabel,
            unitPriceEur: existing.unitPriceEur,
          );
        } else {
          boughtByKey[catalogId] = BoughtElementItem(
            metalId: catalogId,
            name: name,
            quantity: qty.toDouble(),
            unitLabel: 'vnt.',
            unitPriceEur: price,
          );
        }
      }
    }

    // 3. Hardware, sheets, and bought piece items from estimate.metals
    for (final line in estimate.metals) {
      if (ornamentControlledMetalIds.contains(line.metalId)) {
        // Already governed by ornamentSpecs (selfForged vs bought toggle)
        continue;
      }
      final isNonLinear = line.metalUnit != MetalUnit.meter;
      if (!isNonLinear) {
        continue;
      }

      final catalogItem = store.findById(line.metalId);
      final unitPrice = catalogItem != null
          ? store.unitPriceOf(catalogItem)
          : line.pricePerUnit;
      final existing = boughtByKey[line.metalId];
      if (existing != null) {
        boughtByKey[line.metalId] = BoughtElementItem(
          metalId: line.metalId,
          name: existing.name,
          quantity: existing.quantity + line.quantity,
          unitLabel: existing.unitLabel,
          unitPriceEur: existing.unitPriceEur,
        );
      } else {
        boughtByKey[line.metalId] = BoughtElementItem(
          metalId: line.metalId,
          name: catalogItem?.name ?? line.metalName,
          quantity: line.quantity,
          unitLabel: line.unit.shortLabel,
          unitPriceEur: unitPrice,
        );
      }
    }

    // 4. Run First Fit Decreasing (FFD) for each metal profile separately
    final profiles = <ProfileCuttingPlan>[];
    for (final entry in groupedCuts.entries) {
      final metalId = entry.key;
      final metalName = metalNames[metalId] ?? metalId;
      final rawPieces = entry.value;

      final splicedLabels = <String>[];
      final packablePieces = <PlacedCutPiece>[];

      for (final piece in rawPieces) {
        if (piece.lengthMeters > stockLen + 1e-6) {
          splicedLabels.add(
            '${piece.label} (${formatDecimal(piece.lengthMeters)} m)',
          );
          final totalParts = (piece.lengthMeters / stockLen).ceil();
          double rem = piece.lengthMeters;
          int partNo = 1;
          while (rem > 0.005) {
            final segLen = math.min(stockLen, rem);
            packablePieces.add(
              PlacedCutPiece(
                label: '${piece.label} (sudurti $partNo/$totalParts)',
                lengthMeters: segLen,
                category: piece.category,
                requiresSplice: true,
                originalTotalLengthMeters: piece.lengthMeters,
              ),
            );
            rem -= segLen;
            partNo++;
          }
        } else {
          packablePieces.add(piece);
        }
      }

      // First Fit Decreasing: sort longest -> shortest
      packablePieces.sort((a, b) => b.lengthMeters.compareTo(a.lengthMeters));

      // Expand matching warehouse offcuts (sorted shortest -> longest for tightest fit!)
      final unusedWarehouseBins = <_MutableBar>[];
      if (effectiveUseOffcuts && availableOffcuts.isNotEmpty) {
        final normName = metalName.trim().toLowerCase();
        for (final offcut in availableOffcuts) {
          final matches = offcut.quantity > 0 &&
              (offcut.metalId == metalId ||
                  (normName.isNotEmpty &&
                      offcut.metalName.trim().toLowerCase() == normName));
          if (!matches) {
            continue;
          }
          for (int copyIdx = 0; copyIdx < offcut.quantity; copyIdx++) {
            unusedWarehouseBins.add(
              _MutableBar(
                offcut.lengthMeters,
                isWarehouseOffcut: true,
                sourceOffcutId: offcut.id,
                offcutCopyIndex: copyIdx + 1,
              ),
            );
          }
        }
        unusedWarehouseBins.sort(
          (a, b) => a.stockLengthMeters.compareTo(b.stockLengthMeters),
        );
      }

      final usedWarehouseBars = <_MutableBar>[];
      final newStockBars = <_MutableBar>[];

      for (final piece in packablePieces) {
        _MutableBar? target;

        // 1. Try already-opened warehouse offcuts first
        for (final bar in usedWarehouseBars) {
          if (bar.canFit(piece.lengthMeters, kerfM)) {
            target = bar;
            break;
          }
        }

        // 2. Otherwise pick the tightest-fitting unused warehouse offcut
        if (target == null && unusedWarehouseBins.isNotEmpty) {
          for (int idx = 0; idx < unusedWarehouseBins.length; idx++) {
            if (unusedWarehouseBins[idx].canFit(piece.lengthMeters, kerfM)) {
              target = unusedWarehouseBins.removeAt(idx);
              usedWarehouseBars.add(target);
              break;
            }
          }
        }

        // 3. Fall back to already-opened new stock bars, or open a new stock bar
        if (target == null) {
          for (final bar in newStockBars) {
            if (bar.canFit(piece.lengthMeters, kerfM)) {
              target = bar;
              break;
            }
          }
        }
        if (target == null) {
          target = _MutableBar(stockLen);
          newStockBars.add(target);
        }

        target.add(piece, kerfM);
      }

      final orderedBars = <_MutableBar>[
        ...usedWarehouseBars,
        ...newStockBars,
      ];

      final barPlans = <StockBarPlan>[];
      double profileUseful = 0.0;
      double profileKerf = 0.0;
      double totalConsumedStock = 0.0;
      int newBarNum = 0;
      int offcutNum = 0;

      for (final b in orderedBars) {
        final barLen = b.stockLengthMeters;
        // Account for final cut kerf if there is a leftover offcut on the bar
        double totalKerf = b.kerfMeters;
        final rawLeft = barLen - b.usedMeters - totalKerf;
        if (rawLeft > kerfM + 0.001 && b.cuts.isNotEmpty) {
          totalKerf += kerfM;
        }
        final remainder = math.max(0.0, barLen - b.usedMeters - totalKerf);

        profileUseful += b.usedMeters;
        profileKerf += totalKerf;
        totalConsumedStock += barLen;

        final int idx;
        final String key;
        if (b.isWarehouseOffcut) {
          offcutNum++;
          idx = offcutNum;
          key = 'offcut_${metalId}_${b.sourceOffcutId ?? offcutNum}_${b.offcutCopyIndex}';
        } else {
          newBarNum++;
          idx = newBarNum;
          key = '$metalId#$newBarNum';
        }

        barPlans.add(
          StockBarPlan(
            barIndex: idx,
            barKey: key,
            stockLengthMeters: barLen,
            cuts: List<PlacedCutPiece>.unmodifiable(b.cuts),
            usefulMeters: b.usedMeters,
            kerfMeters: totalKerf,
            remainderMeters: remainder,
            hasSplicedPiece: b.cuts.any((c) => c.requiresSplice),
            isWarehouseOffcut: b.isWarehouseOffcut,
            sourceOffcutId: b.sourceOffcutId,
          ),
        );
      }

      final newBarsCount = newStockBars.length;
      final newStockMeters = newBarsCount * stockLen;
      final totalWaste = math.max(0.0, totalConsumedStock - profileUseful);
      final wastePct = totalConsumedStock > 0
          ? (totalWaste / totalConsumedStock) * 100.0
          : 0.0;

      final catalogItem = store.findById(metalId);
      double pricePerM = 0.0;
      if (catalogItem != null) {
        pricePerM = store.unitPriceOf(catalogItem);
      } else {
        for (final line in estimate.metals) {
          if (line.metalId == metalId) {
            pricePerM = line.pricePerUnit;
            break;
          }
        }
      }

      profiles.add(
        ProfileCuttingPlan(
          metalId: metalId,
          metalName: metalName,
          stockLengthMeters: stockLen,
          bars: barPlans,
          totalUsefulMeters: profileUseful,
          totalKerfMeters: profileKerf,
          totalWasteMeters: totalWaste,
          wastePercent: wastePct,
          unitPricePerMeter: pricePerM,
          totalPurchaseCostEur: newStockMeters * pricePerM,
          hasSplicedParts: splicedLabels.isNotEmpty,
          splicedPartLabels: splicedLabels,
          newBarsToBuy: newBarsCount,
          warehouseOffcutsUsed: usedWarehouseBars.length,
        ),
      );
    }

    final boughtList = boughtByKey.values.toList();
    final totalStockM =
        profiles.fold<double>(0.0, (sum, p) => sum + p.totalStockMeters);
    final totalConsumedM = profiles.fold<double>(
      0.0,
      (sum, p) =>
          sum + p.bars.fold<double>(0.0, (bs, b) => bs + b.stockLengthMeters),
    );
    final totalUsefulM =
        profiles.fold<double>(0.0, (sum, p) => sum + p.totalUsefulMeters);
    final totalWasteM = math.max(0.0, totalConsumedM - totalUsefulM);
    final overallWastePct =
        totalConsumedM > 0 ? (totalWasteM / totalConsumedM) * 100.0 : 0.0;
    final totalLinearCost =
        profiles.fold<double>(0.0, (sum, p) => sum + p.totalPurchaseCostEur);
    final totalBoughtCost =
        boughtList.fold<double>(0.0, (sum, b) => sum + b.totalCostEur);

    return CuttingOptimizationResult(
      stockLengthMeters: stockLen,
      kerfMm: kerf,
      profiles: profiles,
      boughtElements: boughtList,
      totalStockMeters: totalStockM,
      totalUsefulMeters: totalUsefulM,
      totalWasteMeters: totalWasteM,
      overallWastePercent: overallWastePct,
      totalLinearPurchaseCostEur: totalLinearCost,
      totalBoughtElementsCostEur: totalBoughtCost,
      gateType: effectiveGateType,
      jointType: effectiveJointType,
      hingeGapMm: effectiveHingeGapMm,
      centerGapMm: effectiveCenterGapMm,
      frameProfileWidthMm: frameProfileMm,
      openingWidthMeters: dims.widthMeters,
      openingHeightMeters: dims.heightMeters,
      leafOuterWidthMm: leafOuterWidthMm,
      leafDiagonalMm: leafDiagonalMm,
    );
  }

  /// Generates a clean Lithuanian supplier order list ready to copy & paste.
  static String formatPurchaseListText({
    required String estimateTitle,
    required CuttingOptimizationResult result,
  }) {
    final buf = StringBuffer();
    final title =
        estimateTitle.trim().isNotEmpty ? estimateTitle.trim() : 'Kalvio sąmata';
    buf.writeln('PIRKIMO SĄRAŠAS – $title');
    buf.writeln(
      'Standartinis strypas: ${formatCompactNumber(result.stockLengthMeters)} m · Pjūvis: ${formatCompactNumber(result.kerfMm)} mm',
    );
    buf.writeln('');

    if (result.profiles.isNotEmpty) {
      buf.writeln('METALAS (pilni strypai):');
      for (final p in result.profiles) {
        final offcutNote = p.warehouseOffcutsUsed > 0
            ? ' (+${p.warehouseOffcutsUsed} iš sandėliuko)'
            : '';
        buf.writeln(
          '- ${p.metalName}: ${p.barsToBuy} vnt. (po ${formatCompactNumber(p.stockLengthMeters)} m = ${formatDecimal(p.totalStockMeters)} m)$offcutNote | Naudinga: ${formatDecimal(p.totalUsefulMeters)} m | Atraižos: ${formatDecimal(p.totalWasteMeters)} m (${p.wastePercent.toStringAsFixed(1)}%)',
        );
        if (p.hasSplicedParts) {
          buf.writeln('  * Dėmesio – reikės sudurti: ${p.splicedPartLabels.join(', ')}');
        }
      }
      buf.writeln('');
    }

    if (result.boughtElements.isNotEmpty) {
      buf.writeln('PERKAMI ELEMENTAI (vnt. / m²):');
      for (final item in result.boughtElements) {
        buf.writeln(
          '- ${item.name}: ${formatCompactNumber(item.quantity)} ${item.unitLabel}',
        );
      }
      buf.writeln('');
    }

    buf.writeln(
      'Orientacinė pirkimo suma: ${formatDecimal(result.totalPurchaseCostEur)} € (bendros atraižos: ${result.overallWastePercent.toStringAsFixed(1)}%)',
    );
    return buf.toString().trim();
  }
}
