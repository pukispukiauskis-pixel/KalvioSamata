import 'package:flutter/material.dart';

import '../models/cutting_plan.dart';
import '../models/estimate.dart';
import '../models/metal_item.dart';
import '../services/estimate_storage.dart';
import '../services/metals_store.dart';
import '../services/workshop_calculators.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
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

  /// When opened from [PjovimoZiniarastisScreen], tapping "Pridėti į Pjovimo žiniaraštį"
  /// pops and returns the created [CutPartSpec] directly to the active cutting plan.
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

  // 3. Arkos ilgio skaičiuoklė
  late final TextEditingController _archChordController;
  final TextEditingController _archRiseController =
      TextEditingController(text: '250');
  final TextEditingController _archAllowanceController =
      TextEditingController(text: '100');

  @override
  void initState() {
    super.initState();
    _metalsStore.ensureLoaded();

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
    super.dispose();
  }

  Future<void> _addArchToCuttingPlan(ArchRollResult result) async {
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

    final defaultMetal = _metalsStore.findById('pipe_50x50x2') ??
        _metalsStore.findById('pipe_60x40x2') ??
        _metalsStore.findById('pipe_40x40x2') ??
        linearMetals.first;

    final selection = await showModalBottomSheet<_ArchToCuttingSelection>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (context) => _ArchToCuttingSheet(
        archResult: result,
        linearMetals: linearMetals,
        initialMetal: defaultMetal,
        savedEstimates: widget.returnCutDirectly ? const [] : estimates,
        directReturnMode: widget.returnCutDirectly,
      ),
    );

    if (selection == null || !mounted) {
      return;
    }

    final roundedMeters = (result.fullCutLengthMm.round()) / 1000.0;
    final radiusSuffix = result.radiusMm != null
        ? ' (R ${result.radiusMm!.round()} mm)'
        : '';
    final cutPart = CutPartSpec(
      id: 'arch_calc_${DateTime.now().microsecondsSinceEpoch}',
      metalId: selection.metal.id,
      metalName: selection.metal.name,
      lengthMeters: roundedMeters,
      quantity: selection.quantity,
      label: 'Valcuota arka$radiusSuffix',
      category: CutPartCategory.frame,
      role: CutPartRole.none,
    );

    if (widget.returnCutDirectly) {
      Navigator.of(context).pop(cutPart);
      return;
    }

    if (selection.targetEstimate != null) {
      final target = selection.targetEstimate!;
      final updated = target.copyWith(
        updatedAt: DateTime.now(),
        cutParts: [...target.cutParts, cutPart],
      );
      await _storage.upsertEstimate(updated);
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Pridėta į „${target.title}“: ${formatDecimal(roundedMeters, decimals: 3)} m × ${selection.quantity} vnt.',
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
        title: 'Valcuota arka (${result.chordMm.round()} mm)',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        metals: const [],
        cutParts: [cutPart],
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
    final archResult = WorkshopCalculators.calculateArchRoll(
      chordMm: parseNonNegativeDouble(_archChordController.text),
      riseMm: parseNonNegativeDouble(_archRiseController.text),
      bendAllowanceMm: parseNonNegativeDouble(_archAllowanceController.text),
    );

    return DefaultTabController(
      length: 3,
      initialIndex: widget.initialTabIndex.clamp(0, 2),
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Dirbtuvių įrankiai'),
          actions: const [
            AppVersionBadge(),
          ],
          bottom: const TabBar(
            indicatorColor: AppColors.accent,
            labelColor: AppColors.accent,
            unselectedLabelColor: AppColors.textSecondary,
            labelStyle: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
            tabs: [
              Tab(text: 'Strypų tarpai'),
              Tab(text: 'Įstrižainė'),
              Tab(text: 'Arkos ilgis'),
            ],
          ),
        ),
        body: SafeArea(
          child: TabBarView(
            children: [
              // 1. Strypų tarpų skaičiuoklė
              _buildBarSpacingTab(barResult),
              // 2. Įstrižainės skaičiuoklė
              _buildDiagonalTab(diagResult),
              // 3. Arkos ilgio skaičiuoklė
              _buildArchRollTab(archResult),
            ],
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

  Widget _buildArchRollTab(ArchRollResult? result) {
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
                  icon: Icons.architecture_rounded,
                  title: 'Arkos ilgio skaičiuoklė (valcavimui)',
                  subtitle:
                      'Apskaičiuoja valcavimo spindulį R, grynąjį arkos ilgį ir pilną pjovimo ilgį su atsarga galams.',
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _archChordController,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Arkos plotis / styga (mm)',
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
                          labelText: 'Pakilimo aukštis (mm)',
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
                          labelText: 'Atsarga galams (mm)',
                          hintText: '100',
                          suffixText: 'mm',
                        ),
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
            accentLabel: 'Pilnas pjovimo ilgis su atsarga',
            accentValue:
                '${formatDecimal(result.fullCutLengthMm, decimals: 1)} mm',
            rows: [
              _ResultMetricRow(
                label: 'Lenkimo spindulys R',
                value: result.radiusMm != null
                    ? '${formatDecimal(result.radiusMm!, decimals: 1)} mm'
                    : 'Tiesi atkarpa (∞)',
                bold: true,
              ),
              _ResultMetricRow(
                label: 'Grynasis arkos ilgis',
                value:
                    '${formatDecimal(result.netArcLengthMm, decimals: 1)} mm',
              ),
              _ResultMetricRow(
                label: 'Atsarga lenkimo galams',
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
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: () => _addArchToCuttingPlan(result),
            icon: const Icon(Icons.content_cut_rounded),
            label: const Text('Pridėti į Pjovimo žiniaraštį'),
          ),
        ] else
          const _EmptyCalcHint(
            text: 'Įveskite arkos plotį (stygą) ir pakilimo aukštį milimetrais.',
          ),
      ],
    );
  }
}

class _ArchToCuttingSelection {
  const _ArchToCuttingSelection({
    required this.metal,
    required this.quantity,
    this.targetEstimate,
  });

  final MetalItem metal;
  final int quantity;
  final Estimate? targetEstimate;
}

class _ArchToCuttingSheet extends StatefulWidget {
  const _ArchToCuttingSheet({
    required this.archResult,
    required this.linearMetals,
    required this.initialMetal,
    required this.savedEstimates,
    required this.directReturnMode,
  });

  final ArchRollResult archResult;
  final List<MetalItem> linearMetals;
  final MetalItem initialMetal;
  final List<Estimate> savedEstimates;
  final bool directReturnMode;

  @override
  State<_ArchToCuttingSheet> createState() => _ArchToCuttingSheetState();
}

class _ArchToCuttingSheetState extends State<_ArchToCuttingSheet> {
  late MetalItem _selectedMetal;
  Estimate? _selectedEstimate;
  int _quantity = 2;

  @override
  void initState() {
    super.initState();
    _selectedMetal = widget.initialMetal;
    if (widget.savedEstimates.isNotEmpty) {
      _selectedEstimate = widget.savedEstimates.first;
    }
  }

  @override
  Widget build(BuildContext context) {
    final lenMeters = (widget.archResult.fullCutLengthMm.round()) / 1000.0;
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
              'Pridėti arką į Pjovimo žiniaraštį',
              style: TextStyle(
                fontSize: 17.5,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Pjovimo ilgis: ${formatDecimal(lenMeters, decimals: 3)} m (${widget.archResult.fullCutLengthMm.round()} mm)',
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
                labelText: 'Profilis valcavimui',
                prefixIcon: Icon(Icons.hardware_rounded),
              ),
              items: [
                for (final item in widget.linearMetals)
                  DropdownMenuItem(
                    value: item,
                    child: Text(
                      item.name,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (val) {
                if (val != null) {
                  setState(() => _selectedMetal = val);
                }
              },
            ),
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
              children: [
                for (final qty in [1, 2, 3, 4])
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
                  _ArchToCuttingSelection(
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
              fontSize: 28,
              fontWeight: FontWeight.w900,
              color: AppColors.accent,
              letterSpacing: -0.4,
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
        Text(
          value,
          style: TextStyle(
            fontSize: bold ? 14.5 : 13.5,
            fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
      ],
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
