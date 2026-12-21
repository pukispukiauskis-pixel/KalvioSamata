import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/cutting_plan.dart';
import '../services/cutting_optimizer.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';

/// Anatomical zones drawn on the simplified 2D gate parts map.
enum GateMapZone {
  topArch,
  frameBottom,
  frameSide,
  middleCrossbar,
  infill,
  rail,
  ornament,
  other,
}

/// One letter-coded, color-coded part group in the cutting scheme.
class CuttingPartLegendItem {
  const CuttingPartLegendItem({
    required this.code,
    required this.groupKey,
    required this.label,
    required this.color,
    required this.zone,
    required this.cutAngleLabel,
    required this.totalCount,
    required this.minLengthMeters,
    required this.maxLengthMeters,
  });

  final String code;
  final String groupKey;
  final String label;
  final Color color;
  final GateMapZone zone;
  final String cutAngleLabel;
  final int totalCount;
  final double minLengthMeters;
  final double maxLengthMeters;

  bool get hasUniformLength => (maxLengthMeters - minLengthMeters).abs() < 0.002;

  String get lengthDisplay => hasUniformLength
      ? '${formatDecimal(maxLengthMeters, decimals: 3)} m'
      : '${formatDecimal(minLengthMeters, decimals: 3)}–${formatDecimal(maxLengthMeters, decimals: 3)} m';

  String get countAndLengthSummary => '($totalCount vnt. × $lengthDisplay)';

  String selectionSummary({double? specificLengthMeters}) {
    final len = specificLengthMeters != null
        ? '${formatDecimal(specificLengthMeters, decimals: 3)} m'
        : lengthDisplay;
    return 'Pasirinkta: $code · $label ($len · $cutAngleLabel)';
  }
}

/// Deterministic letter + color assignment for every cut piece across all bars.
class CuttingPartMapIndex {
  const CuttingPartMapIndex({
    required this.items,
    required this.byCode,
    required this.byGroupKey,
    required this.hasArch,
  });

  final List<CuttingPartLegendItem> items;
  final Map<String, CuttingPartLegendItem> byCode;
  final Map<String, CuttingPartLegendItem> byGroupKey;
  final bool hasArch;

  static const List<Color> _extraPalette = [
    Color(0xFF14B8A6), // Teal
    Color(0xFF6366F1), // Indigo
    Color(0xFF84CC16), // Lime
    Color(0xFFEAB308), // Yellow
    Color(0xFFF43F5E), // Rose
  ];

  static Color _colorForZone(GateMapZone zone, int extraIndex) {
    return switch (zone) {
      GateMapZone.topArch => const Color(0xFF3B82F6), // Blue
      GateMapZone.frameBottom => const Color(0xFF22C55E), // Green
      GateMapZone.frameSide => const Color(0xFFA855F7), // Purple
      GateMapZone.middleCrossbar => const Color(0xFFF97316), // Orange
      GateMapZone.infill => const Color(0xFF06B6D4), // Cyan
      GateMapZone.rail => const Color(0xFFF59E0B), // Amber
      GateMapZone.ornament => const Color(0xFFEC4899), // Pink
      GateMapZone.other => _extraPalette[extraIndex % _extraPalette.length],
    };
  }

  static ({GateMapZone zone, String groupKey, String displayLabel, bool isArch})
      classifyPiece(PlacedCutPiece piece) {
    final raw = piece.label.trim();
    final lower = raw
        .toLowerCase()
        .replaceAll('ė', 'e')
        .replaceAll('š', 's')
        .replaceAll('ū', 'u')
        .replaceAll('ž', 'z')
        .replaceAll('č', 'c')
        .replaceAll('ą', 'a')
        .replaceAll('į', 'i')
        .replaceAll('ų', 'u');

    if (piece.category == CutPartCategory.ornamentBlank) {
      final cleanLabel = raw.isNotEmpty ? raw : 'Ornamento ruošinys';
      return (
        zone: GateMapZone.ornament,
        groupKey: 'ornament_${cleanLabel.toLowerCase()}',
        displayLabel: cleanLabel,
        isArch: false,
      );
    }

    if (piece.category == CutPartCategory.rail ||
        lower.contains('begis') ||
        lower.contains('gembin')) {
      return (
        zone: GateMapZone.rail,
        groupKey: 'rail',
        displayLabel: raw.isNotEmpty ? raw : 'Gembinis bėgis',
        isArch: false,
      );
    }

    if (piece.category == CutPartCategory.underArchStrip ||
        lower.contains('skersin') ||
        lower.contains('juosta po arka') ||
        lower.contains('horizontali juosta')) {
      final label = lower.contains('juosta po arka')
          ? 'Juosta po arka'
          : (raw.isNotEmpty ? raw : 'Vidurio skersinis');
      return (
        zone: GateMapZone.middleCrossbar,
        groupKey: 'crossbar_${label.toLowerCase()}',
        displayLabel: label,
        isArch: lower.contains('arka'),
      );
    }

    if (piece.category == CutPartCategory.verticalBar ||
        lower.contains('stryp') ||
        lower.contains('uzpild') ||
        lower.contains('zaliuz')) {
      return (
        zone: GateMapZone.infill,
        groupKey: 'infill',
        displayLabel: 'Užpildas (strypai)',
        isArch: false,
      );
    }

    if (lower.contains('arka') ||
        lower.contains('virsut') ||
        lower.contains('virsus')) {
      return (
        zone: GateMapZone.topArch,
        groupKey: 'top_arch',
        displayLabel: lower.contains('arka') ? 'Viršutinė arka' : 'Rėmo viršus',
        isArch: lower.contains('arka'),
      );
    }

    if (lower.contains('apacia') ||
        lower.contains('horizontali') ||
        lower.contains('remo plotis')) {
      return (
        zone: GateMapZone.frameBottom,
        groupKey: 'frame_bottom',
        displayLabel: 'Rėmo apačia',
        isArch: false,
      );
    }

    if (lower.contains('sonas') ||
        lower.contains('vertikali') ||
        lower.contains('remo aukst') ||
        lower.contains('stulp')) {
      return (
        zone: GateMapZone.frameSide,
        groupKey: 'frame_side',
        displayLabel: 'Rėmo šonas',
        isArch: false,
      );
    }

    if (piece.category == CutPartCategory.frame) {
      return (
        zone: GateMapZone.frameBottom,
        groupKey: 'frame_${raw.toLowerCase()}',
        displayLabel: raw.isNotEmpty ? raw : 'Rėmo detalė',
        isArch: false,
      );
    }

    final fallbackLabel = raw.isNotEmpty ? raw : 'Papildoma detalė';
    return (
      zone: GateMapZone.other,
      groupKey: 'other_${fallbackLabel.toLowerCase()}',
      displayLabel: fallbackLabel,
      isArch: false,
    );
  }

  static String _cutAngleFor(GateMapZone zone, FrameJointType jointType, bool isArch) {
    if (jointType == FrameJointType.miter45) {
      if (zone == GateMapZone.frameBottom ||
          zone == GateMapZone.frameSide ||
          (zone == GateMapZone.topArch && !isArch)) {
        return '∠ 45°';
      }
    }
    return '∠ 90°';
  }

  static String _letterCodeForIndex(int index) {
    const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
    if (index < alphabet.length) {
      return alphabet[index];
    }
    final first = alphabet[(index ~/ alphabet.length) - 1];
    final second = alphabet[index % alphabet.length];
    return '$first$second';
  }

  factory CuttingPartMapIndex.fromResult(
    CuttingOptimizationResult result, {
    required FrameJointType jointType,
  }) {
    final buckets = <String, _PartAccumulator>{};
    bool anyArch = false;

    for (final profile in result.profiles) {
      for (final bar in profile.bars) {
        for (final piece in bar.cuts) {
          final info = classifyPiece(piece);
          if (info.isArch) {
            anyArch = true;
          }
          final acc = buckets.putIfAbsent(
            info.groupKey,
            () => _PartAccumulator(
              groupKey: info.groupKey,
              label: info.displayLabel,
              zone: info.zone,
              isArch: info.isArch,
              minLen: piece.lengthMeters,
              maxLen: piece.lengthMeters,
            ),
          );
          acc.count += 1;
          if (piece.lengthMeters < acc.minLen) {
            acc.minLen = piece.lengthMeters;
          }
          if (piece.lengthMeters > acc.maxLen) {
            acc.maxLen = piece.lengthMeters;
          }
          if (info.isArch) {
            acc.isArch = true;
          }
        }
      }
    }

    final sorted = buckets.values.toList()
      ..sort((a, b) {
        final z = a.zone.index.compareTo(b.zone.index);
        if (z != 0) {
          return z;
        }
        return b.maxLen.compareTo(a.maxLen);
      });

    final items = <CuttingPartLegendItem>[];
    final byCode = <String, CuttingPartLegendItem>{};
    final byGroupKey = <String, CuttingPartLegendItem>{};
    int extraIdx = 0;

    for (int i = 0; i < sorted.length; i++) {
      final acc = sorted[i];
      final code = _letterCodeForIndex(i);
      final color = _colorForZone(acc.zone, extraIdx);
      if (acc.zone == GateMapZone.other) {
        extraIdx++;
      }
      final item = CuttingPartLegendItem(
        code: code,
        groupKey: acc.groupKey,
        label: acc.label,
        color: color,
        zone: acc.zone,
        cutAngleLabel: _cutAngleFor(acc.zone, jointType, acc.isArch),
        totalCount: acc.count,
        minLengthMeters: acc.minLen,
        maxLengthMeters: acc.maxLen,
      );
      items.add(item);
      byCode[code] = item;
      byGroupKey[acc.groupKey] = item;
    }

    return CuttingPartMapIndex(
      items: items,
      byCode: byCode,
      byGroupKey: byGroupKey,
      hasArch: anyArch,
    );
  }

  CuttingPartLegendItem? lookupPiece(PlacedCutPiece piece) {
    final info = classifyPiece(piece);
    return byGroupKey[info.groupKey];
  }

  CuttingPartLegendItem? firstForZone(GateMapZone zone) {
    for (final item in items) {
      if (item.zone == zone) {
        return item;
      }
    }
    return null;
  }
}

class _PartAccumulator {
  _PartAccumulator({
    required this.groupKey,
    required this.label,
    required this.zone,
    required this.isArch,
    required this.minLen,
    required this.maxLen,
  });

  final String groupKey;
  final String label;
  final GateMapZone zone;
  bool isArch;
  int count = 0;
  double minLen;
  double maxLen;
}

/// Interactive „VARTŲ DETALIŲ ŽEMĖLAPIS“ panel (sticky on Desktop, collapsible card on Mobile).
class GatePartsMapPanel extends StatelessWidget {
  const GatePartsMapPanel({
    super.key,
    required this.partIndex,
    required this.gateType,
    required this.activeCode,
    required this.lockedCode,
    required this.activeSpecificLengthMeters,
    required this.onHoverCode,
    required this.onToggleLockCode,
    required this.onClearSelection,
    this.isDesktopPanel = true,
  });

  final CuttingPartMapIndex partIndex;
  final GateCuttingType gateType;
  final String? activeCode;
  final String? lockedCode;
  final double? activeSpecificLengthMeters;
  final ValueChanged<String?> onHoverCode;
  final ValueChanged<String> onToggleLockCode;
  final VoidCallback onClearSelection;
  final bool isDesktopPanel;

  @override
  Widget build(BuildContext context) {
    final activeItem =
        activeCode != null ? partIndex.byCode[activeCode!] : null;

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: activeItem != null
              ? activeItem.color.withValues(alpha: 0.65)
              : AppColors.border,
          width: activeItem != null ? 1.4 : 1.0,
        ),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: AppColors.accentSoft,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.map_outlined,
                  size: 16,
                  color: AppColors.accent,
                ),
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'VARTŲ DETALIŲ ŽEMĖLAPIS',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.7,
                    color: AppColors.accent,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: AppColors.border),
                ),
                child: Text(
                  gateType.label,
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Active selection banner above the 2D schematic
          AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: activeItem != null
                  ? activeItem.color.withValues(alpha: 0.16)
                  : AppColors.background,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: activeItem != null
                    ? activeItem.color.withValues(alpha: 0.75)
                    : AppColors.border,
              ),
            ),
            child: Row(
              children: [
                if (activeItem != null) ...[
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: activeItem.color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 7),
                ],
                Expanded(
                  child: Text(
                    activeItem != null
                        ? activeItem.selectionSummary(
                            specificLengthMeters: activeSpecificLengthMeters,
                          )
                        : 'Užveskite arba paspauskite detalę, kad matytumėte jos vietą',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: activeItem != null
                          ? FontWeight.w800
                          : FontWeight.w600,
                      color: activeItem != null
                          ? AppColors.textPrimary
                          : AppColors.textSecondary,
                    ),
                  ),
                ),
                if (lockedCode != null)
                  InkWell(
                    onTap: onClearSelection,
                    borderRadius: BorderRadius.circular(6),
                    child: const Padding(
                      padding: EdgeInsets.all(2),
                      child: Icon(
                        Icons.close_rounded,
                        size: 15,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Interactive simplified 2D Gate Schematic
          _InteractiveGateSchematic(
            partIndex: partIndex,
            gateType: gateType,
            activeCode: activeCode,
            onHoverCode: onHoverCode,
            onTapCode: onToggleLockCode,
          ),
          const SizedBox(height: 12),

          // Legend with letter badge, part name, quantity & length
          for (int i = 0; i < partIndex.items.length; i++) ...[
            _LegendItemRow(
              item: partIndex.items[i],
              isActive: activeCode == partIndex.items[i].code,
              isDimmed:
                  activeCode != null && activeCode != partIndex.items[i].code,
              onHover: (hovering) => onHoverCode(
                hovering ? partIndex.items[i].code : null,
              ),
              onTap: () => onToggleLockCode(partIndex.items[i].code),
            ),
            if (i < partIndex.items.length - 1) const SizedBox(height: 5),
          ],

          const SizedBox(height: 10),

          // Workshop marker tip
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.border),
            ),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.edit_outlined,
                  size: 14,
                  color: AppColors.accent,
                ),
                SizedBox(width: 7),
                Expanded(
                  child: Text(
                    'Pažymėkite detales markeriu (A, B, C...) pjaudami – lengvas surinkimas',
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.3,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LegendItemRow extends StatelessWidget {
  const _LegendItemRow({
    required this.item,
    required this.isActive,
    required this.isDimmed,
    required this.onHover,
    required this.onTap,
  });

  final CuttingPartLegendItem item;
  final bool isActive;
  final bool isDimmed;
  final ValueChanged<bool> onHover;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => onHover(true),
      onExit: (_) => onHover(false),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(9),
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 120),
          opacity: isDimmed ? 0.45 : 1.0,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: isActive
                  ? item.color.withValues(alpha: 0.18)
                  : AppColors.surfaceElevated,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                color: isActive
                    ? item.color
                    : item.color.withValues(alpha: 0.35),
                width: isActive ? 1.4 : 1.0,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 22,
                  height: 22,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: item.color,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    item.code,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF0B0E12),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${item.label} — ${item.countAndLengthSummary}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  item.cutAngleLabel,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: item.color,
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

class _SchematicHitTarget {
  const _SchematicHitTarget({
    required this.code,
    required this.center,
    required this.radius,
  });

  final String code;
  final Offset center;
  final double radius;
}

class _InteractiveGateSchematic extends StatefulWidget {
  const _InteractiveGateSchematic({
    required this.partIndex,
    required this.gateType,
    required this.activeCode,
    required this.onHoverCode,
    required this.onTapCode,
  });

  final CuttingPartMapIndex partIndex;
  final GateCuttingType gateType;
  final String? activeCode;
  final ValueChanged<String?> onHoverCode;
  final ValueChanged<String> onTapCode;

  @override
  State<_InteractiveGateSchematic> createState() =>
      _InteractiveGateSchematicState();
}

class _InteractiveGateSchematicState extends State<_InteractiveGateSchematic> {
  List<_SchematicHitTarget> _buildHitTargets(Size size) {
    final targets = <_SchematicHitTarget>[];
    final rect = _gateRect(size, widget.gateType);
    final isArch = widget.partIndex.hasArch;
    final archLift = isArch ? rect.height * 0.22 : 0.0;

    final topItem = widget.partIndex.firstForZone(GateMapZone.topArch);
    final bottomItem = widget.partIndex.firstForZone(GateMapZone.frameBottom);
    final sideItem = widget.partIndex.firstForZone(GateMapZone.frameSide);
    final crossbarItem =
        widget.partIndex.firstForZone(GateMapZone.middleCrossbar);
    final infillItem = widget.partIndex.firstForZone(GateMapZone.infill);
    final railItem = widget.partIndex.firstForZone(GateMapZone.rail);
    final ornamentItem = widget.partIndex.firstForZone(GateMapZone.ornament);

    if (topItem != null) {
      targets.add(
        _SchematicHitTarget(
          code: topItem.code,
          center: Offset(rect.center.dx, rect.top - archLift * 0.65),
          radius: 22,
        ),
      );
    }
    if (bottomItem != null) {
      targets.add(
        _SchematicHitTarget(
          code: bottomItem.code,
          center: Offset(rect.center.dx, rect.bottom),
          radius: 20,
        ),
      );
    }
    if (sideItem != null) {
      targets.add(
        _SchematicHitTarget(
          code: sideItem.code,
          center: Offset(rect.left, rect.center.dy),
          radius: 20,
        ),
      );
      targets.add(
        _SchematicHitTarget(
          code: sideItem.code,
          center: Offset(rect.right, rect.center.dy),
          radius: 20,
        ),
      );
    }
    if (crossbarItem != null) {
      targets.add(
        _SchematicHitTarget(
          code: crossbarItem.code,
          center: Offset(rect.left + rect.width * 0.30, rect.top + rect.height * 0.48),
          radius: 20,
        ),
      );
    }
    if (infillItem != null) {
      targets.add(
        _SchematicHitTarget(
          code: infillItem.code,
          center: Offset(rect.left + rect.width * 0.72, rect.top + rect.height * 0.42),
          radius: 22,
        ),
      );
    }
    if (railItem != null) {
      targets.add(
        _SchematicHitTarget(
          code: railItem.code,
          center: Offset(rect.center.dx, rect.bottom + 14),
          radius: 20,
        ),
      );
    }
    if (ornamentItem != null) {
      targets.add(
        _SchematicHitTarget(
          code: ornamentItem.code,
          center: Offset(rect.left + rect.width * 0.25, rect.top + rect.height * 0.24),
          radius: 18,
        ),
      );
    }
    return targets;
  }

  String? _hitTestCode(Offset pos, Size size) {
    final targets = _buildHitTargets(size);
    _SchematicHitTarget? best;
    double bestDist = double.infinity;
    for (final t in targets) {
      final d = (pos - t.center).distance;
      if (d <= t.radius && d < bestDist) {
        best = t;
        bestDist = d;
      }
    }
    if (best != null) {
      return best.code;
    }

    // Broad fallback hit-zones along frame edges so clicking anywhere on a bar works
    final rect = _gateRect(size, widget.gateType);
    if ((pos.dy - rect.top).abs() <= 18 &&
        pos.dx >= rect.left - 10 &&
        pos.dx <= rect.right + 10) {
      return widget.partIndex.firstForZone(GateMapZone.topArch)?.code;
    }
    if ((pos.dy - rect.bottom).abs() <= 14 &&
        pos.dx >= rect.left - 10 &&
        pos.dx <= rect.right + 10) {
      return widget.partIndex.firstForZone(GateMapZone.frameBottom)?.code ??
          widget.partIndex.firstForZone(GateMapZone.rail)?.code;
    }
    if (((pos.dx - rect.left).abs() <= 14 || (pos.dx - rect.right).abs() <= 14) &&
        pos.dy >= rect.top - 10 &&
        pos.dy <= rect.bottom + 10) {
      return widget.partIndex.firstForZone(GateMapZone.frameSide)?.code;
    }
    if ((pos.dy - (rect.top + rect.height * 0.48)).abs() <= 14 &&
        pos.dx >= rect.left &&
        pos.dx <= rect.right) {
      return widget.partIndex.firstForZone(GateMapZone.middleCrossbar)?.code;
    }
    if (rect.contains(pos)) {
      return widget.partIndex.firstForZone(GateMapZone.infill)?.code;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('gate_parts_schematic'),
      height: 176,
      decoration: BoxDecoration(
        color: const Color(0xFF0C1017),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = Size(constraints.maxWidth, constraints.maxHeight);
          return MouseRegion(
            cursor: SystemMouseCursors.click,
            onHover: (event) {
              final hit = _hitTestCode(event.localPosition, size);
              widget.onHoverCode(hit);
            },
            onExit: (_) => widget.onHoverCode(null),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (details) {
                final hit = _hitTestCode(details.localPosition, size);
                if (hit != null) {
                  widget.onTapCode(hit);
                }
              },
              child: CustomPaint(
                size: size,
                painter: _GateSchematicPainter(
                  partIndex: widget.partIndex,
                  gateType: widget.gateType,
                  activeCode: widget.activeCode,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

Rect _gateRect(Size size, GateCuttingType gateType) {
  final padX = gateType == GateCuttingType.wicketGate
      ? size.width * 0.28
      : size.width * 0.11;
  final topY = size.height * 0.25;
  final bottomY = gateType == GateCuttingType.slidingGate
      ? size.height * 0.78
      : size.height * 0.84;
  return Rect.fromLTRB(padX, topY, size.width - padX, bottomY);
}

class _GateSchematicPainter extends CustomPainter {
  const _GateSchematicPainter({
    required this.partIndex,
    required this.gateType,
    required this.activeCode,
  });

  final CuttingPartMapIndex partIndex;
  final GateCuttingType gateType;
  final String? activeCode;

  @override
  void paint(Canvas canvas, Size size) {
    // Subtle engineering grid background
    final gridPaint = Paint()
      ..color = const Color(0x1494A3B8)
      ..strokeWidth = 0.75;
    for (double x = 18; x < size.width; x += 18) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = 18; y < size.height; y += 18) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final rect = _gateRect(size, gateType);
    final isArch = partIndex.hasArch;
    final archLift = isArch ? rect.height * 0.22 : 0.0;

    final topItem = partIndex.firstForZone(GateMapZone.topArch);
    final bottomItem = partIndex.firstForZone(GateMapZone.frameBottom);
    final sideItem = partIndex.firstForZone(GateMapZone.frameSide);
    final crossbarItem = partIndex.firstForZone(GateMapZone.middleCrossbar);
    final infillItem = partIndex.firstForZone(GateMapZone.infill);
    final railItem = partIndex.firstForZone(GateMapZone.rail);
    final ornamentItem = partIndex.firstForZone(GateMapZone.ornament);

    final double mainRight = gateType == GateCuttingType.slidingGate
        ? rect.left + rect.width * 0.72
        : rect.right;
    final mainRect = Rect.fromLTRB(rect.left, rect.top, mainRight, rect.bottom);

    double topYAtX(double x) {
      if (!isArch) {
        return mainRect.top;
      }
      final t = ((x - mainRect.left) / math.max(1.0, mainRect.width))
          .clamp(0.0, 1.0);
      // Smooth parabolic arch peak at center
      final lift = archLift * (1.0 - 4.0 * (t - 0.5) * (t - 0.5));
      return mainRect.top - lift;
    }

    // 1. Vertical infill bars (drawn first so frame overlaps neatly)
    final infillColor = infillItem?.color ?? const Color(0xFF334155);
    final infillActive = infillItem != null && activeCode == infillItem.code;
    final infillDimmed = activeCode != null && !infillActive;
    final barCount = gateType == GateCuttingType.wicketGate ? 6 : 12;
    final double gapHalf = gateType == GateCuttingType.doubleGate ? 4.0 : 0.0;
    for (int i = 1; i < barCount; i++) {
      final t = i / barCount;
      final x = mainRect.left + mainRect.width * t;
      if (gapHalf > 0 && (x - mainRect.center.dx).abs() < gapHalf + 3) {
        continue;
      }
      _drawStrokeSegment(
        canvas,
        Offset(x, topYAtX(x) + 2),
        Offset(x, mainRect.bottom - 2),
        color: infillColor,
        strokeWidth: infillActive ? 3.2 : 2.0,
        glow: infillActive,
        dimmed: infillDimmed,
      );
    }

    // 2. Middle crossbar
    final crossY = mainRect.top + mainRect.height * 0.48;
    if (crossbarItem != null) {
      final isAct = activeCode == crossbarItem.code;
      final isDim = activeCode != null && !isAct;
      if (gateType == GateCuttingType.doubleGate) {
        _drawStrokeSegment(
          canvas,
          Offset(mainRect.left + 2, crossY),
          Offset(mainRect.center.dx - gapHalf, crossY),
          color: crossbarItem.color,
          strokeWidth: isAct ? 4.8 : 3.2,
          glow: isAct,
          dimmed: isDim,
        );
        _drawStrokeSegment(
          canvas,
          Offset(mainRect.center.dx + gapHalf, crossY),
          Offset(mainRect.right - 2, crossY),
          color: crossbarItem.color,
          strokeWidth: isAct ? 4.8 : 3.2,
          glow: isAct,
          dimmed: isDim,
        );
      } else {
        _drawStrokeSegment(
          canvas,
          Offset(mainRect.left + 2, crossY),
          Offset(mainRect.right - 2, crossY),
          color: crossbarItem.color,
          strokeWidth: isAct ? 4.8 : 3.2,
          glow: isAct,
          dimmed: isDim,
        );
      }
    }

    // 3. Sliding gate counterweight tail triangle (if sliding gate)
    if (gateType == GateCuttingType.slidingGate) {
      final tailColor = sideItem?.color ?? const Color(0xFF64748B);
      final tailActive = sideItem != null && activeCode == sideItem.code;
      final tailDimmed = activeCode != null && !tailActive;
      _drawStrokeSegment(
        canvas,
        Offset(mainRect.right, mainRect.top),
        Offset(rect.right, mainRect.bottom),
        color: tailColor,
        strokeWidth: tailActive ? 4.4 : 3.0,
        glow: tailActive,
        dimmed: tailDimmed,
      );
      _drawStrokeSegment(
        canvas,
        Offset(mainRect.right, mainRect.bottom),
        Offset(rect.right, mainRect.bottom),
        color: bottomItem?.color ?? const Color(0xFF64748B),
        strokeWidth: 3.2,
        glow: bottomItem != null && activeCode == bottomItem.code,
        dimmed: activeCode != null &&
            (bottomItem == null || activeCode != bottomItem.code),
      );
    }

    // 4. Frame sides (left, right, and center double-leaf stiles)
    final sideColor = sideItem?.color ?? const Color(0xFF64748B);
    final sideActive = sideItem != null && activeCode == sideItem.code;
    final sideDimmed = activeCode != null && !sideActive;
    _drawStrokeSegment(
      canvas,
      Offset(mainRect.left, mainRect.top),
      Offset(mainRect.left, mainRect.bottom),
      color: sideColor,
      strokeWidth: sideActive ? 5.2 : 3.6,
      glow: sideActive,
      dimmed: sideDimmed,
    );
    _drawStrokeSegment(
      canvas,
      Offset(mainRect.right, mainRect.top),
      Offset(mainRect.right, mainRect.bottom),
      color: sideColor,
      strokeWidth: sideActive ? 5.2 : 3.6,
      glow: sideActive,
      dimmed: sideDimmed,
    );
    if (gateType == GateCuttingType.doubleGate) {
      final midTopY = topYAtX(mainRect.center.dx);
      _drawStrokeSegment(
        canvas,
        Offset(mainRect.center.dx - gapHalf, midTopY),
        Offset(mainRect.center.dx - gapHalf, mainRect.bottom),
        color: sideColor,
        strokeWidth: sideActive ? 4.6 : 3.0,
        glow: sideActive,
        dimmed: sideDimmed,
      );
      _drawStrokeSegment(
        canvas,
        Offset(mainRect.center.dx + gapHalf, midTopY),
        Offset(mainRect.center.dx + gapHalf, mainRect.bottom),
        color: sideColor,
        strokeWidth: sideActive ? 4.6 : 3.0,
        glow: sideActive,
        dimmed: sideDimmed,
      );
    }

    // 5. Frame bottom rail
    final bottomColor = bottomItem?.color ?? const Color(0xFF64748B);
    final bottomActive = bottomItem != null && activeCode == bottomItem.code;
    final bottomDimmed = activeCode != null && !bottomActive;
    if (gateType == GateCuttingType.doubleGate) {
      _drawStrokeSegment(
        canvas,
        Offset(mainRect.left, mainRect.bottom),
        Offset(mainRect.center.dx - gapHalf, mainRect.bottom),
        color: bottomColor,
        strokeWidth: bottomActive ? 5.4 : 3.8,
        glow: bottomActive,
        dimmed: bottomDimmed,
      );
      _drawStrokeSegment(
        canvas,
        Offset(mainRect.center.dx + gapHalf, mainRect.bottom),
        Offset(mainRect.right, mainRect.bottom),
        color: bottomColor,
        strokeWidth: bottomActive ? 5.4 : 3.8,
        glow: bottomActive,
        dimmed: bottomDimmed,
      );
    } else {
      _drawStrokeSegment(
        canvas,
        Offset(mainRect.left, mainRect.bottom),
        Offset(mainRect.right, mainRect.bottom),
        color: bottomColor,
        strokeWidth: bottomActive ? 5.4 : 3.8,
        glow: bottomActive,
        dimmed: bottomDimmed,
      );
    }

    // 6. Top frame / arch
    final topColor = topItem?.color ?? bottomColor;
    final topActive = topItem != null && activeCode == topItem.code;
    final topDimmed = activeCode != null && !topActive;
    final topPath = Path();
    if (isArch) {
      if (gateType == GateCuttingType.doubleGate) {
        topPath.moveTo(mainRect.left, mainRect.top);
        topPath.quadraticBezierTo(
          mainRect.left + mainRect.width * 0.25,
          mainRect.top - archLift,
          mainRect.center.dx - gapHalf,
          mainRect.top - archLift,
        );
        topPath.moveTo(mainRect.center.dx + gapHalf, mainRect.top - archLift);
        topPath.quadraticBezierTo(
          mainRect.left + mainRect.width * 0.75,
          mainRect.top - archLift,
          mainRect.right,
          mainRect.top,
        );
      } else {
        topPath.moveTo(mainRect.left, mainRect.top);
        topPath.quadraticBezierTo(
          mainRect.center.dx,
          mainRect.top - archLift * 2.0,
          mainRect.right,
          mainRect.top,
        );
      }
    } else if (gateType == GateCuttingType.doubleGate) {
      topPath.moveTo(mainRect.left, mainRect.top);
      topPath.lineTo(mainRect.center.dx - gapHalf, mainRect.top);
      topPath.moveTo(mainRect.center.dx + gapHalf, mainRect.top);
      topPath.lineTo(mainRect.right, mainRect.top);
    } else {
      topPath.moveTo(mainRect.left, mainRect.top);
      topPath.lineTo(mainRect.right, mainRect.top);
    }
    _drawStrokePath(
      canvas,
      topPath,
      color: topColor,
      strokeWidth: topActive ? 5.6 : 4.0,
      glow: topActive,
      dimmed: topDimmed,
    );

    // 7. Cantilever bottom rail (if sliding gate or rail part exists)
    if (railItem != null || gateType == GateCuttingType.slidingGate) {
      final rColor = railItem?.color ?? const Color(0xFFF59E0B);
      final rActive = railItem != null && activeCode == railItem.code;
      final rDimmed = activeCode != null && !rActive;
      _drawStrokeSegment(
        canvas,
        Offset(rect.left - 4, rect.bottom + 11),
        Offset(rect.right + 4, rect.bottom + 11),
        color: rColor,
        strokeWidth: rActive ? 6.0 : 4.5,
        glow: rActive,
        dimmed: rDimmed,
      );
    }

    // 8. Letter badges directly on each anatomical zone
    if (topItem != null) {
      _drawLetterBadge(
        canvas,
        Offset(mainRect.center.dx, mainRect.top - archLift * 0.85 - 2),
        topItem,
        isActive: activeCode == topItem.code,
        isDimmed: activeCode != null && activeCode != topItem.code,
      );
    }
    if (bottomItem != null) {
      _drawLetterBadge(
        canvas,
        Offset(mainRect.center.dx, mainRect.bottom),
        bottomItem,
        isActive: activeCode == bottomItem.code,
        isDimmed: activeCode != null && activeCode != bottomItem.code,
      );
    }
    if (sideItem != null) {
      _drawLetterBadge(
        canvas,
        Offset(mainRect.left, mainRect.center.dy),
        sideItem,
        isActive: activeCode == sideItem.code,
        isDimmed: activeCode != null && activeCode != sideItem.code,
      );
    }
    if (crossbarItem != null) {
      _drawLetterBadge(
        canvas,
        Offset(mainRect.left + mainRect.width * 0.28, crossY),
        crossbarItem,
        isActive: activeCode == crossbarItem.code,
        isDimmed: activeCode != null && activeCode != crossbarItem.code,
      );
    }
    if (infillItem != null) {
      _drawLetterBadge(
        canvas,
        Offset(
          mainRect.left + mainRect.width * 0.72,
          mainRect.top + mainRect.height * 0.36,
        ),
        infillItem,
        isActive: activeCode == infillItem.code,
        isDimmed: activeCode != null && activeCode != infillItem.code,
      );
    }
    if (railItem != null) {
      _drawLetterBadge(
        canvas,
        Offset(rect.right - 16, rect.bottom + 11),
        railItem,
        isActive: activeCode == railItem.code,
        isDimmed: activeCode != null && activeCode != railItem.code,
      );
    }
    if (ornamentItem != null) {
      _drawLetterBadge(
        canvas,
        Offset(
          mainRect.left + mainRect.width * 0.24,
          mainRect.top + mainRect.height * 0.22,
        ),
        ornamentItem,
        isActive: activeCode == ornamentItem.code,
        isDimmed: activeCode != null && activeCode != ornamentItem.code,
      );
    }
  }

  void _drawStrokeSegment(
    Canvas canvas,
    Offset p1,
    Offset p2, {
    required Color color,
    required double strokeWidth,
    required bool glow,
    required bool dimmed,
  }) {
    final path = Path()
      ..moveTo(p1.dx, p1.dy)
      ..lineTo(p2.dx, p2.dy);
    _drawStrokePath(
      canvas,
      path,
      color: color,
      strokeWidth: strokeWidth,
      glow: glow,
      dimmed: dimmed,
    );
  }

  void _drawStrokePath(
    Canvas canvas,
    Path path, {
    required Color color,
    required double strokeWidth,
    required bool glow,
    required bool dimmed,
  }) {
    if (glow) {
      final glowPaint = Paint()
        ..color = color.withValues(alpha: 0.72)
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth + 7
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
      canvas.drawPath(path, glowPaint);
    }

    final paint = Paint()
      ..color = dimmed ? color.withValues(alpha: 0.25) : color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, paint);

    if (glow) {
      final corePaint = Paint()
        ..color = Colors.white.withValues(alpha: 0.72)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round;
      canvas.drawPath(path, corePaint);
    }
  }

  void _drawLetterBadge(
    Canvas canvas,
    Offset center,
    CuttingPartLegendItem item, {
    required bool isActive,
    required bool isDimmed,
  }) {
    final radius = isActive ? 12.5 : 10.0;
    if (isActive) {
      final halo = Paint()
        ..color = item.color.withValues(alpha: 0.55)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7);
      canvas.drawCircle(center, radius + 4, halo);
    }

    final fill = Paint()
      ..color = isDimmed ? item.color.withValues(alpha: 0.35) : item.color;
    canvas.drawCircle(center, radius, fill);

    final border = Paint()
      ..color = isActive ? Colors.white : const Color(0xFF0C1017)
      ..style = PaintingStyle.stroke
      ..strokeWidth = isActive ? 2.0 : 1.5;
    canvas.drawCircle(center, radius, border);

    final tp = TextPainter(
      text: TextSpan(
        text: item.code,
        style: TextStyle(
          fontSize: isActive ? 11.5 : 10.0,
          fontWeight: FontWeight.w900,
          color: const Color(0xFF0B0E12),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(
      canvas,
      Offset(center.dx - tp.width / 2, center.dy - tp.height / 2),
    );
  }

  @override
  bool shouldRepaint(covariant _GateSchematicPainter oldDelegate) {
    return oldDelegate.activeCode != activeCode ||
        oldDelegate.gateType != gateType ||
        oldDelegate.partIndex.items.length != partIndex.items.length ||
        oldDelegate.partIndex.hasArch != partIndex.hasArch;
  }
}
