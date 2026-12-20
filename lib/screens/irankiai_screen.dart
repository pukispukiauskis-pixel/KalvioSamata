import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/cutting_plan.dart';
import '../models/estimate.dart';
import '../models/metal_item.dart';
import '../services/estimate_storage.dart';
import '../services/metals_store.dart';
import '../services/workshop_calculators.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../utils/responsive.dart';
import '../widgets/app_version_badge.dart';
import 'pjovimo_ziniarastis_screen.dart';

class IrankiaiScreen extends StatefulWidget {
  const IrankiaiScreen({
    super.key,
    this.initialInnerWidthMm,
    this.initialLeafWidthMm,
    this.initialLeafHeightMm,
    this.returnCutDirectly = false,
    this.initialTabIndex = 0,
  });

  final double? initialInnerWidthMm;
  final double? initialLeafWidthMm;
  final double? initialLeafHeightMm;

  /// When opened from [PjovimoZiniarastisScreen], adding cut parts pops and returns
  /// the created `List<CutPartSpec>` directly to the active cutting plan.
  final bool returnCutDirectly;
  final int initialTabIndex;

  @override
  State<IrankiaiScreen> createState() => _IrankiaiScreenState();
}

class _IrankiaiScreenState extends State<IrankiaiScreen> {
  final MetalsStore _metalsStore = MetalsStore.instance;
  final EstimateStorage _storage = EstimateStorage();

  // 1. Strypų tarpų skaičiuoklė
  late final TextEditingController _innerWidthController;
  final TextEditingController _barThicknessController =
      TextEditingController(text: '12');
  final TextEditingController _desiredGapController =
      TextEditingController(text: '100');

  // 2. Įstrižainės skaičiuoklė
  late final TextEditingController _diagWidthController;
  late final TextEditingController _diagHeightController;

  // 3. Arkos ilgio ir strypų po arka skaičiuoklė
  ArchType _archType = ArchType.simple;
  late final TextEditingController _archChordController;
  final TextEditingController _archRiseController =
      TextEditingController(text: '250');
  final TextEditingController _archAllowanceController =
      TextEditingController(text: '100');

  // 3b. Vertikalūs strypai po arka
  bool _archBarsEnabled = true;
  final TextEditingController _archBarThicknessController =
      TextEditingController(text: '12');
  final TextEditingController _archBarDesiredGapController =
      TextEditingController(text: '110');
  final TextEditingController _archBarBaseHeightController =
      TextEditingController(text: '1100');
  final TextEditingController _archBarTrimAllowanceController =
      TextEditingController(text: '0');
  int _archLeafCount = 2;
  String _selectedArchBarMetalId = 'solid_bar_12x12';

  // 4. Laiptų turėklų (nuolydžio) skaičiuoklė
  bool _stairBySingleStep = false;
  final TextEditingController _stairTotalRiseController =
      TextEditingController(text: '2040');
  final TextEditingController _stairTotalRunController =
      TextEditingController(text: '3000');
  final TextEditingController _stairStepRiseController =
      TextEditingController(text: '170');
  final TextEditingController _stairStepDepthController =
      TextEditingController(text: '280');
  final TextEditingController _stairStepCountController =
      TextEditingController(text: '12');

  // 5. Stumdomų (gembinių) vartų geometrijos skaičiuoklė
  final TextEditingController _slidingOpeningController =
      TextEditingController(text: '4500');
  double _slidingTailPercent = 35.0;
  final TextEditingController _slidingHeightController =
      TextEditingController(text: '1500');

  // 6. Horizontalių profilių (žaliuzių / tvoralenčių) užpildo skaičiuoklė
  final TextEditingController _slatFrameHeightController =
      TextEditingController(text: '1400');
  late final TextEditingController _slatFrameWidthController;
  final TextEditingController _slatWidthController =
      TextEditingController(text: '80');
  final TextEditingController _slatDesiredGapController =
      TextEditingController(text: '15');

  // 7. Žiedų ir lankstomų ruošinių ilgio skaičiuoklė
  final TextEditingController _ringDiameterController =
      TextEditingController(text: '150');
  RingDiameterMode _ringDiameterMode = RingDiameterMode.outer;
  final TextEditingController _ringThicknessController =
      TextEditingController(text: '12');

  @override
  void initState() {
    super.initState();
    _metalsStore.ensureLoaded().then((_) {
      if (mounted) {
        setState(() {});
      }
    });

    final initInner = widget.initialInnerWidthMm ?? 2465.0;
    final initLeafW = widget.initialLeafWidthMm ?? 2565.0;
    final initLeafH = widget.initialLeafHeightMm ?? 1500.0;

    _innerWidthController = TextEditingController(
      text: formatCompactNumber(initInner),
    );
    _diagWidthController = TextEditingController(
      text: formatCompactNumber(initLeafW),
    );
    _diagHeightController = TextEditingController(
      text: formatCompactNumber(initLeafH),
    );
    _archChordController = TextEditingController(
      text: formatCompactNumber(initInner),
    );
    _slatFrameWidthController = TextEditingController(
      text: formatCompactNumber(initInner),
    );
  }

  @override
  void dispose() {
    _innerWidthController.dispose();
    _barThicknessController.dispose();
    _desiredGapController.dispose();
    _diagWidthController.dispose();
    _diagHeightController.dispose();
    _archChordController.dispose();
    _archRiseController.dispose();
    _archAllowanceController.dispose();
    _archBarThicknessController.dispose();
    _archBarDesiredGapController.dispose();
    _archBarBaseHeightController.dispose();
    _archBarTrimAllowanceController.dispose();
    _stairTotalRiseController.dispose();
    _stairTotalRunController.dispose();
    _stairStepRiseController.dispose();
    _stairStepDepthController.dispose();
    _stairStepCountController.dispose();
    _slidingOpeningController.dispose();
    _slidingHeightController.dispose();
    _slatFrameHeightController.dispose();
    _slatFrameWidthController.dispose();
    _slatWidthController.dispose();
    _slatDesiredGapController.dispose();
    _ringDiameterController.dispose();
    _ringThicknessController.dispose();
    super.dispose();
  }

  Future<void> _deliverCutsToCuttingPlan({
    required List<CutPartSpec> cutParts,
    required String fallbackEstimateTitle,
    Estimate? targetEstimate,
  }) async {
    if (cutParts.isEmpty || !mounted) {
      return;
    }
    if (widget.returnCutDirectly) {
      Navigator.of(context).pop(cutParts);
      return;
    }

    if (targetEstimate != null) {
      final updated = targetEstimate.copyWith(
        updatedAt: DateTime.now(),
        cutParts: [...targetEstimate.cutParts, ...cutParts],
      );
      await _storage.upsertEstimate(updated);
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Pridėta į „${targetEstimate.title}“ (${cutParts.length} poz.)',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      await Navigator.of(context).push<Estimate>(
        MaterialPageRoute(
          builder: (context) => PjovimoZiniarastisScreen(
            estimate: updated,
            persistChanges: true,
          ),
        ),
      );
    } else {
      final adHocEstimate = Estimate(
        id: '',
        title: fallbackEstimateTitle,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        metals: const [],
        cutParts: cutParts,
      );
      await Navigator.of(context).push<Estimate>(
        MaterialPageRoute(
          builder: (context) => PjovimoZiniarastisScreen(
            estimate: adHocEstimate,
            persistChanges: false,
          ),
        ),
      );
    }
  }

  Future<void> _openSingleCutToCuttingSheet({
    required String sheetTitle,
    required double lengthMm,
    required int defaultQuantity,
    required List<int> quantityChoices,
    required String preferredMetalId,
    required String fallbackMetalId,
    required String cutLabel,
    required CutPartCategory category,
    required String adHocTitle,
    bool lockQuantityToDefault = false,
  }) async {
    await _metalsStore.ensureLoaded();
    final estimates = await _storage.loadEstimates();
    if (!mounted) {
      return;
    }

    final linearMetals = _metalsStore.items
        .where((item) => item.unit == MetalUnit.meter)
        .toList();
    if (linearMetals.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Metalų kataloge nėra linijinių profilių.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final defaultMetal = _metalsStore.findById(preferredMetalId) ??
        _metalsStore.findById(fallbackMetalId) ??
        linearMetals.first;

    final selection = await showModalBottomSheet<_SingleCutSelection>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (context) => _SingleCutToCuttingSheet(
        sheetTitle: sheetTitle,
        lengthMm: lengthMm,
        linearMetals: linearMetals,
        initialMetal: defaultMetal,
        initialQuantity: defaultQuantity,
        quantityChoices: quantityChoices,
        lockQuantityToDefault: lockQuantityToDefault,
        savedEstimates: widget.returnCutDirectly ? const [] : estimates,
        directReturnMode: widget.returnCutDirectly,
      ),
    );

    if (selection == null || !mounted) {
      return;
    }

    final roundedMeters = (lengthMm.round()) / 1000.0;
    final cutPart = CutPartSpec(
      id: 'tool_cut_${DateTime.now().microsecondsSinceEpoch}',
      metalId: selection.metal.id,
      metalName: selection.metal.name,
      lengthMeters: roundedMeters,
      quantity: selection.quantity,
      label: cutLabel,
      category: category,
      role: CutPartRole.none,
    );

    await _deliverCutsToCuttingPlan(
      cutParts: [cutPart],
      fallbackEstimateTitle: adHocTitle,
      targetEstimate: selection.targetEstimate,
    );
  }

  Future<void> _addArchToCuttingPlan(ArchRollResult result) {
    final isSCurve = result.archType == ArchType.sCurve;
    final radiusSuffix = result.radiusMm != null
        ? (isSCurve
            ? ' (R_S ${result.radiusMm!.round()} mm)'
            : ' (R ${result.radiusMm!.round()} mm)')
        : '';
    final labelPrefix = isSCurve ? 'Valcuota S-arka' : 'Valcuota arka';
    return _openSingleCutToCuttingSheet(
      sheetTitle: 'Pridėti arkos vamzdį į Pjovimo žiniaraštį',
      lengthMm: result.fullCutLengthMm,
      defaultQuantity: _archLeafCount,
      quantityChoices: const [1, 2, 3, 4],
      preferredMetalId: 'pipe_50x50x2',
      fallbackMetalId: 'pipe_60x40x2',
      cutLabel: '$labelPrefix$radiusSuffix',
      category: CutPartCategory.frame,
      adHocTitle: '$labelPrefix (${result.chordMm.round()} mm)',
    );
  }

  Future<void> _addArchBarsToCuttingPlan(ArchBarsResult result) async {
    await _metalsStore.ensureLoaded();
    final estimates = await _storage.loadEstimates();
    if (!mounted) {
      return;
    }

    final linearMetals = _metalsStore.items
        .where((item) => item.unit == MetalUnit.meter)
        .toList();
    if (linearMetals.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Metalų kataloge nėra linijinių profilių.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final chosenMetal = linearMetals.firstWhere(
      (m) => m.id == _selectedArchBarMetalId,
      orElse: () => linearMetals.firstWhere(
        (m) => m.id == 'solid_bar_12x12',
        orElse: () => linearMetals.first,
      ),
    );

    Estimate? targetEstimate;
    if (!widget.returnCutDirectly && estimates.isNotEmpty) {
      final picked = await showModalBottomSheet<({bool confirmed, Estimate? estimate})>(
        context: context,
        isScrollControlled: true,
        backgroundColor: AppColors.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        builder: (context) => _ArchBarsTargetEstimateSheet(
          result: result,
          metalName: chosenMetal.name,
          savedEstimates: estimates,
        ),
      );
      if (picked == null || !picked.confirmed || !mounted) {
        return;
      }
      targetEstimate = picked.estimate;
    }

    final ts = DateTime.now().microsecondsSinceEpoch;
    final tag = result.archType == ArchType.sCurve ? 'S-arka' : 'arka';
    final cutParts = [
      for (final bar in result.bars)
        CutPartSpec(
          id: 'arch_bar_${ts}_${bar.index}',
          metalId: chosenMetal.id,
          metalName: chosenMetal.name,
          lengthMeters: bar.cutLengthMeters,
          quantity: bar.quantity,
          label: 'Strypas #${bar.index} ($tag)',
          category: CutPartCategory.verticalBar,
          role: CutPartRole.none,
        ),
    ];

    await _deliverCutsToCuttingPlan(
      cutParts: cutParts,
      fallbackEstimateTitle:
          'Strypai po ${result.archType == ArchType.sCurve ? 'S-arka' : 'arka'} (${result.totalBarCount} vnt.)',
      targetEstimate: targetEstimate,
    );
  }

  Future<void> _addStairHandrailToCuttingPlan(StairRailingResult result) {
    return _openSingleCutToCuttingSheet(
      sheetTitle: 'Pridėti porankį į Pjovimo žiniaraštį',
      lengthMm: result.handrailLengthMm,
      defaultQuantity: 1,
      quantityChoices: const [1, 2, 3, 4],
      preferredMetalId: 'flat_handrail_40x8',
      fallbackMetalId: 'pipe_40x40x2',
      cutLabel:
          'Laiptų porankis (${formatDecimal(result.slopeAngleDeg, decimals: 1)}°)',
      category: CutPartCategory.frame,
      adHocTitle: 'Laiptų turėklas (${result.handrailLengthMm.round()} mm)',
    );
  }

  Future<void> _addHorizontalSlatsToCuttingPlan(HorizontalSlatsResult result) {
    return _openSingleCutToCuttingSheet(
      sheetTitle: 'Pridėti horizontalius profilius',
      lengthMm: result.innerFrameWidthMm,
      defaultQuantity: result.slatCount,
      quantityChoices: [
        result.slatCount,
        result.slatCount * 2,
      ],
      preferredMetalId: 'pipe_60x40x2',
      fallbackMetalId: 'pipe_40x20x2',
      cutLabel:
          'Horizontalus profilis (${formatCompactNumber(result.slatWidthMm)} mm)',
      category: CutPartCategory.custom,
      adHocTitle:
          'Žaliuzių užpildas (${result.slatCount} vnt. × ${result.innerFrameWidthMm.round()} mm)',
      lockQuantityToDefault: false,
    );
  }

  Future<void> _addRingBlankToCuttingPlan(RingBlankResult result) {
    return _openSingleCutToCuttingSheet(
      sheetTitle: 'Pridėti žiedo ruošinį į Pjovimo žiniaraštį',
      lengthMm: result.cutLengthMm,
      defaultQuantity: 4,
      quantityChoices: const [1, 2, 4, 8, 12],
      preferredMetalId: 'solid_bar_12x12',
      fallbackMetalId: 'flat_20x4',
      cutLabel: 'Žiedo ruošinys (Ø${formatCompactNumber(result.diameterMm)} mm)',
      category: CutPartCategory.ornamentBlank,
      adHocTitle:
          'Žiedo ruošiniai (Ø${formatCompactNumber(result.diameterMm)} mm)',
    );
  }

  Future<void> _addSlidingGatePartsToCuttingPlan(
    SlidingGateGeometryResult result,
  ) async {
    await _metalsStore.ensureLoaded();
    final estimates = await _storage.loadEstimates();
    if (!mounted) {
      return;
    }

    final linearMetals = _metalsStore.items
        .where((item) => item.unit == MetalUnit.meter)
        .toList();
    if (linearMetals.isEmpty) {
      return;
    }

    final defaultRail = _metalsStore.findById('c_rail_70x70x4') ??
        _metalsStore.findById('c_rail_80x80x5') ??
        linearMetals.first;
    final defaultFrame = _metalsStore.findById('pipe_60x40x2') ??
        _metalsStore.findById('pipe_50x50x2') ??
        linearMetals.first;

    final selection = await showModalBottomSheet<_SlidingGatePartsSelection>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (context) => _SlidingGatePartsSheet(
        result: result,
        linearMetals: linearMetals,
        initialRailMetal: defaultRail,
        initialFrameMetal: defaultFrame,
        savedEstimates: widget.returnCutDirectly ? const [] : estimates,
        directReturnMode: widget.returnCutDirectly,
      ),
    );

    if (selection == null || !mounted) {
      return;
    }

    final ts = DateTime.now().microsecondsSinceEpoch;
    final parts = <CutPartSpec>[];

    if (selection.includeRail) {
      parts.add(
        CutPartSpec(
          id: 'sg_rail_$ts',
          metalId: selection.railMetal.id,
          metalName: selection.railMetal.name,
          lengthMeters: result.totalRailLengthMm.round() / 1000.0,
          quantity: 1,
          label: 'Gembinis bėgis',
          category: CutPartCategory.rail,
          role: CutPartRole.rail,
        ),
      );
    }
    if (selection.includeDiagonal) {
      parts.add(
        CutPartSpec(
          id: 'sg_diag_$ts',
          metalId: selection.frameMetal.id,
          metalName: selection.frameMetal.name,
          lengthMeters: result.tailDiagonalLengthMm.round() / 1000.0,
          quantity: 1,
          label:
              'Atsvaros įstrižainė (${formatDecimal(result.diagonalBottomAngleDeg, decimals: 1)}°/${formatDecimal(result.diagonalTopAngleDeg, decimals: 1)}°)',
          category: CutPartCategory.frame,
          role: CutPartRole.none,
        ),
      );
    }
    if (selection.includeFrame) {
      parts.addAll([
        CutPartSpec(
          id: 'sg_top_$ts',
          metalId: selection.frameMetal.id,
          metalName: selection.frameMetal.name,
          lengthMeters: result.openingWidthMm.round() / 1000.0,
          quantity: 1,
          label: 'Rėmo viršus (stumdomi)',
          category: CutPartCategory.frame,
          role: CutPartRole.none,
        ),
        CutPartSpec(
          id: 'sg_posts_$ts',
          metalId: selection.frameMetal.id,
          metalName: selection.frameMetal.name,
          lengthMeters: result.gateHeightMm.round() / 1000.0,
          quantity: 2,
          label: 'Rėmo statramstis',
          category: CutPartCategory.frame,
          role: CutPartRole.none,
        ),
      ]);
    }

    await _deliverCutsToCuttingPlan(
      cutParts: parts,
      fallbackEstimateTitle:
          'Stumdomi vartai ${formatCompactNumber(result.openingWidthMm / 1000.0)} × ${formatCompactNumber(result.gateHeightMm / 1000.0)} m',
      targetEstimate: selection.targetEstimate,
    );
  }

  @override
  Widget build(BuildContext context) {
    final barResult = WorkshopCalculators.calculateBarSpacing(
      innerFrameWidthMm: parseNonNegativeDouble(_innerWidthController.text),
      barThicknessMm: parseNonNegativeDouble(_barThicknessController.text),
      desiredGapMm: parseNonNegativeDouble(_desiredGapController.text),
    );
    final diagResult = WorkshopCalculators.calculateDiagonal(
      widthMm: parseNonNegativeDouble(_diagWidthController.text),
      heightMm: parseNonNegativeDouble(_diagHeightController.text),
    );
    final archWidthMm = parseNonNegativeDouble(_archChordController.text);
    final archRiseMm = parseNonNegativeDouble(_archRiseController.text);
    final archResult = WorkshopCalculators.calculateArchRoll(
      chordMm: archWidthMm,
      riseMm: archRiseMm,
      bendAllowanceMm: parseNonNegativeDouble(_archAllowanceController.text),
      archType: _archType,
    );
    final archBarsResult = _archBarsEnabled
        ? WorkshopCalculators.calculateArchVerticalBars(
            archType: _archType,
            innerWidthMm: archWidthMm,
            archRiseMm: archRiseMm,
            barThicknessMm:
                parseNonNegativeDouble(_archBarThicknessController.text),
            desiredGapMm:
                parseNonNegativeDouble(_archBarDesiredGapController.text),
            baseBarHeightMm:
                parseNonNegativeDouble(_archBarBaseHeightController.text),
            trimAllowanceMm:
                parseNonNegativeDouble(_archBarTrimAllowanceController.text),
            leafCount: _archLeafCount,
          )
        : null;

    final stairRiseMm = _stairBySingleStep
        ? parseNonNegativeDouble(_stairStepRiseController.text) *
            (int.tryParse(_stairStepCountController.text.trim()) ?? 0)
        : parseNonNegativeDouble(_stairTotalRiseController.text);
    final stairRunMm = _stairBySingleStep
        ? parseNonNegativeDouble(_stairStepDepthController.text) *
            (int.tryParse(_stairStepCountController.text.trim()) ?? 0)
        : parseNonNegativeDouble(_stairTotalRunController.text);
    final stairResult = WorkshopCalculators.calculateStairRailing(
      totalRiseMm: stairRiseMm,
      totalRunMm: stairRunMm,
    );

    final slidingResult = WorkshopCalculators.calculateSlidingGateGeometry(
      openingWidthMm: parseNonNegativeDouble(_slidingOpeningController.text),
      tailPercent: _slidingTailPercent,
      gateHeightMm: parseNonNegativeDouble(_slidingHeightController.text),
    );

    final slatsResult = WorkshopCalculators.calculateHorizontalSlats(
      innerFrameHeightMm:
          parseNonNegativeDouble(_slatFrameHeightController.text),
      innerFrameWidthMm: parseNonNegativeDouble(_slatFrameWidthController.text),
      slatWidthMm: parseNonNegativeDouble(_slatWidthController.text),
      desiredGapMm: parseNonNegativeDouble(_slatDesiredGapController.text),
    );

    final ringResult = WorkshopCalculators.calculateRingBlank(
      diameterMm: parseNonNegativeDouble(_ringDiameterController.text),
      diameterMode: _ringDiameterMode,
      materialThicknessMm:
          parseNonNegativeDouble(_ringThicknessController.text),
    );

    return DefaultTabController(
      length: 7,
      initialIndex: widget.initialTabIndex.clamp(0, 6),
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Dirbtuvių įrankiai'),
          actions: const [
            AppVersionBadge(),
          ],
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            indicatorColor: AppColors.accent,
            labelColor: AppColors.accent,
            unselectedLabelColor: AppColors.textSecondary,
            labelStyle: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
            tabs: [
              Tab(text: 'Strypų tarpai'),
              Tab(text: 'Įstrižainė'),
              Tab(text: 'Arkos ilgis'),
              Tab(text: 'Laiptų turėklai'),
              Tab(text: 'Stumdomi vartai'),
              Tab(text: 'Žaliuzės / lentos'),
              Tab(text: 'Žiedai / ruošiniai'),
            ],
          ),
        ),
        body: SafeArea(
          child: DesktopCenteredBody(
            maxWidth: 900,
            child: TabBarView(
              children: [
                _buildBarSpacingTab(barResult),
                _buildDiagonalTab(diagResult),
                _buildArchRollTab(archResult, archBarsResult),
                _buildStairRailingTab(stairResult),
                _buildSlidingGateTab(slidingResult),
                _buildHorizontalSlatsTab(slatsResult),
                _buildRingBlankTab(ringResult),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBarSpacingTab(BarSpacingResult? result) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _CalcHeader(
                  icon: Icons.view_week_rounded,
                  title: 'Strypų tarpų skaičiuoklė',
                  subtitle:
                      'Apskaičiuoja idealiai vienodus tarpus tarp vertikalių strypų milimetrais.',
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _innerWidthController,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Vidinis rėmo plotis (mm)',
                    hintText: 'pvz., 2465',
                    suffixText: 'mm',
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _barThicknessController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Strypo storis (mm)',
                          hintText: '12',
                          suffixText: 'mm',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _desiredGapController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Norimas tarpas (mm)',
                          hintText: '100',
                          suffixText: 'mm',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final thick in [10, 12, 14, 15, 16, 20])
                      _QuickMmChip(
                        label: '$thick mm strypas',
                        onTap: () {
                          setState(() {
                            _barThicknessController.text = '$thick';
                          });
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        if (result != null)
          _ResultCard(
            accentLabel: 'Tikslus tarpas tarp strypų',
            accentValue: '${formatDecimal(result.exactGapMm, decimals: 1)} mm',
            rows: [
              _ResultMetricRow(
                label: 'Tikslus strypų skaičius',
                value: '${result.barCount} vnt.',
                bold: true,
              ),
              _ResultMetricRow(
                label: 'Tarpų skaičius',
                value: '${result.spaceCount} tarpai',
              ),
              _ResultMetricRow(
                label: 'Žingsnis (nuo centro iki centro)',
                value:
                    '${formatDecimal(result.centerToCenterMm, decimals: 1)} mm',
                bold: true,
              ),
            ],
          )
        else
          const _EmptyCalcHint(
            text: 'Įveskite vidinį rėmo plotį ir pageidaujamą tarpą milimetrais.',
          ),
      ],
    );
  }

  Widget _buildDiagonalTab(DiagonalResult? result) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _CalcHeader(
                  icon: Icons.square_foot_rounded,
                  title: 'Įstrižainės skaičiuoklė',
                  subtitle:
                      'Tiksli stačiojo kampo (90°) patikra virinant vartų ar tvoros rėmą.',
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _diagWidthController,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Varčios plotis (mm)',
                    hintText: 'pvz., 2565',
                    suffixText: 'mm',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _diagHeightController,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Varčios aukštis (mm)',
                    hintText: 'pvz., 1500',
                    suffixText: 'mm',
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        if (result != null)
          _ResultCard(
            accentLabel: 'Tiksli įstrižainė (√(a² + b²))',
            accentValue: '${formatDecimal(result.diagonalMm, decimals: 1)} mm',
            rows: [
              _ResultMetricRow(
                label: 'Suapvalinta iki milimetro',
                value: '${result.diagonalMm.round()} mm',
                bold: true,
              ),
              _ResultMetricRow(
                label: 'Metrais',
                value:
                    '${formatDecimal(result.diagonalMm / 1000.0, decimals: 3)} m',
              ),
              _ResultMetricRow(
                label: 'Matmenys (a × b)',
                value:
                    '${formatCompactNumber(result.widthMm)} × ${formatCompactNumber(result.heightMm)} mm',
              ),
            ],
          )
        else
          const _EmptyCalcHint(
            text: 'Įveskite varčios plotį ir aukštį milimetrais.',
          ),
      ],
    );
  }

  Widget _buildArchRollTab(
    ArchRollResult? result,
    ArchBarsResult? barsResult,
  ) {
    final isSCurve = _archType == ArchType.sCurve;
    final linearMetals = _metalsStore.items
        .where((item) => item.unit == MetalUnit.meter)
        .toList();
    final activeBarMetalId = linearMetals.any((m) => m.id == _selectedArchBarMetalId)
        ? _selectedArchBarMetalId
        : (linearMetals.any((m) => m.id == 'solid_bar_12x12')
            ? 'solid_bar_12x12'
            : (linearMetals.isNotEmpty ? linearMetals.first.id : null));

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 32),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _CalcHeader(
                  icon: Icons.architecture_rounded,
                  title: 'Arkos ilgio skaičiuoklė (valcavimui)',
                  subtitle:
                      'Paprastos arba S formos (dvigubo linkio) arkos valcavimo spindulys, ilgis ir strypai po arka.',
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final type in ArchType.values)
                      _SelectPill(
                        label: type.label,
                        selected: _archType == type,
                        onTap: () => setState(() => _archType = type),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _archChordController,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: _archLeafCount == 1
                        ? 'Angos / arkos vidinis plotis W (mm)'
                        : 'Vienos varčios vidinis plotis W (mm)',
                    hintText: 'pvz., 2465',
                    suffixText: 'mm',
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _archRiseController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Pakilimo aukštis H (mm)',
                          hintText: '250',
                          suffixText: 'mm',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _archAllowanceController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Atsarga valcų galams (mm)',
                          hintText: '100',
                          suffixText: 'mm',
                        ),
                      ),
                    ),
                  ],
                ),
                if (result != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    height: 92,
                    decoration: BoxDecoration(
                      color: AppColors.background,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: CustomPaint(
                      painter: _ArchSchematicPainter(
                        archResult: result,
                        barsResult: barsResult,
                      ),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        if (result != null) ...[
          _ResultCard(
            accentLabel: 'Pilnas pjovimo ilgis su atsarga',
            accentValue:
                '${formatDecimal(result.fullCutLengthMm, decimals: 1)} mm',
            rows: [
              _ResultMetricRow(
                label: isSCurve
                    ? 'Lenkimo spindulys R_S (kiekvienai pusei)'
                    : 'Lenkimo spindulys R',
                value: result.radiusMm != null
                    ? '${formatDecimal(result.radiusMm!, decimals: 1)} mm'
                    : 'Tiesi atkarpa (∞)',
                bold: true,
              ),
              if (isSCurve && result.inflectionPointXmm != null) ...[
                _ResultMetricRow(
                  label: 'Perėjimo (apvertimo) taškas (W / 2)',
                  value:
                      '${formatDecimal(result.inflectionPointXmm!, decimals: 1)} mm',
                  bold: true,
                ),
                if (result.rollerFlipMarkMm != null)
                  _ResultMetricRow(
                    label: 'Apvertimo žyma ant vamzdžio (su atsarga)',
                    value:
                        '${formatDecimal(result.rollerFlipMarkMm!, decimals: 1)} mm nuo galo',
                  ),
              ],
              _ResultMetricRow(
                label: 'Grynasis arkos ilgis',
                value:
                    '${formatDecimal(result.netArcLengthMm, decimals: 1)} mm',
              ),
              _ResultMetricRow(
                label: 'Atsarga valcų galams',
                value: '+${formatCompactNumber(result.bendAllowanceMm)} mm',
              ),
              _ResultMetricRow(
                label: 'Pilnas pjovimo ilgis (m)',
                value:
                    '${formatDecimal(result.fullCutLengthMeters, decimals: 3)} m',
                bold: true,
              ),
            ],
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => _addArchToCuttingPlan(result),
            icon: const Icon(Icons.content_cut_rounded),
            label: const Text('Pridėti arkos vamzdį į Pjovimo žiniaraštį'),
          ),
        ] else
          const _EmptyCalcHint(
            text: 'Įveskite varčios vidinį plotį W ir pakilimo aukštį H milimetrais.',
          ),

        // -------------------------------------------------------------------
        // 3B. VERTIKALIŲ STRYPŲ PO ARKA SKAIČIUOKLĖ
        // -------------------------------------------------------------------
        const SizedBox(height: 18),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: AppColors.accentSoft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.bar_chart_rounded,
                        color: AppColors.accent,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Vertikalūs strypai po arka',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          Text(
                            'Tikslūs skirtingo ilgio strypai su vienodais tarpais',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: _archBarsEnabled,
                      onChanged: (v) => setState(() => _archBarsEnabled = v),
                    ),
                  ],
                ),
                if (_archBarsEnabled) ...[
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _archBarThicknessController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Strypo storis (mm)',
                            hintText: '12',
                            suffixText: 'mm',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _archBarDesiredGapController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Norimas tarpas (mm)',
                            hintText: '110',
                            suffixText: 'mm',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: _archBarBaseHeightController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Bazinis aukštis prie šono (mm)',
                            hintText: '1100',
                            suffixText: 'mm',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: _archBarTrimAllowanceController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Atsarga (mm)',
                            hintText: '0',
                            suffixText: 'mm',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Varčių skaičius',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      _SelectPill(
                        label: '1 varčia (×1)',
                        selected: _archLeafCount == 1,
                        onTap: () => setState(() => _archLeafCount = 1),
                      ),
                      _SelectPill(
                        label: '2 simetriškos varčios (×2)',
                        selected: _archLeafCount == 2,
                        onTap: () => setState(() => _archLeafCount = 2),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),

        if (_archBarsEnabled && barsResult != null) ...[
          const SizedBox(height: 12),
          _ResultCard(
            accentLabel: 'Tikslus tarpas tarp strypų po arka',
            accentValue:
                '${formatDecimal(barsResult.exactGapMm, decimals: 1)} mm',
            rows: [
              _ResultMetricRow(
                label: 'Strypų skaičius (1 varčioje)',
                value: '${barsResult.barsPerLeaf} vnt.',
                bold: true,
              ),
              _ResultMetricRow(
                label: 'Žingsnis (nuo centro iki centro)',
                value:
                    '${formatDecimal(barsResult.centerToCenterMm, decimals: 1)} mm',
              ),
              _ResultMetricRow(
                label: 'Bendras strypų kiekis (×${barsResult.leafCount})',
                value: '${barsResult.totalBarCount} vnt.',
                bold: true,
              ),
              _ResultMetricRow(
                label: 'Bendras bėginių metrų ilgis',
                value: '${formatDecimal(barsResult.totalLinearMeters, decimals: 2)} m',
                bold: true,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Strypų ilgiai (iš kairės į dešinę)',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        barsResult.archType.shortLabel,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.accent,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final bar in barsResult.bars)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceElevated,
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Text(
                            '#${bar.index}: ${bar.roundedCutLengthMm} mm (${bar.quantity} vnt.)',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (linearMetals.isNotEmpty && activeBarMetalId != null) ...[
                    const SizedBox(height: 14),
                    DropdownButtonFormField<String>(
                      initialValue: activeBarMetalId,
                      dropdownColor: AppColors.surfaceElevated,
                      decoration: const InputDecoration(
                        labelText: 'Strypų metalo profilis',
                      ),
                      items: [
                        for (final item in linearMetals)
                          DropdownMenuItem(
                            value: item.id,
                            child: Text(
                              item.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (val) {
                        if (val != null) {
                          setState(() => _selectedArchBarMetalId = val);
                        }
                      },
                    ),
                  ],
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () => _addArchBarsToCuttingPlan(barsResult),
                    icon: const Icon(Icons.playlist_add_check_rounded),
                    label: const Text(
                      'Perkelti visus strypus į Pjovimo žiniaraštį',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ] else if (_archBarsEnabled) ...[
          const SizedBox(height: 10),
          const _EmptyCalcHint(
            text:
                'Įveskite bazinį strypo aukštį prie šono ir pageidaujamą tarpą milimetrais.',
          ),
        ],
      ],
    );
  }

  // -------------------------------------------------------------------------
  // 4. LAIPTŲ TURĖKLŲ (NUOLYDŽIO) SKAIČIUOKLĖ
  // -------------------------------------------------------------------------
  Widget _buildStairRailingTab(StairRailingResult? result) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _CalcHeader(
                  icon: Icons.stairs_outlined,
                  title: 'Laiptų turėklų (nuolydžio) skaičiuoklė',
                  subtitle:
                      'Tikslus nuolydžio kampas, porankio ilgis ir statramsčio pjovimo kampas.',
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _SelectPill(
                      label: 'Bendri matmenys (H × L)',
                      selected: !_stairBySingleStep,
                      onTap: () => setState(() => _stairBySingleStep = false),
                    ),
                    _SelectPill(
                      label: 'Pagal vieną pakopą',
                      selected: _stairBySingleStep,
                      onTap: () => setState(() => _stairBySingleStep = true),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (!_stairBySingleStep)
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _stairTotalRiseController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Pakilimo aukštis H (mm)',
                            hintText: '2040',
                            suffixText: 'mm',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _stairTotalRunController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Horizontalus ilgis L (mm)',
                            hintText: '3000',
                            suffixText: 'mm',
                          ),
                        ),
                      ),
                    ],
                  )
                else ...[
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _stairStepRiseController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Pakopos aukštis (mm)',
                            hintText: '170',
                            suffixText: 'mm',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _stairStepDepthController,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Pakopos gylis (mm)',
                            hintText: '280',
                            suffixText: 'mm',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _stairStepCountController,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Pakopų skaičius (vnt.)',
                      hintText: '12',
                      suffixText: 'vnt.',
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        if (result != null) ...[
          _ResultCard(
            accentLabel: 'Nuolydžio kampas (atan(H / L))',
            accentValue:
                '${formatDecimal(result.slopeAngleDeg, decimals: 1)}°',
            rows: [
              _ResultMetricRow(
                label: 'Tikslus porankio ilgis (√(H² + L²))',
                value:
                    '${formatDecimal(result.handrailLengthMm, decimals: 1)} mm (${formatDecimal(result.handrailLengthMeters, decimals: 3)} m)',
                bold: true,
              ),
              _ResultMetricRow(
                label: 'Pjovimo kampas vertikaliam statramsčiui',
                value:
                    '${formatDecimal(result.verticalPostCutAngleDeg, decimals: 1)}°',
                bold: true,
              ),
              _ResultMetricRow(
                label: 'Bendri matmenys (H × L)',
                value:
                    '${result.totalRiseMm.round()} × ${result.totalRunMm.round()} mm',
              ),
            ],
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: () => _addStairHandrailToCuttingPlan(result),
            icon: const Icon(Icons.content_cut_rounded),
            label: const Text('Pridėti porankį į Pjovimo žiniaraštį'),
          ),
        ] else
          const _EmptyCalcHint(
            text: 'Įveskite pakilimo aukštį H ir horizontalų ilgį L milimetrais.',
          ),
      ],
    );
  }

  // -------------------------------------------------------------------------
  // 5. STUMDOMŲ (GEMBINIŲ) VARTŲ GEOMETRIJOS SKAIČIUOKLĖ
  // -------------------------------------------------------------------------
  Widget _buildSlidingGateTab(SlidingGateGeometryResult? result) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _CalcHeader(
                  icon: Icons.view_carousel_outlined,
                  title: 'Stumdomų (gembinių) vartų geometrija',
                  subtitle:
                      'Atsvaros ilgis, bendras gembės ilgis, atstumas tarp vežimėlių ir įstrižainės kampai.',
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _slidingOpeningController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Pravažiavimo anga (mm)',
                          hintText: '4500',
                          suffixText: 'mm',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _slidingHeightController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Vartų aukštis (mm)',
                          hintText: '1500',
                          suffixText: 'mm',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text(
                  'Atsvaros (uodegos) procentas',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final pct in [30.0, 35.0, 40.0])
                      _SelectPill(
                        label: '${pct.toInt()}%',
                        selected: (_slidingTailPercent - pct).abs() < 0.1,
                        onTap: () => setState(() => _slidingTailPercent = pct),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        if (result != null) ...[
          _ResultCard(
            accentLabel: 'Bendras gembės ilgis (anga + atsvara)',
            accentValue:
                '${result.totalRailLengthMm.round()} mm (${formatDecimal(result.totalRailLengthMeters, decimals: 3)} m)',
            rows: [
              _ResultMetricRow(
                label: 'Atsvaros (uodegos) ilgis (${result.tailPercent.toInt()}%)',
                value: '${result.tailLengthMm.round()} mm',
                bold: true,
              ),
              _ResultMetricRow(
                label: 'Rekomenduojamas atstumas tarp vežimėlių centrų',
                value: '${result.recommendedRollerSpacingMm.round()} mm',
                bold: true,
              ),
              _ResultMetricRow(
                label: 'Atsvaros įstrižainės pjovimo ilgis',
                value:
                    '${formatDecimal(result.tailDiagonalLengthMm, decimals: 1)} mm (${formatDecimal(result.tailDiagonalLengthMeters, decimals: 3)} m)',
                bold: true,
              ),
              _ResultMetricRow(
                label: 'Įstrižainės pjovimo kampai (bėgis / statramstis)',
                value:
                    '${formatDecimal(result.diagonalBottomAngleDeg, decimals: 1)}° / ${formatDecimal(result.diagonalTopAngleDeg, decimals: 1)}°',
              ),
            ],
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: () => _addSlidingGatePartsToCuttingPlan(result),
            icon: const Icon(Icons.content_cut_rounded),
            label: const Text('Pridėti detales į Pjovimo žiniaraštį'),
          ),
        ] else
          const _EmptyCalcHint(
            text: 'Įveskite pravažiavimo angą ir vartų aukštį milimetrais.',
          ),
      ],
    );
  }

  // -------------------------------------------------------------------------
  // 6. HORIZONTALIŲ PROFILIŲ (ŽALIUZIŲ / TVORALENČIŲ) UŽPILDO SKAIČIUOKLĖ
  // -------------------------------------------------------------------------
  Widget _buildHorizontalSlatsTab(HorizontalSlatsResult? result) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _CalcHeader(
                  icon: Icons.view_stream_rounded,
                  title: 'Horizontalių profilių (žaliuzių) užpildas',
                  subtitle:
                      'Apskaičiuoja profilių kiekį, tikslų tarpelį (0,1 mm) ir bendrus bėginius metrus.',
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _slatFrameHeightController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Vidinis rėmo aukštis (mm)',
                          hintText: '1400',
                          suffixText: 'mm',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _slatFrameWidthController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Vidinis rėmo plotis (mm)',
                          hintText: '2465',
                          suffixText: 'mm',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _slatWidthController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Profilio plotis (mm)',
                          hintText: '80',
                          suffixText: 'mm',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _slatDesiredGapController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Norimas tarpelis (mm)',
                          hintText: '15',
                          suffixText: 'mm',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final w in [40, 60, 80, 100, 120])
                      _QuickMmChip(
                        label: '$w mm profilis',
                        onTap: () =>
                            setState(() => _slatWidthController.text = '$w'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        if (result != null) ...[
          _ResultCard(
            accentLabel: 'Tikslus tarpelis tarp profilių',
            accentValue: '${formatDecimal(result.exactGapMm, decimals: 1)} mm',
            rows: [
              _ResultMetricRow(
                label: 'Tikslus profilių skaičius',
                value: '${result.slatCount} vnt.',
                bold: true,
              ),
              _ResultMetricRow(
                label: 'Vienos atkarpos ilgis',
                value:
                    '${result.innerFrameWidthMm.round()} mm (${formatDecimal(result.slatLengthMeters, decimals: 3)} m)',
              ),
              _ResultMetricRow(
                label: 'Bendras bėginių metrų kiekis',
                value: '${formatDecimal(result.totalLinearMeters)} m',
                bold: true,
              ),
            ],
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: () => _addHorizontalSlatsToCuttingPlan(result),
            icon: const Icon(Icons.content_cut_rounded),
            label: const Text('Pridėti į Pjovimo žiniaraštį'),
          ),
        ] else
          const _EmptyCalcHint(
            text:
                'Įveskite vidinį rėmo aukštį, plotį, profilio plotį ir tarpelį milimetrais.',
          ),
      ],
    );
  }

  // -------------------------------------------------------------------------
  // 7. ŽIEDŲ IR LANKSTOMŲ RUOŠINIŲ ILGIO SKAIČIUOKLĖ
  // -------------------------------------------------------------------------
  Widget _buildRingBlankTab(RingBlankResult? result) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _CalcHeader(
                  icon: Icons.radio_button_unchecked_rounded,
                  title: 'Žiedų ir lankstomų ruošinių ilgis',
                  subtitle:
                      'Skaičiavimas pagal neutralią (vidurinę) liniją: π×(D−S) išoriniam arba π×(D+S) vidiniam skersmeniui.',
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final mode in RingDiameterMode.values)
                      _SelectPill(
                        label: mode.label,
                        selected: _ringDiameterMode == mode,
                        onTap: () => setState(() => _ringDiameterMode = mode),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _ringDiameterController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          labelText: _ringDiameterMode == RingDiameterMode.outer
                              ? 'Išorinis skersmuo D (mm)'
                              : 'Vidinis skersmuo D (mm)',
                          hintText: '150',
                          suffixText: 'mm',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _ringThicknessController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Metalo storis S (mm)',
                          hintText: '12',
                          suffixText: 'mm',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final s in [4, 6, 10, 12, 14, 16])
                      _QuickMmChip(
                        label: '$s mm',
                        onTap: () => setState(
                          () => _ringThicknessController.text = '$s',
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        if (result != null) ...[
          _ResultCard(
            accentLabel: 'Tikslus tiesaus ruošinio pjovimo ilgis',
            accentValue: '${formatDecimal(result.cutLengthMm, decimals: 1)} mm',
            rows: [
              _ResultMetricRow(
                label: 'Neutralios linijos skersmuo',
                value:
                    '${formatDecimal(result.neutralDiameterMm, decimals: 1)} mm (${result.diameterMode == RingDiameterMode.outer ? 'D − S' : 'D + S'})',
              ),
              _ResultMetricRow(
                label: 'Suapvalinta iki milimetro',
                value: '${result.cutLengthMm.round()} mm',
                bold: true,
              ),
              _ResultMetricRow(
                label: 'Pjovimo ilgis (m)',
                value:
                    '${formatDecimal(result.cutLengthMeters, decimals: 3)} m',
                bold: true,
              ),
            ],
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: () => _addRingBlankToCuttingPlan(result),
            icon: const Icon(Icons.content_cut_rounded),
            label: const Text('Pridėti į Pjovimo žiniaraštį'),
          ),
        ] else
          const _EmptyCalcHint(
            text:
                'Įveskite žiedo skersmenį D ir metalo storį S (išoriniam žiedui D turi būti didesnis už S).',
          ),
      ],
    );
  }
}

class _SingleCutSelection {
  const _SingleCutSelection({
    required this.metal,
    required this.quantity,
    this.targetEstimate,
  });

  final MetalItem metal;
  final int quantity;
  final Estimate? targetEstimate;
}

class _SingleCutToCuttingSheet extends StatefulWidget {
  const _SingleCutToCuttingSheet({
    required this.sheetTitle,
    required this.lengthMm,
    required this.linearMetals,
    required this.initialMetal,
    required this.initialQuantity,
    required this.quantityChoices,
    required this.lockQuantityToDefault,
    required this.savedEstimates,
    required this.directReturnMode,
  });

  final String sheetTitle;
  final double lengthMm;
  final List<MetalItem> linearMetals;
  final MetalItem initialMetal;
  final int initialQuantity;
  final List<int> quantityChoices;
  final bool lockQuantityToDefault;
  final List<Estimate> savedEstimates;
  final bool directReturnMode;

  @override
  State<_SingleCutToCuttingSheet> createState() =>
      _SingleCutToCuttingSheetState();
}

class _SingleCutToCuttingSheetState extends State<_SingleCutToCuttingSheet> {
  late MetalItem _selectedMetal;
  Estimate? _selectedEstimate;
  late int _quantity;

  @override
  void initState() {
    super.initState();
    _selectedMetal = widget.initialMetal;
    _quantity = widget.initialQuantity;
    if (widget.savedEstimates.isNotEmpty) {
      _selectedEstimate = widget.savedEstimates.first;
    }
  }

  @override
  Widget build(BuildContext context) {
    final lenMeters = (widget.lengthMm.round()) / 1000.0;
    final uniqueChoices = widget.quantityChoices.toSet().toList()..sort();

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              widget.sheetTitle,
              style: const TextStyle(
                fontSize: 17.5,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Pjovimo ilgis: ${formatDecimal(lenMeters, decimals: 3)} m (${widget.lengthMm.round()} mm)',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.accent,
              ),
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<MetalItem>(
              initialValue: _selectedMetal,
              dropdownColor: AppColors.surfaceElevated,
              decoration: const InputDecoration(
                labelText: 'Metalo profilis',
                prefixIcon: Icon(Icons.hardware_rounded),
              ),
              items: [
                for (final item in widget.linearMetals)
                  DropdownMenuItem(
                    value: item,
                    child: Text(item.name, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (val) {
                if (val != null) {
                  setState(() => _selectedMetal = val);
                }
              },
            ),
            if (!widget.lockQuantityToDefault && uniqueChoices.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text(
                'Detalių kiekis (vnt.)',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final qty in uniqueChoices)
                    ChoiceChip(
                      label: Text('$qty vnt.'),
                      selected: _quantity == qty,
                      onSelected: (_) => setState(() => _quantity = qty),
                      selectedColor: AppColors.accent,
                      labelStyle: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: _quantity == qty
                            ? const Color(0xFF111317)
                            : AppColors.textPrimary,
                      ),
                    ),
                ],
              ),
            ],
            if (!widget.directReturnMode &&
                widget.savedEstimates.isNotEmpty) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<Estimate>(
                initialValue: _selectedEstimate,
                dropdownColor: AppColors.surfaceElevated,
                decoration: const InputDecoration(
                  labelText: 'Pridėti prie sąmatos',
                  prefixIcon: Icon(Icons.description_outlined),
                ),
                items: [
                  for (final est in widget.savedEstimates)
                    DropdownMenuItem(
                      value: est,
                      child: Text(
                        est.title.isNotEmpty ? est.title : 'Sąmata',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (val) => setState(() => _selectedEstimate = val),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () {
                Navigator.of(context).pop(
                  _SingleCutSelection(
                    metal: _selectedMetal,
                    quantity: _quantity,
                    targetEstimate: _selectedEstimate,
                  ),
                );
              },
              icon: const Icon(Icons.check_rounded),
              label: const Text('Įkelti į Pjovimo žiniaraštį'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SlidingGatePartsSelection {
  const _SlidingGatePartsSelection({
    required this.railMetal,
    required this.frameMetal,
    required this.includeRail,
    required this.includeDiagonal,
    required this.includeFrame,
    this.targetEstimate,
  });

  final MetalItem railMetal;
  final MetalItem frameMetal;
  final bool includeRail;
  final bool includeDiagonal;
  final bool includeFrame;
  final Estimate? targetEstimate;
}

class _SlidingGatePartsSheet extends StatefulWidget {
  const _SlidingGatePartsSheet({
    required this.result,
    required this.linearMetals,
    required this.initialRailMetal,
    required this.initialFrameMetal,
    required this.savedEstimates,
    required this.directReturnMode,
  });

  final SlidingGateGeometryResult result;
  final List<MetalItem> linearMetals;
  final MetalItem initialRailMetal;
  final MetalItem initialFrameMetal;
  final List<Estimate> savedEstimates;
  final bool directReturnMode;

  @override
  State<_SlidingGatePartsSheet> createState() => _SlidingGatePartsSheetState();
}

class _SlidingGatePartsSheetState extends State<_SlidingGatePartsSheet> {
  late MetalItem _railMetal;
  late MetalItem _frameMetal;
  Estimate? _selectedEstimate;
  bool _includeRail = true;
  bool _includeDiagonal = true;
  bool _includeFrame = true;

  @override
  void initState() {
    super.initState();
    _railMetal = widget.initialRailMetal;
    _frameMetal = widget.initialFrameMetal;
    if (widget.savedEstimates.isNotEmpty) {
      _selectedEstimate = widget.savedEstimates.first;
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.result;
    final canSubmit = _includeRail || _includeDiagonal || _includeFrame;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Pridėti stumdomų vartų detales',
              style: TextStyle(
                fontSize: 17.5,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 10),
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: _includeRail,
              onChanged: (v) => setState(() => _includeRail = v ?? false),
              title: Text(
                'Gembinis bėgis (${r.totalRailLengthMm.round()} mm)',
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: _includeDiagonal,
              onChanged: (v) => setState(() => _includeDiagonal = v ?? false),
              title: Text(
                'Atsvaros įstrižainė (${r.tailDiagonalLengthMm.round()} mm)',
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: _includeFrame,
              onChanged: (v) => setState(() => _includeFrame = v ?? false),
              title: Text(
                'Viršus (${r.openingWidthMm.round()} mm) ir 2 statramsčiai (${r.gateHeightMm.round()} mm)',
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<MetalItem>(
              initialValue: _railMetal,
              dropdownColor: AppColors.surfaceElevated,
              decoration: const InputDecoration(
                labelText: 'Gembinio bėgio profilis',
              ),
              items: [
                for (final item in widget.linearMetals)
                  DropdownMenuItem(
                    value: item,
                    child: Text(item.name, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (val) {
                if (val != null) {
                  setState(() => _railMetal = val);
                }
              },
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<MetalItem>(
              initialValue: _frameMetal,
              dropdownColor: AppColors.surfaceElevated,
              decoration: const InputDecoration(
                labelText: 'Rėmo ir įstrižainės profilis',
              ),
              items: [
                for (final item in widget.linearMetals)
                  DropdownMenuItem(
                    value: item,
                    child: Text(item.name, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (val) {
                if (val != null) {
                  setState(() => _frameMetal = val);
                }
              },
            ),
            if (!widget.directReturnMode &&
                widget.savedEstimates.isNotEmpty) ...[
              const SizedBox(height: 10),
              DropdownButtonFormField<Estimate>(
                initialValue: _selectedEstimate,
                dropdownColor: AppColors.surfaceElevated,
                decoration: const InputDecoration(
                  labelText: 'Pridėti prie sąmatos',
                ),
                items: [
                  for (final est in widget.savedEstimates)
                    DropdownMenuItem(
                      value: est,
                      child: Text(
                        est.title.isNotEmpty ? est.title : 'Sąmata',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (val) => setState(() => _selectedEstimate = val),
              ),
            ],
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: canSubmit
                  ? () {
                      Navigator.of(context).pop(
                        _SlidingGatePartsSelection(
                          railMetal: _railMetal,
                          frameMetal: _frameMetal,
                          includeRail: _includeRail,
                          includeDiagonal: _includeDiagonal,
                          includeFrame: _includeFrame,
                          targetEstimate: _selectedEstimate,
                        ),
                      );
                    }
                  : null,
              icon: const Icon(Icons.check_rounded),
              label: const Text('Įkelti detales į Pjovimo žiniaraštį'),
            ),
          ],
        ),
      ),
    );
  }
}

class _CalcHeader extends StatelessWidget {
  const _CalcHeader({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: AppColors.accentSoft,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(icon, color: AppColors.accent, size: 21),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(
                  fontSize: 12,
                  height: 1.35,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({
    required this.accentLabel,
    required this.accentValue,
    required this.rows,
  });

  final String accentLabel;
  final String accentValue;
  final List<_ResultMetricRow> rows;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.accentSoft, width: 1.4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            accentLabel,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            accentValue,
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w900,
              color: AppColors.accent,
              letterSpacing: -0.3,
            ),
          ),
          const Divider(height: 20, color: AppColors.border),
          for (int i = 0; i < rows.length; i++) ...[
            rows[i],
            if (i < rows.length - 1) const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }
}

class _ResultMetricRow extends StatelessWidget {
  const _ResultMetricRow({
    required this.label,
    required this.value,
    this.bold = false,
  });

  final String label;
  final String value;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.textSecondary,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          style: TextStyle(
            fontSize: bold ? 14 : 13,
            fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
      ],
    );
  }
}

class _SelectPill extends StatelessWidget {
  const _SelectPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? AppColors.accent : AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? AppColors.accent : AppColors.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: selected ? const Color(0xFF111317) : AppColors.textPrimary,
          ),
        ),
      ),
    );
  }
}

class _QuickMmChip extends StatelessWidget {
  const _QuickMmChip({
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.border),
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _EmptyCalcHint extends StatelessWidget {
  const _EmptyCalcHint({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Text(
        text,
        style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
      ),
    );
  }
}

class _ArchSchematicPainter extends CustomPainter {
  const _ArchSchematicPainter({
    required this.archResult,
    required this.barsResult,
  });

  final ArchRollResult archResult;
  final ArchBarsResult? barsResult;

  @override
  void paint(Canvas canvas, Size size) {
    const double padX = 18.0;
    const double padTop = 14.0;
    const double padBottom = 14.0;
    final drawW = math.max(20.0, size.width - padX * 2);
    final drawH = math.max(20.0, size.height - padTop - padBottom);

    final baseY = size.height - padBottom;
    final maxRise = math.max(1.0, archResult.riseMm);
    // Keep a visual base zone for vertical bars and top zone for arch curvature
    final barZoneH = barsResult != null ? drawH * 0.44 : 0.0;
    final archZoneH = math.max(12.0, drawH - barZoneH);
    final archBaseY = baseY - barZoneH;

    double mapX(double xMm) =>
        padX + (xMm / math.max(1.0, archResult.chordMm)) * drawW;
    double mapY(double yMm) {
      if (archResult.riseMm <= 0) {
        return archBaseY;
      }
      return archBaseY - (yMm / maxRise) * archZoneH;
    }

    // Bottom horizontal baseline
    final basePaint = Paint()
      ..color = AppColors.border
      ..strokeWidth = 1.4;
    canvas.drawLine(
      Offset(padX, baseY),
      Offset(padX + drawW, baseY),
      basePaint,
    );

    // Side frame posts
    final leftTopY = mapY(0.0);
    final rightTopY = mapY(
      archResult.archType == ArchType.sCurve ? archResult.riseMm : 0.0,
    );
    final framePaint = Paint()
      ..color = const Color(0xFF64748B)
      ..strokeWidth = 2.0;
    canvas.drawLine(Offset(padX, baseY), Offset(padX, leftTopY), framePaint);
    canvas.drawLine(
      Offset(padX + drawW, baseY),
      Offset(padX + drawW, rightTopY),
      framePaint,
    );

    // Vertical bars under the arch (if enabled)
    final bars = barsResult;
    if (bars != null && bars.bars.isNotEmpty) {
      final barPaint = Paint()
        ..color = const Color(0xCC94A3B8)
        ..strokeWidth = 1.6;
      for (final bar in bars.bars) {
        final px = mapX(bar.centerXmm);
        final pyTop = mapY(bar.archRiseAtXmm);
        canvas.drawLine(Offset(px, baseY), Offset(px, pyTop), barPaint);
      }
    }

    // Arch top rail curve
    final path = Path();
    const int steps = 48;
    for (int i = 0; i <= steps; i++) {
      final xMm = (i / steps) * archResult.chordMm;
      final yMm = WorkshopCalculators.archRiseAtX(
        archType: archResult.archType,
        widthMm: archResult.chordMm,
        riseMm: archResult.riseMm,
        xMm: xMm,
      );
      final pt = Offset(mapX(xMm), mapY(yMm));
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = AppColors.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round,
    );

    // Highlight roller flip / inflection point W/2 on S-curve arch
    if (archResult.archType == ArchType.sCurve) {
      final midX = mapX(archResult.chordMm / 2.0);
      final midY = mapY(archResult.riseMm / 2.0);
      canvas.drawCircle(
        Offset(midX, midY),
        4.5,
        Paint()..color = const Color(0xFF38BDF8),
      );
      canvas.drawCircle(
        Offset(midX, midY),
        4.5,
        Paint()
          ..color = AppColors.background
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      );
      final tp = TextPainter(
        text: const TextSpan(
          text: 'W/2 (apvertimas)',
          style: TextStyle(
            color: Color(0xFF7DD3FC),
            fontSize: 9.5,
            fontWeight: FontWeight.w800,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(
          (midX - tp.width / 2).clamp(padX, size.width - padX - tp.width),
          math.max(2.0, midY - tp.height - 6.0),
        ),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ArchSchematicPainter oldDelegate) =>
      oldDelegate.archResult.archType != archResult.archType ||
      oldDelegate.archResult.chordMm != archResult.chordMm ||
      oldDelegate.archResult.riseMm != archResult.riseMm ||
      oldDelegate.barsResult?.barsPerLeaf != barsResult?.barsPerLeaf;
}

class _ArchBarsTargetEstimateSheet extends StatefulWidget {
  const _ArchBarsTargetEstimateSheet({
    required this.result,
    required this.metalName,
    required this.savedEstimates,
  });

  final ArchBarsResult result;
  final String metalName;
  final List<Estimate> savedEstimates;

  @override
  State<_ArchBarsTargetEstimateSheet> createState() =>
      _ArchBarsTargetEstimateSheetState();
}

class _ArchBarsTargetEstimateSheetState
    extends State<_ArchBarsTargetEstimateSheet> {
  Estimate? _selectedEstimate;

  @override
  void initState() {
    super.initState();
    _selectedEstimate = widget.savedEstimates.isNotEmpty
        ? widget.savedEstimates.first
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.result;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Perkelti strypus į Pjovimo žiniaraštį',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${widget.metalName} · ${r.barsPerLeaf} skirtingi ilgiai × ${r.leafCount} = ${r.totalBarCount} vnt. (${formatDecimal(r.totalLinearMeters, decimals: 2)} m)',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppColors.accent,
              ),
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<Estimate?>(
              initialValue: _selectedEstimate,
              dropdownColor: AppColors.surfaceElevated,
              decoration: const InputDecoration(
                labelText: 'Pridėti prie sąmatos',
              ),
              items: [
                const DropdownMenuItem<Estimate?>(
                  value: null,
                  child: Text('Atidaryti kaip atskirą pjovimo schemą'),
                ),
                for (final est in widget.savedEstimates)
                  DropdownMenuItem<Estimate?>(
                    value: est,
                    child: Text(
                      est.title.isNotEmpty ? est.title : 'Sąmata',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (val) => setState(() => _selectedEstimate = val),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: () {
                Navigator.of(context).pop((
                  confirmed: true,
                  estimate: _selectedEstimate,
                ));
              },
              icon: const Icon(Icons.check_rounded),
              label: const Text('Perkelti visus strypus'),
            ),
          ],
        ),
      ),
    );
  }
}
