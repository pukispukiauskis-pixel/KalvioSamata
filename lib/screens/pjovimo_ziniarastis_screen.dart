import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/cutting_plan.dart';
import '../models/estimate.dart';
import '../models/metal_item.dart';
import '../services/cutting_optimizer.dart';
import '../services/estimate_storage.dart';
import '../services/metals_store.dart';
import '../services/offcuts_store.dart';
import '../services/settings_service.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../utils/responsive.dart';
import '../widgets/app_version_badge.dart';
import '../widgets/cutting_part_map.dart';
import 'irankiai_screen.dart';

class PjovimoZiniarastisScreen extends StatefulWidget {
  const PjovimoZiniarastisScreen({
    super.key,
    required this.estimate,
    this.persistChanges = true,
  });

  final Estimate estimate;
  final bool persistChanges;

  @override
  State<PjovimoZiniarastisScreen> createState() =>
      _PjovimoZiniarastisScreenState();
}

class _PjovimoZiniarastisScreenState extends State<PjovimoZiniarastisScreen> {
  final MetalsStore _metalsStore = MetalsStore.instance;
  final OffcutsStore _offcutsStore = OffcutsStore.instance;
  final EstimateStorage _storage = EstimateStorage();

  late Estimate _estimate;
  late double _stockLengthMeters;
  late double _kerfMm;
  late GateCuttingType _gateType;
  late FrameJointType _jointType;
  late double _hingeGapMm;
  late double _centerGapMm;
  late bool _hasCustomWorkshopOverrides;
  late bool _useWarehouseOffcuts;
  late Set<String> _completedBarKeys;
  late Set<String> _savedRemainderBarKeys;
  late List<CutPartSpec> _cutParts;
  late List<EstimateOrnamentSpec> _ornamentSpecs;

  bool _ornamentsExpanded = false;

  @override
  void initState() {
    super.initState();
    _metalsStore.ensureLoaded();
    _offcutsStore.addListener(_onOffcutsChanged);
    _offcutsStore.ensureLoaded();
    _estimate = widget.estimate;
    final cs = widget.estimate.cuttingSettings;
    final defaults = SettingsService.settingsNotifier.value;

    _stockLengthMeters = cs.stockLengthMeters;
    _kerfMm = cs.kerfMm;
    _gateType = cs.gateType ?? GateCuttingType.inferFromTitle(widget.estimate.title);
    _hasCustomWorkshopOverrides = cs.hasCustomWorkshopOverrides;
    _useWarehouseOffcuts = cs.useWarehouseOffcuts;

    final useSavedWorkshop = cs.hasCustomWorkshopOverrides ||
        cs.jointType != FrameJointType.butt90 ||
        (cs.hingeGapMm - 25.0).abs() > 0.01 ||
        (cs.centerGapMm - 20.0).abs() > 0.01;
    _jointType = useSavedWorkshop ? cs.jointType : defaults.defaultJointType;
    _hingeGapMm = useSavedWorkshop ? cs.hingeGapMm : defaults.defaultHingeGapMm;
    _centerGapMm =
        useSavedWorkshop ? cs.centerGapMm : defaults.defaultCenterGapMm;
    _completedBarKeys = Set<String>.from(cs.completedBarKeys);
    _savedRemainderBarKeys = Set<String>.from(cs.savedRemainderBarKeys);

    final hydrated = CuttingOptimizer.hydrateMissingCutsAndOrnaments(
      estimate: widget.estimate,
      store: _metalsStore,
      stockLengthMeters: _stockLengthMeters,
    );
    _cutParts = hydrated.cutParts;
    _ornamentSpecs = hydrated.ornamentSpecs;
  }

  @override
  void dispose() {
    _offcutsStore.removeListener(_onOffcutsChanged);
    super.dispose();
  }

  void _onOffcutsChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  Estimate _buildUpdatedEstimate() {
    return _estimate.copyWith(
      updatedAt: DateTime.now(),
      cutParts: List<CutPartSpec>.from(_cutParts),
      ornamentSpecs: List<EstimateOrnamentSpec>.from(_ornamentSpecs),
      cuttingSettings: _estimate.cuttingSettings.copyWith(
        stockLengthMeters: _stockLengthMeters,
        kerfMm: _kerfMm,
        completedBarKeys: _completedBarKeys.toList(),
        gateType: _gateType,
        jointType: _jointType,
        hingeGapMm: _hingeGapMm,
        centerGapMm: _centerGapMm,
        hasCustomWorkshopOverrides: _hasCustomWorkshopOverrides,
        useWarehouseOffcuts: _useWarehouseOffcuts,
        savedRemainderBarKeys: _savedRemainderBarKeys.toList(),
      ),
    );
  }

  Future<void> _persistState() async {
    _estimate = _buildUpdatedEstimate();
    if (widget.persistChanges && _estimate.id.isNotEmpty) {
      await _storage.upsertEstimate(_estimate);
    }
  }

  void _updateStockLength(double value) {
    final clamped = value.clamp(0.5, 24.0);
    setState(() {
      _stockLengthMeters = (clamped * 100).round() / 100.0;
    });
    _persistState();
  }

  void _updateKerfMm(double value) {
    final clamped = value.clamp(0.0, 20.0);
    setState(() {
      _kerfMm = (clamped * 10).round() / 10.0;
    });
    _persistState();
  }

  void _updateGateType(GateCuttingType next) {
    setState(() {
      _gateType = next;
      _hasCustomWorkshopOverrides = true;
    });
    _persistState();
  }

  void _updateJointType(FrameJointType next) {
    setState(() {
      _jointType = next;
      _hasCustomWorkshopOverrides = true;
    });
    _persistState();
  }

  void _updateHingeGapMm(double value) {
    final clamped = value.clamp(0.0, 150.0);
    setState(() {
      _hingeGapMm = (clamped * 10).round() / 10.0;
      _hasCustomWorkshopOverrides = true;
    });
    _persistState();
  }

  void _updateCenterGapMm(double value) {
    final clamped = value.clamp(0.0, 150.0);
    setState(() {
      _centerGapMm = (clamped * 10).round() / 10.0;
      _hasCustomWorkshopOverrides = true;
    });
    _persistState();
  }

  void _toggleUseWarehouseOffcuts() {
    setState(() {
      _useWarehouseOffcuts = !_useWarehouseOffcuts;
    });
    _persistState();
  }

  Future<void> _saveBarRemainderToWarehouse(
    ProfileCuttingPlan profile,
    StockBarPlan bar,
  ) async {
    if (bar.remainderMeters < 0.50 ||
        _savedRemainderBarKeys.contains(bar.barKey)) {
      return;
    }
    await _offcutsStore.addOffcut(
      metalId: profile.metalId,
      metalName: profile.metalName,
      lengthMeters: bar.remainderMeters,
      quantity: 1,
    );
    if (!mounted) {
      return;
    }
    setState(() {
      _savedRemainderBarKeys.add(bar.barKey);
    });
    await _persistState();
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Išsaugota sandėliuke: ${profile.metalName} (${formatDecimal(bar.remainderMeters)} m)',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _toggleBarCompleted(
    ProfileCuttingPlan profile,
    StockBarPlan bar,
  ) async {
    final wasCompleted = _completedBarKeys.contains(bar.barKey);
    setState(() {
      if (wasCompleted) {
        _completedBarKeys.remove(bar.barKey);
      } else {
        _completedBarKeys.add(bar.barKey);
      }
    });
    await _persistState();

    // When checking off a warehouse offcut as cut, offer 1-tap write-off from warehouse
    if (!wasCompleted &&
        bar.isWarehouseOffcut &&
        bar.sourceOffcutId != null &&
        mounted) {
      final confirmWriteOff = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: AppColors.surface,
          title: const Text('Nurašyti atraižą iš sandėliuko?'),
          content: Text(
            'Pažymėjote, kad „${profile.metalName}“ sandėlio atraiža (${formatDecimal(bar.stockLengthMeters)} m) jau supjauta. Ar nurašyti ją iš Atraižų sandėliuko?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Palikti'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Nurašyti iš sandėliuko'),
            ),
          ],
        ),
      );
      if (confirmWriteOff == true && mounted) {
        await _offcutsStore.decrementOrRemove(bar.sourceOffcutId!);
        if (!mounted) {
          return;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Sandėlio atraiža nurašyta iš Atraižų sandėliuko.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  void _toggleOrnamentMode(int index, OrnamentProductionMode mode) {
    setState(() {
      _ornamentSpecs[index] = _ornamentSpecs[index].copyWith(mode: mode);
    });
    _persistState();
  }

  Future<void> _pickOrnamentForgedMetal(int index) async {
    await _metalsStore.ensureLoaded();
    if (!mounted) {
      return;
    }
    final linearItems = _metalsStore.items
        .where((i) => i.unit == MetalUnit.meter)
        .toList();
    if (linearItems.isEmpty) {
      return;
    }

    final current = _ornamentSpecs[index];
    final picked = await showModalBottomSheet<MetalItem>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (context) => _LinearMetalChooserSheet(
        title: 'Profilis lankstymui (${current.type.label})',
        items: linearItems,
        selectedId: current.forgedMetalId,
        store: _metalsStore,
      ),
    );

    if (picked != null && mounted) {
      setState(() {
        _ornamentSpecs[index] = current.copyWith(
          forgedMetalId: picked.id,
          forgedMetalName: picked.name,
        );
      });
      _persistState();
    }
  }

  Future<void> _openCustomStockDialog() async {
    final picked = await showDialog<double>(
      context: context,
      builder: (context) => _NumberInputDialog(
        title: 'Standartinis strypo ilgis',
        label: 'Strypo ilgis (m)',
        unitLabel: 'm',
        initialValue: formatCompactNumber(_stockLengthMeters),
        minValue: 0.5,
        maxValue: 24.0,
      ),
    );
    if (picked != null && mounted) {
      _updateStockLength(picked);
    }
  }

  Future<void> _openKerfDialog() async {
    final picked = await showDialog<double>(
      context: context,
      builder: (context) => _NumberInputDialog(
        title: 'Pjūvio storis',
        label: 'Pjūvio storis (mm)',
        unitLabel: 'mm',
        initialValue: formatCompactNumber(_kerfMm),
        minValue: 0.0,
        maxValue: 20.0,
      ),
    );
    if (picked != null && mounted) {
      _updateKerfMm(picked);
    }
  }

  Future<void> _openHingeGapDialog() async {
    final picked = await showDialog<double>(
      context: context,
      builder: (context) => _NumberInputDialog(
        title: 'Tarpas prie vyrių',
        label: 'Tarpas vienai pusei (mm)',
        unitLabel: 'mm',
        initialValue: formatCompactNumber(_hingeGapMm),
        minValue: 0.0,
        maxValue: 150.0,
      ),
    );
    if (picked != null && mounted) {
      _updateHingeGapMm(picked);
    }
  }

  Future<void> _openCenterGapDialog() async {
    final picked = await showDialog<double>(
      context: context,
      builder: (context) => _NumberInputDialog(
        title: 'Vidurinis / spynos tarpas',
        label: 'Tarpas (mm)',
        unitLabel: 'mm',
        initialValue: formatCompactNumber(_centerGapMm),
        minValue: 0.0,
        maxValue: 150.0,
      ),
    );
    if (picked != null && mounted) {
      _updateCenterGapMm(picked);
    }
  }

  Future<void> _openAddOrEditCutSheet({CutPartSpec? existing, int? index}) async {
    await _metalsStore.ensureLoaded();
    if (!mounted) {
      return;
    }
    final linearItems = _metalsStore.items
        .where((i) => i.unit == MetalUnit.meter)
        .toList();
    if (linearItems.isEmpty) {
      return;
    }

    final result = await showModalBottomSheet<CutPartSpec>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (context) => _CutPartEditorSheet(
        linearItems: linearItems,
        store: _metalsStore,
        existing: existing,
      ),
    );

    if (result == null || !mounted) {
      return;
    }

    setState(() {
      if (index != null && index >= 0 && index < _cutParts.length) {
        _cutParts[index] = result;
      } else {
        _cutParts.add(result);
      }
    });
    _persistState();
  }

  Future<void> _openManageCutsSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) {
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
              child: SizedBox(
                height: MediaQuery.of(context).size.height * 0.68,
                child: Column(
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
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Visos pjovimo atkarpos (${_cutParts.length})',
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: () async {
                            Navigator.of(context).pop();
                            await _openAddOrEditCutSheet();
                          },
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('Pridėti'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: _cutParts.isEmpty
                          ? const Center(
                              child: Text(
                                'Atkarpų sąrašas tuščias. Pridėkite atkarpas ranka.',
                                style: TextStyle(color: AppColors.textSecondary),
                              ),
                            )
                          : ListView.separated(
                              itemCount: _cutParts.length,
                              separatorBuilder: (context, i) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (context, i) {
                                final part = _cutParts[i];
                                final dims = CuttingOptimizer.inferOpeningDimensions(
                                  _buildUpdatedEstimate(),
                                );
                                final frameMm =
                                    CuttingOptimizer.detectFrameProfileWidthMm(
                                  estimate: _buildUpdatedEstimate(),
                                  cutParts: _cutParts,
                                  store: _metalsStore,
                                );
                                final resolvedLen =
                                    CuttingOptimizer.resolvePartLengthMeters(
                                  part: part,
                                  gateType: _gateType,
                                  jointType: _jointType,
                                  hingeGapMm: _hingeGapMm,
                                  centerGapMm: _centerGapMm,
                                  frameProfileWidthMm: frameMm,
                                  openingWidthMeters: dims.widthMeters,
                                  openingHeightMeters: dims.heightMeters,
                                );
                                return Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.surfaceElevated,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: AppColors.border),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: InkWell(
                                          onTap: () async {
                                            Navigator.of(context).pop();
                                            await _openAddOrEditCutSheet(
                                              existing: part,
                                              index: i,
                                            );
                                          },
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                '${formatDecimal(resolvedLen, decimals: 3)} m × ${part.quantity} vnt. · ${part.label}',
                                                style: const TextStyle(
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: AppColors.textPrimary,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                part.metalName,
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                  color: AppColors.accent,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      IconButton(
                                        onPressed: () {
                                          setState(() {
                                            _cutParts.removeAt(i);
                                          });
                                          setModalState(() {});
                                          _persistState();
                                        },
                                        tooltip: 'Ištrinti atkarpą',
                                        icon: const Icon(
                                          Icons.delete_outline_rounded,
                                          size: 19,
                                          color: Color(0xFFF87171),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openWorkshopTools(CuttingOptimizationResult result) async {
    final innerW = result.leafOuterWidthMm != null
        ? (result.leafOuterWidthMm! - 2.0 * result.frameProfileWidthMm)
            .clamp(100.0, 20000.0)
        : null;
    final addedCuts = await Navigator.of(context).push<List<CutPartSpec>>(
      MaterialPageRoute(
        builder: (context) => IrankiaiScreen(
          initialInnerWidthMm: innerW,
          initialLeafWidthMm: result.leafOuterWidthMm,
          initialLeafHeightMm: result.openingHeightMeters != null
              ? result.openingHeightMeters! * 1000.0
              : null,
          returnCutDirectly: true,
        ),
      ),
    );
    if (addedCuts != null && addedCuts.isNotEmpty && mounted) {
      setState(() {
        _cutParts.addAll(addedCuts);
      });
      await _persistState();
      if (!mounted) {
        return;
      }
      final summaryText = addedCuts.length == 1
          ? 'Pridėta atkarpa: ${formatDecimal(addedCuts.first.lengthMeters, decimals: 3)} m × ${addedCuts.first.quantity} vnt. (${addedCuts.first.label})'
          : 'Pridėta detalių į Pjovimo žiniaraštį: ${addedCuts.length} poz.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(summaryText),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _copyPurchaseList(CuttingOptimizationResult result) async {
    final text = CuttingOptimizer.formatPurchaseListText(
      estimateTitle: _estimate.title,
      result: result,
    );
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Pirkimo sąrašas nukopijuotas – galite siųsti metalo bazei.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentEstimate = _buildUpdatedEstimate();
    final result = CuttingOptimizer.optimize(
      estimate: currentEstimate,
      store: _metalsStore,
      stockLengthMeters: _stockLengthMeters,
      kerfMm: _kerfMm,
      gateType: _gateType,
      jointType: _jointType,
      hingeGapMm: _hingeGapMm,
      centerGapMm: _centerGapMm,
      useWarehouseOffcuts: _useWarehouseOffcuts,
      warehouseOffcuts: _offcutsStore.items,
    );

    final isStock6 = (_stockLengthMeters - 6.0).abs() < 0.01;
    final isStock3 = (_stockLengthMeters - 3.0).abs() < 0.01;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          return;
        }
        Navigator.of(context).pop(_buildUpdatedEstimate());
      },
      child: DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Pjovimo žiniaraštis'),
            leading: IconButton(
              onPressed: () =>
                  Navigator.of(context).pop(_buildUpdatedEstimate()),
              icon: const Icon(Icons.arrow_back_rounded),
            ),
            actions: [
              IconButton(
                onPressed: () => _openWorkshopTools(result),
                tooltip: 'Įrankiai',
                icon: const Icon(
                  Icons.straighten_rounded,
                  color: AppColors.accent,
                ),
              ),
              const AppVersionBadge(),
            ],
          ),
          body: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. Pjovimo optimizavimo nustatymai (ekrano viršuje)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  const Text(
                                    'Strypas:',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                  _SettingPill(
                                    label: '6.0 m',
                                    selected: isStock6,
                                    onTap: () => _updateStockLength(6.0),
                                  ),
                                  _SettingPill(
                                    label: '3.0 m',
                                    selected: isStock3,
                                    onTap: () => _updateStockLength(3.0),
                                  ),
                                  _SettingPill(
                                    label: (!isStock6 && !isStock3)
                                        ? '${formatCompactNumber(_stockLengthMeters)} m'
                                        : 'Kitas',
                                    selected: !isStock6 && !isStock3,
                                    onTap: _openCustomStockDialog,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            // Pjūvio storis (mm)
                            InkWell(
                              onTap: _openKerfDialog,
                              borderRadius: BorderRadius.circular(9),
                              child: Container(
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
                                  'Pjūvis: ${formatCompactNumber(_kerfMm)} mm',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.accent,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),

                        // Kompaktiškas blokas „Tarpai ir sujungimas“
                        Container(
                          padding: const EdgeInsets.fromLTRB(9, 7, 9, 7),
                          decoration: BoxDecoration(
                            color: AppColors.background,
                            borderRadius: BorderRadius.circular(11),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  const Text(
                                    'Tarpai ir sujungimas',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                  if (result.leafOuterWidthMm != null) ...[
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'Varčia: ${result.leafOuterWidthMm!.round()} mm · Prof.: ${formatCompactNumber(result.frameProfileWidthMm)} mm',
                                        textAlign: TextAlign.end,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.accent,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              if (result.leafDiagonalMm != null) ...[
                                const SizedBox(height: 3),
                                Row(
                                  children: [
                                    const Icon(
                                      Icons.square_foot_rounded,
                                      size: 13,
                                      color: Color(0xFF7DD3FC),
                                    ),
                                    const SizedBox(width: 4),
                                    Expanded(
                                      child: Text(
                                        'Varčios įstrižainė (90° patikrai): ${formatDecimal(result.leafDiagonalMm!, decimals: 1)} mm',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF7DD3FC),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 5,
                                runSpacing: 5,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  for (final gt in GateCuttingType.values)
                                    _SettingPill(
                                      label: gt.label,
                                      selected: _gateType == gt,
                                      onTap: () => _updateGateType(gt),
                                    ),
                                  const SizedBox(width: 2),
                                  for (final jt in FrameJointType.values)
                                    _SettingPill(
                                      label: jt.shortLabel,
                                      selected: _jointType == jt,
                                      onTap: () => _updateJointType(jt),
                                    ),
                                  InkWell(
                                    onTap: _openHingeGapDialog,
                                    borderRadius: BorderRadius.circular(8),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppColors.surfaceElevated,
                                        borderRadius: BorderRadius.circular(8),
                                        border:
                                            Border.all(color: AppColors.border),
                                      ),
                                      child: Text(
                                        'Vyriai: ${formatCompactNumber(_hingeGapMm)} mm',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.textPrimary,
                                        ),
                                      ),
                                    ),
                                  ),
                                  InkWell(
                                    onTap: _openCenterGapDialog,
                                    borderRadius: BorderRadius.circular(8),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppColors.surfaceElevated,
                                        borderRadius: BorderRadius.circular(8),
                                        border:
                                            Border.all(color: AppColors.border),
                                      ),
                                      child: Text(
                                        'Vidurys: ${formatCompactNumber(_centerGapMm)} mm',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.textPrimary,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            _ActionChipButton(
                              label: '+ Pridėti atkarpą',
                              primary: true,
                              onTap: () => _openAddOrEditCutSheet(),
                            ),
                            _ActionChipButton(
                              icon: Icons.list_alt_rounded,
                              label: 'Atkarpos (${_cutParts.length})',
                              onTap: _openManageCutsSheet,
                            ),
                            _ActionChipButton(
                              icon: _useWarehouseOffcuts
                                  ? Icons.inventory_2_rounded
                                  : Icons.inventory_2_outlined,
                              label: _offcutsStore.totalPieces > 0
                                  ? 'Naudoti sandėlio atraižas (${_offcutsStore.totalPieces})'
                                  : 'Naudoti sandėlio atraižas',
                              highlighted: _useWarehouseOffcuts,
                              onTap: _toggleUseWarehouseOffcuts,
                            ),
                            if (_ornamentSpecs.isNotEmpty)
                              _ActionChipButton(
                                icon: _ornamentsExpanded
                                    ? Icons.expand_less_rounded
                                    : Icons.auto_awesome_rounded,
                                label:
                                    'Ornamentai (${_ornamentSpecs.length})',
                                highlighted: _ornamentsExpanded,
                                onTap: () {
                                  setState(() {
                                    _ornamentsExpanded = !_ornamentsExpanded;
                                  });
                                },
                              ),
                          ],
                        ),

                        // Kalvio lankstomi ornamentai vs. Perkami elementai
                        if (_ornamentSpecs.isNotEmpty &&
                            _ornamentsExpanded) ...[
                          const Divider(height: 16, color: AppColors.border),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 190),
                            child: ListView.separated(
                              shrinkWrap: true,
                              itemCount: _ornamentSpecs.length,
                              separatorBuilder: (context, i) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (context, i) {
                                final spec = _ornamentSpecs[i];
                                final isForged = spec.mode ==
                                    OrnamentProductionMode.selfForged;
                                return Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: AppColors.background,
                                    borderRadius: BorderRadius.circular(11),
                                    border: Border.all(
                                      color: isForged
                                          ? AppColors.accentSoft
                                          : AppColors.border,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              '${spec.type.label} × ${spec.quantity} vnt.',
                                              style: const TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w700,
                                                color: AppColors.textPrimary,
                                              ),
                                            ),
                                          ),
                                          Text(
                                            'Išklotinė: ${formatDecimal(spec.unfoldedLengthMeters)} m',
                                            style: const TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                              color: AppColors.accent,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      Row(
                                        children: [
                                          _SettingPill(
                                            label: 'Lankstau pats',
                                            selected: isForged,
                                            onTap: () => _toggleOrnamentMode(
                                              i,
                                              OrnamentProductionMode.selfForged,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          _SettingPill(
                                            label: 'Perku gatavą',
                                            selected: !isForged,
                                            onTap: () => _toggleOrnamentMode(
                                              i,
                                              OrnamentProductionMode.bought,
                                            ),
                                          ),
                                          if (isForged) ...[
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: InkWell(
                                                onTap: () =>
                                                    _pickOrnamentForgedMetal(i),
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                                child: Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    horizontal: 8,
                                                    vertical: 5,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: AppColors
                                                        .surfaceElevated,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            8),
                                                    border: Border.all(
                                                      color: AppColors.border,
                                                    ),
                                                  ),
                                                  child: Row(
                                                    children: [
                                                      Expanded(
                                                        child: Text(
                                                          spec.forgedMetalName,
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style:
                                                              const TextStyle(
                                                            fontSize: 11,
                                                            fontWeight:
                                                                FontWeight.w700,
                                                            color: AppColors
                                                                .textPrimary,
                                                          ),
                                                        ),
                                                      ),
                                                      const Icon(
                                                        Icons
                                                            .unfold_more_rounded,
                                                        size: 14,
                                                        color: AppColors.accent,
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),

                // 2. Skirtukai: Pirkimo sąrašas | Pjovimo schema
                const TabBar(
                  indicatorColor: AppColors.accent,
                  labelColor: AppColors.accent,
                  unselectedLabelColor: AppColors.textSecondary,
                  labelStyle: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                  tabs: [
                    Tab(text: 'Pirkimo sąrašas'),
                    Tab(text: 'Pjovimo schema'),
                  ],
                ),

                Expanded(
                  child: TabBarView(
                    children: [
                      _PurchaseListTab(
                        result: result,
                        ornamentSpecs: _ornamentSpecs,
                        onToggleOrnamentMode: _toggleOrnamentMode,
                        onPickOrnamentMetal: _pickOrnamentForgedMetal,
                        onCopy: () => _copyPurchaseList(result),
                        onAddCut: () => _openAddOrEditCutSheet(),
                      ),
                      _CuttingSchemeTab(
                        result: result,
                        gateType: _gateType,
                        jointType: _jointType,
                        completedBarKeys: _completedBarKeys,
                        savedRemainderBarKeys: _savedRemainderBarKeys,
                        onToggleBar: _toggleBarCompleted,
                        onSaveRemainder: _saveBarRemainderToWarehouse,
                        onAddCut: () => _openAddOrEditCutSheet(),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PurchaseListTab extends StatelessWidget {
  const _PurchaseListTab({
    required this.result,
    required this.ornamentSpecs,
    required this.onToggleOrnamentMode,
    required this.onPickOrnamentMetal,
    required this.onCopy,
    required this.onAddCut,
  });

  final CuttingOptimizationResult result;
  final List<EstimateOrnamentSpec> ornamentSpecs;
  final void Function(int index, OrnamentProductionMode mode)
      onToggleOrnamentMode;
  final ValueChanged<int> onPickOrnamentMetal;
  final VoidCallback onCopy;
  final VoidCallback onAddCut;

  @override
  Widget build(BuildContext context) {
    final isEmpty = result.profiles.isEmpty &&
        result.boughtElements.isEmpty &&
        ornamentSpecs.isEmpty;
    if (isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.content_cut_rounded,
                size: 44,
                color: AppColors.accent,
              ),
              const SizedBox(height: 12),
              const Text(
                'Dar nėra pjovimo atkarpų',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Spauskite „+ Pridėti atkarpą“, kad suvestumėte detalių ilgius 1D optimizavimui.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: onAddCut,
                child: const Text('+ Pridėti atkarpą'),
              ),
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 26),
      children: [
        // Grand Summary card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.accentSoft, width: 1.4),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Bendra pirkimo kaina',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${formatDecimal(result.totalPurchaseCostEur)} €',
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: AppColors.accent,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                width: 1,
                height: 38,
                color: AppColors.border,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Bendros atraižos',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${result.overallWastePercent.toStringAsFixed(1)}% (${formatDecimal(result.totalWasteMeters)} m)',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    Text(
                      'Pilnų strypų: ${result.totalBarsToBuy} vnt.',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    if (result.totalWarehouseOffcutsUsed > 0)
                      Text(
                        'Iš sandėliuko: ${result.totalWarehouseOffcutsUsed} vnt.',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF7DD3FC),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        if (result.profiles.isNotEmpty) ...[
          const Text(
            'Pilni metalo strypai (metalo bazei)',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          for (final profile in result.profiles) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            profile.metalName,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        Text(
                          '${formatDecimal(profile.totalPurchaseCostEur)} €',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: AppColors.accent,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      profile.barsToBuy == 0 && profile.warehouseOffcutsUsed > 0
                          ? 'Pirkti: 0 vnt. (užtenka sandėlio atraižų) | Naudinga: ${formatDecimal(profile.totalUsefulMeters)} m | Atraižos: ${formatDecimal(profile.totalWasteMeters)} m (${profile.wastePercent.toStringAsFixed(1)}%)'
                          : 'Pirkti: ${profile.barsToBuy} vnt. (po ${formatCompactNumber(profile.stockLengthMeters)} m) | Naudinga: ${formatDecimal(profile.totalUsefulMeters)} m | Atraižos: ${formatDecimal(profile.totalWasteMeters)} m (${profile.wastePercent.toStringAsFixed(1)}%)',
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 1.4,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    if (profile.warehouseOffcutsUsed > 0) ...[
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0x2238BDF8),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0x6638BDF8)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.inventory_2_rounded,
                              size: 14,
                              color: Color(0xFF7DD3FC),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Panaudota iš sandėliuko: ${profile.warehouseOffcutsUsed} vnt. (neskaičiuojama į pirkimą)',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFFBAE6FD),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (profile.hasSplicedParts) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0x26F87171),
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: const Color(0x80F87171)),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.warning_amber_rounded,
                              size: 16,
                              color: Color(0xFFF87171),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Reikės sudurti (> ${formatCompactNumber(profile.stockLengthMeters)} m): ${profile.splicedPartLabels.join(', ')}',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFFFCA5A5),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
        ],

        if (ornamentSpecs.isNotEmpty) ...[
          const SizedBox(height: 6),
          const Text(
            'Ornamentų gamyba (Lankstau pats / Perku)',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  for (int i = 0; i < ornamentSpecs.length; i++) ...[
                    _PurchaseOrnamentRow(
                      spec: ornamentSpecs[i],
                      onToggleMode: (mode) => onToggleOrnamentMode(i, mode),
                      onPickMetal: () => onPickOrnamentMetal(i),
                    ),
                    if (i < ornamentSpecs.length - 1)
                      const Divider(height: 16, color: AppColors.border),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],

        if (result.boughtElements.isNotEmpty) ...[
          const SizedBox(height: 6),
          const Text(
            'Perkami elementai (vnt.)',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  for (int i = 0; i < result.boughtElements.length; i++) ...[
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            result.boughtElements[i].name,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        Text(
                          '${formatCompactNumber(result.boughtElements[i].quantity)} ${result.boughtElements[i].unitLabel}',
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: AppColors.accent,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          '${formatDecimal(result.boughtElements[i].totalCostEur)} €',
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    if (i < result.boughtElements.length - 1)
                      const Divider(height: 16, color: AppColors.border),
                  ],
                ],
              ),
            ),
          ),
        ],

        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: onCopy,
          icon: const Icon(Icons.copy_rounded),
          label: const Text('Kopijuoti pirkimo sąrašą'),
        ),
      ],
    );
  }
}

class _CuttingSchemeTab extends StatefulWidget {
  const _CuttingSchemeTab({
    required this.result,
    required this.gateType,
    required this.jointType,
    required this.completedBarKeys,
    required this.savedRemainderBarKeys,
    required this.onToggleBar,
    required this.onSaveRemainder,
    required this.onAddCut,
  });

  final CuttingOptimizationResult result;
  final GateCuttingType gateType;
  final FrameJointType jointType;
  final Set<String> completedBarKeys;
  final Set<String> savedRemainderBarKeys;
  final void Function(ProfileCuttingPlan profile, StockBarPlan bar) onToggleBar;
  final void Function(ProfileCuttingPlan profile, StockBarPlan bar)
      onSaveRemainder;
  final VoidCallback onAddCut;

  @override
  State<_CuttingSchemeTab> createState() => _CuttingSchemeTabState();
}

class _CuttingSchemeTabState extends State<_CuttingSchemeTab> {
  String? _hoveredCode;
  double? _hoveredLengthMeters;
  String? _lockedCode;
  double? _lockedLengthMeters;
  bool _mobileMapExpanded = false;

  void _setHover(String? code, [double? specificLength]) {
    if (_hoveredCode == code && _hoveredLengthMeters == specificLength) {
      return;
    }
    setState(() {
      _hoveredCode = code;
      _hoveredLengthMeters = specificLength;
    });
  }

  void _toggleLock(String code, [double? specificLength]) {
    setState(() {
      if (_lockedCode == code &&
          (_lockedLengthMeters == specificLength || specificLength == null)) {
        _lockedCode = null;
        _lockedLengthMeters = null;
      } else {
        _lockedCode = code;
        _lockedLengthMeters = specificLength;
      }
    });
  }

  void _clearSelection() {
    setState(() {
      _hoveredCode = null;
      _hoveredLengthMeters = null;
      _lockedCode = null;
      _lockedLengthMeters = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.result.profiles.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.straighten_rounded,
                size: 42,
                color: AppColors.accent,
              ),
              const SizedBox(height: 10),
              const Text(
                'Pjovimo schemai dar nėra linijinių metalų',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: widget.onAddCut,
                child: const Text('+ Pridėti atkarpą'),
              ),
            ],
          ),
        ),
      );
    }

    final partIndex = CuttingPartMapIndex.fromResult(
      widget.result,
      jointType: widget.jointType,
    );
    final desktop = isDesktopLayout(context);

    // Clear stale selection if a code disappeared after editing cuts
    final effectiveLocked =
        (_lockedCode != null && partIndex.byCode.containsKey(_lockedCode))
            ? _lockedCode
            : null;
    final effectiveHovered =
        (_hoveredCode != null && partIndex.byCode.containsKey(_hoveredCode))
            ? _hoveredCode
            : null;
    final activeCode = effectiveHovered ?? effectiveLocked;
    final activeSpecificLength = effectiveHovered != null
        ? _hoveredLengthMeters
        : _lockedLengthMeters;
    final activeItem =
        activeCode != null ? partIndex.byCode[activeCode] : null;

    final barsList = ListView(
      padding: EdgeInsets.fromLTRB(16, 14, desktop ? 12 : 16, 26),
      children: [
        // Mobile (< 900px): compact collapsible Gate Parts Map card above bars
        if (!desktop && partIndex.items.isNotEmpty) ...[
          Container(
            key: const Key('gate_parts_map_mobile_card'),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: activeItem != null
                    ? activeItem.color.withValues(alpha: 0.7)
                    : AppColors.border,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  onTap: () {
                    setState(() {
                      _mobileMapExpanded = !_mobileMapExpanded;
                    });
                  },
                  borderRadius: BorderRadius.circular(14),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.map_outlined,
                              size: 17,
                              color: AppColors.accent,
                            ),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'Vartų detalių žemėlapis',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                            if (!_mobileMapExpanded)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  for (final item in partIndex.items.take(5))
                                    Container(
                                      width: 18,
                                      height: 18,
                                      margin: const EdgeInsets.only(right: 3),
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: item.color,
                                        borderRadius: BorderRadius.circular(5),
                                      ),
                                      child: Text(
                                        item.code,
                                        style: const TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w900,
                                          color: Color(0xFF0B0E12),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            const SizedBox(width: 4),
                            Icon(
                              _mobileMapExpanded
                                  ? Icons.expand_less_rounded
                                  : Icons.expand_more_rounded,
                              color: AppColors.accent,
                            ),
                          ],
                        ),
                        if (!_mobileMapExpanded && activeItem != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            activeItem.selectionSummary(
                              specificLengthMeters: activeSpecificLength,
                            ),
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: activeItem.color,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (_mobileMapExpanded)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                    child: GatePartsMapPanel(
                      partIndex: partIndex,
                      gateType: widget.gateType,
                      activeCode: activeCode,
                      lockedCode: effectiveLocked,
                      activeSpecificLengthMeters: activeSpecificLength,
                      onHoverCode: (code) => _setHover(code),
                      onToggleLockCode: (code) => _toggleLock(code),
                      onClearSelection: _clearSelection,
                      isDesktopPanel: false,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],

        for (final profile in widget.result.profiles) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    profile.metalName,
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.accent,
                    ),
                  ),
                ),
                Text(
                  profile.warehouseOffcutsUsed > 0
                      ? '${profile.barsToBuy} nauji + ${profile.warehouseOffcutsUsed} sand. · lik. ${profile.wastePercent.toStringAsFixed(1)}%'
                      : '${profile.barsToBuy} stryp. · atraižos ${profile.wastePercent.toStringAsFixed(1)}%',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          for (final bar in profile.bars) ...[
            _StockBarCard(
              bar: bar,
              partIndex: partIndex,
              activeCode: activeCode,
              completed: widget.completedBarKeys.contains(bar.barKey),
              isRemainderSaved:
                  widget.savedRemainderBarKeys.contains(bar.barKey),
              onToggle: () => widget.onToggleBar(profile, bar),
              onSaveRemainder: () => widget.onSaveRemainder(profile, bar),
              onHoverPiece: (code, len) => _setHover(code, len),
              onTapPiece: (code, len) => _toggleLock(code, len),
            ),
            const SizedBox(height: 10),
          ],
          const SizedBox(height: 8),
        ],
      ],
    );

    if (!desktop) {
      return barsList;
    }

    // Desktop (>= 900px): Left cutting bars + Right sticky "VARTŲ DETALIŲ ŽEMĖLAPIS"
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: barsList),
        SizedBox(
          width: 364,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(4, 14, 16, 26),
            child: GatePartsMapPanel(
              key: const Key('gate_parts_map_desktop_panel'),
              partIndex: partIndex,
              gateType: widget.gateType,
              activeCode: activeCode,
              lockedCode: effectiveLocked,
              activeSpecificLengthMeters: activeSpecificLength,
              onHoverCode: (code) => _setHover(code),
              onToggleLockCode: (code) => _toggleLock(code),
              onClearSelection: _clearSelection,
              isDesktopPanel: true,
            ),
          ),
        ),
      ],
    );
  }
}

class _StockBarCard extends StatelessWidget {
  const _StockBarCard({
    required this.bar,
    required this.partIndex,
    required this.activeCode,
    required this.completed,
    required this.isRemainderSaved,
    required this.onToggle,
    required this.onSaveRemainder,
    required this.onHoverPiece,
    required this.onTapPiece,
  });

  final StockBarPlan bar;
  final CuttingPartMapIndex partIndex;
  final String? activeCode;
  final bool completed;
  final bool isRemainderSaved;
  final VoidCallback onToggle;
  final VoidCallback onSaveRemainder;
  final void Function(String? code, double? lengthMeters) onHoverPiece;
  final void Function(String code, double lengthMeters) onTapPiece;

  @override
  Widget build(BuildContext context) {
    final stock = bar.stockLengthMeters > 0 ? bar.stockLengthMeters : 6.0;
    final canSaveRemainder = bar.remainderMeters >= 0.50;

    return Card(
      shape: bar.isWarehouseOffcut
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: Color(0xFF38BDF8), width: 1.4),
            )
          : null,
      color: bar.isWarehouseOffcut ? const Color(0xFF132235) : null,
      child: Opacity(
        opacity: completed ? 0.58 : 1.0,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 28,
                    height: 28,
                    child: Checkbox(
                      value: completed,
                      onChanged: (_) => onToggle(),
                      activeColor: const Color(0xFF22C55E),
                      checkColor: const Color(0xFF111317),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            if (bar.isWarehouseOffcut) ...[
                              Container(
                                margin: const EdgeInsets.only(right: 6),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0x3338BDF8),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: const Color(0x9938BDF8),
                                  ),
                                ),
                                child: const Text(
                                  'Iš sandėliuko',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF7DD3FC),
                                  ),
                                ),
                              ),
                            ],
                            Expanded(
                              child: Text(
                                bar.isWarehouseOffcut
                                    ? 'Sandėlio atraiža (${formatDecimal(bar.stockLengthMeters)} m)'
                                    : 'Strypas #${bar.barIndex} (${formatCompactNumber(bar.stockLengthMeters)} m)',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  decoration: completed
                                      ? TextDecoration.lineThrough
                                      : TextDecoration.none,
                                  color: bar.isWarehouseOffcut
                                      ? const Color(0xFFE0F2FE)
                                      : AppColors.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (bar.hasSplicedPiece)
                    Container(
                      margin: const EdgeInsets.only(right: 6),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0x33EF4444),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        'Sudurti',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFFFCA5A5),
                        ),
                      ),
                    ),
                  Text(
                    'likutis ${formatDecimal(bar.remainderMeters, decimals: 3)} m',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
              if (canSaveRemainder) ...[
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerRight,
                  child: InkWell(
                    onTap: isRemainderSaved ? null : onSaveRemainder,
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: isRemainderSaved
                            ? const Color(0x2622C55E)
                            : AppColors.accentSoft,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: isRemainderSaved
                              ? const Color(0x9922C55E)
                              : AppColors.accent,
                        ),
                      ),
                      child: Text(
                        isRemainderSaved ? 'Išsaugota ✓' : '+ Į sandėliuką',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: isRemainderSaved
                              ? const Color(0xFF4ADE80)
                              : AppColors.accent,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 8),

              // Proportional color-coded & letter-coded horizontal cutting bar
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  height: 44,
                  color: const Color(0xFF11151B),
                  child: Row(
                    children: [
                      for (int i = 0; i < bar.cuts.length; i++) ...[
                        Builder(
                          builder: (context) {
                            final piece = bar.cuts[i];
                            final legend = partIndex.lookupPiece(piece);
                            final code = legend?.code ?? '?';
                            final angle = legend?.cutAngleLabel ?? '∠ 90°';
                            final baseColor = piece.requiresSplice
                                ? const Color(0xFFEF4444)
                                : (legend?.color ?? AppColors.accent);
                            final isHighlighted =
                                activeCode != null && activeCode == code;
                            final isDimmed =
                                activeCode != null && activeCode != code;
                            final lengthText = formatDecimal(
                              piece.lengthMeters,
                              decimals: 3,
                            );

                            return Expanded(
                              flex: (piece.lengthMeters / stock * 1000)
                                  .round()
                                  .clamp(1, 1000),
                              child: MouseRegion(
                                cursor: SystemMouseCursors.click,
                                onEnter: (_) => onHoverPiece(
                                  code,
                                  piece.lengthMeters,
                                ),
                                onExit: (_) => onHoverPiece(null, null),
                                child: GestureDetector(
                                  onTap: () =>
                                      onTapPiece(code, piece.lengthMeters),
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 120),
                                    alignment: Alignment.center,
                                    margin: const EdgeInsets.only(right: 2),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 3,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isDimmed
                                          ? baseColor.withValues(alpha: 0.28)
                                          : baseColor,
                                      border: isHighlighted
                                          ? Border.all(
                                              color: Colors.white,
                                              width: 2.0,
                                            )
                                          : null,
                                    ),
                                    child: LayoutBuilder(
                                      builder: (context, segConstraints) {
                                        final w = segConstraints.maxWidth;
                                        if (w >= 72) {
                                          return Column(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              Text(
                                                '$code · $lengthText m',
                                                maxLines: 1,
                                                overflow: TextOverflow.clip,
                                                style: const TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w900,
                                                  color: Color(0xFF0B0E12),
                                                  height: 1.15,
                                                ),
                                              ),
                                              Text(
                                                angle,
                                                maxLines: 1,
                                                overflow: TextOverflow.clip,
                                                style: TextStyle(
                                                  fontSize: 9,
                                                  fontWeight: FontWeight.w800,
                                                  color: const Color(0xFF0B0E12)
                                                      .withValues(alpha: 0.78),
                                                  height: 1.1,
                                                ),
                                              ),
                                            ],
                                          );
                                        }
                                        if (w >= 34) {
                                          return Column(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                              Text(
                                                code,
                                                maxLines: 1,
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w900,
                                                  color: Color(0xFF0B0E12),
                                                  height: 1.1,
                                                ),
                                              ),
                                              Text(
                                                angle,
                                                maxLines: 1,
                                                overflow: TextOverflow.clip,
                                                style: TextStyle(
                                                  fontSize: 8.5,
                                                  fontWeight: FontWeight.w800,
                                                  color: const Color(0xFF0B0E12)
                                                      .withValues(alpha: 0.78),
                                                  height: 1.05,
                                                ),
                                              ),
                                            ],
                                          );
                                        }
                                        return Text(
                                          code,
                                          maxLines: 1,
                                          style: const TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w900,
                                            color: Color(0xFF0B0E12),
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                      if (bar.remainderMeters > 0.005)
                        Expanded(
                          flex: (bar.remainderMeters / stock * 1000)
                              .round()
                              .clamp(1, 1000),
                          child: Container(
                            alignment: Alignment.center,
                            color: const Color(0xFF262E3A),
                            child: Text(
                              bar.remainderMeters >= 0.35
                                  ? formatDecimal(
                                      bar.remainderMeters,
                                      decimals: 3,
                                    )
                                  : '',
                              maxLines: 1,
                              overflow: TextOverflow.clip,
                              style: const TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),

              // Detailed letter-coded & angle-coded cut pills below the bar
              Wrap(
                spacing: 6,
                runSpacing: 5,
                children: [
                  for (int i = 0; i < bar.cuts.length; i++)
                    Builder(
                      builder: (context) {
                        final piece = bar.cuts[i];
                        final legend = partIndex.lookupPiece(piece);
                        final code = legend?.code ?? '?';
                        final angle = legend?.cutAngleLabel ?? '∠ 90°';
                        final baseColor = piece.requiresSplice
                            ? const Color(0xFFEF4444)
                            : (legend?.color ?? AppColors.accent);
                        final isHighlighted =
                            activeCode != null && activeCode == code;
                        final isDimmed =
                            activeCode != null && activeCode != code;

                        return MouseRegion(
                          cursor: SystemMouseCursors.click,
                          onEnter: (_) => onHoverPiece(
                            code,
                            piece.lengthMeters,
                          ),
                          onExit: (_) => onHoverPiece(null, null),
                          child: InkWell(
                            onTap: () => onTapPiece(code, piece.lengthMeters),
                            borderRadius: BorderRadius.circular(8),
                            child: AnimatedOpacity(
                              duration: const Duration(milliseconds: 120),
                              opacity: isDimmed ? 0.42 : 1.0,
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 120),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 3.5,
                                ),
                                decoration: BoxDecoration(
                                  color: isHighlighted
                                      ? baseColor.withValues(alpha: 0.22)
                                      : AppColors.surfaceElevated,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: isHighlighted
                                        ? baseColor
                                        : baseColor.withAlpha(150),
                                    width: isHighlighted ? 1.4 : 1.0,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 1,
                                      ),
                                      decoration: BoxDecoration(
                                        color: baseColor,
                                        borderRadius: BorderRadius.circular(5),
                                      ),
                                      child: Text(
                                        code,
                                        style: const TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w900,
                                          color: Color(0xFF0B0E12),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      '${formatDecimal(piece.lengthMeters, decimals: 3)} m (${piece.label})',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                    Text(
                                      ' · $angle',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                        color: baseColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SettingPill extends StatelessWidget {
  const _SettingPill({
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
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? AppColors.accent : AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? AppColors.accent : AppColors.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            color: selected ? const Color(0xFF111317) : AppColors.textPrimary,
          ),
        ),
      ),
    );
  }
}

class _PurchaseOrnamentRow extends StatelessWidget {
  const _PurchaseOrnamentRow({
    required this.spec,
    required this.onToggleMode,
    required this.onPickMetal,
  });

  final EstimateOrnamentSpec spec;
  final ValueChanged<OrnamentProductionMode> onToggleMode;
  final VoidCallback onPickMetal;

  @override
  Widget build(BuildContext context) {
    final isForged = spec.mode == OrnamentProductionMode.selfForged;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${spec.type.label} × ${spec.quantity} vnt.',
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            Text(
              isForged
                  ? 'Ruošinys: ~${formatDecimal(spec.unfoldedLengthMeters)} m/vnt.'
                  : 'Perkamas (${spec.quantity} vnt.)',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: isForged ? AppColors.accent : AppColors.textSecondary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 7),
        Row(
          children: [
            _SettingPill(
              label: 'Lankstau pats',
              selected: isForged,
              onTap: () => onToggleMode(OrnamentProductionMode.selfForged),
            ),
            const SizedBox(width: 6),
            _SettingPill(
              label: 'Perku',
              selected: !isForged,
              onTap: () => onToggleMode(OrnamentProductionMode.bought),
            ),
            if (isForged) ...[
              const SizedBox(width: 8),
              Expanded(
                child: InkWell(
                  onTap: onPickMetal,
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            spec.forgedMetalName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        const Icon(
                          Icons.unfold_more_rounded,
                          size: 14,
                          color: AppColors.accent,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _ActionChipButton extends StatelessWidget {
  const _ActionChipButton({
    this.icon,
    required this.label,
    required this.onTap,
    this.primary = false,
    this.highlighted = false,
  });

  final IconData? icon;
  final String label;
  final VoidCallback onTap;
  final bool primary;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final bg = primary
        ? AppColors.accent
        : (highlighted ? AppColors.accentSoft : AppColors.surfaceElevated);
    final fg = primary
        ? const Color(0xFF111317)
        : (highlighted ? AppColors.accent : AppColors.textPrimary);

    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(9),
        side: primary
            ? BorderSide.none
            : BorderSide(
                color: highlighted ? AppColors.accent : AppColors.border,
              ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(9),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 15, color: primary ? fg : AppColors.accent),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NumberInputDialog extends StatefulWidget {
  const _NumberInputDialog({
    required this.title,
    required this.label,
    required this.unitLabel,
    required this.initialValue,
    required this.minValue,
    required this.maxValue,
  });

  final String title;
  final String label;
  final String unitLabel;
  final String initialValue;
  final double minValue;
  final double maxValue;

  @override
  State<_NumberInputDialog> createState() => _NumberInputDialogState();
}

class _NumberInputDialogState extends State<_NumberInputDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppColors.border),
      ),
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: widget.label,
          suffixText: widget.unitLabel,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Atšaukti'),
        ),
        FilledButton(
          onPressed: () {
            final parsed =
                parseNonNegativeDouble(_controller.text, fallback: -1);
            if (parsed < widget.minValue || parsed > widget.maxValue) {
              return;
            }
            Navigator.of(context).pop(parsed);
          },
          child: const Text('Taikyti'),
        ),
      ],
    );
  }
}

class _CutPartEditorSheet extends StatefulWidget {
  const _CutPartEditorSheet({
    required this.linearItems,
    required this.store,
    this.existing,
  });

  final List<MetalItem> linearItems;
  final MetalsStore store;
  final CutPartSpec? existing;

  @override
  State<_CutPartEditorSheet> createState() => _CutPartEditorSheetState();
}

class _CutPartEditorSheetState extends State<_CutPartEditorSheet> {
  late MetalItem _selectedMetal;
  late final TextEditingController _lengthController;
  late final TextEditingController _qtyController;
  late final TextEditingController _labelController;

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    _selectedMetal = widget.linearItems.firstWhere(
      (i) => i.id == ex?.metalId,
      orElse: () => widget.linearItems.first,
    );
    _lengthController = TextEditingController(
      text: ex != null ? formatCompactNumber(ex.lengthMeters) : '1,8',
    );
    _qtyController = TextEditingController(
      text: ex != null ? '${ex.quantity}' : '1',
    );
    _labelController = TextEditingController(
      text: ex?.label ?? 'Detalė',
    );
  }

  @override
  void dispose() {
    _lengthController.dispose();
    _qtyController.dispose();
    _labelController.dispose();
    super.dispose();
  }

  Future<void> _pickMetal() async {
    final picked = await showModalBottomSheet<MetalItem>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (context) => _LinearMetalChooserSheet(
        title: 'Pasirinkite metalo profilį',
        items: widget.linearItems,
        selectedId: _selectedMetal.id,
        store: widget.store,
      ),
    );
    if (picked != null && mounted) {
      setState(() => _selectedMetal = picked);
    }
  }

  void _submit() {
    final len = parseNonNegativeDouble(_lengthController.text, fallback: 0);
    final qty = int.tryParse(_qtyController.text.trim()) ?? 0;
    if (len <= 0.01 || qty <= 0) {
      return;
    }
    final label = _labelController.text.trim().isNotEmpty
        ? _labelController.text.trim()
        : 'Detalė';

    Navigator.of(context).pop(
      CutPartSpec(
        id: widget.existing?.id ??
            'man_${DateTime.now().microsecondsSinceEpoch}',
        metalId: _selectedMetal.id,
        metalName: _selectedMetal.name,
        lengthMeters: len,
        quantity: qty,
        label: label,
        category: widget.existing?.category ?? CutPartCategory.manual,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + bottomInset),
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
              widget.existing == null
                  ? 'Pridėti pjovimo atkarpą'
                  : 'Redaguoti atkarpą',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 14),
            InkWell(
              onTap: _pickMetal,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.hardware_rounded,
                      color: AppColors.accent,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _selectedMetal.name,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: AppColors.textSecondary,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _lengthController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Ilgis (m)',
                      hintText: '1,85',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _qtyController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Kiekis (vnt.)',
                      hintText: '4',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _labelController,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Pastaba / pavadinimas',
                hintText: 'pvz., Strypas, Skersinis, Rėmas',
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _submit,
              icon: const Icon(Icons.check_rounded),
              label: const Text('Išsaugoti atkarpą'),
            ),
          ],
        ),
      ),
    );
  }
}

class _LinearMetalChooserSheet extends StatefulWidget {
  const _LinearMetalChooserSheet({
    required this.title,
    required this.items,
    required this.selectedId,
    required this.store,
  });

  final String title;
  final List<MetalItem> items;
  final String selectedId;
  final MetalsStore store;

  @override
  State<_LinearMetalChooserSheet> createState() =>
      _LinearMetalChooserSheetState();
}

class _LinearMetalChooserSheetState extends State<_LinearMetalChooserSheet> {
  final TextEditingController _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final filtered = widget.items
        .where((i) => q.isEmpty || i.name.toLowerCase().contains(q))
        .toList();

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.65,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.title,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _search,
                onChanged: (v) => setState(() => _query = v),
                decoration: const InputDecoration(
                  labelText: 'Ieškoti profilio...',
                  prefixIcon: Icon(Icons.search_rounded),
                ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: ListView.separated(
                  itemCount: filtered.length,
                  separatorBuilder: (context, i) => const SizedBox(height: 6),
                  itemBuilder: (context, i) {
                    final item = filtered[i];
                    final selected = item.id == widget.selectedId;
                    return ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: selected ? AppColors.accent : AppColors.border,
                        ),
                      ),
                      tileColor: selected
                          ? AppColors.accentSoft
                          : AppColors.surfaceElevated,
                      title: Text(
                        item.name,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      subtitle: Text(
                        '${formatDecimal(widget.store.unitPriceOf(item))} €/m · ${formatDecimal(item.weightPerUnit)} kg/m',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      onTap: () => Navigator.of(context).pop(item),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
