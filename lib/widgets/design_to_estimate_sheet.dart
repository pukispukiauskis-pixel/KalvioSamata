import 'package:flutter/material.dart';

import '../models/design_config.dart';
import '../models/estimate.dart';
import '../models/metal_item.dart';
import '../models/ornament.dart';
import '../models/placed_metal.dart';
import '../services/design_to_estimate_builder.dart';
import '../services/metals_store.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';

Future<Estimate?> showDesignToEstimateSheet({
  required BuildContext context,
  required DesignConfig config,
  required DesignSummary summary,
  required List<PlacedOrnament> ornaments,
  List<PlacedMetal> placedMetals = const [],
  String? initialFrameMetalId,
  String? initialBarMetalId,
  String? initialRailMetalId,
  String? initialUnderArchStripMetalId,
}) async {
  await MetalsStore.instance.ensureLoaded();
  if (!context.mounted) {
    return null;
  }

  return showModalBottomSheet<Estimate>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) => _DesignToEstimateSheet(
      config: config,
      summary: summary,
      ornaments: ornaments,
      placedMetals: placedMetals,
      initialFrameMetalId: initialFrameMetalId,
      initialBarMetalId: initialBarMetalId,
      initialRailMetalId: initialRailMetalId,
      initialUnderArchStripMetalId: initialUnderArchStripMetalId,
    ),
  );
}

class _DesignToEstimateSheet extends StatefulWidget {
  const _DesignToEstimateSheet({
    required this.config,
    required this.summary,
    required this.ornaments,
    required this.placedMetals,
    this.initialFrameMetalId,
    this.initialBarMetalId,
    this.initialRailMetalId,
    this.initialUnderArchStripMetalId,
  });

  final DesignConfig config;
  final DesignSummary summary;
  final List<PlacedOrnament> ornaments;
  final List<PlacedMetal> placedMetals;
  final String? initialFrameMetalId;
  final String? initialBarMetalId;
  final String? initialRailMetalId;
  final String? initialUnderArchStripMetalId;

  @override
  State<_DesignToEstimateSheet> createState() => _DesignToEstimateSheetState();
}

class _DesignToEstimateSheetState extends State<_DesignToEstimateSheet> {
  final MetalsStore _store = MetalsStore.instance;

  late MetalItem _frameMetal;
  late MetalItem _barMetal;
  MetalItem? _cantileverRailMetal;
  MetalItem? _underArchStripMetal;
  bool _includeSlidingRollers = true;

  @override
  void initState() {
    super.initState();
    final meterItems = _meterItems();
    final fallback =
        meterItems.isNotEmpty ? meterItems.first : _store.items.first;

    _frameMetal = _findFirstByIds([
          if (widget.initialFrameMetalId != null) widget.initialFrameMetalId!,
          'pipe_60x40x2',
          'pipe_40x40x2',
          'pipe_50x50x2',
        ]) ??
        _findFirstByCategory(MetalCategory.pipes) ??
        fallback;

    _barMetal = _findFirstByIds([
          if (widget.initialBarMetalId != null) widget.initialBarMetalId!,
          'solid_bar_12x12',
          'pipe_15x15x1_5',
          'pipe_20x20x1_5',
        ]) ??
        _findFirstByCategory(MetalCategory.bars) ??
        fallback;

    if (widget.config.template.isSlidingGate) {
      _cantileverRailMetal = _findFirstByIds([
            if (widget.initialRailMetalId != null) widget.initialRailMetalId!,
            'c_rail_70x70x4',
            'c_rail_80x80x5',
          ]) ??
          _findFirstByCategory(MetalCategory.cantileverRails) ??
          fallback;
    }

    if (widget.config.hasUnderArchStrip) {
      _underArchStripMetal = _findFirstByIds([
            if (widget.initialUnderArchStripMetalId != null)
              widget.initialUnderArchStripMetalId!,
            'flat_40x4',
            'flat_30x4',
            'flat_50x5',
          ]) ??
          _findFirstByCategory(MetalCategory.flatsAndAngles) ??
          fallback;
    }
  }

  List<MetalItem> _meterItems() {
    return _store.items.where((item) => item.unit == MetalUnit.meter).toList();
  }

  MetalItem? _findFirstByIds(List<String> ids) {
    for (final id in ids) {
      final found = _store.findById(id);
      if (found != null) {
        return found;
      }
    }
    return null;
  }

  MetalItem? _findFirstByCategory(MetalCategory category) {
    for (final item in _store.items) {
      if (item.category == category) {
        return item;
      }
    }
    return null;
  }

  Future<void> _pickMetal({
    required String title,
    required MetalItem current,
    required List<MetalCategory> preferredCategories,
    required ValueChanged<MetalItem> onSelected,
  }) async {
    final meterItems = _meterItems();
    final candidates = meterItems.isNotEmpty ? meterItems : _store.items;

    final sorted = List<MetalItem>.from(candidates)
      ..sort((a, b) {
        final aPref = preferredCategories.indexOf(a.category);
        final bPref = preferredCategories.indexOf(b.category);
        final aRank = aPref >= 0 ? aPref : 99;
        final bRank = bPref >= 0 ? bPref : 99;
        return aRank.compareTo(bRank);
      });

    final picked = await showModalBottomSheet<MetalItem>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => _CatalogMetalChooserSheet(
        title: title,
        items: sorted,
        selectedId: current.id,
        store: _store,
      ),
    );

    if (picked != null && mounted) {
      setState(() {
        onSelected(picked);
      });
    }
  }

  void _createEstimate() {
    final isBlank = widget.config.template.isBlankSheet;
    final estimate = DesignToEstimateBuilder.buildEstimate(
      config: widget.config,
      summary: widget.summary,
      ornaments: widget.ornaments,
      placedMetals: widget.placedMetals,
      store: _store,
      frameMetal: isBlank ? null : _frameMetal,
      barMetal: isBlank ? null : _barMetal,
      cantileverRailMetal: isBlank ? null : _cantileverRailMetal,
      underArchStripMetal: isBlank ? null : _underArchStripMetal,
      includeSlidingRollers:
          !isBlank && widget.config.template.isSlidingGate && _includeSlidingRollers,
    );
    Navigator.of(context).pop(estimate);
  }

  @override
  Widget build(BuildContext context) {
    final isBlank = widget.config.template.isBlankSheet;
    final isSliding = widget.config.template.isSlidingGate;
    final groupedPlaced =
        DesignToEstimateBuilder.groupPlacedMetals(widget.placedMetals);
    final ornamentCounts =
        DesignToEstimateBuilder.countOrnamentsByType(widget.ornaments);
    final previewEstimate = DesignToEstimateBuilder.buildEstimate(
      config: widget.config,
      summary: widget.summary,
      ornaments: widget.ornaments,
      placedMetals: widget.placedMetals,
      store: _store,
      frameMetal: isBlank ? null : _frameMetal,
      barMetal: isBlank ? null : _barMetal,
      cantileverRailMetal: isBlank ? null : _cantileverRailMetal,
      underArchStripMetal: isBlank ? null : _underArchStripMetal,
      includeSlidingRollers: !isBlank && isSliding && _includeSlidingRollers,
    );

    final frameMeters = isSliding && _cantileverRailMetal != null
        ? widget.summary.frameTubeOnlyLengthMeters
        : widget.summary.frameLengthMeters;
    final rollerKit = _store.findById('hw_sliding_gate_rollers');
    final rollerPrice =
        rollerKit != null ? _store.unitPriceOf(rollerKit) : 145.0;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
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
              'Perkelti į sąmatą',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              DesignToEstimateBuilder.buildTitle(widget.config),
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: AppColors.accent,
              ),
            ),
            const SizedBox(height: 16),

            // Template metal selectors (shown for gate / fence / railing templates)
            if (!isBlank) ...[
              _MetalSelectorTile(
                label: 'Rėmo metalas',
                metal: _frameMetal,
                unitPrice: _store.unitPriceOf(_frameMetal),
                quantityInfo: '${formatDecimal(frameMeters)} m',
                onTap: () => _pickMetal(
                  title: 'Pasirinkite rėmo metalą',
                  current: _frameMetal,
                  preferredCategories: const [
                    MetalCategory.pipes,
                    MetalCategory.flatsAndAngles,
                  ],
                  onSelected: (item) => _frameMetal = item,
                ),
              ),
              const SizedBox(height: 10),
              _MetalSelectorTile(
                label: 'Vertikalių strypų metalas',
                metal: _barMetal,
                unitPrice: _store.unitPriceOf(_barMetal),
                quantityInfo:
                    '${widget.summary.verticalBarCount} vnt. · ${formatDecimal(widget.summary.verticalBarsTotalLengthMeters)} m',
                onTap: () => _pickMetal(
                  title: 'Pasirinkite strypų metalą',
                  current: _barMetal,
                  preferredCategories: const [
                    MetalCategory.bars,
                    MetalCategory.pipes,
                    MetalCategory.flatsAndAngles,
                  ],
                  onSelected: (item) => _barMetal = item,
                ),
              ),
              if (widget.config.hasUnderArchStrip &&
                  _underArchStripMetal != null) ...[
                const SizedBox(height: 10),
                _MetalSelectorTile(
                  label:
                      'Juosta po arka (tarpas ${(widget.config.underArchOffsetMeters * 100).round()} cm)',
                  metal: _underArchStripMetal!,
                  unitPrice: _store.unitPriceOf(_underArchStripMetal!),
                  quantityInfo:
                      '${formatDecimal(widget.summary.underArchStripLengthMeters)} m',
                  onTap: () => _pickMetal(
                    title: 'Pasirinkite juostos po arka metalą',
                    current: _underArchStripMetal!,
                    preferredCategories: const [
                      MetalCategory.flatsAndAngles,
                      MetalCategory.bars,
                      MetalCategory.pipes,
                    ],
                    onSelected: (item) => _underArchStripMetal = item,
                  ),
                ),
              ],
              if (isSliding && _cantileverRailMetal != null) ...[
                const SizedBox(height: 10),
                _MetalSelectorTile(
                  label: 'Gembinis bėgis (pravažiavimas + uodega)',
                  metal: _cantileverRailMetal!,
                  unitPrice: _store.unitPriceOf(_cantileverRailMetal!),
                  quantityInfo:
                      '${formatDecimal(widget.summary.cantileverRailLengthMeters)} m',
                  onTap: () => _pickMetal(
                    title: 'Pasirinkite gembinį bėgį',
                    current: _cantileverRailMetal!,
                    preferredCategories: const [
                      MetalCategory.cantileverRails,
                      MetalCategory.pipes,
                    ],
                    onSelected: (item) => _cantileverRailMetal = item,
                  ),
                ),
                const SizedBox(height: 10),
                Material(
                  color: AppColors.surfaceElevated,
                  clipBehavior: Clip.antiAlias,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(
                      color: _includeSlidingRollers
                          ? AppColors.accentSoft
                          : AppColors.border,
                    ),
                  ),
                  child: CheckboxListTile(
                    value: _includeSlidingRollers,
                    onChanged: (value) {
                      setState(() {
                        _includeSlidingRollers = value ?? true;
                      });
                    },
                    activeColor: AppColors.accent,
                    checkColor: const Color(0xFF111317),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 2,
                    ),
                    title: const Text(
                      'Pridėti ratukų komplektą',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    subtitle: Text(
                      '1 vnt. · ${formatDecimal(rollerPrice)} €',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ),
              ],
            ],

            // Placed custom metals from canvas
            if (groupedPlaced.isNotEmpty) ...[
              if (!isBlank) const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isBlank
                          ? 'Metalai iš brėžinio (${widget.placedMetals.length} det.)'
                          : 'Papildomi metalai ant drobės (${widget.placedMetals.length} det.)',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final group in groupedPlaced)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                '${group.metalName} (${group.pieceCount} vnt.)',
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                            Text(
                              '${formatDecimal(group.totalLengthMeters)} m',
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.accent,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],

            // Ornaments from canvas
            if (ornamentCounts.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Ornamentai iš brėžinio (${widget.ornaments.length} vnt.)',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final entry in ornamentCounts.entries)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              entry.key.label,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            Text(
                              '${entry.value} vnt.',
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.accent,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.accentSoft,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.accent, width: 1.1),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Preliminariai (su 10% atraižų)',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${formatDecimal(previewEstimate.totalWeightKg)} kg',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    '${formatDecimal(previewEstimate.finalTotalEur)} €',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                      color: AppColors.accent,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _createEstimate,
              icon: const Icon(Icons.calculate_rounded),
              label: const Text('Sukurti sąmatą'),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetalSelectorTile extends StatelessWidget {
  const _MetalSelectorTile({
    required this.label,
    required this.metal,
    required this.unitPrice,
    required this.quantityInfo,
    required this.onTap,
  });

  final String label;
  final MetalItem metal;
  final double unitPrice;
  final String quantityInfo;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    metal.name,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '$quantityInfo  ·  ${formatDecimal(unitPrice)} ${metal.unit.priceUnitLabel}',
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.accent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.keyboard_arrow_down_rounded,
              color: AppColors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}

class _CatalogMetalChooserSheet extends StatefulWidget {
  const _CatalogMetalChooserSheet({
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
  State<_CatalogMetalChooserSheet> createState() =>
      _CatalogMetalChooserSheetState();
}

class _CatalogMetalChooserSheetState extends State<_CatalogMetalChooserSheet> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final filtered = widget.items.where((item) {
      if (q.isEmpty) {
        return true;
      }
      return item.name.toLowerCase().contains(q) ||
          item.category.label.toLowerCase().contains(q);
    }).toList();

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          14,
          20,
          16 + MediaQuery.of(context).viewInsets.bottom,
        ),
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
              widget.title,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _searchController,
              onChanged: (value) => setState(() => _query = value),
              decoration: const InputDecoration(
                hintText: 'Ieškoti metalo...',
                prefixIcon: Icon(Icons.search_rounded),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: filtered.length,
                separatorBuilder: (context, index) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final item = filtered[index];
                  final selected = item.id == widget.selectedId;
                  final price = widget.store.unitPriceOf(item);
                  return InkWell(
                    onTap: () => Navigator.of(context).pop(item),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? AppColors.accentSoft
                            : AppColors.surfaceElevated,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: selected ? AppColors.accent : AppColors.border,
                          width: selected ? 1.5 : 1.0,
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.name,
                                  style: const TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${item.category.label} · ${formatDecimal(item.weightPerUnit)} ${item.unit.weightUnitLabel}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            '${formatDecimal(price)} ${item.unit.priceUnitLabel}',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: AppColors.accent,
                            ),
                          ),
                        ],
                      ),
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
