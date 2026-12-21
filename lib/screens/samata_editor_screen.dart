import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../models/cutting_plan.dart';
import '../models/estimate.dart';
import '../models/hardware_kit.dart';
import '../models/metal_item.dart';
import '../services/estimate_storage.dart';
import '../services/hardware_kits_store.dart';
import '../services/metals_store.dart';
import '../services/project_media_service.dart';
import '../services/settings_service.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../utils/responsive.dart';
import '../widgets/app_version_badge.dart';
import '../widgets/pdf_proposal_prep_sheet.dart';
import 'pjovimo_ziniarastis_screen.dart';

enum SamataEditorResult { saved, deleted }

class SamataEditorScreen extends StatefulWidget {
  const SamataEditorScreen({
    super.key,
    this.initialEstimate,
  });

  final Estimate? initialEstimate;

  @override
  State<SamataEditorScreen> createState() => _SamataEditorScreenState();
}

class _SamataEditorScreenState extends State<SamataEditorScreen> {
  final EstimateStorage _storage = EstimateStorage();
  final MetalsStore _metalsStore = MetalsStore.instance;
  final HardwareKitsStore _kitsStore = HardwareKitsStore.instance;
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _wasteController = TextEditingController();
  final TextEditingController _galvanizingPriceController =
      TextEditingController();
  final TextEditingController _paintController = TextEditingController();
  final TextEditingController _weldingController = TextEditingController();
  final TextEditingController _laborController = TextEditingController();

  late List<EstimateMetalLine> _metals;
  late List<CutPartSpec> _cutParts;
  late List<EstimateOrnamentSpec> _ornamentSpecs;
  late EstimateCuttingSettings _cuttingSettings;
  late bool _galvanizingEnabled;
  late bool _weldingEnabled;
  late WeldingCostMode _weldingCostMode;
  bool _isSaving = false;
  Uint8List? _previewPhotoBytes;

  bool get _isEditing => widget.initialEstimate != null;

  @override
  void initState() {
    super.initState();
    _metalsStore.ensureLoaded();
    _kitsStore.ensureLoaded();
    final existing = widget.initialEstimate;
    if (existing != null) {
      _titleController.text = existing.title;
      _metals = List<EstimateMetalLine>.from(existing.metals);
      _cutParts = List<CutPartSpec>.from(existing.cutParts);
      _ornamentSpecs = List<EstimateOrnamentSpec>.from(existing.ornamentSpecs);
      _cuttingSettings = existing.cuttingSettings;
      _wasteController.text = formatCompactNumber(existing.wastePercent);
      _galvanizingEnabled = existing.galvanizingEnabled;
      _galvanizingPriceController.text =
          formatDecimal(existing.galvanizingPricePerKg);
      _paintController.text = existing.paintPrimerCost > 0
          ? formatCompactNumber(existing.paintPrimerCost)
          : '';
      _weldingEnabled = existing.weldingConsumablesEnabled;
      _weldingCostMode = existing.weldingCostMode;
      if (_weldingCostMode == WeldingCostMode.percentOfMetal) {
        _weldingController.text = formatCompactNumber(existing.weldingPercent);
      } else {
        _weldingController.text = existing.weldingConsumablesCost > 0
            ? formatCompactNumber(existing.weldingConsumablesCost)
            : '';
      }
      _laborController.text = existing.laborCost > 0
          ? formatCompactNumber(existing.laborCost)
          : '';
      _loadPreviewPhoto(existing);
    } else {
      final defaults = SettingsService.settingsNotifier.value;
      _metals = [];
      _cutParts = [];
      _ornamentSpecs = [];
      _cuttingSettings = const EstimateCuttingSettings();
      _wasteController.text = '10';
      _galvanizingEnabled = false;
      _galvanizingPriceController.text = '1,50';
      _weldingEnabled = true;
      _weldingCostMode = defaults.defaultWeldingCostMode;
      _weldingController.text =
          _weldingCostMode == WeldingCostMode.percentOfMetal
              ? formatCompactNumber(defaults.defaultWeldingPercent)
              : formatCompactNumber(defaults.defaultWeldingFixedEur);
    }
  }

  Future<void> _loadPreviewPhoto(Estimate estimate) async {
    final bytes = await ProjectMediaService.resolveEstimateImageBytes(
      localPath: estimate.aiVisualizationPath,
      base64Data: estimate.imageBase64,
    );
    if (mounted && bytes != null && bytes.isNotEmpty) {
      setState(() {
        _previewPhotoBytes = bytes;
      });
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _wasteController.dispose();
    _galvanizingPriceController.dispose();
    _paintController.dispose();
    _weldingController.dispose();
    _laborController.dispose();
    super.dispose();
  }

  bool _hasOutdatedCatalogPrices() {
    for (final line in _metals) {
      final catalogItem = _metalsStore.findById(line.metalId);
      if (catalogItem == null) {
        continue;
      }
      final currentPrice = _metalsStore.unitPriceOf(catalogItem);
      if ((currentPrice - line.pricePerUnit).abs() > 0.005 ||
          (catalogItem.weightPerUnit - line.weightPerUnit).abs() > 0.001) {
        return true;
      }
    }
    return false;
  }

  void _refreshLinesFromCatalog() {
    setState(() {
      _metals = _metals.map((line) {
        final catalogItem = _metalsStore.findById(line.metalId);
        if (catalogItem == null) {
          return line;
        }
        return line.copyWith(
          metalName: catalogItem.name,
          metalUnit: catalogItem.unit,
          weightPerUnit: catalogItem.weightPerUnit,
          pricePerUnit: _metalsStore.unitPriceOf(catalogItem),
        );
      }).toList();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Metalų kainos atnaujintos pagal katalogą.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Estimate _buildCurrentEstimate() {
    final now = DateTime.now();
    final existing = widget.initialEstimate;
    return Estimate(
      id: existing?.id ?? 'est_${now.microsecondsSinceEpoch}',
      title: _titleController.text.trim(),
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
      metals: List<EstimateMetalLine>.from(_metals),
      wastePercent: parseNonNegativeDouble(_wasteController.text),
      galvanizingEnabled: _galvanizingEnabled,
      galvanizingPricePerKg: parseNonNegativeDouble(
        _galvanizingPriceController.text,
      ),
      paintPrimerCost: parseNonNegativeDouble(_paintController.text),
      weldingConsumablesEnabled: _weldingEnabled,
      weldingCostMode: _weldingCostMode,
      weldingPercent: _weldingCostMode == WeldingCostMode.percentOfMetal
          ? parseNonNegativeDouble(_weldingController.text)
          : (existing?.weldingPercent ??
              SettingsService.settingsNotifier.value.defaultWeldingPercent),
      weldingConsumablesCost: _weldingCostMode == WeldingCostMode.fixedEur
          ? parseNonNegativeDouble(_weldingController.text)
          : (existing?.weldingConsumablesCost ?? 0.0),
      laborCost: parseNonNegativeDouble(_laborController.text),
      cutParts: List<CutPartSpec>.from(_cutParts),
      ornamentSpecs: List<EstimateOrnamentSpec>.from(_ornamentSpecs),
      cuttingSettings: _cuttingSettings,
      aiVisualizationPath: existing?.aiVisualizationPath,
      blueprintImagePath: existing?.blueprintImagePath,
      imageBase64: existing?.imageBase64,
      blueprintBase64: existing?.blueprintBase64,
    );
  }

  Future<void> _openPdfProposal() async {
    await showPdfProposalPrepSheet(
      context: context,
      estimate: _buildCurrentEstimate(),
    );
  }

  Future<void> _openCuttingPlan() async {
    final current = _buildCurrentEstimate();
    final updated = await Navigator.of(context).push<Estimate>(
      MaterialPageRoute(
        builder: (context) => PjovimoZiniarastisScreen(
          estimate: current,
          persistChanges: _isEditing,
        ),
      ),
    );
    if (updated != null && mounted) {
      setState(() {
        _cutParts = List<CutPartSpec>.from(updated.cutParts);
        _ornamentSpecs = List<EstimateOrnamentSpec>.from(updated.ornamentSpecs);
        _cuttingSettings = updated.cuttingSettings;
      });
    }
  }

  Future<void> _openMetalPicker({
    EstimateMetalLine? existingLine,
    int? editIndex,
  }) async {
    await _metalsStore.ensureLoaded();
    if (!mounted) {
      return;
    }

    if (_metalsStore.items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Metalų katalogas tuščias. Pirmiausia pridėkite metalų skiltyje „Metalai“.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final result = await showModalBottomSheet<EstimateMetalLine>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => _MetalPickerSheet(
        existingLine: existingLine,
        store: _metalsStore,
      ),
    );

    if (result == null) {
      return;
    }

    setState(() {
      if (editIndex != null && editIndex >= 0 && editIndex < _metals.length) {
        _metals[editIndex] = result;
      } else {
        _metals.add(result);
      }
    });
  }

  void _removeMetalLine(int index) {
    setState(() {
      _metals.removeAt(index);
    });
  }

  Future<void> _openHardwareKitPicker() async {
    await _kitsStore.ensureLoaded();
    if (!mounted) {
      return;
    }

    final kits = _kitsStore.kits;
    if (kits.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Nėra išsaugotų furnitūros komplektų. Sukurkite juos skiltyje „Metalai“ → „Komplektai“.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final selected = await showModalBottomSheet<HardwareKit>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => _HardwareKitPickerSheet(kits: kits),
    );

    if (selected == null || !mounted) {
      return;
    }

    final baseTs = DateTime.now().microsecondsSinceEpoch;
    final newLines = <EstimateMetalLine>[];
    for (int i = 0; i < selected.items.length; i++) {
      final item = selected.items[i];
      newLines.add(
        EstimateMetalLine(
          id: 'kit_${baseTs}_$i',
          metalId: 'hw_kit_${selected.id}_${item.id}',
          metalName: item.name,
          metalUnit: MetalUnit.piece,
          weightPerUnit: item.weightPerUnitKg,
          pricePerUnit: item.unitPriceEur,
          unit: QuantityUnit.pieces,
          quantity: item.quantity,
        ),
      );
    }

    setState(() {
      _metals.addAll(newLines);
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Įkeltas komplektas: ${selected.name} (${selected.items.length} det. · ${formatDecimal(selected.totalPriceEur)} €)',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _saveEstimate() async {
    if (_isSaving) {
      return;
    }

    final title = _titleController.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Įveskite gaminio pavadinimą.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      final estimate = _buildCurrentEstimate();
      await _storage.upsertEstimate(estimate);
      if (!mounted) {
        return;
      }
      Navigator.of(context).pop(SamataEditorResult.saved);
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  Future<void> _confirmDelete() async {
    final existing = widget.initialEstimate;
    if (existing == null) {
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Ištrinti sąmatą?'),
        content: Text(
          'Ar tikrai norite ištrinti sąmatą „${existing.title}“? Šio veiksmo atšaukti nepavyks.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Atšaukti'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Ištrinti'),
          ),
        ],
      ),
    );

    if (confirmed != true) {
      return;
    }

    await _storage.deleteEstimate(existing.id);
    if (!mounted) {
      return;
    }
    Navigator.of(context).pop(SamataEditorResult.deleted);
  }

  @override
  Widget build(BuildContext context) {
    final estimate = _buildCurrentEstimate();
    final hasOutdatedPrices = _hasOutdatedCatalogPrices();

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'Redaguoti sąmatą' : 'Nauja sąmata'),
        actions: [
          if (_isEditing)
            IconButton(
              onPressed: _confirmDelete,
              tooltip: 'Ištrinti sąmatą',
              icon: const Icon(
                Icons.delete_outline_rounded,
                color: Color(0xFFF87171),
              ),
            ),
          const AppVersionBadge(),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          child: DesktopCenteredBody(
            maxWidth: 900,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
              // 1. Pavadinimas
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const _SectionTitle(
                        icon: Icons.edit_note_rounded,
                        title: 'Gaminio informacija',
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _titleController,
                        textCapitalization: TextCapitalization.sentences,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Pavadinimas',
                          hintText: 'pvz., Dvivėriai vartai 4x1.8m',
                          prefixIcon: Icon(Icons.title_rounded),
                        ),
                      ),
                      if (_previewPhotoBytes != null) ...[
                        const SizedBox(height: 14),
                        ClipRRect(
                          key: const Key('estimate_photo_preview'),
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            width: double.infinity,
                            constraints: const BoxConstraints(maxHeight: 220),
                            decoration: BoxDecoration(
                              color: AppColors.background,
                              border: Border.all(color: AppColors.border),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Image.memory(
                              _previewPhotoBytes!,
                              fit: BoxFit.contain,
                              errorBuilder: (_, __, ___) =>
                                  const SizedBox.shrink(),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: _openCuttingPlan,
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.accentSoft,
                            foregroundColor: AppColors.accent,
                            side: const BorderSide(color: AppColors.accent),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 13,
                            ),
                          ),
                          icon: const Icon(Icons.content_cut_rounded, size: 19),
                          label: Text(
                            _cutParts.isNotEmpty || _ornamentSpecs.isNotEmpty
                                ? 'Pjovimo žiniaraštis (${_cutParts.length} det. · ${_ornamentSpecs.length} orn.)'
                                : 'Pjovimo žiniaraštis',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: _openPdfProposal,
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF0D2B4E),
                            foregroundColor: const Color(0xFFF0F9FF),
                            side: const BorderSide(color: Color(0xFF38BDF8)),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 13,
                            ),
                          ),
                          icon: const Icon(
                            Icons.picture_as_pdf_rounded,
                            size: 19,
                            color: Color(0xFF7DD3FC),
                          ),
                          label: const Text(
                            'PDF pasiūlymas klientui',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // 2. Metalai
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: _SectionTitle(
                              icon: Icons.hardware_rounded,
                              title: 'Metalai',
                            ),
                          ),
                          OutlinedButton(
                            onPressed: () => _openMetalPicker(),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.accent,
                              side: const BorderSide(color: AppColors.accent),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: const Text(
                              '+ Pridėti metalą',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: _openHardwareKitPicker,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF7DD3FC),
                            backgroundColor: const Color(0x1A38BDF8),
                            side: const BorderSide(color: Color(0x8038BDF8)),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 11,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          icon: const Icon(Icons.handyman_outlined, size: 18),
                          label: const Text(
                            '+ Furnitūros komplektas',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                      if (hasOutdatedPrices) ...[
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: _refreshLinesFromCatalog,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.accent,
                            backgroundColor: AppColors.accentSoft,
                            side: const BorderSide(color: AppColors.accentSoft),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          icon: const Icon(Icons.sync_rounded, size: 18),
                          label: const Text(
                            'Atnaujinti metalų kainas pagal katalogą',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      if (_metals.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceElevated,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: const Text(
                            'Dar nepridėta nė vieno metalo. Spauskite „+ Pridėti metalą“, kad pasirinktumėte profilius ar detales iš Metalų katalogo.',
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.4,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        )
                      else
                        Column(
                          children: [
                            for (int i = 0; i < _metals.length; i++) ...[
                              _MetalLineRow(
                                line: _metals[i],
                                onTap: () => _openMetalPicker(
                                  existingLine: _metals[i],
                                  editIndex: i,
                                ),
                                onRemove: () => _removeMetalLine(i),
                              ),
                              if (i < _metals.length - 1)
                                const SizedBox(height: 10),
                            ],
                          ],
                        ),
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceElevated,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Column(
                          children: [
                            _CalculationRow(
                              label: 'Metalas (be atraižų)',
                              value:
                                  '${formatDecimal(estimate.baseMetalWeightKg)} kg · ${formatDecimal(estimate.baseMetalCostEur)} €',
                            ),
                            const SizedBox(height: 6),
                            _CalculationRow(
                              label:
                                  'Atraižos (+${formatCompactNumber(estimate.wastePercent)}%)',
                              value:
                                  '+${formatDecimal(estimate.wasteWeightKg)} kg · +${formatDecimal(estimate.wasteCostEur)} €',
                            ),
                            const Divider(
                              height: 18,
                              color: AppColors.border,
                            ),
                            _CalculationRow(
                              label: 'Bendras metalo svoris ir kaina',
                              value:
                                  '${formatDecimal(estimate.totalWeightKg)} kg · ${formatDecimal(estimate.totalMetalCostEur)} €',
                              highlight: true,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // 3. Atraižos ir Cinkavimas
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const _SectionTitle(
                        icon: Icons.tune_rounded,
                        title: 'Atraižos ir cinkavimas',
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _wasteController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Atraižos (%)',
                          hintText: '10',
                          prefixIcon: Icon(Icons.percent_rounded),
                          suffixText: '%',
                        ),
                      ),
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceElevated,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: _galvanizingEnabled
                                ? AppColors.accentSoft
                                : AppColors.border,
                          ),
                        ),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                const Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Cinkavimas (€/kg)',
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.textPrimary,
                                        ),
                                      ),
                                      SizedBox(height: 2),
                                      Text(
                                        'Automatiškai dauginama iš bendro svorio',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: AppColors.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Switch(
                                  value: _galvanizingEnabled,
                                  onChanged: (value) {
                                    setState(() {
                                      _galvanizingEnabled = value;
                                    });
                                  },
                                ),
                              ],
                            ),
                            if (_galvanizingEnabled) ...[
                              const SizedBox(height: 10),
                              TextField(
                                controller: _galvanizingPriceController,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
                                onChanged: (_) => setState(() {}),
                                decoration: const InputDecoration(
                                  labelText: 'Cinkavimo kaina (€/kg)',
                                  hintText: 'pvz., 1,50',
                                  prefixIcon: Icon(Icons.shield_outlined),
                                  suffixText: '€/kg',
                                ),
                              ),
                              const SizedBox(height: 10),
                              _CalculationRow(
                                label:
                                    'Cinkavimo suma (${formatDecimal(estimate.totalWeightKg)} kg)',
                                value:
                                    '${formatDecimal(estimate.galvanizingCostEur)} €',
                                highlight: true,
                              ),
                              const SizedBox(height: 4),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // 4. Papildomos išlaidos
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const _SectionTitle(
                        icon: Icons.euro_rounded,
                        title: 'Papildomos išlaidos',
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _paintController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Dažai / gruntas (€)',
                          hintText: '0,00',
                          prefixIcon: Icon(Icons.format_paint_outlined),
                          suffixText: '€',
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceElevated,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: _weldingEnabled
                                ? AppColors.accentSoft
                                : AppColors.border,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Suvirinimo sąnaudos (diskai, viela, dujos)',
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        _weldingEnabled
                                            ? '${formatDecimal(estimate.effectiveWeldingConsumablesCostEur)} € · PDF faile įskaičiuojama į gamybą'
                                            : 'Išjungta (0,00 €)',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: _weldingEnabled
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                          color: _weldingEnabled
                                              ? AppColors.accent
                                              : AppColors.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Switch(
                                  value: _weldingEnabled,
                                  onChanged: (value) {
                                    setState(() {
                                      _weldingEnabled = value;
                                    });
                                  },
                                ),
                              ],
                            ),
                            if (_weldingEnabled) ...[
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  for (final mode in WeldingCostMode.values)
                                    ChoiceChip(
                                      label: Text(mode.shortLabel),
                                      selected: _weldingCostMode == mode,
                                      selectedColor: AppColors.accent,
                                      labelStyle: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w800,
                                        color: _weldingCostMode == mode
                                            ? const Color(0xFF111317)
                                            : AppColors.textPrimary,
                                      ),
                                      onSelected: (_) {
                                        if (_weldingCostMode == mode) {
                                          return;
                                        }
                                        final defaults = SettingsService
                                            .settingsNotifier.value;
                                        setState(() {
                                          _weldingCostMode = mode;
                                          _weldingController.text = mode ==
                                                  WeldingCostMode.percentOfMetal
                                              ? formatCompactNumber(
                                                  defaults.defaultWeldingPercent,
                                                )
                                              : formatCompactNumber(
                                                  defaults
                                                      .defaultWeldingFixedEur,
                                                );
                                        });
                                      },
                                    ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                controller: _weldingController,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
                                onChanged: (_) => setState(() {}),
                                decoration: InputDecoration(
                                  labelText: _weldingCostMode ==
                                          WeldingCostMode.percentOfMetal
                                      ? 'Suvirinimo sąnaudos (% nuo metalo)'
                                      : 'Suvirinimo sąnaudos (€)',
                                  hintText: _weldingCostMode ==
                                          WeldingCostMode.percentOfMetal
                                      ? '5'
                                      : '25,00',
                                  prefixIcon:
                                      const Icon(Icons.build_circle_outlined),
                                  suffixText: _weldingCostMode ==
                                          WeldingCostMode.percentOfMetal
                                      ? '%'
                                      : '€',
                                ),
                              ),
                              const SizedBox(height: 4),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _laborController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Darbo kaina (€)',
                          hintText: '0,00',
                          prefixIcon: Icon(Icons.handyman_outlined),
                          suffixText: '€',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: AppColors.surface,
          border: Border(
            top: BorderSide(color: AppColors.border, width: 1),
          ),
        ),
        child: SafeArea(
          top: false,
          child: DesktopCenteredBody(
            maxWidth: 900,
            shrinkWrapHeight: true,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Bendras svoris',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${formatDecimal(estimate.totalWeightKg)} kg',
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          const Text(
                            'Galutinė suma',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${formatDecimal(estimate.finalTotalEur)} €',
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              color: AppColors.accent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _isSaving ? null : _saveEstimate,
                  icon: const Icon(Icons.save_rounded),
                  label: Text(
                    _isSaving ? 'Saugoma...' : 'Išsaugoti sąmatą',
                  ),
                ),
              ],
            ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({
    required this.icon,
    required this.title,
  });

  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 20, color: AppColors.accent),
        const SizedBox(width: 8),
        Text(
          title,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
      ],
    );
  }
}

class _CalculationRow extends StatelessWidget {
  const _CalculationRow({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  final String label;
  final String value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: highlight ? 14 : 13,
              fontWeight: highlight ? FontWeight.w700 : FontWeight.w500,
              color: highlight ? AppColors.textPrimary : AppColors.textSecondary,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          style: TextStyle(
            fontSize: highlight ? 14 : 13,
            fontWeight: highlight ? FontWeight.w800 : FontWeight.w600,
            color: highlight ? AppColors.accent : AppColors.textPrimary,
          ),
        ),
      ],
    );
  }
}

class _MetalLineRow extends StatelessWidget {
  const _MetalLineRow({
    required this.line,
    required this.onTap,
    required this.onRemove,
  });

  final EstimateMetalLine line;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final String quantityText;
    if (line.isMeterItemCountedInPieces) {
      quantityText =
          '${formatCompactNumber(line.quantity)} vnt. × ${formatCompactNumber(line.pieceLengthMeters)} m = ${formatDecimal(line.effectiveUnits)} m';
    } else {
      quantityText =
          '${formatCompactNumber(line.quantity)} ${line.unit.shortLabel}';
    }

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
        decoration: BoxDecoration(
          color: AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    line.metalName,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '$quantityText  (${formatDecimal(line.pricePerUnit)} ${line.metalUnit.priceUnitLabel})',
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${formatDecimal(line.weightKg)} kg  ·  ${formatDecimal(line.costEur)} €',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.accent,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: onRemove,
              tooltip: 'Pašalinti metalą',
              icon: const Icon(
                Icons.close_rounded,
                size: 20,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetalPickerSheet extends StatefulWidget {
  const _MetalPickerSheet({
    required this.store,
    this.existingLine,
  });

  final MetalsStore store;
  final EstimateMetalLine? existingLine;

  @override
  State<_MetalPickerSheet> createState() => _MetalPickerSheetState();
}

class _MetalPickerSheetState extends State<_MetalPickerSheet> {
  late MetalItem _selectedMetal;
  late QuantityUnit _unit;
  MetalCategory? _selectedCategory;
  String _searchQuery = '';

  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _quantityController = TextEditingController();
  final TextEditingController _pieceLengthController = TextEditingController();

  @override
  void initState() {
    super.initState();
    final existing = widget.existingLine;
    if (existing != null) {
      _selectedMetal = widget.store.findById(existing.metalId) ??
          widget.store.items.first;
      _selectedCategory = _selectedMetal.category;
      _unit = existing.unit;
      _quantityController.text = formatCompactNumber(existing.quantity);
      _pieceLengthController.text =
          formatCompactNumber(existing.pieceLengthMeters);
    } else {
      _selectedMetal = widget.store.items.first;
      _unit = _defaultQuantityUnitFor(_selectedMetal);
      _quantityController.text = '';
      _pieceLengthController.text =
          formatCompactNumber(_selectedMetal.standardLengthMeters);
    }
  }

  Future<void> _loadPreviewPhoto(Estimate estimate) async {
    final bytes = await ProjectMediaService.resolveEstimateImageBytes(
      localPath: estimate.aiVisualizationPath,
      base64Data: estimate.imageBase64,
    );
    if (mounted && bytes != null && bytes.isNotEmpty) {
      setState(() {
        _previewPhotoBytes = bytes;
      });
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _quantityController.dispose();
    _pieceLengthController.dispose();
    super.dispose();
  }

  QuantityUnit _defaultQuantityUnitFor(MetalItem metal) {
    return switch (metal.unit) {
      MetalUnit.meter => QuantityUnit.meters,
      MetalUnit.squareMeter => QuantityUnit.squareMeters,
      MetalUnit.piece => QuantityUnit.pieces,
    };
  }

  void _selectMetal(MetalItem metal) {
    setState(() {
      _selectedMetal = metal;
      _unit = _defaultQuantityUnitFor(metal);
      _pieceLengthController.text =
          formatCompactNumber(metal.standardLengthMeters);
    });
  }

  List<MetalItem> _filteredItems() {
    final query = _searchQuery.trim().toLowerCase();
    return widget.store.items.where((item) {
      if (_selectedCategory != null && item.category != _selectedCategory) {
        return false;
      }
      if (query.isEmpty) {
        return true;
      }
      return item.name.toLowerCase().contains(query) ||
          item.category.label.toLowerCase().contains(query);
    }).toList();
  }

  double get _quantity => parseNonNegativeDouble(_quantityController.text);

  double get _pieceLength => parseNonNegativeDouble(
        _pieceLengthController.text,
        fallback: _selectedMetal.standardLengthMeters,
      );

  bool get _isMeterCountedInPieces =>
      _selectedMetal.unit == MetalUnit.meter && _unit == QuantityUnit.pieces;

  double get _effectiveUnits =>
      _isMeterCountedInPieces ? _quantity * _pieceLength : _quantity;

  double get _unitPrice => widget.store.unitPriceOf(_selectedMetal);

  double get _previewWeight => _effectiveUnits * _selectedMetal.weightPerUnit;

  double get _previewCost => _effectiveUnits * _unitPrice;

  void _submit() {
    if (_quantity <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Įveskite didesnį nei 0 kiekį.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (_isMeterCountedInPieces && _pieceLength <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Įveskite vieneto ilgį metrais.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final line = EstimateMetalLine(
      id: widget.existingLine?.id ??
          'line_${DateTime.now().microsecondsSinceEpoch}',
      metalId: _selectedMetal.id,
      metalName: _selectedMetal.name,
      metalUnit: _selectedMetal.unit,
      weightPerUnit: _selectedMetal.weightPerUnit,
      pricePerUnit: _unitPrice,
      unit: _unit,
      quantity: _quantity,
      pieceLengthMeters: _pieceLength,
    );

    Navigator.of(context).pop(line);
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final filtered = _filteredItems();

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
              widget.existingLine != null
                  ? 'Redaguoti metalą'
                  : 'Pasirinkite metalą',
              style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _searchController,
              onChanged: (value) => setState(() => _searchQuery = value),
              decoration: InputDecoration(
                hintText: 'Ieškoti metalo...',
                prefixIcon: const Icon(Icons.search_rounded),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                        },
                        icon: const Icon(Icons.close_rounded, size: 18),
                      )
                    : null,
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 36,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  _PickerFilterChip(
                    label: 'Visi',
                    selected: _selectedCategory == null,
                    onTap: () => setState(() => _selectedCategory = null),
                  ),
                  const SizedBox(width: 6),
                  for (final cat in MetalCategory.values) ...[
                    _PickerFilterChip(
                      label: cat.label,
                      selected: _selectedCategory == cat,
                      onTap: () => setState(() => _selectedCategory = cat),
                    ),
                    const SizedBox(width: 6),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 200),
              child: filtered.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: Text(
                          'Nerasta atitinkančių įrašų',
                          style: TextStyle(color: AppColors.textSecondary),
                        ),
                      ),
                    )
                  : ListView.separated(
                      shrinkWrap: true,
                      itemCount: filtered.length,
                      separatorBuilder: (context, index) =>
                          const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final metal = filtered[index];
                        return _MetalOptionTile(
                          metal: metal,
                          unitPrice: widget.store.unitPriceOf(metal),
                          pricePerKg: widget.store.pricePerKgOf(metal),
                          selected: metal.id == _selectedMetal.id,
                          onTap: () => _selectMetal(metal),
                        );
                      },
                    ),
            ),
            const SizedBox(height: 12),
            if (_selectedMetal.unit == MetalUnit.meter) ...[
              SegmentedButton<QuantityUnit>(
                segments: const [
                  ButtonSegment<QuantityUnit>(
                    value: QuantityUnit.meters,
                    label: Text('Metrais (m)'),
                    icon: Icon(Icons.straighten_rounded),
                  ),
                  ButtonSegment<QuantityUnit>(
                    value: QuantityUnit.pieces,
                    label: Text('Vienetais (vnt.)'),
                    icon: Icon(Icons.view_week_outlined),
                  ),
                ],
                selected: {_unit},
                onSelectionChanged: (selection) {
                  setState(() {
                    _unit = selection.first;
                  });
                },
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _quantityController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: switch (_unit) {
                  QuantityUnit.meters => 'Kiekis (m)',
                  QuantityUnit.squareMeters => 'Kiekis (m²)',
                  QuantityUnit.pieces => 'Kiekis (vnt.)',
                },
                hintText: switch (_unit) {
                  QuantityUnit.meters => 'pvz., 12,5',
                  QuantityUnit.squareMeters => 'pvz., 2,5',
                  QuantityUnit.pieces => 'pvz., 4',
                },
                suffixText: _unit.shortLabel,
              ),
            ),
            if (_isMeterCountedInPieces) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _pieceLengthController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Vieno vieneto ilgis (m)',
                  hintText: '6',
                  helperText: 'Standartinis strypo / vamzdžio ilgis – 6 m',
                  suffixText: 'm',
                ),
              ),
            ],
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.surfaceElevated,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Iš viso: ${formatDecimal(_effectiveUnits)} ${_selectedMetal.unit.shortLabel}',
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  Text(
                    '${formatDecimal(_previewWeight)} kg · ${formatDecimal(_previewCost)} €',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: AppColors.accent,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: _submit,
              child: Text(
                widget.existingLine != null
                    ? 'Atnaujinti metalą'
                    : 'Pridėti prie sąmatos',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PickerFilterChip extends StatelessWidget {
  const _PickerFilterChip({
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
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? AppColors.accent : AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: selected ? AppColors.accent : AppColors.border,
          ),
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: selected
                  ? const Color(0xFF111317)
                  : AppColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _MetalOptionTile extends StatelessWidget {
  const _MetalOptionTile({
    required this.metal,
    required this.unitPrice,
    required this.pricePerKg,
    required this.selected,
    required this.onTap,
  });

  final MetalItem metal;
  final double unitPrice;
  final double pricePerKg;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? AppColors.accentSoft : AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? AppColors.accent : AppColors.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(
              metal.icon,
              color: selected ? AppColors.accent : AppColors.textSecondary,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    metal.name,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${formatDecimal(unitPrice)} ${metal.unit.priceUnitLabel}  ·  ${formatDecimal(pricePerKg)} €/kg | ${formatDecimal(metal.weightPerUnit)} ${metal.unit.weightUnitLabel}',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            if (selected)
              const Icon(
                Icons.check_circle_rounded,
                color: AppColors.accent,
                size: 20,
              ),
          ],
        ),
      ),
    );
  }
}

class _HardwareKitPickerSheet extends StatelessWidget {
  const _HardwareKitPickerSheet({required this.kits});

  final List<HardwareKit> kits;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 20),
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
              const Text(
                'Pasirinkite furnitūros komplektą',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Paspaudus ant komplekto, visos jo detalės iškart įkeliamos į sąmatą.',
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: ListView.separated(
                  itemCount: kits.length,
                  separatorBuilder: (context, i) => const SizedBox(height: 10),
                  itemBuilder: (context, i) {
                    final kit = kits[i];
                    return Material(
                      color: AppColors.surfaceElevated,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: const BorderSide(color: AppColors.border),
                      ),
                      child: InkWell(
                        onTap: () => Navigator.of(context).pop(kit),
                        borderRadius: BorderRadius.circular(14),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      kit.name,
                                      style: const TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    '${formatDecimal(kit.totalPriceEur)} €',
                                    style: const TextStyle(
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w900,
                                      color: AppColors.accent,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                kit.items
                                    .map(
                                      (item) =>
                                          '${item.name} (${formatCompactNumber(item.quantity)} ${item.unitLabel})',
                                    )
                                    .join(' · '),
                                style: const TextStyle(
                                  fontSize: 12,
                                  height: 1.35,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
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
  }
}
