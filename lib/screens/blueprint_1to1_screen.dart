import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../models/cutting_plan.dart';
import '../models/estimate.dart';
import '../models/metal_item.dart';
import '../services/blueprint_1to1_service.dart';
import '../services/estimate_storage.dart';
import '../services/local_blueprint_processor.dart';
import '../services/metals_store.dart';
import '../services/project_media_service.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/app_version_badge.dart';

class Blueprint1To1Screen extends StatefulWidget {
  const Blueprint1To1Screen({
    super.key,
    required this.result,
    this.localBuffer,
    this.initialSensitivity = 0.55,
    this.backgroundHotspotsFuture,
  });

  final Blueprint1To1Result result;

  /// Non-null when opened via "Nemokamas vietinis Blueprint (0 €)" mode,
  /// enabling the real-time "Kontūrų ryškumas" slider.
  final LocalBlueprintBuffer? localBuffer;
  final double initialSensitivity;

  /// Optional silent background hotspot extraction (e.g. from free analysis AI).
  final Future<List<BlueprintHotspot>>? backgroundHotspotsFuture;

  @override
  State<Blueprint1To1Screen> createState() => _Blueprint1To1ScreenState();
}

class _Blueprint1To1ScreenState extends State<Blueprint1To1Screen> {
  final GlobalKey _repaintBoundaryKey = GlobalKey();
  final TransformationController _transformationController =
      TransformationController();
  final MetalsStore _metalsStore = MetalsStore.instance;
  final EstimateStorage _estimateStorage = EstimateStorage();

  bool _showHotspots = true;
  bool _rulerMode = false;
  bool _capturingForPdf = false;
  bool _isSavingPdfBlueprint = false;

  late Uint8List _currentBlueprintBytes;
  late List<BlueprintHotspot> _hotspots;
  late double _contourSensitivity;

  BlueprintHotspot? _selectedHotspot;

  // Active finger ruler measurement (normalized 0..1 inside the 1:1 blueprint rect)
  Offset? _draftStartNorm;
  Offset? _draftEndNorm;
  int? _draftDistanceMm;

  final List<PinnedBlueprintMeasurement> _pinnedMeasurements = [];

  @override
  void initState() {
    super.initState();
    _metalsStore.ensureLoaded();
    _currentBlueprintBytes = widget.result.blueprintImageBytes;
    _hotspots = List<BlueprintHotspot>.from(widget.result.hotspots);
    _contourSensitivity = widget.initialSensitivity.clamp(0.15, 1.0);

    final bgFuture = widget.backgroundHotspotsFuture;
    if (bgFuture != null) {
      bgFuture.then((loaded) {
        if (!mounted || loaded.isEmpty) {
          return;
        }
        setState(() {
          _hotspots = loaded;
        });
      }).catchError((_) {
        // Silent fallback: local blueprint always works cleanly offline
      });
    }
  }

  void _updateContourSensitivity(double nextValue) {
    final buffer = widget.localBuffer;
    if (buffer == null) {
      return;
    }
    final clamped = nextValue.clamp(0.15, 1.0);
    final updatedBytes = LocalBlueprintProcessor.renderFromBuffer(
      buffer,
      sensitivity: clamped,
    );
    setState(() {
      _contourSensitivity = clamped;
      _currentBlueprintBytes = updatedBytes;
    });
  }

  @override
  void dispose() {
    _transformationController.dispose();
    super.dispose();
  }

  Rect _computeBlueprintRect(Size canvasSize) {
    const double padLeft = 52.0;
    const double padRight = 24.0;
    const double padTop = 28.0;
    const double padBottom = 64.0;

    final availW = math.max(60.0, canvasSize.width - padLeft - padRight);
    final availH = math.max(60.0, canvasSize.height - padTop - padBottom);
    final aspect =
        widget.result.widthMeters / math.max(0.1, widget.result.heightMeters);

    double drawW = availW;
    double drawH = drawW / aspect;
    if (drawH > availH) {
      drawH = availH;
      drawW = drawH * aspect;
    }

    final left = padLeft + (availW - drawW) / 2.0;
    final top = padTop + (availH - drawH) / 2.0;
    return Rect.fromLTWH(left, top, drawW, drawH);
  }

  Offset _viewportToScene(Offset localPos) {
    final inv = Matrix4.inverted(_transformationController.value);
    return MatrixUtils.transformPoint(inv, localPos);
  }

  Offset _sceneToNormalized(Offset scenePt, Rect bpRect) {
    final u = ((scenePt.dx - bpRect.left) / bpRect.width).clamp(0.0, 1.0);
    final v = ((scenePt.dy - bpRect.top) / bpRect.height).clamp(0.0, 1.0);
    return Offset(u, v);
  }

  void _handlePointerDown(PointerDownEvent event, Size canvasSize) {
    final bpRect = _computeBlueprintRect(canvasSize);
    final scenePt = _viewportToScene(event.localPosition);

    if (_rulerMode) {
      final norm = _sceneToNormalized(scenePt, bpRect);
      setState(() {
        _selectedHotspot = null;
        _draftStartNorm = norm;
        _draftEndNorm = norm;
        _draftDistanceMm = 0;
      });
      return;
    }

    // Check interactive hotspots if visible
    if (_showHotspots) {
      final zoom =
          math.max(1.0, _transformationController.value.getMaxScaleOnAxis());
      final hitRadius = 26.0 / zoom;
      BlueprintHotspot? hit;
      double bestDist = hitRadius;
      for (final hs in _hotspots) {
        final px = Offset(
          bpRect.left + hs.relX * bpRect.width,
          bpRect.top + hs.relY * bpRect.height,
        );
        final d = (scenePt - px).distance;
        if (d <= bestDist) {
          bestDist = d;
          hit = hs;
        }
      }
      if (hit != null) {
        setState(() {
          _selectedHotspot = hit;
        });
        return;
      }
    }

    // Tapping empty space closes the hotspot card
    if (_selectedHotspot != null) {
      setState(() {
        _selectedHotspot = null;
      });
    }
  }

  void _handlePointerMove(PointerMoveEvent event, Size canvasSize) {
    if (!_rulerMode || _draftStartNorm == null) {
      return;
    }
    final bpRect = _computeBlueprintRect(canvasSize);
    final scenePt = _viewportToScene(event.localPosition);
    final endNorm = _sceneToNormalized(scenePt, bpRect);
    final distMm = Blueprint1To1Service.computeDistanceMm(
      x1: _draftStartNorm!.dx,
      y1: _draftStartNorm!.dy,
      x2: endNorm.dx,
      y2: endNorm.dy,
      widthMeters: widget.result.widthMeters,
      heightMeters: widget.result.heightMeters,
    );
    setState(() {
      _draftEndNorm = endNorm;
      _draftDistanceMm = distMm;
    });
  }

  void _pinDraftMeasurement() {
    final start = _draftStartNorm;
    final end = _draftEndNorm;
    final mm = _draftDistanceMm;
    if (start == null || end == null || mm == null || mm < 5) {
      return;
    }
    setState(() {
      _pinnedMeasurements.add(
        PinnedBlueprintMeasurement(
          id: 'pm_${DateTime.now().microsecondsSinceEpoch}',
          x1: start.dx,
          y1: start.dy,
          x2: end.dx,
          y2: end.dy,
          distanceMm: mm,
        ),
      );
      _draftStartNorm = null;
      _draftEndNorm = null;
      _draftDistanceMm = null;
    });
  }

  void _clearPinnedMeasurements() {
    setState(() {
      _pinnedMeasurements.clear();
      _draftStartNorm = null;
      _draftEndNorm = null;
      _draftDistanceMm = null;
    });
  }

  Future<void> _addLengthToCuttingPlan({
    required int lengthMm,
    required String defaultLabel,
  }) async {
    await _metalsStore.ensureLoaded();
    if (!mounted) {
      return;
    }
    final linearItems =
        _metalsStore.items.where((i) => i.unit == MetalUnit.meter).toList();
    if (linearItems.isEmpty) {
      return;
    }

    final picked = await showModalBottomSheet<
        ({MetalItem metal, int qty, String label})>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (context) => _AddMeasuredCutSheet(
        lengthMm: lengthMm,
        defaultLabel: defaultLabel,
        linearItems: linearItems,
      ),
    );

    if (picked == null || !mounted) {
      return;
    }

    final lengthMeters = (lengthMm / 1000.0 * 1000).round() / 1000.0;
    final newCut = CutPartSpec(
      id: 'ruler_${DateTime.now().microsecondsSinceEpoch}',
      metalId: picked.metal.id,
      metalName: picked.metal.name,
      lengthMeters: lengthMeters,
      quantity: picked.qty,
      label: picked.label,
      category: CutPartCategory.manual,
    );

    final estimates = await _estimateStorage.loadEstimates();
    Estimate target;
    if (estimates.isNotEmpty) {
      target = estimates.firstWhere(
        (e) => e.id == widget.result.linkedEstimateId,
        orElse: () => estimates.first,
      );
      final updatedCuts = List<CutPartSpec>.from(target.cutParts)..add(newCut);
      await _estimateStorage.upsertEstimate(
        target.copyWith(
          updatedAt: DateTime.now(),
          cutParts: updatedCuts,
        ),
      );
    } else {
      final now = DateTime.now();
      target = Estimate(
        id: 'est_${now.microsecondsSinceEpoch}',
        title:
            '${widget.result.title} (${formatCompactNumber(widget.result.widthMeters)} x ${formatCompactNumber(widget.result.heightMeters)} m)',
        createdAt: now,
        updatedAt: now,
        metals: [
          EstimateMetalLine(
            id: 'line_${now.microsecondsSinceEpoch}',
            metalId: picked.metal.id,
            metalName: picked.metal.name,
            metalUnit: MetalUnit.meter,
            weightPerUnit: picked.metal.weightPerUnit,
            pricePerUnit: _metalsStore.unitPriceOf(picked.metal),
            unit: QuantityUnit.meters,
            quantity: ((lengthMeters * picked.qty) * 100).round() / 100.0,
          ),
        ],
        cutParts: [newCut],
      );
      await _estimateStorage.upsertEstimate(target);
    }

    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Pridėta į pjovimo žiniaraštį („${target.title}“): ${formatDecimal(lengthMeters)} m × ${picked.qty} vnt. (${picked.metal.name}).',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _saveBlueprintForPdf() async {
    if (_isSavingPdfBlueprint) {
      return;
    }
    setState(() {
      _isSavingPdfBlueprint = true;
      _capturingForPdf = true;
      _selectedHotspot = null;
      _draftStartNorm = null;
      _draftEndNorm = null;
      _draftDistanceMm = null;
    });

    try {
      // Wait for clean frame without hotspot dots
      await WidgetsBinding.instance.endOfFrame;

      final boundary = _repaintBoundaryKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) {
        throw StateError('Nepavyko nuskaityti brėžinio drobės.');
      }
      final image = await boundary.toImage(pixelRatio: 2.4);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (byteData == null) {
        throw StateError('Nepavyko konvertuoti brėžinio į PNG.');
      }

      final pngBytes = byteData.buffer.asUint8List();
      final savedPath = await ProjectMediaService.recordBlueprint(pngBytes);
      final aiPath =
          await ProjectMediaService.recordAiDesign(widget.result.originalPhotoBytes);

      // Attach this 1:1 Blueprint directly to linked or latest Estimate so PDF Proposal picks it up automatically!
      final estimates = await _estimateStorage.loadEstimates();
      if (estimates.isNotEmpty) {
        final target = estimates.firstWhere(
          (e) => e.id == widget.result.linkedEstimateId,
          orElse: () => estimates.first,
        );
        await _estimateStorage.upsertEstimate(
          target.copyWith(
            blueprintImagePath: savedPath ?? target.blueprintImagePath,
            aiVisualizationPath: aiPath ?? target.aiVisualizationPath,
          ),
        );
      }

      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            '1:1 Blueprint brėžinys (su prisegtais matmenimis) išsaugotas PDF pasiūlymui klientui!',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Nepavyko išsaugoti brėžinio: $error'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _capturingForPdf = false;
          _isSavingPdfBlueprint = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasDraftMeasurement =
        _draftStartNorm != null && _draftEndNorm != null && (_draftDistanceMm ?? 0) >= 5;

    return Scaffold(
      appBar: AppBar(
        title: const Text('1:1 Blueprint brėžinys'),
        actions: [
          IconButton(
            onPressed: () {
              _transformationController.value = Matrix4.identity();
            },
            tooltip: 'Centruoti',
            icon: const Icon(Icons.center_focus_strong_outlined),
          ),
          const AppVersionBadge(),
        ],
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. Viršutinė įrankių juosta: Liniuotė, Akis (taškeliai), Išvalyti prisegtus matmenis
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                children: [
                  _BlueprintToolChip(
                    icon: Icons.straighten_rounded,
                    label: 'Liniuotė',
                    active: _rulerMode,
                    onTap: () {
                      setState(() {
                        _rulerMode = !_rulerMode;
                        _selectedHotspot = null;
                        if (!_rulerMode) {
                          _draftStartNorm = null;
                          _draftEndNorm = null;
                          _draftDistanceMm = null;
                        }
                      });
                    },
                  ),
                  const SizedBox(width: 8),
                  _BlueprintToolChip(
                    icon: _showHotspots
                        ? Icons.visibility_rounded
                        : Icons.visibility_off_outlined,
                    label: _showHotspots ? 'Taškai įjungti' : 'Taškai paslėpti',
                    active: _showHotspots,
                    onTap: () {
                      setState(() {
                        _showHotspots = !_showHotspots;
                        if (!_showHotspots) {
                          _selectedHotspot = null;
                        }
                      });
                    },
                  ),
                  if (_pinnedMeasurements.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    _BlueprintToolChip(
                      icon: Icons.layers_clear_outlined,
                      label: 'Išvalyti prisegtus matmenis',
                      destructive: true,
                      onTap: _clearPinnedMeasurements,
                    ),
                  ],
                ],
              ),
            ),

            // Compact real-time "Kontūrų ryškumas" slider for Local Offline Blueprint mode
            if (widget.localBuffer != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 2, 14, 6),
                child: Container(
                  height: 38,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.tune_rounded,
                        size: 16,
                        color: AppColors.accent,
                      ),
                      const SizedBox(width: 6),
                      const Text(
                        'Kontūrų ryškumas',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Expanded(
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 2.5,
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 6.5,
                            ),
                            overlayShape: const RoundSliderOverlayShape(
                              overlayRadius: 13.0,
                            ),
                            activeTrackColor: AppColors.accent,
                            inactiveTrackColor: AppColors.border,
                            thumbColor: AppColors.accent,
                          ),
                          child: Slider(
                            value: _contourSensitivity,
                            min: 0.15,
                            max: 1.0,
                            divisions: 17,
                            onChanged: _updateContourSensitivity,
                          ),
                        ),
                      ),
                      Text(
                        '${(_contourSensitivity * 100).round()}%',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.accent,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

            // Scale banner
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 2, 14, 6),
              child: Text(
                _rulerMode
                    ? 'Piršto liniuotė (1:1): perbraukite tarp bet kurių dviejų taškų matavimui milimetrais'
                    : 'Mastelis 1:1 (${widget.result.widthMm} mm × ${widget.result.heightMm} mm) · Palieskite taškelį detalės matmenims',
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
            ),

            // 2. Interaktyvus 1:1 Blueprint lapas
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF0D2B4E),
                      border: Border.all(
                        color: _rulerMode
                            ? AppColors.accent
                            : const Color(0xFF38BDF8),
                        width: 1.3,
                      ),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final canvasSize = Size(
                          constraints.maxWidth,
                          constraints.maxHeight,
                        );
                        final bpRect = _computeBlueprintRect(canvasSize);

                        return Listener(
                          behavior: HitTestBehavior.opaque,
                          onPointerDown: (e) =>
                              _handlePointerDown(e, canvasSize),
                          onPointerMove: (e) =>
                              _handlePointerMove(e, canvasSize),
                          child: InteractiveViewer(
                            transformationController: _transformationController,
                            panEnabled: !_rulerMode,
                            scaleEnabled: !_rulerMode,
                            minScale: 0.8,
                            maxScale: 5.0,
                            child: RepaintBoundary(
                              key: _repaintBoundaryKey,
                              child: Stack(
                                children: [
                                  // Background grid + blueprint frame
                                  Positioned.fill(
                                    child: CustomPaint(
                                      painter: _BlueprintSheetBackgroundPainter(),
                                    ),
                                  ),
                                  // 1:1 CAD Blueprint image placed inside exact aspect rect
                                  Positioned.fromRect(
                                    rect: bpRect,
                                    child: Image.memory(
                                      _currentBlueprintBytes,
                                      gaplessPlayback: true,
                                      fit: BoxFit.fill,
                                      filterQuality: FilterQuality.medium,
                                    ),
                                  ),
                                  // Outer dimensions, pinned measurements, live ruler, hotspots & stamp
                                  Positioned.fill(
                                    child: CustomPaint(
                                      painter: _BlueprintOverlayPainter(
                                        bpRect: bpRect,
                                        widthMm: widget.result.widthMm,
                                        heightMm: widget.result.heightMm,
                                        title: widget.result.title,
                                        hotspots: _hotspots,
                                        showHotspots:
                                            _showHotspots && !_capturingForPdf,
                                        selectedHotspotId: _selectedHotspot?.id,
                                        pinnedMeasurements: _pinnedMeasurements,
                                        draftStartNorm: _capturingForPdf
                                            ? null
                                            : _draftStartNorm,
                                        draftEndNorm: _capturingForPdf
                                            ? null
                                            : _draftEndNorm,
                                        draftDistanceMm: _capturingForPdf
                                            ? null
                                            : _draftDistanceMm,
                                      ),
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
                ),
              ),
            ),

            // 3a. Informacinė kortelė palietus taškelį
            if (_selectedHotspot != null) ...[
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.accent, width: 1.3),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.info_outline_rounded,
                        color: AppColors.accent,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _selectedHotspot!.formattedSummary,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Tikslus matmuo: ${formatDecimal(_selectedHotspot!.dimensionMm / 1000.0)} m',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: () => _addLengthToCuttingPlan(
                          lengthMm: _selectedHotspot!.dimensionMm,
                          defaultLabel: _selectedHotspot!.name,
                        ),
                        child: const Text('+ Į pjovimą'),
                      ),
                    ],
                  ),
                ),
              ),
            ],

            // 3b. Piršto liniuotės veiksmų juosta (atleidus pirštą)
            if (hasDraftMeasurement) ...[
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: const Color(0xFF38BDF8),
                      width: 1.3,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Išmatuotas atstumas: $_draftDistanceMm mm (${formatDecimal(_draftDistanceMm! / 1000.0)} m)',
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF7DD3FC),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _pinDraftMeasurement,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFF7DD3FC),
                                side: const BorderSide(
                                  color: Color(0xFF38BDF8),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 10,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(11),
                                ),
                              ),
                              icon: const Icon(Icons.push_pin_outlined, size: 16),
                              label: const Text(
                                'Prisegti ant brėžinio',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () => _addLengthToCuttingPlan(
                                lengthMm: _draftDistanceMm!,
                                defaultLabel: 'Liniuotės matmuo',
                              ),
                              style: FilledButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 10,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(11),
                                ),
                              ),
                              icon: const Icon(Icons.content_cut_rounded, size: 16),
                              label: const Text(
                                '+ Į pjovimo žiniaraštį',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],

            // 4. Apatinis mygtukas: Išsaugoti brėžinį PDF pasiūlymui
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              child: FilledButton.icon(
                onPressed: _isSavingPdfBlueprint ? null : _saveBlueprintForPdf,
                icon: _isSavingPdfBlueprint
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: Color(0xFF111317),
                        ),
                      )
                    : const Icon(Icons.picture_as_pdf_rounded, size: 19),
                label: Text(
                  _isSavingPdfBlueprint
                      ? 'Saugomas 1:1 brėžinys...'
                      : 'Išsaugoti brėžinį PDF pasiūlymui',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BlueprintSheetBackgroundPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF0D2B4E),
    );

    const double minorStep = 11.0;
    const int majorEvery = 5;
    final minorPaint = Paint()
      ..color = const Color(0xFF143861)
      ..strokeWidth = 0.65;
    final majorPaint = Paint()
      ..color = const Color(0xFF1E4C7D)
      ..strokeWidth = 1.05;

    final cols = (size.width / minorStep).ceil();
    for (int i = 0; i <= cols; i++) {
      final x = i * minorStep;
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        i % majorEvery == 0 ? majorPaint : minorPaint,
      );
    }

    final rows = (size.height / minorStep).ceil();
    for (int j = 0; j <= rows; j++) {
      final y = j * minorStep;
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        j % majorEvery == 0 ? majorPaint : minorPaint,
      );
    }

    canvas.drawRect(
      Rect.fromLTWH(5, 5, size.width - 10, size.height - 10),
      Paint()
        ..color = const Color(0x997DD3FC)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _BlueprintOverlayPainter extends CustomPainter {
  const _BlueprintOverlayPainter({
    required this.bpRect,
    required this.widthMm,
    required this.heightMm,
    required this.title,
    required this.hotspots,
    required this.showHotspots,
    required this.selectedHotspotId,
    required this.pinnedMeasurements,
    required this.draftStartNorm,
    required this.draftEndNorm,
    required this.draftDistanceMm,
  });

  final Rect bpRect;
  final int widthMm;
  final int heightMm;
  final String title;
  final List<BlueprintHotspot> hotspots;
  final bool showHotspots;
  final String? selectedHotspotId;
  final List<PinnedBlueprintMeasurement> pinnedMeasurements;
  final Offset? draftStartNorm;
  final Offset? draftEndNorm;
  final int? draftDistanceMm;

  static const Color _cyan = Color(0xFF7DD3FC);
  static const Color _white = Color(0xFFF0F9FF);

  @override
  void paint(Canvas canvas, Size size) {
    // 1. Subtle border around 1:1 gate rect
    canvas.drawRect(
      bpRect,
      Paint()
        ..color = const Color(0x4D7DD3FC)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    // 2. Outer overall dimensions (width bottom, height left)
    _drawOuterDimensions(canvas);

    // 3. Pinned ruler measurements (preserved in PDF!)
    for (final m in pinnedMeasurements) {
      final p1 = Offset(
        bpRect.left + m.x1 * bpRect.width,
        bpRect.top + m.y1 * bpRect.height,
      );
      final p2 = Offset(
        bpRect.left + m.x2 * bpRect.width,
        bpRect.top + m.y2 * bpRect.height,
      );
      _drawRulerLine(canvas, p1, p2, '${m.distanceMm} mm', _cyan);
    }

    // 4. Live draft ruler measurement while dragging
    if (draftStartNorm != null &&
        draftEndNorm != null &&
        draftDistanceMm != null) {
      final p1 = Offset(
        bpRect.left + draftStartNorm!.dx * bpRect.width,
        bpRect.top + draftStartNorm!.dy * bpRect.height,
      );
      final p2 = Offset(
        bpRect.left + draftEndNorm!.dx * bpRect.width,
        bpRect.top + draftEndNorm!.dy * bpRect.height,
      );
      _drawRulerLine(canvas, p1, p2, '$draftDistanceMm mm', AppColors.accent);
    }

    // 5. Subtle translucent interactive hotspots (hidden when capturing PDF or toggled off)
    if (showHotspots) {
      for (final hs in hotspots) {
        final pt = Offset(
          bpRect.left + hs.relX * bpRect.width,
          bpRect.top + hs.relY * bpRect.height,
        );
        final isSel = hs.id == selectedHotspotId;
        canvas.drawCircle(
          pt,
          isSel ? 13.0 : 9.0,
          Paint()
            ..color = isSel
                ? const Color(0x66F59E0B)
                : const Color(0x407DD3FC),
        );
        canvas.drawCircle(
          pt,
          isSel ? 6.5 : 4.8,
          Paint()
            ..color = isSel
                ? AppColors.accent
                : const Color(0xCCF0F9FF),
        );
        canvas.drawCircle(
          pt,
          isSel ? 6.5 : 4.8,
          Paint()
            ..color = const Color(0xFF0D2B4E)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
      }
    }

    // 6. Small technical stamp bottom-right
    _drawStamp(canvas, size);
  }

  void _drawOuterDimensions(Canvas canvas) {
    final linePaint = Paint()
      ..color = _cyan
      ..strokeWidth = 1.2;
    final extPaint = Paint()
      ..color = const Color(0x807DD3FC)
      ..strokeWidth = 0.85;

    // Bottom width arrow
    final dimY = bpRect.bottom + 20.0;
    canvas.drawLine(
      Offset(bpRect.left, bpRect.bottom + 3),
      Offset(bpRect.left, dimY + 5),
      extPaint,
    );
    canvas.drawLine(
      Offset(bpRect.right, bpRect.bottom + 3),
      Offset(bpRect.right, dimY + 5),
      extPaint,
    );
    _drawArrowLine(
      canvas,
      Offset(bpRect.left, dimY),
      Offset(bpRect.right, dimY),
      linePaint,
    );
    _drawPillLabel(
      canvas,
      '$widthMm mm',
      Offset((bpRect.left + bpRect.right) / 2.0, dimY + 13),
      _white,
    );

    // Left height arrow
    final dimX = bpRect.left - 22.0;
    canvas.drawLine(
      Offset(bpRect.left - 3, bpRect.top),
      Offset(dimX - 5, bpRect.top),
      extPaint,
    );
    canvas.drawLine(
      Offset(bpRect.left - 3, bpRect.bottom),
      Offset(dimX - 5, bpRect.bottom),
      extPaint,
    );
    _drawArrowLine(
      canvas,
      Offset(dimX, bpRect.bottom),
      Offset(dimX, bpRect.top),
      linePaint,
    );
    _drawRotatedLabel(
      canvas,
      '$heightMm mm',
      Offset(dimX - 13, (bpRect.top + bpRect.bottom) / 2.0),
      _white,
    );
  }

  void _drawRulerLine(
    Canvas canvas,
    Offset p1,
    Offset p2,
    String text,
    Color color,
  ) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.9
      ..strokeCap = StrokeCap.round;

    _drawArrowLine(canvas, p1, p2, paint);
    canvas.drawCircle(p1, 3.6, Paint()..color = color);
    canvas.drawCircle(p2, 3.6, Paint()..color = color);

    final mid = Offset((p1.dx + p2.dx) / 2.0, (p1.dy + p2.dy) / 2.0 - 14.0);
    _drawPillLabel(canvas, text, mid, color);
  }

  void _drawArrowLine(Canvas canvas, Offset start, Offset end, Paint paint) {
    canvas.drawLine(start, end, paint);
    final dx = end.dx - start.dx;
    final dy = end.dy - start.dy;
    final len = math.sqrt(dx * dx + dy * dy);
    if (len < 10) {
      return;
    }
    final ux = dx / len;
    final uy = dy / len;
    const arrowLen = 6.5;
    const arrowHalfW = 3.2;

    void head(Offset tip, double dirX, double dirY) {
      final base = Offset(tip.dx - dirX * arrowLen, tip.dy - dirY * arrowLen);
      final px = -dirY * arrowHalfW;
      final py = dirX * arrowHalfW;
      final path = Path()
        ..moveTo(tip.dx, tip.dy)
        ..lineTo(base.dx + px, base.dy + py)
        ..lineTo(base.dx - px, base.dy - py)
        ..close();
      canvas.drawPath(
        path,
        Paint()
          ..color = paint.color
          ..style = PaintingStyle.fill,
      );
    }

    head(end, ux, uy);
    head(start, -ux, -uy);
  }

  void _drawPillLabel(
    Canvas canvas,
    String text,
    Offset center,
    Color textColor,
  ) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: textColor,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final rect = Rect.fromCenter(
      center: center,
      width: tp.width + 10,
      height: tp.height + 4,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(5)),
      Paint()..color = const Color(0xEB0A223E),
    );
    tp.paint(
      canvas,
      Offset(center.dx - tp.width / 2, center.dy - tp.height / 2),
    );
  }

  void _drawRotatedLabel(
    Canvas canvas,
    String text,
    Offset center,
    Color textColor,
  ) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: textColor,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-math.pi / 2);
    final rect = Rect.fromCenter(
      center: Offset.zero,
      width: tp.width + 10,
      height: tp.height + 4,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(5)),
      Paint()..color = const Color(0xEB0A223E),
    );
    tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
    canvas.restore();
  }

  void _drawStamp(Canvas canvas, Size size) {
    const w = 152.0;
    const h = 36.0;
    if (size.width < w + 30 || size.height < h + 30) {
      return;
    }
    final rect = Rect.fromLTWH(size.width - w - 10, size.height - h - 10, w, h);
    canvas.drawRect(rect, Paint()..color = const Color(0xE60A223E));
    canvas.drawRect(
      rect,
      Paint()
        ..color = const Color(0xB37DD3FC)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
    final now = DateTime.now();
    final d =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

    void paintLine(String txt, Offset pos, Color col, double sz) {
      final tp = TextPainter(
        text: TextSpan(
          text: txt,
          style: TextStyle(
            color: col,
            fontSize: sz,
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: w - 10);
      tp.paint(canvas, pos);
    }

    paintLine(
      '1:1 CAD · $widthMm × $heightMm mm',
      Offset(rect.left + 6, rect.top + 5),
      _cyan,
      8.5,
    );
    paintLine(
      '$title · $d',
      Offset(rect.left + 6, rect.top + 19),
      _white,
      8.0,
    );
  }

  @override
  bool shouldRepaint(covariant _BlueprintOverlayPainter oldDelegate) => true;
}

class _BlueprintToolChip extends StatelessWidget {
  const _BlueprintToolChip({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final bg = destructive
        ? const Color(0x26F87171)
        : (active ? AppColors.accent : AppColors.surface);
    final fg = destructive
        ? const Color(0xFFFCA5A5)
        : (active ? const Color(0xFF111317) : AppColors.textPrimary);
    final borderCol = destructive
        ? const Color(0x66F87171)
        : (active ? AppColors.accent : AppColors.border);

    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: borderCol),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: fg),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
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

class _AddMeasuredCutSheet extends StatefulWidget {
  const _AddMeasuredCutSheet({
    required this.lengthMm,
    required this.defaultLabel,
    required this.linearItems,
  });

  final int lengthMm;
  final String defaultLabel;
  final List<MetalItem> linearItems;

  @override
  State<_AddMeasuredCutSheet> createState() => _AddMeasuredCutSheetState();
}

class _AddMeasuredCutSheetState extends State<_AddMeasuredCutSheet> {
  late MetalItem _selectedMetal;
  late final TextEditingController _qtyController;
  late final TextEditingController _labelController;

  @override
  void initState() {
    super.initState();
    _selectedMetal = widget.linearItems.firstWhere(
      (i) => i.id == 'solid_bar_12x12',
      orElse: () => widget.linearItems.first,
    );
    _qtyController = TextEditingController(text: '1');
    _labelController = TextEditingController(text: widget.defaultLabel);
  }

  @override
  void dispose() {
    _qtyController.dispose();
    _labelController.dispose();
    super.dispose();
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
            Text(
              'Pridėti į pjovimo žiniaraštį (${widget.lengthMm} mm)',
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _selectedMetal.id,
              dropdownColor: AppColors.surfaceElevated,
              decoration: const InputDecoration(labelText: 'Metalo profilis'),
              items: [
                for (final item in widget.linearItems)
                  DropdownMenuItem(
                    value: item.id,
                    child: Text(item.name, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (id) {
                if (id == null) return;
                setState(() {
                  _selectedMetal = widget.linearItems.firstWhere(
                    (i) => i.id == id,
                    orElse: () => _selectedMetal,
                  );
                });
              },
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _qtyController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Kiekis (vnt.)'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _labelController,
                    decoration: const InputDecoration(labelText: 'Pavadinimas'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: () {
                final qty = int.tryParse(_qtyController.text.trim()) ?? 1;
                if (qty <= 0) return;
                Navigator.of(context).pop((
                  metal: _selectedMetal,
                  qty: qty,
                  label: _labelController.text.trim().isNotEmpty
                      ? _labelController.text.trim()
                      : widget.defaultLabel,
                ));
              },
              icon: const Icon(Icons.check_rounded),
              label: const Text('Pridėti atkarpą'),
            ),
          ],
        ),
      ),
    );
  }
}
