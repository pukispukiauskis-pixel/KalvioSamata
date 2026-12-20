import 'package:flutter/material.dart';

import '../models/metal_item.dart';
import '../models/offcut_item.dart';
import '../services/hardware_kits_store.dart';
import '../services/metals_store.dart';
import '../services/offcuts_store.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../utils/responsive.dart';
import '../widgets/app_settings_button.dart';
import '../widgets/app_tools_button.dart';
import '../widgets/app_version_badge.dart';
import '../widgets/hardware_kits_tab.dart';

class MetalaiScreen extends StatefulWidget {
  const MetalaiScreen({super.key});

  @override
  State<MetalaiScreen> createState() => _MetalaiScreenState();
}

class _MetalaiScreenState extends State<MetalaiScreen>
    with SingleTickerProviderStateMixin {
  final MetalsStore _store = MetalsStore.instance;
  final OffcutsStore _offcutsStore = OffcutsStore.instance;
  final HardwareKitsStore _kitsStore = HardwareKitsStore.instance;
  final TextEditingController _searchController = TextEditingController();
  late final TabController _tabController;

  MetalCategory? _selectedCategory;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this)
      ..addListener(() {
        if (mounted) {
          setState(() {});
        }
      });
    _store.addListener(_onStoreChanged);
    _offcutsStore.addListener(_onStoreChanged);
    _kitsStore.addListener(_onStoreChanged);
    _store.ensureLoaded();
    _offcutsStore.ensureLoaded();
    _kitsStore.ensureLoaded();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _store.removeListener(_onStoreChanged);
    _offcutsStore.removeListener(_onStoreChanged);
    _kitsStore.removeListener(_onStoreChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _onStoreChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  List<MetalItem> _filteredItems() {
    final query = _searchQuery.trim().toLowerCase();
    return _store.items.where((item) {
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

  Future<void> _openBasePriceDialog() async {
    final updated = await showDialog<double>(
      context: context,
      builder: (context) => _BasePriceDialog(
        initialPrice: _store.basePricePerKg,
      ),
    );

    if (updated == null) {
      return;
    }

    await _store.setBasePricePerKg(updated);
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Bazinė metalo kaina atnaujinta: ${formatDecimal(updated)} €/kg',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _openMetalEditor({MetalItem? existing}) async {
    final action = await showModalBottomSheet<_MetalEditorAction>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => _MetalEditorSheet(
        existing: existing,
        basePricePerKg: _store.basePricePerKg,
        initialCategory: _selectedCategory ?? MetalCategory.pipes,
      ),
    );

    if (action == null || !mounted) {
      return;
    }

    if (action.deletedId != null) {
      await _store.deleteMetal(action.deletedId!);
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Įrašas ištrintas iš katalogo.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (action.savedItem != null) {
      await _store.upsertMetal(action.savedItem!);
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            existing == null
                ? 'Pridėta į katalogą: ${action.savedItem!.name}'
                : 'Atnaujinta: ${action.savedItem!.name}',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _openAddOffcutSheet() async {
    await _store.ensureLoaded();
    if (!mounted) {
      return;
    }
    final linearMetals = _store.items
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

    final created = await showModalBottomSheet<
        ({MetalItem metal, double lengthMeters, int quantity})>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => _AddOffcutSheet(linearMetals: linearMetals),
    );

    if (created == null || !mounted) {
      return;
    }

    await _offcutsStore.addOffcut(
      metalId: created.metal.id,
      metalName: created.metal.name,
      lengthMeters: created.lengthMeters,
      quantity: created.quantity,
    );
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Pridėta į sandėliuką: ${created.metal.name} (${formatDecimal(created.lengthMeters)} m × ${created.quantity} vnt.)',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredItems();
    final isCatalogTab = _tabController.index == 0;
    final desktop = isDesktopLayout(context);
    final screenW = MediaQuery.sizeOf(context).width;
    final metalColumns = !desktop ? 1 : (screenW >= 1340 ? 3 : 2);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Metalai'),
        actions: [
          if (!desktop) const AppToolsButton(),
          if (!desktop) const AppSettingsButton(),
          if (!desktop) const AppVersionBadge(),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: AppColors.accent,
          labelColor: AppColors.accent,
          unselectedLabelColor: AppColors.textSecondary,
          labelStyle: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
          ),
          tabs: [
            const Tab(text: 'Kainynas'),
            Tab(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Atraižos'),
                  if (_offcutsStore.totalPieces > 0) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.accentSoft,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '${_offcutsStore.totalPieces}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: AppColors.accent,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const Tab(text: 'Komplektai'),
          ],
        ),
      ),
      floatingActionButton: isCatalogTab
          ? FloatingActionButton(
              onPressed: () => _openMetalEditor(),
              backgroundColor: AppColors.accent,
              foregroundColor: const Color(0xFF111317),
              tooltip: 'Pridėti naują metalą',
              child: const Icon(Icons.add_rounded, size: 28),
            )
          : null,
      body: SafeArea(
        child: TabBarView(
          controller: _tabController,
          children: [
            // 1 skirtukas: Metalų kainynas
            DesktopCenteredBody(
              maxWidth: 1400,
              child: Column(
                children: [
                  // Top controls: Base steel price card + Search + Category chips
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                    child: desktop
                        ? Row(
                            children: [
                              Expanded(
                                flex: 5,
                                child: _BasePriceCard(
                                  basePricePerKg: _store.basePricePerKg,
                                  onEdit: _openBasePriceDialog,
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                flex: 5,
                                child: TextField(
                                  controller: _searchController,
                                  onChanged: (value) {
                                    setState(() {
                                      _searchQuery = value;
                                    });
                                  },
                                  decoration: InputDecoration(
                                    hintText: 'Ieškoti metalo ar detalės...',
                                    prefixIcon: const Icon(Icons.search_rounded),
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 18,
                                    ),
                                    suffixIcon: _searchQuery.isNotEmpty
                                        ? IconButton(
                                            onPressed: () {
                                              _searchController.clear();
                                              setState(() {
                                                _searchQuery = '';
                                              });
                                            },
                                            icon: const Icon(
                                              Icons.close_rounded,
                                              size: 18,
                                            ),
                                          )
                                        : null,
                                  ),
                                ),
                              ),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _BasePriceCard(
                                basePricePerKg: _store.basePricePerKg,
                                onEdit: _openBasePriceDialog,
                              ),
                              const SizedBox(height: 12),
                              TextField(
                                controller: _searchController,
                                onChanged: (value) {
                                  setState(() {
                                    _searchQuery = value;
                                  });
                                },
                                decoration: InputDecoration(
                                  hintText: 'Ieškoti metalo ar detalės...',
                                  prefixIcon: const Icon(Icons.search_rounded),
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 12,
                                  ),
                                  suffixIcon: _searchQuery.isNotEmpty
                                      ? IconButton(
                                          onPressed: () {
                                            _searchController.clear();
                                            setState(() {
                                              _searchQuery = '';
                                            });
                                          },
                                          icon: const Icon(
                                            Icons.close_rounded,
                                            size: 18,
                                          ),
                                        )
                                      : null,
                                ),
                              ),
                            ],
                          ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 40,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      children: [
                        _CategoryChip(
                          label: 'Visi (${_store.items.length})',
                          selected: _selectedCategory == null,
                          onTap: () => setState(() => _selectedCategory = null),
                        ),
                        const SizedBox(width: 8),
                        for (final category in MetalCategory.values) ...[
                          _CategoryChip(
                            label: category.label,
                            selected: _selectedCategory == category,
                            onTap: () =>
                                setState(() => _selectedCategory = category),
                          ),
                          const SizedBox(width: 8),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: filtered.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.search_off_rounded,
                                    size: 42,
                                    color: AppColors.textSecondary,
                                  ),
                                  const SizedBox(height: 12),
                                  const Text(
                                    'Nerasta atitinkančių metalų',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  const Text(
                                    'Pakeiskite paieškos frazę arba spauskite „+“, kad pridėtumėte naują įrašą.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : metalColumns > 1
                            ? ListView(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  4,
                                  16,
                                  88,
                                ),
                                children: buildResponsiveCardRows(
                                  columns: metalColumns,
                                  horizontalGap: 12,
                                  verticalGap: 12,
                                  items: [
                                    for (final metal in filtered)
                                      _MetalCatalogCard(
                                        metal: metal,
                                        unitPrice: _store.unitPriceOf(metal),
                                        pricePerKg:
                                            _store.pricePerKgOf(metal),
                                        onTap: () =>
                                            _openMetalEditor(existing: metal),
                                      ),
                                  ],
                                ),
                              )
                            : ListView.separated(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  4,
                                  16,
                                  88,
                                ),
                                itemCount: filtered.length,
                                separatorBuilder: (context, index) =>
                                    const SizedBox(height: 10),
                                itemBuilder: (context, index) {
                                  final metal = filtered[index];
                                  final unitPrice = _store.unitPriceOf(metal);
                                  final perKgPrice = _store.pricePerKgOf(metal);

                                  return _MetalCatalogCard(
                                    metal: metal,
                                    unitPrice: unitPrice,
                                    pricePerKg: perKgPrice,
                                    onTap: () =>
                                        _openMetalEditor(existing: metal),
                                  );
                                },
                              ),
                  ),
                ],
              ),
            ),

            // 2 skirtukas: Atraižų sandėliukas
            DesktopCenteredBody(
              maxWidth: 1100,
              child: _OffcutsWarehouseTab(
                offcuts: _offcutsStore.items,
                totalPieces: _offcutsStore.totalPieces,
                totalMeters: _offcutsStore.totalMeters,
                onAddOffcut: _openAddOffcutSheet,
                onChangeQuantity: (item, nextQty) =>
                    _offcutsStore.updateQuantity(item.id, nextQty),
                onDelete: (item) async {
                  await _offcutsStore.removeOffcut(item.id);
                  if (!context.mounted) {
                    return;
                  }
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        'Pašalinta iš sandėliuko: ${item.metalName} (${formatDecimal(item.lengthMeters)} m)',
                      ),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                },
              ),
            ),

            // 3 skirtukas: Furnitūros komplektai
            DesktopCenteredBody(
              maxWidth: 1100,
              child: HardwareKitsTab(
                kits: _kitsStore.kits,
                onCreateKit: () => showHardwareKitEditorSheet(context: context),
                onEditKit: (kit) => showHardwareKitEditorSheet(
                  context: context,
                  existing: kit,
                ),
                onDeleteKit: (kit) async {
                  await _kitsStore.deleteKit(kit.id);
                  if (!context.mounted) {
                    return;
                  }
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Komplektas ištrintas: ${kit.name}'),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BasePriceCard extends StatelessWidget {
  const _BasePriceCard({
    required this.basePricePerKg,
    required this.onEdit,
  });

  final double basePricePerKg;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onEdit,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.accentSoft, width: 1.5),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: AppColors.accentSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.scale_rounded,
                color: AppColors.accent,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Bazinė juodojo metalo kaina (€/kg)',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${formatDecimal(basePricePerKg)} €/kg',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                      color: AppColors.accent,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.surfaceElevated,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.border),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.edit_rounded,
                    size: 15,
                    color: AppColors.textPrimary,
                  ),
                  SizedBox(width: 6),
                  Text(
                    'Keisti',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? AppColors.accent : AppColors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? AppColors.accent : AppColors.border,
          ),
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: selected
                  ? const Color(0xFF111317)
                  : AppColors.textSecondary,
            ),
          ),
        ),
      ),
      ),
    );
  }
}

class _MetalCatalogCard extends StatelessWidget {
  const _MetalCatalogCard({
    required this.metal,
    required this.unitPrice,
    required this.pricePerKg,
    required this.onTap,
  });

  final MetalItem metal;
  final double unitPrice;
  final double pricePerKg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isFixed = metal.pricingMode == MetalPricingMode.fixed;
    final hasCustomKg =
        !isFixed && metal.customPricePerKg != null;

    return DesktopHoverSurface(
      borderRadius: 16,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: AppColors.border),
                ),
                child: Icon(
                  metal.icon,
                  color: AppColors.accent,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            metal.name,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${formatDecimal(pricePerKg)} €/kg | ${formatDecimal(metal.weightPerUnit)} ${metal.unit.weightUnitLabel}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        _MiniBadge(
                          text: metal.category.label,
                        ),
                        _MiniBadge(
                          text: isFixed
                              ? 'Fiksuota'
                              : (hasCustomKg ? 'Atskira €/kg' : 'Pagal kg'),
                          highlighted: isFixed || hasCustomKg,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${formatDecimal(unitPrice)} ${metal.unit.priceUnitLabel}',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: AppColors.accent,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: AppColors.textSecondary,
                  ),
                ],
              ),
            ],
          ),
        ),
    );
  }
}

class _MiniBadge extends StatelessWidget {
  const _MiniBadge({
    required this.text,
    this.highlighted = false,
  });

  final String text;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: highlighted ? AppColors.accentSoft : AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: highlighted ? AppColors.accent : AppColors.textSecondary,
        ),
      ),
    );
  }
}

class _BasePriceDialog extends StatefulWidget {
  const _BasePriceDialog({required this.initialPrice});

  final double initialPrice;

  @override
  State<_BasePriceDialog> createState() => _BasePriceDialogState();
}

class _BasePriceDialogState extends State<_BasePriceDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: formatDecimal(widget.initialPrice),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _adjust(double delta) {
    final current = parseNonNegativeDouble(
      _controller.text,
      fallback: widget.initialPrice,
    );
    final next = (current + delta).clamp(0.0, 999.0);
    setState(() {
      _controller.text = formatDecimal(next);
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: AppColors.border),
      ),
      title: const Text('Bazinė metalo kaina (€/kg)'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Ši kaina automatiškai perskaičiuoja visus metalus su režimu „Pagal kg“.',
            style: TextStyle(
              fontSize: 13,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _controller,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Kaina (€/kg)',
              suffixText: '€/kg',
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _adjust(-0.10),
                  child: const Text('-0,10 €'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _adjust(0.10),
                  child: const Text('+0,10 €'),
                ),
              ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Atšaukti'),
        ),
        FilledButton(
          onPressed: () {
            final value = parseNonNegativeDouble(
              _controller.text,
              fallback: -1,
            );
            if (value <= 0) {
              return;
            }
            Navigator.of(context).pop(value);
          },
          child: const Text('Išsaugoti'),
        ),
      ],
    );
  }
}

class _MetalEditorAction {
  const _MetalEditorAction({
    this.savedItem,
    this.deletedId,
  });

  final MetalItem? savedItem;
  final String? deletedId;
}

class _MetalEditorSheet extends StatefulWidget {
  const _MetalEditorSheet({
    required this.basePricePerKg,
    required this.initialCategory,
    this.existing,
  });

  final MetalItem? existing;
  final double basePricePerKg;
  final MetalCategory initialCategory;

  @override
  State<_MetalEditorSheet> createState() => _MetalEditorSheetState();
}

class _MetalEditorSheetState extends State<_MetalEditorSheet> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _weightController = TextEditingController();
  final TextEditingController _customKgController = TextEditingController();
  final TextEditingController _fixedPriceController = TextEditingController();

  late MetalCategory _category;
  late MetalUnit _unit;
  late MetalPricingMode _pricingMode;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    if (existing != null) {
      _nameController.text = existing.name;
      _category = existing.category;
      _unit = existing.unit;
      _weightController.text = formatCompactNumber(existing.weightPerUnit);
      _pricingMode = existing.pricingMode;
      if (existing.customPricePerKg != null) {
        _customKgController.text = formatDecimal(existing.customPricePerKg!);
      }
      if (existing.fixedUnitPrice > 0) {
        _fixedPriceController.text = formatDecimal(existing.fixedUnitPrice);
      } else {
        _fixedPriceController.text = formatDecimal(
          existing.effectiveUnitPrice(widget.basePricePerKg),
        );
      }
    } else {
      _category = widget.initialCategory;
      _unit = _defaultUnitForCategory(_category);
      _pricingMode = _defaultPricingForCategory(_category);
      _weightController.text = '';
      _fixedPriceController.text = '';
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _weightController.dispose();
    _customKgController.dispose();
    _fixedPriceController.dispose();
    super.dispose();
  }

  MetalUnit _defaultUnitForCategory(MetalCategory category) {
    return switch (category) {
      MetalCategory.sheets => MetalUnit.squareMeter,
      MetalCategory.forgedElements || MetalCategory.hardware => MetalUnit.piece,
      _ => MetalUnit.meter,
    };
  }

  MetalPricingMode _defaultPricingForCategory(MetalCategory category) {
    return switch (category) {
      MetalCategory.forgedElements || MetalCategory.hardware =>
        MetalPricingMode.fixed,
      _ => MetalPricingMode.perKg,
    };
  }

  MetalItem _buildDraft() {
    final existing = widget.existing;
    final weight = parseNonNegativeDouble(_weightController.text);
    final customKgText = _customKgController.text.trim();
    final customKg = customKgText.isEmpty
        ? null
        : parseNonNegativeDouble(customKgText, fallback: -1);
    final fixedPrice = parseNonNegativeDouble(_fixedPriceController.text);

    return MetalItem(
      id: existing?.id ?? 'custom_${DateTime.now().microsecondsSinceEpoch}',
      name: _nameController.text.trim(),
      category: _category,
      unit: _unit,
      weightPerUnit: weight,
      pricingMode: _pricingMode,
      customPricePerKg: (customKg != null && customKg > 0) ? customKg : null,
      fixedUnitPrice: fixedPrice,
      standardLengthMeters: existing?.standardLengthMeters ?? 6.0,
    );
  }

  void _save() {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Įveskite metalo arba detalės pavadinimą.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final weight = parseNonNegativeDouble(_weightController.text, fallback: -1);
    if (weight < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Įveskite teisingą svorį.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (_pricingMode == MetalPricingMode.fixed) {
      final fixed = parseNonNegativeDouble(
        _fixedPriceController.text,
        fallback: -1,
      );
      if (fixed <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Įveskite fiksuotą kainą eurais.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }
    }

    Navigator.of(context).pop(_MetalEditorAction(savedItem: _buildDraft()));
  }

  Future<void> _confirmDelete() async {
    final existing = widget.existing;
    if (existing == null) {
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Ištrinti įrašą?'),
        content: Text(
          'Ar tikrai norite ištrinti „${existing.name}“ iš metalų katalogo?',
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

    if (confirmed == true && mounted) {
      Navigator.of(context).pop(_MetalEditorAction(deletedId: existing.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final draft = _buildDraft();
    final previewUnitPrice = draft.effectiveUnitPrice(widget.basePricePerKg);
    final previewPerKg = draft.effectivePricePerKg(widget.basePricePerKg);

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
            Row(
              children: [
                Expanded(
                  child: Text(
                    _isEditing ? 'Redaguoti metalą' : 'Naujas metalas / detalė',
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                if (_isEditing)
                  IconButton(
                    onPressed: _confirmDelete,
                    tooltip: 'Ištrinti',
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      color: Color(0xFFF87171),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _nameController,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Pavadinimas',
                hintText: 'pvz., 60x40x2 vamzdis',
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Kategorija',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final category in MetalCategory.values)
                  _CategoryChip(
                    label: category.label,
                    selected: _category == category,
                    onTap: () {
                      setState(() {
                        _category = category;
                        if (!_isEditing) {
                          _unit = _defaultUnitForCategory(category);
                          _pricingMode = _defaultPricingForCategory(category);
                        }
                      });
                    },
                  ),
              ],
            ),
            const SizedBox(height: 14),
            const Text(
              'Matavimo vienetas',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            SegmentedButton<MetalUnit>(
              segments: const [
                ButtonSegment<MetalUnit>(
                  value: MetalUnit.meter,
                  label: Text('m'),
                ),
                ButtonSegment<MetalUnit>(
                  value: MetalUnit.squareMeter,
                  label: Text('m²'),
                ),
                ButtonSegment<MetalUnit>(
                  value: MetalUnit.piece,
                  label: Text('vnt.'),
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
              controller: _weightController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Svoris (${_unit.weightUnitLabel})',
                hintText: 'pvz., 2,93',
                suffixText: _unit.weightUnitLabel,
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Kainos skaičiavimo režimas',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            SegmentedButton<MetalPricingMode>(
              segments: const [
                ButtonSegment<MetalPricingMode>(
                  value: MetalPricingMode.perKg,
                  label: Text('Pagal kg'),
                  icon: Icon(Icons.scale_rounded),
                ),
                ButtonSegment<MetalPricingMode>(
                  value: MetalPricingMode.fixed,
                  label: Text('Fiksuota kaina'),
                  icon: Icon(Icons.euro_rounded),
                ),
              ],
              selected: {_pricingMode},
              onSelectionChanged: (selection) {
                setState(() {
                  _pricingMode = selection.first;
                });
              },
            ),
            const SizedBox(height: 14),
            if (_pricingMode == MetalPricingMode.perKg)
              TextField(
                controller: _customKgController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'Atskira kaina (€/kg) – nebūtina',
                  hintText:
                      'Numatyta bazinė: ${formatDecimal(widget.basePricePerKg)} €/kg',
                  helperText:
                      'Palikite tuščią, kad automatiškai naudotų bazinę €/kg kainą',
                  suffixText: '€/kg',
                ),
              )
            else
              TextField(
                controller: _fixedPriceController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'Fiksuota kaina (${_unit.priceUnitLabel})',
                  hintText: 'pvz., 4,50',
                  suffixText: _unit.priceUnitLabel,
                ),
              ),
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
                    '${formatDecimal(previewPerKg)} €/kg | ${formatDecimal(draft.weightPerUnit)} ${_unit.weightUnitLabel}',
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  Text(
                    '${formatDecimal(previewUnitPrice)} ${_unit.priceUnitLabel}',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: AppColors.accent,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _save,
              child: Text(_isEditing ? 'Išsaugoti pakeitimus' : 'Pridėti'),
            ),
          ],
        ),
      ),
    );
  }
}

class _OffcutsWarehouseTab extends StatelessWidget {
  const _OffcutsWarehouseTab({
    required this.offcuts,
    required this.totalPieces,
    required this.totalMeters,
    required this.onAddOffcut,
    required this.onChangeQuantity,
    required this.onDelete,
  });

  final List<OffcutItem> offcuts;
  final int totalPieces;
  final double totalMeters;
  final VoidCallback onAddOffcut;
  final void Function(OffcutItem item, int nextQty) onChangeQuantity;
  final ValueChanged<OffcutItem> onDelete;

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
                      Icons.inventory_2_outlined,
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
                          'Atraižų sandėliukas',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          totalPieces == 0
                              ? 'Saugokite likučius ir naudokite juos Pjovimo schemoje'
                              : 'Turimi likučiai: $totalPieces vnt. · Iš viso ${formatDecimal(totalMeters)} m',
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
                onPressed: onAddOffcut,
                child: const Text('+ Pridėti atraižą'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (offcuts.isEmpty)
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
                  Icons.warehouse_outlined,
                  size: 42,
                  color: AppColors.textSecondary,
                ),
                SizedBox(height: 10),
                Text(
                  'Atraižų sandėliukas tuščias',
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                SizedBox(height: 6),
                Text(
                  'Pridėkite turimus metalo likučius ranka arba išsaugokite juos tiesiai iš „Pjovimo schemos“ vienu paspaudimu.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.4,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          )
        else
          for (final item in offcuts) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                child: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: const Color(0x2238BDF8),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0x6638BDF8)),
                      ),
                      child: const Icon(
                        Icons.straighten_rounded,
                        size: 19,
                        color: Color(0xFF7DD3FC),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.metalName,
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${formatDecimal(item.lengthMeters)} m (${item.lengthMm.round()} mm) · ${item.quantity} vnt.',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.accent,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () =>
                          onChangeQuantity(item, item.quantity - 1),
                      tooltip: 'Sumažinti kiekį',
                      icon: const Icon(
                        Icons.remove_circle_outline_rounded,
                        size: 20,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    Text(
                      '${item.quantity}',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    IconButton(
                      onPressed: () =>
                          onChangeQuantity(item, item.quantity + 1),
                      tooltip: 'Padidinti kiekį',
                      icon: const Icon(
                        Icons.add_circle_outline_rounded,
                        size: 20,
                        color: AppColors.accent,
                      ),
                    ),
                    IconButton(
                      onPressed: () => onDelete(item),
                      tooltip: 'Ištrinti atraižą',
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        size: 20,
                        color: Color(0xFFF87171),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
      ],
    );
  }
}

class _AddOffcutSheet extends StatefulWidget {
  const _AddOffcutSheet({required this.linearMetals});

  final List<MetalItem> linearMetals;

  @override
  State<_AddOffcutSheet> createState() => _AddOffcutSheetState();
}

class _AddOffcutSheetState extends State<_AddOffcutSheet> {
  late MetalItem _selectedMetal;
  final TextEditingController _lengthController = TextEditingController();
  final TextEditingController _qtyController = TextEditingController(text: '1');
  bool _inputInMm = false;

  @override
  void initState() {
    super.initState();
    _selectedMetal = widget.linearMetals.firstWhere(
      (m) => m.id == 'pipe_50x50x2',
      orElse: () => widget.linearMetals.firstWhere(
        (m) => m.id == 'pipe_60x40x2',
        orElse: () => widget.linearMetals.first,
      ),
    );
  }

  @override
  void dispose() {
    _lengthController.dispose();
    _qtyController.dispose();
    super.dispose();
  }

  void _submit() {
    final raw = parseNonNegativeDouble(_lengthController.text, fallback: 0.0);
    final lengthM = _inputInMm ? raw / 1000.0 : raw;
    final qty = int.tryParse(_qtyController.text.trim()) ?? 0;
    if (lengthM < 0.05 || qty <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Įveskite tinkamą atraižos ilgį ir kiekį.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    Navigator.of(context).pop((
      metal: _selectedMetal,
      lengthMeters: lengthM,
      quantity: qty,
    ));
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
            const Text(
              'Pridėti atraižą į sandėliuką',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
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
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Metrais (m)'),
                  selected: !_inputInMm,
                  selectedColor: AppColors.accent,
                  labelStyle: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: !_inputInMm
                        ? const Color(0xFF111317)
                        : AppColors.textPrimary,
                  ),
                  onSelected: (_) => setState(() => _inputInMm = false),
                ),
                ChoiceChip(
                  label: const Text('Milimetrais (mm)'),
                  selected: _inputInMm,
                  selectedColor: AppColors.accent,
                  labelStyle: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: _inputInMm
                        ? const Color(0xFF111317)
                        : AppColors.textPrimary,
                  ),
                  onSelected: (_) => setState(() => _inputInMm = true),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _lengthController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: _inputInMm ? 'Ilgis (mm)' : 'Ilgis (m)',
                      hintText: _inputInMm ? '1490' : '1,49',
                      suffixText: _inputInMm ? 'mm' : 'm',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 115,
                  child: TextField(
                    controller: _qtyController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Kiekis (vnt.)',
                      hintText: '1',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _submit,
              icon: const Icon(Icons.check_rounded),
              label: const Text('Išsaugoti atraižą'),
            ),
          ],
        ),
      ),
    );
  }
}
