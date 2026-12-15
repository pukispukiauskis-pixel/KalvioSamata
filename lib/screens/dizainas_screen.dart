import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/design_config.dart';
import '../models/ornament.dart';
import '../services/estimate_storage.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/app_settings_button.dart';
import '../widgets/app_version_badge.dart';
import '../widgets/design_canvas_painter.dart';
import '../widgets/design_to_estimate_sheet.dart';
import '../widgets/ornament_painter.dart';
import 'samata_editor_screen.dart';

enum _CanvasDragMode {
  none,
  archHandle,
  moveOrnament,
  resizeCorner,
  resizeWidth,
  resizeHeight,
  rotateOrnament,
}

class DizainasScreen extends StatefulWidget {
  const DizainasScreen({super.key});

  @override
  State<DizainasScreen> createState() => _DizainasScreenState();
}

class _DizainasScreenState extends State<DizainasScreen> {
  final TransformationController _transformationController =
      TransformationController();

  DesignConfig _config = const DesignConfig();
  final List<PlacedOrnament> _ornaments = [];
  String? _selectedOrnamentId;
  bool _controlsExpanded = true;

  // Interactive gesture tracking
  final Set<int> _activePointers = {};
  _CanvasDragMode _dragMode = _CanvasDragMode.none;
  Offset? _lastScenePoint;
  Offset? _pointerDownLocalPos;
  bool _pointerHitInteractive = false;

  @override
  void dispose() {
    _transformationController.dispose();
    super.dispose();
  }

  void _resetView() {
    _transformationController.value = Matrix4.identity();
  }

  void _selectTemplate(DesignTemplate template) {
    setState(() {
      _config = _config.selectTemplate(template);
    });
    _resetView();
  }

  void _updateWidth(double value) {
    final clamped = value.clamp(
      DesignConfig.minWidthMeters,
      DesignConfig.maxWidthMeters,
    );
    final rounded = (clamped * 100).round() / 100.0;
    setState(() {
      if (_config.template.isSlidingGate) {
        final suggestedTail = ((rounded * 0.40) * 10)
            .round()
            .toDouble() /
            10.0;
        _config = _config.copyWith(
          widthMeters: rounded,
          tailLengthMeters: suggestedTail.clamp(
            DesignConfig.minTailLengthMeters,
            DesignConfig.maxTailLengthMeters,
          ),
        );
      } else {
        _config = _config.copyWith(widthMeters: rounded);
      }
    });
  }

  void _updateTailLength(double value) {
    final clamped = value.clamp(
      DesignConfig.minTailLengthMeters,
      DesignConfig.maxTailLengthMeters,
    );
    final rounded = (clamped * 100).round() / 100.0;
    setState(() {
      _config = _config.copyWith(tailLengthMeters: rounded);
    });
  }

  void _updateHeight(double value) {
    final clamped = value.clamp(
      DesignConfig.minHeightMeters,
      DesignConfig.maxHeightMeters,
    );
    final rounded = (clamped * 100).round() / 100.0;
    setState(() {
      _config = _config.copyWith(heightMeters: rounded);
    });
  }

  void _updateSpacing(double value) {
    final clamped = value.clamp(
      DesignConfig.minSpacingCm,
      DesignConfig.maxSpacingCm,
    );
    final rounded = (clamped * 2).round() / 2.0;
    setState(() {
      _config = _config.copyWith(barSpacingCm: rounded);
    });
  }

  PlacedOrnament? get _selectedOrnament {
    final id = _selectedOrnamentId;
    if (id == null) {
      return null;
    }
    for (final ornament in _ornaments) {
      if (ornament.id == id) {
        return ornament;
      }
    }
    return null;
  }

  void _addOrnament(OrnamentType type) {
    final ornament = PlacedOrnament(
      id: 'orn_${DateTime.now().microsecondsSinceEpoch}',
      type: type,
      centerXMeters: _config.widthMeters / 2.0,
      centerYMeters: _config.heightMeters / 2.0,
      widthMeters: type.defaultWidthMeters,
      heightMeters: type.defaultHeightMeters,
    );

    setState(() {
      _ornaments.add(ornament);
      _selectedOrnamentId = ornament.id;
    });
  }

  void _duplicateSelectedOrnament() {
    final selected = _selectedOrnament;
    if (selected == null) {
      return;
    }
    final copy = selected.copyWith(
      id: 'orn_${DateTime.now().microsecondsSinceEpoch}',
      centerXMeters: (selected.centerXMeters + 0.16).clamp(
        0.0,
        _config.totalStructureWidthMeters,
      ),
      centerYMeters: (selected.centerYMeters + 0.08).clamp(
        0.1,
        _config.heightMeters + _config.maxArchHeadroomMeters,
      ),
    );
    setState(() {
      _ornaments.add(copy);
      _selectedOrnamentId = copy.id;
    });
  }

  void _flipSelectedOrnament() {
    final selected = _selectedOrnament;
    if (selected == null) {
      return;
    }
    _replaceSelectedOrnament(
      selected.copyWith(flippedX: !selected.flippedX),
    );
  }

  void _deleteSelectedOrnament() {
    final id = _selectedOrnamentId;
    if (id == null) {
      return;
    }
    setState(() {
      _ornaments.removeWhere((o) => o.id == id);
      _selectedOrnamentId = null;
      _dragMode = _CanvasDragMode.none;
    });
  }

  void _replaceSelectedOrnament(PlacedOrnament updated) {
    final index = _ornaments.indexWhere((o) => o.id == updated.id);
    if (index < 0) {
      return;
    }
    setState(() {
      _ornaments[index] = updated;
    });
  }

  Future<void> _openOrnamentCatalog() async {
    final picked = await showModalBottomSheet<OrnamentType>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => const _OrnamentCatalogSheet(),
    );

    if (picked != null && mounted) {
      _addOrnament(picked);
    }
  }

  Future<void> _transferToEstimate(DesignSummary summary) async {
    final created = await showDesignToEstimateSheet(
      context: context,
      config: _config,
      summary: summary,
      ornaments: _ornaments,
    );

    if (created == null || !mounted) {
      return;
    }

    await EstimateStorage().upsertEstimate(created);
    if (!mounted) {
      return;
    }

    final result = await Navigator.of(context).push<SamataEditorResult>(
      MaterialPageRoute(
        builder: (context) => SamataEditorScreen(initialEstimate: created),
      ),
    );

    if (!mounted || result == null) {
      return;
    }

    final message = result == SamataEditorResult.deleted
        ? 'Sąmata ištrinta.'
        : 'Sąmata išsaugota.';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _openExactNumberDialog({
    required String title,
    required String unitLabel,
    required double currentValue,
    required double minValue,
    required double maxValue,
    required ValueChanged<double> onSubmitted,
  }) async {
    final controller = TextEditingController(
      text: formatCompactNumber(currentValue),
    );

    final result = await showDialog<double>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: AppColors.border),
        ),
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: '$title ($unitLabel)',
            helperText:
                'Intervalas: ${formatCompactNumber(minValue)} – ${formatCompactNumber(maxValue)} $unitLabel',
            suffixText: unitLabel,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Atšaukti'),
          ),
          FilledButton(
            onPressed: () {
              final parsed = parseNonNegativeDouble(
                controller.text,
                fallback: -1,
              );
              if (parsed < minValue || parsed > maxValue) {
                return;
              }
              Navigator.of(context).pop(parsed);
            },
            child: const Text('Taikyti'),
          ),
        ],
      ),
    );

    controller.dispose();
    if (result != null) {
      onSubmitted(result);
    }
  }

  Offset _viewportToScene(Offset viewportPoint) {
    final inverse = Matrix4.inverted(_transformationController.value);
    return MatrixUtils.transformPoint(inverse, viewportPoint);
  }

  double get _currentZoom {
    final scale = _transformationController.value.getMaxScaleOnAxis();
    return scale <= 0.1 ? 1.0 : scale;
  }

  Offset _toOrnamentLocal(
    Offset scenePt,
    Offset ornamentCenterPx,
    double rotationRadians,
  ) {
    final dx = scenePt.dx - ornamentCenterPx.dx;
    final dy = scenePt.dy - ornamentCenterPx.dy;
    final cosA = math.cos(-rotationRadians);
    final sinA = math.sin(-rotationRadians);
    return Offset(
      dx * cosA - dy * sinA,
      dx * sinA + dy * cosA,
    );
  }

  void _handlePointerDown(
    PointerDownEvent event,
    Size canvasSize,
    DesignSummary summary,
  ) {
    _activePointers.add(event.pointer);
    // Multi-touch (pinch zoom): yield immediately to InteractiveViewer
    if (_activePointers.length > 1) {
      if (_dragMode != _CanvasDragMode.none) {
        setState(() {
          _dragMode = _CanvasDragMode.none;
        });
      }
      return;
    }

    _pointerDownLocalPos = event.localPosition;
    _pointerHitInteractive = false;

    final transform = DesignCanvasTransform.fromSize(canvasSize, _config);
    final scenePt = _viewportToScene(event.localPosition);
    final zoom = _currentZoom;
    final handleHitRadius = 24.0 / zoom;
    final archHitRadius = 28.0 / zoom;

    // 1. Check handles of currently selected ornament first
    final selected = _selectedOrnament;
    if (selected != null) {
      final centerPx = transform.toCanvas(
        selected.centerXMeters,
        selected.centerYMeters,
      );
      final local = _toOrnamentLocal(
        scenePt,
        centerPx,
        selected.rotationRadians,
      );
      final hw = (selected.widthMeters * transform.scale) / 2.0;
      final hh = (selected.heightMeters * transform.scale) / 2.0;

      // Rotation handle
      final rotHandle = Offset(0, -hh - DesignCanvasPainter.rotateHandleOffsetPx);
      if ((local - rotHandle).distance <= handleHitRadius) {
        _beginDrag(_CanvasDragMode.rotateOrnament, scenePt);
        return;
      }

      // 4 Corner handles (free width + height resize)
      final corners = [
        Offset(-hw, -hh),
        Offset(hw, -hh),
        Offset(hw, hh),
        Offset(-hw, hh),
      ];
      for (final corner in corners) {
        if ((local - corner).distance <= handleHitRadius) {
          _beginDrag(_CanvasDragMode.resizeCorner, scenePt);
          return;
        }
      }

      // Left / Right side handles (width stretch)
      if ((local - Offset(-hw, 0)).distance <= handleHitRadius ||
          (local - Offset(hw, 0)).distance <= handleHitRadius) {
        _beginDrag(_CanvasDragMode.resizeWidth, scenePt);
        return;
      }

      // Top / Bottom side handles (height stretch)
      if ((local - Offset(0, -hh)).distance <= handleHitRadius ||
          (local - Offset(0, hh)).distance <= handleHitRadius) {
        _beginDrag(_CanvasDragMode.resizeHeight, scenePt);
        return;
      }
    }

    // 2. Check interactive arch / concave drag handle on top center
    if (_config.topShape != TopShape.straight) {
      final archPt = transform.toCanvas(
        _config.widthMeters / 2.0,
        summary.centerHeightMeters,
      );
      if ((scenePt - archPt).distance <= archHitRadius) {
        _beginDrag(_CanvasDragMode.archHandle, scenePt);
        return;
      }
    }

    // 3. Check ornament bodies (topmost first)
    final bodyPad = 12.0 / zoom;
    for (int i = _ornaments.length - 1; i >= 0; i--) {
      final ornament = _ornaments[i];
      final centerPx = transform.toCanvas(
        ornament.centerXMeters,
        ornament.centerYMeters,
      );
      final local = _toOrnamentLocal(
        scenePt,
        centerPx,
        ornament.rotationRadians,
      );
      final hw = (ornament.widthMeters * transform.scale) / 2.0;
      final hh = (ornament.heightMeters * transform.scale) / 2.0;
      if (local.dx.abs() <= hw + bodyPad && local.dy.abs() <= hh + bodyPad) {
        setState(() {
          _selectedOrnamentId = ornament.id;
        });
        _beginDrag(_CanvasDragMode.moveOrnament, scenePt);
        return;
      }
    }
  }

  void _beginDrag(_CanvasDragMode mode, Offset scenePt) {
    _pointerHitInteractive = true;
    _lastScenePoint = scenePt;
    setState(() {
      _dragMode = mode;
    });
  }

  void _handlePointerMove(PointerMoveEvent event, Size canvasSize) {
    if (_activePointers.length > 1 || _dragMode == _CanvasDragMode.none) {
      return;
    }

    final transform = DesignCanvasTransform.fromSize(canvasSize, _config);
    final scenePt = _viewportToScene(event.localPosition);

    switch (_dragMode) {
      case _CanvasDragMode.archHandle:
        final worldY = transform.toWorld(scenePt).dy;
        final double rawOffset;
        if (_config.topShape == TopShape.arch) {
          rawOffset = (worldY - _config.heightMeters).clamp(
            DesignConfig.minArchOffsetMeters,
            DesignConfig.maxArchOffsetMeters,
          );
        } else {
          final maxDip = math.min(
            DesignConfig.maxArchOffsetMeters,
            math.max(0.05, _config.heightMeters - 0.35),
          );
          rawOffset = (_config.heightMeters - worldY).clamp(
            DesignConfig.minArchOffsetMeters,
            maxDip,
          );
        }
        final roundedOffset = (rawOffset * 100).round() / 100.0;
        if ((roundedOffset - _config.archOffsetMeters).abs() >= 0.005) {
          setState(() {
            _config = _config.copyWith(archOffsetMeters: roundedOffset);
          });
        }
        break;

      case _CanvasDragMode.moveOrnament:
        final selected = _selectedOrnament;
        final prev = _lastScenePoint;
        if (selected != null && prev != null) {
          final deltaWorld =
              transform.toWorld(scenePt) - transform.toWorld(prev);
          _replaceSelectedOrnament(
            selected.copyWith(
              centerXMeters: selected.centerXMeters + deltaWorld.dx,
              centerYMeters: selected.centerYMeters + deltaWorld.dy,
            ),
          );
        }
        break;

      case _CanvasDragMode.resizeWidth:
        final selected = _selectedOrnament;
        if (selected != null) {
          final centerPx = transform.toCanvas(
            selected.centerXMeters,
            selected.centerYMeters,
          );
          final local = _toOrnamentLocal(
            scenePt,
            centerPx,
            selected.rotationRadians,
          );
          final newW = (2.0 * local.dx.abs() / transform.scale).clamp(
            PlacedOrnament.minSizeMeters,
            PlacedOrnament.maxSizeMeters,
          );
          _replaceSelectedOrnament(selected.copyWith(widthMeters: newW));
        }
        break;

      case _CanvasDragMode.resizeHeight:
        final selected = _selectedOrnament;
        if (selected != null) {
          final centerPx = transform.toCanvas(
            selected.centerXMeters,
            selected.centerYMeters,
          );
          final local = _toOrnamentLocal(
            scenePt,
            centerPx,
            selected.rotationRadians,
          );
          final newH = (2.0 * local.dy.abs() / transform.scale).clamp(
            PlacedOrnament.minSizeMeters,
            PlacedOrnament.maxSizeMeters,
          );
          _replaceSelectedOrnament(selected.copyWith(heightMeters: newH));
        }
        break;

      case _CanvasDragMode.resizeCorner:
        final selected = _selectedOrnament;
        if (selected != null) {
          final centerPx = transform.toCanvas(
            selected.centerXMeters,
            selected.centerYMeters,
          );
          final local = _toOrnamentLocal(
            scenePt,
            centerPx,
            selected.rotationRadians,
          );
          final newW = (2.0 * local.dx.abs() / transform.scale).clamp(
            PlacedOrnament.minSizeMeters,
            PlacedOrnament.maxSizeMeters,
          );
          final newH = (2.0 * local.dy.abs() / transform.scale).clamp(
            PlacedOrnament.minSizeMeters,
            PlacedOrnament.maxSizeMeters,
          );
          _replaceSelectedOrnament(
            selected.copyWith(widthMeters: newW, heightMeters: newH),
          );
        }
        break;

      case _CanvasDragMode.rotateOrnament:
        final selected = _selectedOrnament;
        if (selected != null) {
          final centerPx = transform.toCanvas(
            selected.centerXMeters,
            selected.centerYMeters,
          );
          final angle = math.atan2(
                scenePt.dy - centerPx.dy,
                scenePt.dx - centerPx.dx,
              ) +
              math.pi / 2.0;
          _replaceSelectedOrnament(selected.copyWith(rotationRadians: angle));
        }
        break;

      case _CanvasDragMode.none:
        break;
    }

    _lastScenePoint = scenePt;
  }

  void _handlePointerUp(PointerEvent event) {
    _activePointers.remove(event.pointer);
    final downPos = _pointerDownLocalPos;
    final wasTap = downPos != null &&
        (event.localPosition - downPos).distance < 8.0;

    if (wasTap && !_pointerHitInteractive && _selectedOrnamentId != null) {
      setState(() {
        _selectedOrnamentId = null;
      });
    }

    if (_dragMode != _CanvasDragMode.none) {
      setState(() {
        _dragMode = _CanvasDragMode.none;
      });
    }
    _lastScenePoint = null;
  }

  @override
  Widget build(BuildContext context) {
    final summary = _config.calculateSummary();
    final selectedOrnament = _selectedOrnament;
    final isDraggingItem = _dragMode != _CanvasDragMode.none;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Dizainas'),
        actions: [
          IconButton(
            onPressed: _resetView,
            tooltip: 'Centruoti brėžinį',
            icon: const Icon(Icons.center_focus_strong_outlined),
          ),
          const AppSettingsButton(),
          const AppVersionBadge(),
        ],
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. Gaminio šablonų pasirinkimas viršuje
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
                children: [
                  for (final template in DesignTemplate.values) ...[
                    _TemplateChip(
                      label: template.label,
                      selected: _config.template == template,
                      onTap: () => _selectTemplate(template),
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 6),

            // 2. Interaktyvi 2D drobė (Canvas) su arkos rankenėle ir ornamentais
            Expanded(
              flex: _controlsExpanded ? 12 : 22,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF0E131A),
                      border: Border.all(color: AppColors.border),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final canvasSize = Size(
                          constraints.maxWidth,
                          constraints.maxHeight,
                        );
                        return Stack(
                          children: [
                            Positioned.fill(
                              child: Listener(
                                behavior: HitTestBehavior.translucent,
                                onPointerDown: (e) =>
                                    _handlePointerDown(e, canvasSize, summary),
                                onPointerMove: (e) =>
                                    _handlePointerMove(e, canvasSize),
                                onPointerUp: _handlePointerUp,
                                onPointerCancel: _handlePointerUp,
                                child: InteractiveViewer(
                                  transformationController:
                                      _transformationController,
                                  panEnabled: !isDraggingItem,
                                  scaleEnabled: !isDraggingItem,
                                  minScale: 0.6,
                                  maxScale: 5.0,
                                  boundaryMargin: const EdgeInsets.all(220),
                                  child: CustomPaint(
                                    painter: DesignCanvasPainter(
                                      config: _config,
                                      summary: summary,
                                      ornaments: _ornaments,
                                      selectedOrnamentId: _selectedOrnamentId,
                                      isDraggingArch:
                                          _dragMode == _CanvasDragMode.archHandle,
                                    ),
                                    child: const SizedBox.expand(),
                                  ),
                                ),
                              ),
                            ),
                            // Floating "+ Ornamentai" button (top-left)
                            Positioned(
                              left: 8,
                              top: 8,
                              child: Material(
                                color: AppColors.accent,
                                borderRadius: BorderRadius.circular(10),
                                child: InkWell(
                                  onTap: _openOrnamentCatalog,
                                  borderRadius: BorderRadius.circular(10),
                                  child: const Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 11,
                                      vertical: 6,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.auto_awesome_rounded,
                                          size: 14,
                                          color: Color(0xFF111317),
                                        ),
                                        SizedBox(width: 5),
                                        Text(
                                          '+ Ornamentai',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFF111317),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            // Fullscreen canvas / controls toggle (top-right)
                            Positioned(
                              right: 8,
                              top: 8,
                              child: Material(
                                color: const Color(0xD9181C22),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(9),
                                  side: const BorderSide(color: AppColors.border),
                                ),
                                child: InkWell(
                                  onTap: () {
                                    setState(() {
                                      _controlsExpanded = !_controlsExpanded;
                                    });
                                  },
                                  borderRadius: BorderRadius.circular(9),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 9,
                                      vertical: 6,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          _controlsExpanded
                                              ? Icons.fullscreen_rounded
                                              : Icons.tune_rounded,
                                          size: 14,
                                          color: AppColors.accent,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          _controlsExpanded
                                              ? 'Drobė'
                                              : 'Valdikliai',
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                            color: AppColors.textPrimary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),

            // 3. Greiti pažymėto ornamento mygtukai: Kopijuoti / Apversti / Ištrinti
            if (selectedOrnament != null) ...[
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.accent, width: 1.2),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          selectedOrnament.type.label,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppColors.accent,
                          ),
                        ),
                      ),
                      _OrnamentActionButton(
                        icon: Icons.copy_rounded,
                        label: 'Kopijuoti',
                        onTap: _duplicateSelectedOrnament,
                      ),
                      const SizedBox(width: 6),
                      _OrnamentActionButton(
                        icon: Icons.flip_rounded,
                        label: 'Apversti',
                        onTap: _flipSelectedOrnament,
                      ),
                      const SizedBox(width: 6),
                      _OrnamentActionButton(
                        icon: Icons.delete_outline_rounded,
                        label: 'Ištrinti',
                        destructive: true,
                        onTap: _deleteSelectedOrnament,
                      ),
                    ],
                  ),
                ),
              ),
            ],

            // 4. Matmenų ir strypų valdymas
            if (_controlsExpanded) ...[
              const SizedBox(height: 8),
              Flexible(
                flex: 10,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Rėmo viršaus forma',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            if (_config.topShape != TopShape.straight)
                              Text(
                                'Tempkite tašką (${(_config.effectiveArchOffsetMeters * 100).round()} cm)',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.accent,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            for (int i = 0; i < TopShape.values.length; i++) ...[
                              Expanded(
                                child: _ShapeOptionButton(
                                  label: TopShape.values[i].label,
                                  selected:
                                      _config.topShape == TopShape.values[i],
                                  onTap: () {
                                    setState(() {
                                      _config = _config.copyWith(
                                        topShape: TopShape.values[i],
                                      );
                                    });
                                  },
                                ),
                              ),
                              if (i < TopShape.values.length - 1)
                                const SizedBox(width: 6),
                            ],
                          ],
                        ),
                        const SizedBox(height: 10),

                        // Plotis (m)
                        _DimensionSliderRow(
                          label: _config.template.isSlidingGate
                              ? 'Pravažiavimo plotis (m)'
                              : 'Plotis (m)',
                          valueText: '${formatDecimal(_config.widthMeters)} m',
                          value: _config.widthMeters,
                          min: DesignConfig.minWidthMeters,
                          max: DesignConfig.maxWidthMeters,
                          divisions: 108,
                          onChanged: _updateWidth,
                          onDecrement: () =>
                              _updateWidth(_config.widthMeters - 0.1),
                          onIncrement: () =>
                              _updateWidth(_config.widthMeters + 0.1),
                          onValueTap: () => _openExactNumberDialog(
                            title: _config.template.isSlidingGate
                                ? 'Pravažiavimo plotis'
                                : 'Plotis',
                            unitLabel: 'm',
                            currentValue: _config.widthMeters,
                            minValue: DesignConfig.minWidthMeters,
                            maxValue: DesignConfig.maxWidthMeters,
                            onSubmitted: _updateWidth,
                          ),
                        ),

                        // Atsvaros uodega (tik stumdomiems vartams)
                        if (_config.template.isSlidingGate)
                          _DimensionSliderRow(
                            label: 'Atsvaros uodega (m)',
                            valueText:
                                '${formatDecimal(_config.tailLengthMeters)} m',
                            value: _config.tailLengthMeters,
                            min: DesignConfig.minTailLengthMeters,
                            max: DesignConfig.maxTailLengthMeters,
                            divisions: 44,
                            onChanged: _updateTailLength,
                            onDecrement: () => _updateTailLength(
                              _config.tailLengthMeters - 0.1,
                            ),
                            onIncrement: () => _updateTailLength(
                              _config.tailLengthMeters + 0.1,
                            ),
                            onValueTap: () => _openExactNumberDialog(
                              title: 'Atsvaros uodega',
                              unitLabel: 'm',
                              currentValue: _config.tailLengthMeters,
                              minValue: DesignConfig.minTailLengthMeters,
                              maxValue: DesignConfig.maxTailLengthMeters,
                              onSubmitted: _updateTailLength,
                            ),
                          ),

                        // Aukštis (m)
                        _DimensionSliderRow(
                          label: 'Aukštis (m)',
                          valueText: '${formatDecimal(_config.heightMeters)} m',
                          value: _config.heightMeters,
                          min: DesignConfig.minHeightMeters,
                          max: DesignConfig.maxHeightMeters,
                          divisions: 38,
                          onChanged: _updateHeight,
                          onDecrement: () =>
                              _updateHeight(_config.heightMeters - 0.1),
                          onIncrement: () =>
                              _updateHeight(_config.heightMeters + 0.1),
                          onValueTap: () => _openExactNumberDialog(
                            title: 'Aukštis',
                            unitLabel: 'm',
                            currentValue: _config.heightMeters,
                            minValue: DesignConfig.minHeightMeters,
                            maxValue: DesignConfig.maxHeightMeters,
                            onSubmitted: _updateHeight,
                          ),
                        ),

                        // Tarpas tarp strypų (cm)
                        _DimensionSliderRow(
                          label: 'Tarpas tarp strypų (cm)',
                          valueText:
                              '${formatCompactNumber(_config.barSpacingCm)} cm',
                          value: _config.barSpacingCm,
                          min: DesignConfig.minSpacingCm,
                          max: DesignConfig.maxSpacingCm,
                          divisions: 24,
                          onChanged: _updateSpacing,
                          onDecrement: () =>
                              _updateSpacing(_config.barSpacingCm - 1.0),
                          onIncrement: () =>
                              _updateSpacing(_config.barSpacingCm + 1.0),
                          onValueTap: () => _openExactNumberDialog(
                            title: 'Tarpas tarp strypų',
                            unitLabel: 'cm',
                            currentValue: _config.barSpacingCm,
                            minValue: DesignConfig.minSpacingCm,
                            maxValue: DesignConfig.maxSpacingCm,
                            onSubmitted: _updateSpacing,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],

            // 5. Atnaujinta gyva suvestinė apačioje + ryškus mygtukas „Į sąmatą“
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: Container(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.accentSoft, width: 1.4),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _SummaryMetric(
                            label: 'Rėmo vamzdis',
                            value:
                                '${formatDecimal(summary.frameLengthMeters)} m',
                          ),
                        ),
                        const _SummaryDivider(),
                        Expanded(
                          child: _SummaryMetric(
                            label: 'Strypai',
                            value: '${summary.verticalBarCount} vnt.',
                          ),
                        ),
                        const _SummaryDivider(),
                        Expanded(
                          child: _SummaryMetric(
                            label: 'Strypų ilgis',
                            value:
                                '${formatDecimal(summary.verticalBarsTotalLengthMeters)} m',
                          ),
                        ),
                        const _SummaryDivider(),
                        Expanded(
                          child: _SummaryMetric(
                            label: 'Ornamentai',
                            value: '${_ornaments.length} vnt.',
                            highlight: true,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 38,
                      child: FilledButton.icon(
                        onPressed: () => _transferToEstimate(summary),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          textStyle: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        icon: const Icon(Icons.calculate_rounded, size: 18),
                        label: const Text('Į sąmatą'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OrnamentCatalogSheet extends StatelessWidget {
  const _OrnamentCatalogSheet();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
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
              'Kalviški ornamentai',
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Pasirinkite ornamentą – jis bus įdėtas į brėžinio vidurį, kur galėsite jį perkelti, tempti ar pasukti.',
              style: TextStyle(
                fontSize: 12.5,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 14),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: OrnamentType.values.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 1.75,
              ),
              itemBuilder: (context, index) {
                final type = OrnamentType.values[index];
                return InkWell(
                  onTap: () => Navigator.of(context).pop(type),
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 46,
                          height: 46,
                          child: CustomPaint(
                            painter: OrnamentPreviewPainter(type: type),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            type.label,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _OrnamentActionButton extends StatelessWidget {
  const _OrnamentActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final fg = destructive ? const Color(0xFFF87171) : AppColors.textPrimary;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(9),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: destructive ? const Color(0x4DF87171) : AppColors.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: fg),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryDivider extends StatelessWidget {
  const _SummaryDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 28,
      color: AppColors.border,
    );
  }
}

class _TemplateChip extends StatelessWidget {
  const _TemplateChip({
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
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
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
              fontSize: 12.5,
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

class _ShapeOptionButton extends StatelessWidget {
  const _ShapeOptionButton({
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
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? AppColors.accentSoft : AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? AppColors.accent : AppColors.border,
            width: selected ? 1.3 : 1.0,
          ),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: selected ? AppColors.accent : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _DimensionSliderRow extends StatelessWidget {
  const _DimensionSliderRow({
    required this.label,
    required this.valueText,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
    required this.onDecrement,
    required this.onIncrement,
    required this.onValueTap,
  });

  final String label;
  final String valueText;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;
  final VoidCallback onValueTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
            _SmallStepButton(
              icon: Icons.remove_rounded,
              onTap: onDecrement,
            ),
            const SizedBox(width: 6),
            InkWell(
              onTap: onValueTap,
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.border),
                ),
                child: Text(
                  valueText,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.accent,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            _SmallStepButton(
              icon: Icons.add_rounded,
              onTap: onIncrement,
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 3.0,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7.5),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 15.0),
            activeTrackColor: AppColors.accent,
            inactiveTrackColor: AppColors.border,
            thumbColor: AppColors.accent,
          ),
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}

class _SmallStepButton extends StatelessWidget {
  const _SmallStepButton({
    required this.icon,
    required this.onTap,
  });

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(7),
      child: Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          color: AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: AppColors.border),
        ),
        child: Icon(
          icon,
          size: 16,
          color: AppColors.textPrimary,
        ),
      ),
    );
  }
}

class _SummaryMetric extends StatelessWidget {
  const _SummaryMetric({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  final String label;
  final String value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 10.5,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
            color: highlight ? AppColors.accent : AppColors.textPrimary,
          ),
        ),
      ],
    );
  }
}
