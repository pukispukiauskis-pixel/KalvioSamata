import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../models/cutting_plan.dart';
import '../models/estimate.dart';
import '../models/metal_item.dart';
import '../models/ornament.dart';
import 'cutting_optimizer.dart';
import 'metals_store.dart';
import 'settings_service.dart';

class GeminiApiException implements Exception {
  const GeminiApiException(this.message, {this.isAuthError = false});

  final String message;
  final bool isAuthError;

  @override
  String toString() => message;
}

class DiPhotoMaterial {
  const DiPhotoMaterial({
    required this.name,
    required this.quantity,
    required this.unit,
    required this.weightKg,
    required this.costEur,
    this.cutLengthsMeters = const [],
    this.role = CutPartRole.none,
    this.pieceCount,
  });

  final String name;
  final double quantity;
  final String unit;
  final double weightKg;
  final double costEur;

  /// Optional preliminary individual cut lengths in meters (e.g. [2.0, 2.0, 1.3, 1.3]).
  final List<double> cutLengthsMeters;

  /// Structural part role (`remo_horizontali`, `remo_vertikali`, `skersine`, `arka`, `strypas`, `begis`).
  final CutPartRole role;

  /// Optional piece count for this role (e.g., 2 bottom rails, 4 vertical posts, 24 bars).
  final int? pieceCount;

  factory DiPhotoMaterial.fromJson(Map<String, dynamic> json) {
    final rawCuts = json['atkarpos'] as List<dynamic>? ?? const [];
    final cuts = rawCuts
        .map(_toDouble)
        .where((v) => v > 0.02 && v <= 24.0)
        .toList();
    final rawPieceCount = (json['detaliu_kiekis'] as num?)?.toInt();

    return DiPhotoMaterial(
      name: (json['pavadinimas'] as String?)?.trim() ?? 'Metalas',
      quantity: _toDouble(json['kiekis']),
      unit: (json['vienetas'] as String?)?.trim() ?? 'm',
      weightKg: _toDouble(json['svoris_kg']),
      costEur: _toDouble(json['kaina_eur']),
      cutLengthsMeters: cuts,
      role: CutPartRole.fromApiOrName(json['role'] as String?),
      pieceCount:
          (rawPieceCount != null && rawPieceCount > 0) ? rawPieceCount : null,
    );
  }
}

class DiPhotoAnalysisResult {
  const DiPhotoAnalysisResult({
    required this.description,
    required this.materials,
    required this.laborCostMin,
    required this.laborCostMax,
    required this.totalCostMin,
    required this.totalCostMax,
  });

  final String description;
  final List<DiPhotoMaterial> materials;
  final double laborCostMin;
  final double laborCostMax;
  final double totalCostMin;
  final double totalCostMax;

  double get totalWeightKg =>
      materials.fold<double>(0.0, (sum, item) => sum + item.weightKg);

  double get totalMaterialsCostEur =>
      materials.fold<double>(0.0, (sum, item) => sum + item.costEur);

  double get averageLaborCostEur {
    final avg = (laborCostMin + laborCostMax) / 2.0;
    return (avg * 100).round() / 100.0;
  }

  factory DiPhotoAnalysisResult.fromJson(Map<String, dynamic> json) {
    final rawMaterials = json['medziagos'] as List<dynamic>? ?? const [];
    final materials = rawMaterials
        .whereType<Map<String, dynamic>>()
        .map(DiPhotoMaterial.fromJson)
        .where((item) => item.name.isNotEmpty && item.quantity > 0)
        .toList();

    final laborMin = _toDouble(json['darbo_kaina_nuo']);
    final laborMax = _toDouble(json['darbo_kaina_iki']);
    final safeLaborMax = laborMax >= laborMin ? laborMax : laborMin;
    final materialsSum = materials.fold<double>(0.0, (s, m) => s + m.costEur);

    // Always compute final price mathematically in code so no item (e.g. lock/hardware)
    // can ever be dropped by AI arithmetic: (materials + laborMin) .. (materials + laborMax).
    final totalMin = materialsSum + laborMin;
    final totalMax = materialsSum + safeLaborMax;

    return DiPhotoAnalysisResult(
      description: (json['aprasymas'] as String?)?.trim() ?? '',
      materials: materials,
      laborCostMin: laborMin,
      laborCostMax: safeLaborMax,
      totalCostMin: totalMin,
      totalCostMax: totalMax,
    );
  }

  Estimate toEstimate({
    required MetalsStore store,
    required double widthMeters,
    required double heightMeters,
    required String notes,
  }) {
    final now = DateTime.now();
    final baseTs = now.microsecondsSinceEpoch;
    final lines = <EstimateMetalLine>[];
    final cutParts = <CutPartSpec>[];
    final ornamentSpecs = <EstimateOrnamentSpec>[];
    final defaultForgedBar = store.findById('solid_bar_12x12') ??
        store.findById('flat_20x4') ??
        store.items.firstWhere(
          (i) => i.unit == MetalUnit.meter,
          orElse: () => store.items.first,
        );

    final workshop = SettingsService.settingsNotifier.value;
    final gateType = GateCuttingType.inferFromTitle('$notes $description');

    // Determine main frame profile width (mm) from frame-role material or first tube
    double frameProfileWidthMm = 40.0;
    for (final mat in materials) {
      final matched = _matchCatalogItem(store, mat.name);
      final resolvedName = matched?.name ?? mat.name;
      if (mat.role == CutPartRole.frameHorizontal ||
          mat.role == CutPartRole.frameVertical ||
          mat.role == CutPartRole.arch) {
        frameProfileWidthMm =
            CuttingOptimizer.extractProfileWidthMm(resolvedName);
        break;
      }
      final lower = resolvedName.toLowerCase();
      if (lower.contains('vamzd') || lower.contains('profil')) {
        frameProfileWidthMm =
            CuttingOptimizer.extractProfileWidthMm(resolvedName);
      }
    }

    final leafOuterMm = CuttingOptimizer.computeLeafOuterWidthMm(
      openingWidthMm: widthMeters * 1000.0,
      gateType: gateType,
      hingeGapMm: workshop.defaultHingeGapMm,
      centerGapMm: workshop.defaultCenterGapMm,
    );
    final innerSpanMm = math.max(50.0, leafOuterMm - 2.0 * frameProfileWidthMm);

    int seq = 0;
    int cutSeq = 0;
    int ornSeq = 0;

    CutPartCategory categoryForRole(CutPartRole role) => switch (role) {
          CutPartRole.frameHorizontal ||
          CutPartRole.frameVertical ||
          CutPartRole.arch =>
            CutPartCategory.frame,
          CutPartRole.crossbar => CutPartCategory.underArchStrip,
          CutPartRole.verticalBar => CutPartCategory.verticalBar,
          CutPartRole.rail => CutPartCategory.rail,
          CutPartRole.none => CutPartCategory.custom,
        };

    int defaultPieceCountForRole(CutPartRole role, double totalMeters) {
      switch (role) {
        case CutPartRole.frameHorizontal:
          return gateType == GateCuttingType.doubleGate ? 2 : 1;
        case CutPartRole.arch:
          return gateType == GateCuttingType.doubleGate ? 2 : 1;
        case CutPartRole.frameVertical:
          return gateType == GateCuttingType.doubleGate ? 4 : 2;
        case CutPartRole.crossbar:
          return gateType == GateCuttingType.doubleGate ? 2 : 1;
        case CutPartRole.verticalBar:
          final estBarH = math.max(
            0.3,
            heightMeters - (2.0 * frameProfileWidthMm / 1000.0),
          );
          return math.max(1, (totalMeters / estBarH).round());
        case CutPartRole.rail:
          return 1;
        case CutPartRole.none:
          return 1;
      }
    }

    for (final mat in materials) {
      seq++;
      final matched = _matchCatalogItem(store, mat.name);
      final parsedMetalUnit = matched?.unit ?? _parseMetalUnit(mat.unit);
      final qtyUnit = switch (parsedMetalUnit) {
        MetalUnit.meter => QuantityUnit.meters,
        MetalUnit.squareMeter => QuantityUnit.squareMeters,
        MetalUnit.piece => QuantityUnit.pieces,
      };

      final double weightPerUnit;
      final double pricePerUnit;
      if (matched != null) {
        weightPerUnit = matched.weightPerUnit;
        pricePerUnit = store.unitPriceOf(matched);
      } else {
        weightPerUnit = mat.quantity > 0 ? mat.weightKg / mat.quantity : 0.0;
        pricePerUnit = mat.quantity > 0 ? mat.costEur / mat.quantity : 0.0;
      }

      final metalId = matched?.id ?? 'di_custom_$seq';
      final metalName = matched?.name ?? mat.name;

      // Merge linear lines that share the same metalId (e.g. when AI splits
      // one frame tube into separate remo_horizontali + remo_vertikali + arka entries)
      final existingIdx = parsedMetalUnit == MetalUnit.meter
          ? lines.indexWhere(
              (l) => l.metalId == metalId && l.unit == QuantityUnit.meters,
            )
          : -1;
      if (existingIdx >= 0) {
        final existing = lines[existingIdx];
        lines[existingIdx] = existing.copyWith(
          quantity: ((existing.quantity + mat.quantity) * 100).round() / 100.0,
        );
      } else {
        lines.add(
          EstimateMetalLine(
            id: 'di_line_${baseTs}_$seq',
            metalId: metalId,
            metalName: metalName,
            metalUnit: parsedMetalUnit,
            weightPerUnit: weightPerUnit,
            pricePerUnit: pricePerUnit,
            unit: qtyUnit,
            quantity: (mat.quantity * 100).round() / 100.0,
            pieceLengthMeters: matched?.standardLengthMeters ?? 6.0,
          ),
        );
      }

      // Build exact millimeter CutPartSpecs with clear workshop labels (no generic "DI atkarpa"!)
      if (parsedMetalUnit == MetalUnit.meter && mat.quantity > 0.01) {
        if (mat.role != CutPartRole.none) {
          final qty = mat.pieceCount ??
              (mat.cutLengthsMeters.isNotEmpty
                  ? mat.cutLengthsMeters.length
                  : defaultPieceCountForRole(mat.role, mat.quantity));

          double riseFactor = 1.0;
          if (mat.role == CutPartRole.arch) {
            if (mat.cutLengthsMeters.isNotEmpty) {
              final avgArchMm =
                  (mat.cutLengthsMeters.reduce((a, b) => a + b) /
                          mat.cutLengthsMeters.length) *
                      1000.0;
              final baseMm = workshop.defaultJointType == FrameJointType.butt90
                  ? innerSpanMm
                  : leafOuterMm;
              riseFactor = (avgArchMm / math.max(100.0, baseMm))
                  .clamp(1.015, 1.35);
            } else {
              riseFactor = 1.0345;
            }
          }

          if (mat.role == CutPartRole.verticalBar &&
              mat.cutLengthsMeters.length >= 2) {
            // Preserve individual varying bar lengths (e.g. under an arch)
            final grouped = <double, int>{};
            for (final len in mat.cutLengthsMeters) {
              final rounded = (len * 1000).round() / 1000.0;
              grouped[rounded] = (grouped[rounded] ?? 0) + 1;
            }
            for (final entry in grouped.entries) {
              cutSeq++;
              cutParts.add(
                CutPartSpec(
                  id: 'di_cut_${baseTs}_$cutSeq',
                  metalId: metalId,
                  metalName: metalName,
                  lengthMeters: entry.key,
                  quantity: entry.value,
                  label: 'Strypas',
                  category: CutPartCategory.verticalBar,
                  role: CutPartRole.verticalBar,
                ),
              );
            }
          } else {
            final baseSpec = CutPartSpec(
              id: 'tmp',
              metalId: metalId,
              metalName: metalName,
              lengthMeters: mat.role == CutPartRole.frameVertical
                  ? heightMeters
                  : mat.role == CutPartRole.verticalBar
                      ? math.max(
                          0.1,
                          (heightMeters * 1000.0 - 2.0 * frameProfileWidthMm) /
                              1000.0,
                        )
                      : mat.role == CutPartRole.rail
                          ? (mat.cutLengthsMeters.isNotEmpty
                              ? mat.cutLengthsMeters.first
                              : mat.quantity)
                          : 0.0,
              label: mat.role.defaultWorkshopLabel,
              quantity: qty,
              category: categoryForRole(mat.role),
              role: mat.role,
              archRiseFactor: riseFactor,
            );

            final exactLen = CuttingOptimizer.resolvePartLengthMeters(
              part: baseSpec,
              gateType: gateType,
              jointType: workshop.defaultJointType,
              hingeGapMm: workshop.defaultHingeGapMm,
              centerGapMm: workshop.defaultCenterGapMm,
              frameProfileWidthMm: frameProfileWidthMm,
              openingWidthMeters: widthMeters,
              openingHeightMeters: heightMeters,
            );

            // For straight double-gate frames with 4 horizontal rails, label 2 as bottom & 2 as top
            if (mat.role == CutPartRole.frameHorizontal &&
                gateType == GateCuttingType.doubleGate &&
                qty == 4) {
              cutSeq++;
              cutParts.add(
                baseSpec.copyWith(
                  id: 'di_cut_${baseTs}_$cutSeq',
                  lengthMeters: exactLen,
                  quantity: 2,
                  label: 'Rėmo apačia',
                ),
              );
              cutSeq++;
              cutParts.add(
                baseSpec.copyWith(
                  id: 'di_cut_${baseTs}_$cutSeq',
                  lengthMeters: exactLen,
                  quantity: 2,
                  label: 'Rėmo viršus',
                ),
              );
            } else {
              cutSeq++;
              cutParts.add(
                baseSpec.copyWith(
                  id: 'di_cut_${baseTs}_$cutSeq',
                  lengthMeters: exactLen,
                  quantity: qty,
                  label: mat.role.defaultWorkshopLabel,
                ),
              );
            }
          }
        } else if (mat.cutLengthsMeters.isNotEmpty) {
          // Fallback for responses without explicit `role`: classify by profile & length
          final lowerName = metalName.toLowerCase();
          final isFlat = lowerName.contains('juost') || lowerName.contains('kampuot');
          final isBar = lowerName.contains('kvadrat') ||
              lowerName.contains('apval') ||
              lowerName.contains('15x15') ||
              lowerName.contains('20x20');
          final isRail = lowerName.contains('c-profil') || lowerName.contains('bėg');

          final grouped = <double, int>{};
          for (final len in mat.cutLengthsMeters) {
            final rounded = (len * 1000).round() / 1000.0;
            grouped[rounded] = (grouped[rounded] ?? 0) + 1;
          }
          for (final entry in grouped.entries) {
            CutPartRole inferredRole = CutPartRole.none;
            String label = 'Rėmo detalė';
            if (isRail) {
              inferredRole = CutPartRole.rail;
              label = 'Gembinis bėgis';
            } else if (isFlat) {
              inferredRole = CutPartRole.crossbar;
              label = 'Skersinė juosta';
            } else if (isBar) {
              inferredRole = CutPartRole.verticalBar;
              label = 'Strypas';
            } else if ((entry.key - heightMeters).abs() <= 0.18) {
              inferredRole = CutPartRole.frameVertical;
              label = 'Rėmo šonas';
            } else if ((entry.key - (leafOuterMm / 1000.0)).abs() <= 0.35) {
              inferredRole = CutPartRole.frameHorizontal;
              label = 'Rėmo apačia';
            }

            final candidate = CutPartSpec(
              id: 'di_cut_${baseTs}_${cutSeq + 1}',
              metalId: metalId,
              metalName: metalName,
              lengthMeters: entry.key,
              quantity: entry.value,
              label: label,
              category: categoryForRole(inferredRole),
              role: inferredRole,
            );
            final exactLen = CuttingOptimizer.resolvePartLengthMeters(
              part: candidate,
              gateType: gateType,
              jointType: workshop.defaultJointType,
              hingeGapMm: workshop.defaultHingeGapMm,
              centerGapMm: workshop.defaultCenterGapMm,
              frameProfileWidthMm: frameProfileWidthMm,
              openingWidthMeters: widthMeters,
              openingHeightMeters: heightMeters,
            );
            cutSeq++;
            cutParts.add(candidate.copyWith(lengthMeters: exactLen));
          }
        } else {
          final fallbackChunk =
              heightMeters >= 0.6 && heightMeters <= 2.5 ? heightMeters : 2.0;
          final chunk = (fallbackChunk * 1000).round() / 1000.0;
          final fullCount = (mat.quantity / chunk).floor();
          final remainder =
              ((mat.quantity - fullCount * chunk) * 1000).round() / 1000.0;
          final lowerName = metalName.toLowerCase();
          final fallbackLabel = lowerName.contains('juost')
              ? 'Skersinė juosta'
              : (lowerName.contains('kvadrat') || lowerName.contains('apval'))
                  ? 'Strypas'
                  : 'Rėmo detalė';
          if (fullCount > 0) {
            cutSeq++;
            cutParts.add(
              CutPartSpec(
                id: 'di_cut_${baseTs}_$cutSeq',
                metalId: metalId,
                metalName: metalName,
                lengthMeters: chunk,
                quantity: fullCount,
                label: fallbackLabel,
                category: CutPartCategory.custom,
              ),
            );
          }
          if (remainder > 0.02) {
            cutSeq++;
            cutParts.add(
              CutPartSpec(
                id: 'di_cut_${baseTs}_$cutSeq',
                metalId: metalId,
                metalName: metalName,
                lengthMeters: remainder,
                quantity: 1,
                label: '$fallbackLabel (likutis)',
                category: CutPartCategory.custom,
              ),
            );
          }
        }
      }

      // Detect catalog ornaments so "Lankstau pats / Perku" works immediately in Cutting Plan!
      if (parsedMetalUnit == MetalUnit.piece && mat.quantity >= 1) {
        final ornType = _matchOrnamentType(metalId, metalName);
        if (ornType != null) {
          ornSeq++;
          ornamentSpecs.add(
            EstimateOrnamentSpec(
              id: 'di_orn_${baseTs}_$ornSeq',
              type: ornType,
              widthMeters: ornType.defaultWidthMeters,
              heightMeters: ornType.defaultHeightMeters,
              quantity: mat.quantity.round(),
              mode: OrnamentProductionMode.defaultFor(ornType),
              forgedMetalId: defaultForgedBar.id,
              forgedMetalName: defaultForgedBar.name,
            ),
          );
        }
      }
    }

    final cleanNotes = notes.trim();
    final dims =
        '${widthMeters.toStringAsFixed(1)} x ${heightMeters.toStringAsFixed(1)} m';
    final title = cleanNotes.isNotEmpty
        ? '$cleanNotes ($dims)'
        : 'DI Foto sąmata $dims';

    return Estimate(
      id: 'est_$baseTs',
      title: title,
      createdAt: now,
      updatedAt: now,
      metals: lines,
      wastePercent: 10.0,
      weldingConsumablesEnabled: true,
      weldingCostMode: workshop.defaultWeldingCostMode,
      weldingPercent: workshop.defaultWeldingPercent,
      weldingConsumablesCost:
          workshop.defaultWeldingCostMode == WeldingCostMode.fixedEur
              ? workshop.defaultWeldingFixedEur
              : 0.0,
      laborCost: averageLaborCostEur,
      cutParts: cutParts,
      ornamentSpecs: ornamentSpecs,
      cuttingSettings: EstimateCuttingSettings(
        gateType: gateType,
        jointType: workshop.defaultJointType,
        hingeGapMm: workshop.defaultHingeGapMm,
        centerGapMm: workshop.defaultCenterGapMm,
        openingWidthMeters: widthMeters,
        openingHeightMeters: heightMeters,
      ),
    );
  }

  static OrnamentType? _matchOrnamentType(String metalId, String name) {
    for (final t in OrnamentType.values) {
      if (t.catalogMetalId == metalId) {
        return t;
      }
    }
    final lower = name.toLowerCase();
    if (lower.contains('c-element')) return OrnamentType.cScroll;
    if (lower.contains('dvigub') && lower.contains('s')) {
      return OrnamentType.doubleSWave;
    }
    if (lower.contains('s-element')) return OrnamentType.sScroll;
    if (lower.contains('žied') || lower.contains('zied') || lower.contains('apskrit')) {
      return OrnamentType.circleRing;
    }
    if (lower.contains('rozet')) return OrnamentType.rosette;
    if (lower.contains('ietigal')) return OrnamentType.spearhead;
    if (lower.contains('krepš') || lower.contains('kreps') || lower.contains('kankor')) {
      return OrnamentType.basket;
    }
    if (lower.contains('lapel')) return OrnamentType.forgedLeaf;
    return null;
  }

  static MetalItem? _matchCatalogItem(MetalsStore store, String aiName) {
    final lower = aiName.trim().toLowerCase();
    if (lower.isEmpty) {
      return null;
    }

    // 1. Exact case-insensitive match
    for (final item in store.items) {
      if (item.name.trim().toLowerCase() == lower) {
        return item;
      }
    }

    // 2. Normalized substring match
    String normalize(String s) => s
        .toLowerCase()
        .replaceAll('ø', '')
        .replaceAll(RegExp(r'[^a-z0-9ąčęėįšųūž]+'), '');

    final normAi = normalize(lower);
    if (normAi.isEmpty) {
      return null;
    }

    for (final item in store.items) {
      final normItem = normalize(item.name);
      if (normItem == normAi ||
          normAi.contains(normItem) ||
          normItem.contains(normAi)) {
        return item;
      }
    }

    return null;
  }

  static MetalUnit _parseMetalUnit(String rawUnit) {
    final normalized = rawUnit.trim().toLowerCase();
    if (normalized.contains('m2') || normalized.contains('m²')) {
      return MetalUnit.squareMeter;
    }
    if (normalized.contains('vnt') || normalized.contains('pcs')) {
      return MetalUnit.piece;
    }
    return MetalUnit.meter;
  }
}

class GeminiPhotoService {
  GeminiPhotoService._();

  static const String endpoint =
      'https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent';

  static const String systemInstruction =
      'Tu esi patyręs Lietuvos kalvis ir sąmatininkas. Išanalizuok pateiktą vaizdą (tai gali būti reali nuotrauka arba DI sukurtas dizaino eskizas) ir nurodytus matmenis. Parink realistiškus profilius ir kaltinius elementus iš pateikto metalų katalogo, suskaičiuok jų preliminarius kiekius (metrais arba vienetais), bendrą svorį, metalo kainą ir orientacinę darbo kainą (įvertinant sudėtingumą ir ornamentų gausą).';

  static String detectMimeType(String? fileName, Uint8List bytes) {
    if (bytes.length >= 4) {
      if (bytes[0] == 0x89 &&
          bytes[1] == 0x50 &&
          bytes[2] == 0x4E &&
          bytes[3] == 0x47) {
        return 'image/png';
      }
      if (bytes[0] == 0x52 &&
          bytes[1] == 0x49 &&
          bytes[2] == 0x46 &&
          bytes[3] == 0x46) {
        return 'image/webp';
      }
    }
    final lower = (fileName ?? '').toLowerCase();
    if (lower.endsWith('.png')) {
      return 'image/png';
    }
    if (lower.endsWith('.webp')) {
      return 'image/webp';
    }
    return 'image/jpeg';
  }

  static String buildCatalogPromptText(MetalsStore store) {
    final buffer = StringBuffer();
    buffer.writeln(
      'Vartotojo dabartinis metalų katalogas (bazinė juodojo metalo kaina: ${store.basePricePerKg.toStringAsFixed(2)} €/kg):',
    );
    for (final item in store.items) {
      final price = store.unitPriceOf(item);
      buffer.writeln(
        '- "${item.name}" | kategorija: ${item.category.label} | vnt.: ${item.unit.shortLabel} | svoris: ${item.weightPerUnit.toStringAsFixed(2)} ${item.unit.weightUnitLabel} | kaina: ${price.toStringAsFixed(2)} ${item.unit.priceUnitLabel}',
      );
    }
    return buffer.toString();
  }

  static Map<String, dynamic> buildRequestBody({
    required Uint8List imageBytes,
    required String mimeType,
    required double widthMeters,
    required double heightMeters,
    required String notes,
    required MetalsStore store,
  }) {
    final area = widthMeters * heightMeters;
    final catalogText = buildCatalogPromptText(store);

    final userPrompt = '''
Gaminio matmenys:
- Plotis: ${widthMeters.toStringAsFixed(2)} m
- Aukštis: ${heightMeters.toStringAsFixed(2)} m
- Orientacinis plotas: ${area.toStringAsFixed(2)} m²
${notes.trim().isNotEmpty ? '- Pastabos: ${notes.trim()}\n' : ''}
$catalogText
Nurodymai atsakymui:
1. Medžiagų pavadinimus imk TIKSLIAI tokius, kokie pateikti kataloge aukščiau (tarp kabučių).
2. Kiekvienai medžiagai tiksliai apskaičiuok `svoris_kg = kiekis * svoris_už_vienetą` ir `kaina_eur = kiekis * kaina_už_vienetą`.
3. `darbo_kaina_nuo` ir `darbo_kaina_iki` – realistiška Lietuvos kalvio gamybos darbo kaina eurais (įvertinus virinimą, šlifavimą, ornamentų sudėtingumą ir montavimo paruošimą).
4. `bendra_kaina_nuo` = (visų medžiagų kaina + ~10% atraižų) + `darbo_kaina_nuo`.
5. `bendra_kaina_iki` = (visų medžiagų kaina + ~10% atraižų) + `darbo_kaina_iki`.
6. Kiekvienam linijiniam metalui (matuojamam metrais `m`), privalomai nurodyk detalės rolę lauke `role`: `"remo_horizontali"` (rėmo apačia / tiesus viršus), `"remo_vertikali"` (rėmo šonai / statramsčiai), `"skersine"` (vidinė skersinė juosta), `"arka"` (viršutinė arka), `"strypas"` (vertikalūs strypai), `"begis"` (gembinis bėgis), bei detalių skaičių `detaliu_kiekis`. Jei tas pats profilis naudojamas skirtingoms rėmo dalims (pvz., rėmo apačiai, šonams ir arkai), pateik jas atskirais įrašais su atitinkama `role` – tikslius milimetrus pagal angos plotį, tarpus ir 90°/45° sujungimą apskaičiuos pati programėlė. Masyve `atkarpos` taip pat gali pateikti orientacinius ilgius metrais; vienetiniams elementams `role` palik `""`, o `atkarpos` – `[]`.
7. Grąžink tik galiojantį JSON pagal nurodytą schemą, visą tekstą rašyk lietuvių kalba.
''';

    return {
      'system_instruction': {
        'parts': [
          {'text': systemInstruction},
        ],
      },
      'contents': [
        {
          'role': 'user',
          'parts': [
            {'text': userPrompt},
            {
              'inline_data': {
                'mime_type': mimeType,
                'data': base64Encode(imageBytes),
              },
            },
          ],
        },
      ],
      'generationConfig': {
        'temperature': 0.2,
        'responseMimeType': 'application/json',
        'responseSchema': {
          'type': 'OBJECT',
          'properties': {
            'aprasymas': {'type': 'STRING'},
            'medziagos': {
              'type': 'ARRAY',
              'items': {
                'type': 'OBJECT',
                'properties': {
                  'pavadinimas': {'type': 'STRING'},
                  'kiekis': {'type': 'NUMBER'},
                  'vienetas': {'type': 'STRING'},
                  'svoris_kg': {'type': 'NUMBER'},
                  'kaina_eur': {'type': 'NUMBER'},
                  'role': {'type': 'STRING'},
                  'detaliu_kiekis': {'type': 'INTEGER'},
                  'atkarpos': {
                    'type': 'ARRAY',
                    'items': {'type': 'NUMBER'},
                  },
                },
                'required': [
                  'pavadinimas',
                  'kiekis',
                  'vienetas',
                  'svoris_kg',
                  'kaina_eur',
                ],
              },
            },
            'darbo_kaina_nuo': {'type': 'NUMBER'},
            'darbo_kaina_iki': {'type': 'NUMBER'},
            'bendra_kaina_nuo': {'type': 'NUMBER'},
            'bendra_kaina_iki': {'type': 'NUMBER'},
          },
          'required': [
            'aprasymas',
            'medziagos',
            'darbo_kaina_nuo',
            'darbo_kaina_iki',
            'bendra_kaina_nuo',
            'bendra_kaina_iki',
          ],
        },
      },
    };
  }

  static DiPhotoAnalysisResult parseGeminiResponse(String rawResponseBody) {
    final decoded = jsonDecode(rawResponseBody);
    if (decoded is! Map<String, dynamic>) {
      throw const GeminiApiException('Netikėtas Gemini API atsakymo formatas.');
    }

    final candidates = decoded['candidates'] as List<dynamic>? ?? const [];
    if (candidates.isEmpty) {
      throw const GeminiApiException(
        'DI negrąžino analizės rezultato. Pabandykite kitą nuotrauką.',
      );
    }

    final firstCandidate = candidates.first as Map<String, dynamic>;
    final content = firstCandidate['content'] as Map<String, dynamic>?;
    final parts = content?['parts'] as List<dynamic>? ?? const [];
    if (parts.isEmpty) {
      throw const GeminiApiException('DI atsakymas buvo tuščias.');
    }

    String rawText = '';
    for (final part in parts) {
      if (part is Map<String, dynamic> && part['text'] is String) {
        rawText = (part['text'] as String).trim();
        if (rawText.isNotEmpty) {
          break;
        }
      }
    }

    if (rawText.isEmpty) {
      throw const GeminiApiException('DI negrąžino JSON teksto.');
    }

    // Strip markdown fences if model ever wraps JSON
    String cleaned = rawText;
    if (cleaned.startsWith('```')) {
      cleaned = cleaned
          .replaceFirst(RegExp(r'^```(?:json)?\s*', caseSensitive: false), '')
          .replaceFirst(RegExp(r'\s*```$'), '')
          .trim();
    }

    final payload = jsonDecode(cleaned);
    if (payload is! Map<String, dynamic>) {
      throw const GeminiApiException(
        'Nepavyko nuskaityti DI grąžinto sąmatos JSON.',
      );
    }

    return DiPhotoAnalysisResult.fromJson(payload);
  }

  static String _buildAnalysisPrompt({
    required double widthMeters,
    required double heightMeters,
    required String notes,
    required MetalsStore store,
  }) {
    final area = widthMeters * heightMeters;
    final catalogText = buildCatalogPromptText(store);

    return '''
Gaminio matmenys:
- Plotis: ${widthMeters.toStringAsFixed(2)} m
- Aukštis: ${heightMeters.toStringAsFixed(2)} m
- Orientacinis plotas: ${area.toStringAsFixed(2)} m²
${notes.trim().isNotEmpty ? '- Pastabos: ${notes.trim()}\n' : ''}
$catalogText
Nurodymai atsakymui:
1. Medžiagų pavadinimus imk TIKSLIAI tokius, kokie pateikti kataloge aukščiau (tarp kabučių).
2. Kiekvienai medžiagai tiksliai apskaičiuok `svoris_kg = kiekis * svoris_už_vienetą` ir `kaina_eur = kiekis * kaina_už_vienetą`.
3. `darbo_kaina_nuo` ir `darbo_kaina_iki` – realistiška Lietuvos kalvio gamybos darbo kaina eurais (įvertinus virinimą, šlifavimą, ornamentų sudėtingumą ir montavimo paruošimą).
4. `bendra_kaina_nuo` = (visų medžiagų kaina + ~10% atraižų) + `darbo_kaina_nuo`.
5. `bendra_kaina_iki` = (visų medžiagų kaina + ~10% atraižų) + `darbo_kaina_iki`.
6. Kiekvienam linijiniam metalui (`vienetas: "m"`), privalomai nurodyk detalės rolę lauke `"role"`: `"remo_horizontali"`, `"remo_vertikali"`, `"skersine"`, `"arka"`, `"strypas"` arba `"begis"`, bei detalių skaičių `"detaliu_kiekis"`. Jei tas pats profilis naudojamas skirtingoms rėmo dalims, pateik jas atskirais įrašais su atitinkama `"role"` – tikslius milimetrus pagal angos plotį, tarpus ir 90°/45° sujungimą apskaičiuos pati programėlė.
7. Grąžink TIK galiojantį JSON objektą su laukais:
   {"aprasymas": "...", "medziagos": [{"pavadinimas": "...", "kiekis": 1.0, "vienetas": "m", "svoris_kg": 1.0, "kaina_eur": 1.0, "role": "remo_horizontali", "detaliu_kiekis": 2, "atkarpos": [2.465, 2.465]}], "darbo_kaina_nuo": 0, "darbo_kaina_iki": 0, "bendra_kaina_nuo": 0, "bendra_kaina_iki": 0}.
   Visą tekstą rašyk lietuvių kalba.
''';
  }

  static DiPhotoAnalysisResult _parseJsonTextPayload(String rawText) {
    String cleaned = rawText.trim();
    if (cleaned.startsWith('```')) {
      cleaned = cleaned
          .replaceFirst(RegExp(r'^```(?:json)?\s*', caseSensitive: false), '')
          .replaceFirst(RegExp(r'\s*```$'), '')
          .trim();
    }
    final firstBrace = cleaned.indexOf('{');
    final lastBrace = cleaned.lastIndexOf('}');
    if (firstBrace >= 0 && lastBrace > firstBrace) {
      cleaned = cleaned.substring(firstBrace, lastBrace + 1);
    }

    final payload = jsonDecode(cleaned);
    if (payload is! Map<String, dynamic>) {
      throw const GeminiApiException(
        'Nepavyko nuskaityti DI grąžinto sąmatos JSON.',
      );
    }
    return DiPhotoAnalysisResult.fromJson(payload);
  }

  static String _extractServerErrorText(String rawBody) {
    final trimmed = rawBody.trim();
    if (trimmed.isEmpty) {
      return 'Tuščias serverio atsakymas.';
    }
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) {
        final err = decoded['error'];
        if (err is Map<String, dynamic> && err['message'] is String) {
          return (err['message'] as String).trim();
        }
        if (err is String && err.trim().isNotEmpty) {
          return err.trim();
        }
        if (decoded['message'] is String) {
          return (decoded['message'] as String).trim();
        }
      }
    } catch (_) {
      // Return raw snippet below
    }
    return trimmed.length > 260 ? '${trimmed.substring(0, 260)}…' : trimmed;
  }

  static Future<DiPhotoAnalysisResult> analyzePhotoWithSettings({
    required AiSettings settings,
    required Uint8List imageBytes,
    required String mimeType,
    required double widthMeters,
    required double heightMeters,
    required String notes,
    required MetalsStore store,
    http.Client? client,
  }) async {
    final provider = settings.analysisProvider;
    final apiKey = settings.activeAnalysisApiKey;
    final model = settings.activeAnalysisModel;

    if (apiKey.isEmpty) {
      throw GeminiApiException(
        'Neįvestas ${provider.label} API raktas. Įveskite jį Nustatymuose.',
        isAuthError: true,
      );
    }

    switch (provider) {
      case AiAnalysisProvider.gemini:
        return analyzePhoto(
          apiKey: apiKey,
          modelName: model,
          imageBytes: imageBytes,
          mimeType: mimeType,
          widthMeters: widthMeters,
          heightMeters: heightMeters,
          notes: notes,
          store: store,
          client: client,
        );
      case AiAnalysisProvider.openai:
        return _analyzeWithOpenAi(
          apiKey: apiKey,
          modelName: model,
          imageBytes: imageBytes,
          mimeType: mimeType,
          widthMeters: widthMeters,
          heightMeters: heightMeters,
          notes: notes,
          store: store,
          client: client,
        );
      case AiAnalysisProvider.anthropic:
        return _analyzeWithAnthropic(
          apiKey: apiKey,
          modelName: model,
          imageBytes: imageBytes,
          mimeType: mimeType,
          widthMeters: widthMeters,
          heightMeters: heightMeters,
          notes: notes,
          store: store,
          client: client,
        );
    }
  }

  static Future<DiPhotoAnalysisResult> _analyzeWithOpenAi({
    required String apiKey,
    required String modelName,
    required Uint8List imageBytes,
    required String mimeType,
    required double widthMeters,
    required double heightMeters,
    required String notes,
    required MetalsStore store,
    http.Client? client,
  }) async {
    final prompt = _buildAnalysisPrompt(
      widthMeters: widthMeters,
      heightMeters: heightMeters,
      notes: notes,
      store: store,
    );
    final dataUri = 'data:$mimeType;base64,${base64Encode(imageBytes)}';
    final httpClient = client ?? http.Client();
    try {
      final response = await httpClient
          .post(
            Uri.parse('https://api.openai.com/v1/chat/completions'),
            headers: {
              'Content-Type': 'application/json; charset=utf-8',
              'Authorization': 'Bearer ${apiKey.trim()}',
            },
            body: jsonEncode({
              'model': modelName.trim(),
              'response_format': {'type': 'json_object'},
              'temperature': 0.2,
              'messages': [
                {'role': 'system', 'content': systemInstruction},
                {
                  'role': 'user',
                  'content': [
                    {'type': 'text', 'text': prompt},
                    {
                      'type': 'image_url',
                      'image_url': {'url': dataUri},
                    },
                  ],
                },
              ],
            }),
          )
          .timeout(const Duration(seconds: 75));

      final bodyText = utf8.decode(response.bodyBytes);
      if (response.statusCode == 200) {
        final decoded = jsonDecode(bodyText) as Map<String, dynamic>;
        final choices = decoded['choices'] as List<dynamic>? ?? const [];
        if (choices.isEmpty) {
          throw const GeminiApiException('OpenAI negrąžino analizės atsakymo.');
        }
        final message =
            (choices.first as Map<String, dynamic>)['message'] as Map<String, dynamic>?;
        final content = (message?['content'] as String?) ?? '';
        return _parseJsonTextPayload(content);
      }

      final detail = _extractServerErrorText(bodyText);
      throw GeminiApiException(
        'OpenAI klaida (HTTP ${response.statusCode}): $detail',
        isAuthError: response.statusCode == 401 || response.statusCode == 403,
      );
    } on TimeoutException {
      throw const GeminiApiException(
        'OpenAI analizė užtruko per ilgai. Patikrinkite ryšį ir bandykite dar kartą.',
      );
    } on GeminiApiException {
      rethrow;
    } catch (error) {
      throw GeminiApiException('OpenAI ryšio klaida: $error');
    } finally {
      if (client == null) {
        httpClient.close();
      }
    }
  }

  static Future<DiPhotoAnalysisResult> _analyzeWithAnthropic({
    required String apiKey,
    required String modelName,
    required Uint8List imageBytes,
    required String mimeType,
    required double widthMeters,
    required double heightMeters,
    required String notes,
    required MetalsStore store,
    http.Client? client,
  }) async {
    final prompt = _buildAnalysisPrompt(
      widthMeters: widthMeters,
      heightMeters: heightMeters,
      notes: notes,
      store: store,
    );
    final httpClient = client ?? http.Client();
    try {
      final response = await httpClient
          .post(
            Uri.parse('https://api.anthropic.com/v1/messages'),
            headers: {
              'Content-Type': 'application/json; charset=utf-8',
              'x-api-key': apiKey.trim(),
              'anthropic-version': '2023-06-01',
            },
            body: jsonEncode({
              'model': modelName.trim(),
              'max_tokens': 2048,
              'system': systemInstruction,
              'messages': [
                {
                  'role': 'user',
                  'content': [
                    {
                      'type': 'image',
                      'source': {
                        'type': 'base64',
                        'media_type': mimeType,
                        'data': base64Encode(imageBytes),
                      },
                    },
                    {'type': 'text', 'text': prompt},
                  ],
                },
              ],
            }),
          )
          .timeout(const Duration(seconds: 75));

      final bodyText = utf8.decode(response.bodyBytes);
      if (response.statusCode == 200) {
        final decoded = jsonDecode(bodyText) as Map<String, dynamic>;
        final contentList = decoded['content'] as List<dynamic>? ?? const [];
        final textBuffer = StringBuffer();
        for (final item in contentList) {
          if (item is Map<String, dynamic> && item['type'] == 'text') {
            textBuffer.write(item['text'] ?? '');
          }
        }
        return _parseJsonTextPayload(textBuffer.toString());
      }

      final detail = _extractServerErrorText(bodyText);
      throw GeminiApiException(
        'Anthropic Claude klaida (HTTP ${response.statusCode}): $detail',
        isAuthError: response.statusCode == 401 || response.statusCode == 403,
      );
    } on TimeoutException {
      throw const GeminiApiException(
        'Anthropic Claude analizė užtruko per ilgai. Bandykite dar kartą.',
      );
    } on GeminiApiException {
      rethrow;
    } catch (error) {
      throw GeminiApiException('Anthropic Claude ryšio klaida: $error');
    } finally {
      if (client == null) {
        httpClient.close();
      }
    }
  }

  static Future<DiPhotoAnalysisResult> analyzePhoto({
    required String apiKey,
    required Uint8List imageBytes,
    required String mimeType,
    required double widthMeters,
    required double heightMeters,
    required String notes,
    required MetalsStore store,
    String? modelName,
    http.Client? client,
  }) async {
    final trimmedKey = apiKey.trim();
    if (trimmedKey.isEmpty) {
      throw const GeminiApiException(
        'Neįvestas Google Gemini API raktas.',
        isAuthError: true,
      );
    }

    final resolvedModel = (modelName ?? '').trim().isNotEmpty
        ? modelName!.trim()
        : AiAnalysisProvider.gemini.defaultModel;
    final requestUri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$resolvedModel:generateContent',
    );

    final body = buildRequestBody(
      imageBytes: imageBytes,
      mimeType: mimeType,
      widthMeters: widthMeters,
      heightMeters: heightMeters,
      notes: notes,
      store: store,
    );

    final httpClient = client ?? http.Client();
    try {
      final response = await httpClient
          .post(
            requestUri,
            headers: {
              'Content-Type': 'application/json; charset=utf-8',
              'x-goog-api-key': trimmedKey,
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 60));

      final bodyText = utf8.decode(response.bodyBytes);
      if (response.statusCode == 200) {
        return parseGeminiResponse(bodyText);
      }

      final detail = _extractServerErrorText(bodyText);
      throw GeminiApiException(
        'Google Gemini klaida (HTTP ${response.statusCode}): $detail',
        isAuthError: response.statusCode == 400 ||
            response.statusCode == 401 ||
            response.statusCode == 403,
      );
    } on TimeoutException {
      throw const GeminiApiException(
        'Google Gemini analizė užtruko per ilgai. Patikrinkite interneto ryšį ir bandykite dar kartą.',
      );
    } on GeminiApiException {
      rethrow;
    } catch (error) {
      throw GeminiApiException(
        'Nepavyko prisijungti prie Google Gemini API: $error',
      );
    } finally {
      if (client == null) {
        httpClient.close();
      }
    }
  }
}

double _toDouble(dynamic value) {
  if (value is num) {
    return value.toDouble();
  }
  if (value is String) {
    return double.tryParse(value.trim().replaceAll(',', '.')) ?? 0.0;
  }
  return 0.0;
}
