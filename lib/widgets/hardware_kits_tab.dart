import 'package:flutter/material.dart';

import '../models/hardware_kit.dart';
import '../services/hardware_kits_store.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';

class HardwareKitsTab extends StatelessWidget {
  const HardwareKitsTab({
    super.key,
    required this.kits,
    required this.onCreateKit,
    required this.onEditKit,
    required this.onDeleteKit,
  });

  final List<HardwareKit> kits;
  final VoidCallback onCreateKit;
  final ValueChanged<HardwareKit> onEditKit;
  final ValueChanged<HardwareKit> onDeleteKit;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.accentSoft, width: 1.4),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppColors.accentSoft,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: const Icon(
                      Icons.handyman_outlined,
                      color: AppColors.accent,
                      size: 21,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Furnitūros komplektai',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Išsaugoti rinkiniai: ${kits.length} · Įkelkite į sąmatą vienu paspaudimu',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: onCreateKit,
                child: const Text('+ Naujas komplektas'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (kits.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: const Column(
              children: [
                Icon(
                  Icons.inventory_outlined,
                  size: 40,
                  color: AppColors.textSecondary,
                ),
                SizedBox(height: 10),
                Text(
                  'Dar nėra furnitūros komplektų',
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                SizedBox(height: 6),
                Text(
                  'Spauskite „+ Naujas komplektas“, kad sukurtumėte savo furnitūros rinkinį.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          )
        else
          for (final kit in kits) ...[
            Card(
              child: InkWell(
                onTap: () => onEditKit(kit),
                borderRadius: BorderRadius.circular(16),
                child: Padding(
                  padding: const EdgeInsets.all(15),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              kit.name,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                          Text(
                            '${formatDecimal(kit.totalPriceEur)} €',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              color: AppColors.accent,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      for (final item in kit.items) ...[
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.circle,
                                size: 5,
                                color: AppColors.accent,
                              ),
                              const SizedBox(width: 7),
                              Expanded(
                                child: Text(
                                  '${item.name} (${formatCompactNumber(item.quantity)} ${item.unitLabel})',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ),
                              Text(
                                '${formatDecimal(item.totalPriceEur)} €',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const Divider(height: 16, color: AppColors.border),
                      Row(
                        children: [
                          Text(
                            'Detalių: ${kit.items.length} · Svoris: ~${formatDecimal(kit.totalWeightKg)} kg',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          const Spacer(),
                          TextButton.icon(
                            onPressed: () => onEditKit(kit),
                            icon: const Icon(Icons.edit_outlined, size: 16),
                            label: const Text('Redaguoti'),
                          ),
                          IconButton(
                            onPressed: () => onDeleteKit(kit),
                            tooltip: 'Ištrinti komplektą',
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              size: 19,
                              color: Color(0xFFF87171),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
      ],
    );
  }
}

/// Opens a modal bottom sheet to create or edit a [HardwareKit].
Future<void> showHardwareKitEditorSheet({
  required BuildContext context,
  HardwareKit? existing,
}) async {
  final saved = await showModalBottomSheet<HardwareKit>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) => _HardwareKitEditorSheet(existing: existing),
  );
  if (saved == null || !context.mounted) {
    return;
  }
  await HardwareKitsStore.instance.upsertKit(saved);
  if (!context.mounted) {
    return;
  }
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        existing == null
            ? 'Sukurtas komplektas: ${saved.name}'
            : 'Komplektas atnaujintas: ${saved.name}',
      ),
      behavior: SnackBarBehavior.floating,
    ),
  );
}

class _HardwareKitEditorSheet extends StatefulWidget {
  const _HardwareKitEditorSheet({this.existing});

  final HardwareKit? existing;

  @override
  State<_HardwareKitEditorSheet> createState() =>
      _HardwareKitEditorSheetState();
}

class _HardwareKitEditorSheetState extends State<_HardwareKitEditorSheet> {
  final TextEditingController _nameController = TextEditingController();
  late List<HardwareKitItem> _items;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    if (existing != null) {
      _nameController.text = existing.name;
      _items = List<HardwareKitItem>.from(existing.items);
    } else {
      _items = [];
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _editOrAddItem({HardwareKitItem? existing, int? index}) async {
    final result = await showDialog<HardwareKitItem>(
      context: context,
      builder: (context) => _KitItemEditorDialog(existing: existing),
    );
    if (result == null || !mounted) {
      return;
    }
    setState(() {
      if (index != null && index >= 0 && index < _items.length) {
        _items[index] = result;
      } else {
        _items.add(result);
      }
    });
  }

  void _save() {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Įveskite komplekto pavadinimą.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    if (_items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pridėkite bent vieną detalę į komplektą.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    Navigator.of(context).pop(
      HardwareKit(
        id: widget.existing?.id ??
            'kit_${DateTime.now().microsecondsSinceEpoch}',
        name: name,
        items: List<HardwareKitItem>.from(_items),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final totalEur =
        _items.fold<double>(0.0, (sum, item) => sum + item.totalPriceEur);

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(18, 14, 18, 18 + bottomInset),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.78,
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
              Text(
                widget.existing == null
                    ? 'Naujas furnitūros komplektas'
                    : 'Redaguoti furnitūros komplektą',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _nameController,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Komplekto pavadinimas',
                  hintText: 'pvz., Dvivėrių vartų komplektas',
                  prefixIcon: Icon(Icons.title_rounded),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Komplekto detalės (${_items.length})',
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => _editOrAddItem(),
                    child: const Text('+ Pridėti detalę'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Expanded(
                child: _items.isEmpty
                    ? Center(
                        child: Text(
                          'Paspauskite „+ Pridėti detalę“, kad sudėtumėte furnitūrą.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.textSecondary.withAlpha(200),
                          ),
                        ),
                      )
                    : ListView.separated(
                        itemCount: _items.length,
                        separatorBuilder: (context, i) =>
                            const SizedBox(height: 8),
                        itemBuilder: (context, i) {
                          final item = _items[i];
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 9,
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
                                    onTap: () => _editOrAddItem(
                                      existing: item,
                                      index: i,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.name,
                                          style: const TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.textPrimary,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${formatCompactNumber(item.quantity)} ${item.unitLabel} × ${formatDecimal(item.unitPriceEur)} € = ${formatDecimal(item.totalPriceEur)} €',
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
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
                                      _items.removeAt(i);
                                    });
                                  },
                                  tooltip: 'Pašalinti detalę',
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
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Bendra komplekto kaina:',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  Text(
                    '${formatDecimal(totalEur)} €',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      color: AppColors.accent,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _save,
                icon: const Icon(Icons.save_rounded),
                label: const Text('Išsaugoti komplektą'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _KitItemEditorDialog extends StatefulWidget {
  const _KitItemEditorDialog({this.existing});

  final HardwareKitItem? existing;

  @override
  State<_KitItemEditorDialog> createState() => _KitItemEditorDialogState();
}

class _KitItemEditorDialogState extends State<_KitItemEditorDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _qtyController;
  late final TextEditingController _priceController;
  late String _unitLabel;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameController = TextEditingController(text: e?.name ?? '');
    _qtyController = TextEditingController(
      text: e != null ? formatCompactNumber(e.quantity) : '1',
    );
    _priceController = TextEditingController(
      text: e != null ? formatDecimal(e.unitPriceEur) : '',
    );
    _unitLabel = e?.unitLabel ?? 'vnt.';
  }

  @override
  void dispose() {
    _nameController.dispose();
    _qtyController.dispose();
    _priceController.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameController.text.trim();
    final qty = parseNonNegativeDouble(_qtyController.text, fallback: 0.0);
    final price = parseNonNegativeDouble(_priceController.text, fallback: 0.0);
    if (name.isEmpty || qty <= 0) {
      return;
    }
    Navigator.of(context).pop(
      HardwareKitItem(
        id: widget.existing?.id ??
            'item_${DateTime.now().microsecondsSinceEpoch}',
        name: name,
        quantity: qty,
        unitLabel: _unitLabel,
        unitPriceEur: price,
        weightPerUnitKg: widget.existing?.weightPerUnitKg ?? 0.5,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.surface,
      title: Text(
        widget.existing == null ? 'Pridėti detalę' : 'Redaguoti detalę',
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _nameController,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Detalės pavadinimas',
                hintText: 'pvz., Reguliuojami vyriai',
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _qtyController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Kiekis',
                      hintText: '4',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _priceController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Kaina (€)',
                      hintText: '9,00',
                      suffixText: '€',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                for (final unit in ['vnt.', 'kompl.'])
                  ChoiceChip(
                    label: Text(unit),
                    selected: _unitLabel == unit,
                    selectedColor: AppColors.accent,
                    labelStyle: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: _unitLabel == unit
                          ? const Color(0xFF111317)
                          : AppColors.textPrimary,
                    ),
                    onSelected: (_) => setState(() => _unitLabel = unit),
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Atšaukti'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Išsaugoti'),
        ),
      ],
    );
  }
}
