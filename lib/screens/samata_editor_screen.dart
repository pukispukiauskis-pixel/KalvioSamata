import 'package:flutter/material.dart';

import '../data/metals_catalog.dart';
import '../models/estimate.dart';
import '../models/metal_item.dart';
import '../services/estimate_storage.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/app_version_badge.dart';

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
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _wasteController = TextEditingController();
  final TextEditingController _galvanizingPriceController =
      TextEditingController();
  final TextEditingController _paintController = TextEditingController();
  final TextEditingController _weldingController = TextEditingController();
  final TextEditingController _laborController = TextEditingController();

  late List<EstimateMetalLine> _metals;
  late bool _galvanizingEnabled;
  bool _isSaving = false;

  bool get _isEditing => widget.initialEstimate != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.initialEstimate;
    if (existing != null) {
      _titleController.text = existing.title;
      _metals = List<EstimateMetalLine>.from(existing.metals);
      _wasteController.text = formatCompactNumber(existing.wastePercent);
      _galvanizingEnabled = existing.galvanizingEnabled;
      _galvanizingPriceController.text =
          formatDecimal(existing.galvanizingPricePerKg);
      _paintController.text = existing.paintPrimerCost > 0
          ? formatCompactNumber(existing.paintPrimerCost)
          : '';
      _weldingController.text = existing.weldingConsumablesCost > 0
          ? formatCompactNumber(existing.weldingConsumablesCost)
          : '';
      _laborController.text = existing.laborCost > 0
          ? formatCompactNumber(existing.laborCost)
          : '';
    } else {
      _metals = [];
      _wasteController.text = '10';
      _galvanizingEnabled = false;
      _galvanizingPriceController.text = '1,50';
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
      weldingConsumablesCost: parseNonNegativeDouble(_weldingController.text),
      laborCost: parseNonNegativeDouble(_laborController.text),
    );
  }

  Future<void> _openMetalPicker({
    EstimateMetalLine? existingLine,
    int? editIndex,
  }) async {
    final result = await showModalBottomSheet<EstimateMetalLine>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => _MetalPickerSheet(existingLine: existingLine),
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
                            'Dar nepridėta nė vieno metalo. Spauskite „+ Pridėti metalą“, kad pasirinktumėte profilius iš Metalų katalogo.',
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
                      TextField(
                        controller: _weldingController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Suvirinimo medžiagos / diskai (€)',
                          hintText: '0,00',
                          prefixIcon: Icon(Icons.build_circle_outlined),
                          suffixText: '€',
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
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: AppColors.surface,
          border: Border(
            top: BorderSide(color: AppColors.border, width: 1),
          ),
        ),
        child: SafeArea(
          top: false,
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
    final quantityText = line.unit == QuantityUnit.meters
        ? '${formatCompactNumber(line.quantity)} m'
        : '${formatCompactNumber(line.quantity)} vnt. × ${formatCompactNumber(line.pieceLengthMeters)} m = ${formatDecimal(line.totalMeters)} m';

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
                    quantityText,
                    style: const TextStyle(
                      fontSize: 13,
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
  const _MetalPickerSheet({this.existingLine});

  final EstimateMetalLine? existingLine;

  @override
  State<_MetalPickerSheet> createState() => _MetalPickerSheetState();
}

class _MetalPickerSheetState extends State<_MetalPickerSheet> {
  late MetalItem _selectedMetal;
  late QuantityUnit _unit;
  final TextEditingController _quantityController = TextEditingController();
  final TextEditingController _pieceLengthController = TextEditingController();

  @override
  void initState() {
    super.initState();
    final existing = widget.existingLine;
    if (existing != null) {
      _selectedMetal = MetalsCatalog.findById(existing.metalId) ??
          MetalsCatalog.items.first;
      _unit = existing.unit;
      _quantityController.text = formatCompactNumber(existing.quantity);
      _pieceLengthController.text =
          formatCompactNumber(existing.pieceLengthMeters);
    } else {
      _selectedMetal = MetalsCatalog.items.first;
      _unit = QuantityUnit.meters;
      _quantityController.text = '';
      _pieceLengthController.text =
          formatCompactNumber(_selectedMetal.standardLengthMeters);
    }
  }

  @override
  void dispose() {
    _quantityController.dispose();
    _pieceLengthController.dispose();
    super.dispose();
  }

  double get _quantity => parseNonNegativeDouble(_quantityController.text);

  double get _pieceLength => parseNonNegativeDouble(
        _pieceLengthController.text,
        fallback: _selectedMetal.standardLengthMeters,
      );

  double get _totalMeters =>
      _unit == QuantityUnit.meters ? _quantity : _quantity * _pieceLength;

  double get _previewWeight => _totalMeters * _selectedMetal.weightKgPerMeter;

  double get _previewCost => _totalMeters * _selectedMetal.priceEurPerMeter;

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

    if (_unit == QuantityUnit.pieces && _pieceLength <= 0) {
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
      weightKgPerMeter: _selectedMetal.weightKgPerMeter,
      priceEurPerMeter: _selectedMetal.priceEurPerMeter,
      unit: _unit,
      quantity: _quantity,
      pieceLengthMeters: _pieceLength,
    );

    Navigator.of(context).pop(line);
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + bottomInset),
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
            const SizedBox(height: 16),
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
            const SizedBox(height: 14),
            for (final metal in MetalsCatalog.items) ...[
              _MetalOptionTile(
                metal: metal,
                selected: metal.id == _selectedMetal.id,
                onTap: () {
                  setState(() {
                    _selectedMetal = metal;
                  });
                },
              ),
              const SizedBox(height: 8),
            ],
            const SizedBox(height: 8),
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
            const SizedBox(height: 14),
            TextField(
              controller: _quantityController,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: _unit == QuantityUnit.meters
                    ? 'Kiekis (m)'
                    : 'Kiekis (vnt.)',
                hintText: _unit == QuantityUnit.meters ? 'pvz., 12,5' : 'pvz., 4',
                suffixText: _unit.shortLabel,
              ),
            ),
            if (_unit == QuantityUnit.pieces) ...[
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
                    'Iš viso: ${formatDecimal(_totalMeters)} m',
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
            const SizedBox(height: 16),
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

class _MetalOptionTile extends StatelessWidget {
  const _MetalOptionTile({
    required this.metal,
    required this.selected,
    required this.onTap,
  });

  final MetalItem metal;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: selected ? AppColors.accentSoft : AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(14),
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
              size: 22,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    metal.name,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${formatDecimal(metal.weightKgPerMeter)} kg/m · ${formatDecimal(metal.priceEurPerMeter)} €/m',
                    style: const TextStyle(
                      fontSize: 12,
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
                size: 22,
              ),
          ],
        ),
      ),
    );
  }
}
