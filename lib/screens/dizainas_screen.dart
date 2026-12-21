import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models/design_config.dart';
import '../models/metal_item.dart';
import '../models/ornament.dart';
import '../models/placed_metal.dart';
import '../services/design_2d_handoff.dart';
import '../services/estimate_storage.dart';
import '../services/image_generation_service.dart';
import '../services/metals_store.dart';
import '../services/project_media_service.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../utils/responsive.dart';
import '../widgets/app_settings_button.dart';
import '../widgets/app_tools_button.dart';
import '../widgets/app_version_badge.dart';
import '../widgets/design_canvas_painter.dart';
import '../widgets/design_to_estimate_sheet.dart';
import '../widgets/ornament_painter.dart';
import 'samata_editor_screen.dart';

enum _CanvasDragMode {
  none,
  archHandle,
  topControlPoint,
  pendingTopRailBend,
  dragUnderArchStrip,
  moveOrnament,
  resizeCorner,
  resizeWidth,
  resizeHeight,
  rotateOrnament,
  moveMetal,
  dragMetalStart,
  dragMetalEnd,
  bendMetal,
}

class DizainasScreen extends StatefulWidget {
  const DizainasScreen({super.key});

  @override
  State<DizainasScreen> createState() => _DizainasScreenState();
}

class _DizainasScreenState extends State<DizainasScreen> {
  final TransformationController _transformationController =
      TransformationController();
  final MetalsStore _metalsStore = MetalsStore.instance;
  final ImagePicker _imagePicker = ImagePicker();

  DesignConfig _config = const DesignConfig();
  final List<PlacedMetal> _placedMetals = [];
  final List<PlacedOrnament> _ornaments = [];

  DesignCanvasViewMode _viewMode = DesignCanvasViewMode.workshop;
  ui.Image? _tracingImage;
  Uint8List? _tracingImageBytes;
  bool _showTracingImage = true;
  double _tracingOpacity = 0.42;

  // Imported 1:1 B&W 2D CAD technical drawing transferred from DI Foto / DI Dizaineris
  Uint8List? _importedCadBytes;
  Uint8List? _importedCadPhotoBytes;
  String? _importedCadTitle;
  bool _showImportedCadView = false;

  String? _selectedMetalId;
  String? _selectedOrnamentId;
  SelectedTemplatePart? _selectedTemplatePart;
  int? _selectedBarIndex;
  String? _activeTopControlPointId;

  // Template metal assignments (used for info card + pre-filled in "Į sąmatą")
  String _templateFrameMetalId = 'pipe_60x40x2';
  String _templateBarMetalId = 'solid_bar_12x12';
  String _templateRailMetalId = 'c_rail_70x70x4';
  String _underArchStripMetalId = 'flat_40x4';

  bool _controlsExpanded = true;

  // Interactive gesture tracking
  final Set<int> _activePointers = {};
  _CanvasDragMode _dragMode = _CanvasDragMode.none;
  Offset? _lastScenePoint;
  Offset? _pointerDownLocalPos;
  bool _pointerHitInteractive = false;
  bool _isSnappedAxis = false;

  // Top-rail freeform double-tap & long-press tracking
  double? _pendingTopRailT;
  DateTime? _lastTopRailTapTime;
  Offset? _lastTopRailTapScenePt;
  Timer? _longPressTimer;

  @override
  void initState() {
    super.initState();
    _metalsStore.ensureLoaded();
    Design2DHandoff.pendingPayload.addListener(_onDesignHandoff);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _onDesignHandoff();
      }
    });
  }

  @override
  void dispose() {
    Design2DHandoff.pendingPayload.removeListener(_onDesignHandoff);
    _tracingImage?.dispose();
    _longPressTimer?.cancel();
    _transformationController.dispose();
    super.dispose();
  }

  void _onDesignHandoff() {
    final payload = Design2DHandoff.consume();
    if (payload == null || !mounted) {
      return;
    }

    if (payload.isCadBlueprint) {
      setState(() {
        _config = payload.config;
        _importedCadBytes = payload.tracingImageBytes;
        _importedCadPhotoBytes = payload.originalPhotoBytes;
        _importedCadTitle = (payload.sourceLabel ?? '').trim().isNotEmpty
            ? payload.sourceLabel!.trim()
            : payload.config.template.label;
        _showImportedCadView = true;
        _clearSelection();
      });
      _resetView();
      unawaited(ProjectMediaService.recordBlueprint(payload.tracingImageBytes));
      if (payload.originalPhotoBytes != null) {
        unawaited(
          ProjectMediaService.recordAiDesign(payload.originalPhotoBytes!),
        );
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            '2D CAD techninis brėžinys perkeltas į Dizaino skyrių ir paruoštas PDF pasiūlymui.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() {
      _config = payload.config;
      _ornaments
        ..clear()
        ..addAll(payload.ornaments);
      _viewMode = payload.viewMode;
      _tracingOpacity = payload.tracingOpacity;
      _showImportedCadView = false;
      _clearSelection();
    });
    _resetView();
    unawaited(_decodeAndSetTracingImage(payload.tracingImageBytes));
  }

  void _clearImportedCad() {
    setState(() {
      _importedCadBytes = null;
      _importedCadPhotoBytes = null;
      _importedCadTitle = null;
      _showImportedCadView = false;
    });
    _resetView();
  }

  Future<void> _decodeAndSetTracingImage(Uint8List bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      codec.dispose();
      if (!mounted) {
        frame.image.dispose();
        return;
      }
      final previous = _tracingImage;
      setState(() {
        _tracingImage = frame.image;
        _tracingImageBytes = bytes;
        _showTracingImage = true;
      });
      previous?.dispose();
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Nepavyko užkrauti kalkės nuotraukos: $error'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _pickTracingImageFromGallery() async {
    try {
      final picked = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 80,
      );
      if (picked == null) {
        return;
      }
      final rawBytes = await picked.readAsBytes();
      final prepared = ImageGenerationService.prepareYardPhotoJpeg(rawBytes);
      if (!mounted) {
        return;
      }
      setState(() {
        _viewMode = DesignCanvasViewMode.workshop;
      });
      await _decodeAndSetTracingImage(prepared);
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Nepavyko įkelti kalkės iš galerijos: $error'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _clearTracingImage() {
    final previous = _tracingImage;
    setState(() {
      _tracingImage = null;
      _tracingImageBytes = null;
      _showTracingImage = false;
    });
    previous?.dispose();
  }

  void _cancelLongPressTimer() {
    _longPressTimer?.cancel();
    _longPressTimer = null;
  }

  void _resetView() {
    _transformationController.value = Matrix4.identity();
  }

  /// Smooth cursor-centered mouse wheel zoom for Desktop / Web CAD drafting.
  void _handleCanvasPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || _dragMode != _CanvasDragMode.none) {
      return;
    }
    final zoomDelta = event.scrollDelta.dy > 0 ? 0.90 : 1.11;
    final current = _transformationController.value;
    final currentScale = current.getMaxScaleOnAxis();
    final targetScale = (currentScale * zoomDelta).clamp(0.6, 5.0);
    final factor = targetScale / currentScale;
    if ((factor - 1.0).abs() < 1e-4) {
      return;
    }
    final focal = event.localPosition;
    final tx = current.storage[12];
    final ty = current.storage[13];
    final nextTx = focal.dx - (focal.dx - tx) * factor;
    final nextTy = focal.dy - (focal.dy - ty) * factor;
    final next = Matrix4.identity();
    next.storage[0] = targetScale;
    next.storage[5] = targetScale;
    next.storage[12] = nextTx;
    next.storage[13] = nextTy;
    _transformationController.value = next;
  }

  void _clearSelection() {
    _selectedMetalId = null;
    _selectedOrnamentId = null;
    _selectedTemplatePart = null;
    _selectedBarIndex = null;
    _activeTopControlPointId = null;
    _isSnappedAxis = false;
  }

  void _selectTemplate(DesignTemplate template) {
    setState(() {
      _config = _config.selectTemplate(template);
      _showImportedCadView = false;
      _selectedTemplatePart = null;
      _selectedBarIndex = null;
      _activeTopControlPointId = null;
    });
    _resetView();
  }

  void _straightenTopRail() {
    setState(() {
      _config = _config.straightenTop();
      _activeTopControlPointId = null;
    });
  }

  void _addOrSelectUnderArchStrip() {
    setState(() {
      if (!_config.hasUnderArchStrip) {
        _config = _config.copyWith(
          hasUnderArchStrip: true,
          underArchOffsetMeters: 0.18,
        );
      }
      _clearSelection();
      _selectedTemplatePart = SelectedTemplatePart.underArchStrip;
    });
  }

  void _removeUnderArchStrip() {
    setState(() {
      _config = _config.copyWith(hasUnderArchStrip: false);
      if (_selectedTemplatePart == SelectedTemplatePart.underArchStrip) {
        _selectedTemplatePart = null;
      }
    });
  }

  void _updateWidth(double value) {
    final clamped = value.clamp(
      DesignConfig.minWidthMeters,
      DesignConfig.maxWidthMeters,
    );
    final rounded = (clamped * 100).round() / 100.0;
    setState(() {
      if (_config.template.isSlidingGate) {
        final suggestedTail =
            ((rounded * 0.40) * 10).round().toDouble() / 10.0;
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

  PlacedMetal? get _selectedMetal {
    final id = _selectedMetalId;
    if (id == null) {
      return null;
    }
    for (final m in _placedMetals) {
      if (m.id == id) {
        return m;
      }
    }
    return null;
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

  double get _placedMetalsTotalLength =>
      _placedMetals.fold<double>(0.0, (sum, m) => sum + m.lengthMeters);

  String _resolveMetalName(String metalId, String fallback) {
    return _metalsStore.findById(metalId)?.name ?? fallback;
  }

  // --- Placed Metal Actions ---

  void _addPlacedMetal(MetalItem item) {
    final cx = _config.widthMeters / 2.0;
    final offsetStep = (_placedMetals.length % 5) * 0.12;
    final cy = (_config.heightMeters / 2.0) + offsetStep - 0.12;
    const defaultLength = 1.0;

    final placed = PlacedMetal(
      id: 'pm_${DateTime.now().microsecondsSinceEpoch}',
      metalId: item.id,
      metalName: item.name,
      x1Meters: cx - defaultLength / 2.0,
      y1Meters: cy,
      x2Meters: cx + defaultLength / 2.0,
      y2Meters: cy,
    );

    setState(() {
      _placedMetals.add(placed);
      _clearSelection();
      _selectedMetalId = placed.id;
    });
  }

  void _replaceSelectedMetal(PlacedMetal updated) {
    final idx = _placedMetals.indexWhere((m) => m.id == updated.id);
    if (idx < 0) {
      return;
    }
    setState(() {
      _placedMetals[idx] = updated;
    });
  }

  void _straightenSelectedMetal() {
    final selected = _selectedMetal;
    if (selected == null) {
      return;
    }
    _replaceSelectedMetal(selected.copyWith(bendOffsetMeters: 0.0));
  }

  void _duplicateSelectedMetal() {
    final selected = _selectedMetal;
    if (selected == null) {
      return;
    }
    final copy = selected.copyWith(
      id: 'pm_${DateTime.now().microsecondsSinceEpoch}',
      x1Meters: selected.x1Meters + 0.14,
      y1Meters: selected.y1Meters + 0.14,
      x2Meters: selected.x2Meters + 0.14,
      y2Meters: selected.y2Meters + 0.14,
    );
    setState(() {
      _placedMetals.add(copy);
      _selectedMetalId = copy.id;
    });
  }

  void _deleteSelectedMetal() {
    final id = _selectedMetalId;
    if (id == null) {
      return;
    }
    setState(() {
      _placedMetals.removeWhere((m) => m.id == id);
      _selectedMetalId = null;
      _dragMode = _CanvasDragMode.none;
      _isSnappedAxis = false;
    });
  }

  Future<void> _openLinearMetalCatalog({
    required String title,
    String? currentMetalId,
    required ValueChanged<MetalItem> onPicked,
  }) async {
    await _metalsStore.ensureLoaded();
    if (!mounted) {
      return;
    }

    final linearItems = _metalsStore.items
        .where((item) => item.unit == MetalUnit.meter)
        .toList();

    if (linearItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Metalų kataloge nerasta metrais matuojamų metalų.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final picked = await showModalBottomSheet<MetalItem>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => _LinearMetalPickerSheet(
        title: title,
        items: linearItems,
        selectedId: currentMetalId,
        store: _metalsStore,
      ),
    );

    if (picked != null && mounted) {
      onPicked(picked);
    }
  }

  Future<void> _openAddMetalSheet() {
    return _openLinearMetalCatalog(
      title: 'Pridėti metalą ant drobės',
      onPicked: _addPlacedMetal,
    );
  }

  Future<void> _changeSelectedPlacedMetal() async {
    final selected = _selectedMetal;
    if (selected == null) {
      return;
    }
    await _openLinearMetalCatalog(
      title: 'Keisti detalės metalą',
      currentMetalId: selected.metalId,
      onPicked: (item) {
        _replaceSelectedMetal(
          selected.copyWith(metalId: item.id, metalName: item.name),
        );
      },
    );
  }

  Future<void> _changeSelectedTemplatePartMetal() async {
    final part = _selectedTemplatePart;
    if (part == null) {
      return;
    }
    final (title, currentId) = switch (part) {
      SelectedTemplatePart.frame => (
          'Keisti rėmo metalą',
          _templateFrameMetalId,
        ),
      SelectedTemplatePart.verticalBar => (
          'Keisti strypų metalą',
          _templateBarMetalId,
        ),
      SelectedTemplatePart.cantileverRail => (
          'Keisti gembinio bėgio profilį',
          _templateRailMetalId,
        ),
      SelectedTemplatePart.underArchStrip => (
          'Keisti juostos po arka metalą',
          _underArchStripMetalId,
        ),
    };

    await _openLinearMetalCatalog(
      title: title,
      currentMetalId: currentId,
      onPicked: (item) {
        setState(() {
          switch (part) {
            case SelectedTemplatePart.frame:
              _templateFrameMetalId = item.id;
            case SelectedTemplatePart.verticalBar:
              _templateBarMetalId = item.id;
            case SelectedTemplatePart.cantileverRail:
              _templateRailMetalId = item.id;
            case SelectedTemplatePart.underArchStrip:
              _underArchStripMetalId = item.id;
          }
        });
      },
    );
  }

  Future<void> _enterExactMetalLength() async {
    final selected = _selectedMetal;
    if (selected == null) {
      return;
    }

    final result = await showDialog<double>(
      context: context,
      builder: (context) => _ExactNumberDialog(
        title: 'Įvesti tikslų ilgį',
        fieldLabel: 'Ilgis (m)',
        hintText: 'pvz., 1,455',
        helperText: 'Nuo 0,05 m iki 12,0 m (galima iki milimetro)',
        unitLabel: 'm',
        initialText: formatDecimal(selected.lengthMeters, decimals: 3)
            .replaceFirst(RegExp(r'0+$'), '')
            .replaceFirst(RegExp(r',$'), ''),
        minValue: PlacedMetal.minLengthMeters,
        maxValue: PlacedMetal.maxLengthMeters,
      ),
    );

    if (result != null && mounted) {
      final latest = _selectedMetal;
      if (latest != null) {
        _replaceSelectedMetal(latest.withExactLength(result));
      }
    }
  }

  // --- Ornament Actions ---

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
      _clearSelection();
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
    if (_config.template.isBlankSheet &&
        _placedMetals.isEmpty &&
        _ornaments.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Tuščiame lape pirmiausia pridėkite bent vieną metalą arba ornamentą.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final created = await showDesignToEstimateSheet(
      context: context,
      config: _config,
      summary: summary,
      ornaments: _ornaments,
      placedMetals: _placedMetals,
      initialFrameMetalId: _templateFrameMetalId,
      initialBarMetalId: _templateBarMetalId,
      initialRailMetalId: _templateRailMetalId,
      initialUnderArchStripMetalId: _underArchStripMetalId,
    );

    if (created == null || !mounted) {
      return;
    }

    final initialEstimate = created.copyWith(
      aiVisualizationPath: ProjectMediaService.latestAiDesignPath,
      imageBase64: ProjectMediaService.encodeImageToBase64Jpeg(
        ProjectMediaService.latestAiDesignBytes,
      ),
    );

    await EstimateStorage().upsertEstimate(initialEstimate);
    if (!mounted) {
      return;
    }

    // Capture crisp 2D Blueprint PNG (preserving imported 1:1 B&W 2D CAD if active)
    // asynchronously so navigating to SamataEditorScreen is instant with zero frame jank.
    final configSnapshot = _config;
    final placedSnapshot = List<PlacedMetal>.from(_placedMetals);
    final ornamentsSnapshot = List<PlacedOrnament>.from(_ornaments);
    final tracingSnapshot = _tracingImageBytes;
    final importedCadSnapshot = _showImportedCadView ? _importedCadBytes : null;
    final importedPhotoSnapshot =
        _showImportedCadView ? _importedCadPhotoBytes : null;
    unawaited(() async {
      String? blueprintPath;
      String? blueprintBase64;
      final blueprintBytes = importedCadSnapshot ??
          await ProjectMediaService.renderBlueprintPng(
            config: configSnapshot,
            summary: summary,
            placedMetals: placedSnapshot,
            ornaments: ornamentsSnapshot,
          );
      if (blueprintBytes != null) {
        blueprintPath = await ProjectMediaService.recordBlueprint(blueprintBytes);
        blueprintBase64 =
            ProjectMediaService.encodeImageToBase64Jpeg(blueprintBytes);
      }

      String? aiVisPath = initialEstimate.aiVisualizationPath;
      String? aiImageBase64 = initialEstimate.imageBase64;
      final photoToRecord = importedPhotoSnapshot ?? tracingSnapshot;
      if (photoToRecord != null) {
        aiVisPath = await ProjectMediaService.recordAiDesign(photoToRecord);
        aiImageBase64 =
            ProjectMediaService.encodeImageToBase64Jpeg(photoToRecord);
      }

      if (blueprintPath != null ||
          blueprintBase64 != null ||
          aiVisPath != null ||
          aiImageBase64 != null) {
        final storage = EstimateStorage();
        final all = await storage.loadEstimates();
        for (final item in all) {
          if (item.id == initialEstimate.id) {
            await storage.upsertEstimate(
              item.copyWith(
                blueprintImagePath: blueprintPath ?? item.blueprintImagePath,
                blueprintBase64: blueprintBase64 ?? item.blueprintBase64,
                aiVisualizationPath: aiVisPath ?? item.aiVisualizationPath,
                imageBase64: aiImageBase64 ?? item.imageBase64,
              ),
            );
            break;
          }
        }
      }
    }());

    final result = await Navigator.of(context).push<SamataEditorResult>(
      MaterialPageRoute(
        builder: (context) =>
            SamataEditorScreen(initialEstimate: initialEstimate),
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
    final result = await showDialog<double>(
      context: context,
      builder: (context) => _ExactNumberDialog(
        title: title,
        fieldLabel: '$title ($unitLabel)',
        helperText:
            'Intervalas: ${formatCompactNumber(minValue)} – ${formatCompactNumber(maxValue)} $unitLabel',
        unitLabel: unitLabel,
        initialText: formatCompactNumber(currentValue),
        minValue: minValue,
        maxValue: maxValue,
      ),
    );

    if (result != null && mounted) {
      onSubmitted(result);
    }
  }

  // --- Top-Rail Freeform Bend Helpers ---

  TopControlPoint _insertTopControlPointAt(double t, {double? explicitOffset}) {
    final clampedT = t.clamp(0.06, 0.94);
    final currentPoints = List<TopControlPoint>.from(_config.topControlPoints);

    // If transitioning from a preset arch/concave into multi-point freeform mode,
    // preserve the existing center peak/dip if the new point is far from center.
    if (currentPoints.isEmpty &&
        _config.topShape != TopShape.straight &&
        (clampedT - 0.5).abs() > 0.12) {
      final centerOffset =
          _config.topHeightAt(_config.widthMeters * 0.5) - _config.heightMeters;
      currentPoints.add(
        TopControlPoint(
          id: 'tcp_center_${DateTime.now().microsecondsSinceEpoch}',
          t: 0.5,
          offsetMeters: centerOffset,
        ),
      );
    }

    final existingY = _config.topHeightAt(clampedT * _config.widthMeters);
    final offset = explicitOffset ?? (existingY - _config.heightMeters);
    final newPoint = TopControlPoint(
      id: 'tcp_${DateTime.now().microsecondsSinceEpoch}',
      t: clampedT,
      offsetMeters: offset,
    );
    currentPoints.add(newPoint);
    currentPoints.sort((a, b) => a.t.compareTo(b.t));

    setState(() {
      _config = _config.copyWith(topControlPoints: currentPoints);
      _activeTopControlPointId = newPoint.id;
    });
    return newPoint;
  }

  void _updateTopControlPoint(String id, {double? t, double? offsetMeters}) {
    final updated = _config.topControlPoints.map((pt) {
      if (pt.id != id) {
        return pt;
      }
      return pt.copyWith(
        t: t?.clamp(0.06, 0.94),
        offsetMeters: offsetMeters,
      );
    }).toList()
      ..sort((a, b) => a.t.compareTo(b.t));

    setState(() {
      _config = _config.copyWith(topControlPoints: updated);
    });
  }

  void _removeTopControlPoint(String id) {
    final remaining =
        _config.topControlPoints.where((pt) => pt.id != id).toList();
    setState(() {
      _config = remaining.isEmpty
          ? _config.straightenTop()
          : _config.copyWith(topControlPoints: remaining);
      _activeTopControlPointId = null;
      _dragMode = _CanvasDragMode.none;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Lenkimo taškas pašalintas.'),
        behavior: SnackBarBehavior.floating,
        duration: Duration(seconds: 2),
      ),
    );
  }

  // --- Canvas Hit-Testing & Gesture Math ---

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

  double? _hitTestTopRailT(
    Offset scenePt,
    DesignCanvasTransform transform,
    double tolerancePx,
  ) {
    const int samples = 32;
    final w = _config.widthMeters;
    double bestDist = tolerancePx;
    double? bestT;

    for (int i = 0; i < samples; i++) {
      final t1 = i / samples;
      final t2 = (i + 1) / samples;
      final x1 = w * t1;
      final x2 = w * t2;
      final p1 = transform.toCanvas(x1, _config.topHeightAt(x1));
      final p2 = transform.toCanvas(x2, _config.topHeightAt(x2));
      final d = PlacedMetal.distanceToSegment(scenePt, p1, p2);
      if (d <= bestDist) {
        bestDist = d;
        final worldX = transform.toWorld(scenePt).dx;
        bestT = (worldX / w).clamp(0.06, 0.94);
      }
    }
    return bestT;
  }

  bool _hitTestUnderArchStrip(
    Offset scenePt,
    DesignCanvasTransform transform,
    double tolerancePx,
  ) {
    if (!_config.hasUnderArchStrip || _config.template.isBlankSheet) {
      return false;
    }
    const int samples = 28;
    final w = _config.widthMeters;
    for (int i = 0; i < samples; i++) {
      final x1 = w * (i / samples);
      final x2 = w * ((i + 1) / samples);
      final p1 = transform.toCanvas(x1, _config.underArchStripHeightAt(x1));
      final p2 = transform.toCanvas(x2, _config.underArchStripHeightAt(x2));
      if (PlacedMetal.distanceToSegment(scenePt, p1, p2) <= tolerancePx) {
        return true;
      }
    }
    return false;
  }

  bool _hitTestTemplateFrameSides(
    Offset scenePt,
    DesignCanvasTransform transform,
    double tolerancePx,
  ) {
    final w = _config.widthMeters;
    final leftH = _config.topHeightAt(0.0);
    final rightH = _config.topHeightAt(w);

    final segments = <(Offset, Offset)>[
      (transform.toCanvas(0.0, 0.0), transform.toCanvas(0.0, leftH)),
      (transform.toCanvas(w, 0.0), transform.toCanvas(w, rightH)),
    ];
    if (!_config.template.isSlidingGate) {
      segments.add((transform.toCanvas(0.0, 0.0), transform.toCanvas(w, 0.0)));
    }
    if (_config.template.hasTwoLeaves) {
      final cx = w / 2.0;
      final ch = _config.topHeightAt(cx);
      segments.add((transform.toCanvas(cx, 0.0), transform.toCanvas(cx, ch)));
    }
    if (_config.template.isSlidingGate) {
      segments.add((
        transform.toCanvas(w, rightH),
        transform.toCanvas(_config.totalStructureWidthMeters, 0.0),
      ));
    }

    for (final seg in segments) {
      if (PlacedMetal.distanceToSegment(scenePt, seg.$1, seg.$2) <=
          tolerancePx) {
        return true;
      }
    }
    return false;
  }

  void _handlePointerDown(
    PointerDownEvent event,
    Size canvasSize,
    DesignSummary summary,
  ) {
    _cancelLongPressTimer();
    _activePointers.add(event.pointer);
    if (_activePointers.length > 1) {
      if (_dragMode != _CanvasDragMode.none) {
        setState(() {
          _dragMode = _CanvasDragMode.none;
          _isSnappedAxis = false;
        });
      }
      return;
    }

    _pointerDownLocalPos = event.localPosition;
    _pointerHitInteractive = false;
    _pendingTopRailT = null;

    final transform = DesignCanvasTransform.fromSize(canvasSize, _config);
    final scenePt = _viewportToScene(event.localPosition);
    final zoom = _currentZoom;
    final handleHitRadius = 25.0 / zoom;
    final archHitRadius = 28.0 / zoom;
    final lineHitRadius = 18.0 / zoom;

    // 1. Selected PlacedMetal handles (endpoint stretch + middle bend handle!)
    final selectedMetal = _selectedMetal;
    if (selectedMetal != null) {
      final p1 = transform.toCanvas(
        selectedMetal.x1Meters,
        selectedMetal.y1Meters,
      );
      final p2 = transform.toCanvas(
        selectedMetal.x2Meters,
        selectedMetal.y2Meters,
      );
      final bendHandle = transform.toCanvas(
        selectedMetal.curveMidWorld.dx,
        selectedMetal.curveMidWorld.dy,
      );

      if ((scenePt - p1).distance <= handleHitRadius) {
        _beginDrag(_CanvasDragMode.dragMetalStart, scenePt);
        return;
      }
      if ((scenePt - p2).distance <= handleHitRadius) {
        _beginDrag(_CanvasDragMode.dragMetalEnd, scenePt);
        return;
      }
      if ((scenePt - bendHandle).distance <= handleHitRadius) {
        _beginDrag(_CanvasDragMode.bendMetal, scenePt);
        return;
      }
    }

    // 2. Selected Ornament handles (rotate, corner, side)
    final selectedOrn = _selectedOrnament;
    if (selectedOrn != null) {
      final centerPx = transform.toCanvas(
        selectedOrn.centerXMeters,
        selectedOrn.centerYMeters,
      );
      final local = _toOrnamentLocal(
        scenePt,
        centerPx,
        selectedOrn.rotationRadians,
      );
      final hw = (selectedOrn.widthMeters * transform.scale) / 2.0;
      final hh = (selectedOrn.heightMeters * transform.scale) / 2.0;

      final rotHandle =
          Offset(0, -hh - DesignCanvasPainter.rotateHandleOffsetPx);
      if ((local - rotHandle).distance <= handleHitRadius) {
        _beginDrag(_CanvasDragMode.rotateOrnament, scenePt);
        return;
      }

      for (final corner in [
        Offset(-hw, -hh),
        Offset(hw, -hh),
        Offset(hw, hh),
        Offset(-hw, hh),
      ]) {
        if ((local - corner).distance <= handleHitRadius) {
          _beginDrag(_CanvasDragMode.resizeCorner, scenePt);
          return;
        }
      }

      if ((local - Offset(-hw, 0)).distance <= handleHitRadius ||
          (local - Offset(hw, 0)).distance <= handleHitRadius) {
        _beginDrag(_CanvasDragMode.resizeWidth, scenePt);
        return;
      }

      if ((local - Offset(0, -hh)).distance <= handleHitRadius ||
          (local - Offset(0, hh)).distance <= handleHitRadius) {
        _beginDrag(_CanvasDragMode.resizeHeight, scenePt);
        return;
      }
    }

    // 3. Existing Top-Rail custom control points (drag to bend, long-press to delete!)
    if (!_config.template.isBlankSheet && _config.hasCustomTopBends) {
      for (final cp in _config.topControlPoints) {
        final wx = cp.t * _config.widthMeters;
        final wy = _config.topHeightAt(wx);
        final pt = transform.toCanvas(wx, wy);
        if ((scenePt - pt).distance <= archHitRadius) {
          setState(() {
            _clearSelection();
            _activeTopControlPointId = cp.id;
          });
          _beginDrag(_CanvasDragMode.topControlPoint, scenePt);
          _longPressTimer = Timer(const Duration(milliseconds: 480), () {
            if (mounted && _activeTopControlPointId == cp.id) {
              _removeTopControlPoint(cp.id);
            }
          });
          return;
        }
      }
    }

    // 4. Preset Arch / Concave center drag handle (long-press straightens!)
    if (!_config.template.isBlankSheet &&
        !_config.hasCustomTopBends &&
        _config.topShape != TopShape.straight) {
      final archPt = transform.toCanvas(
        _config.widthMeters / 2.0,
        summary.centerHeightMeters,
      );
      if ((scenePt - archPt).distance <= archHitRadius) {
        _beginDrag(_CanvasDragMode.archHandle, scenePt);
        _longPressTimer = Timer(const Duration(milliseconds: 480), () {
          if (mounted && _dragMode == _CanvasDragMode.archHandle) {
            _straightenTopRail();
            setState(() => _dragMode = _CanvasDragMode.none);
          }
        });
        return;
      }
    }

    // 5. Placed custom metal bodies (topmost first — uses curve-aware hit-test!)
    for (int i = _placedMetals.length - 1; i >= 0; i--) {
      final metal = _placedMetals[i];
      final dist = metal.distanceToCanvasPoint(scenePt, transform.toCanvas);
      if (dist <= lineHitRadius) {
        setState(() {
          _clearSelection();
          _selectedMetalId = metal.id;
        });
        _beginDrag(_CanvasDragMode.moveMetal, scenePt);
        return;
      }
    }

    // 6. Placed ornament bodies (topmost first)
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
          _clearSelection();
          _selectedOrnamentId = ornament.id;
        });
        _beginDrag(_CanvasDragMode.moveOrnament, scenePt);
        return;
      }
    }

    // 7. Template interactive elements (top rail anywhere, under-arch strip, sides, vertical bars)
    if (!_config.template.isBlankSheet) {
      // 7a. Top rail anywhere: double-tap adds a bend point, drag bends right there!
      final topRailT = _hitTestTopRailT(scenePt, transform, 20.0 / zoom);
      if (topRailT != null) {
        final now = DateTime.now();
        final isDoubleTap = _lastTopRailTapTime != null &&
            _lastTopRailTapScenePt != null &&
            now.difference(_lastTopRailTapTime!).inMilliseconds < 400 &&
            (scenePt - _lastTopRailTapScenePt!).distance < 32.0 / zoom;

        if (isDoubleTap) {
          _lastTopRailTapTime = null;
          _lastTopRailTapScenePt = null;
          _pointerHitInteractive = true;
          _clearSelection();
          final existingOffset =
              _config.topHeightAt(topRailT * _config.widthMeters) -
                  _config.heightMeters;
          final seededOffset =
              existingOffset.abs() < 0.04 ? 0.20 : existingOffset;
          _insertTopControlPointAt(topRailT, explicitOffset: seededOffset);
          return;
        }

        _lastTopRailTapTime = now;
        _lastTopRailTapScenePt = scenePt;
        _pendingTopRailT = topRailT;
        _beginDrag(_CanvasDragMode.pendingTopRailBend, scenePt);
        return;
      }

      // 7b. Parallel "Juosta po arka" strip (tap selects, drag adjusts gap up/down!)
      if (_hitTestUnderArchStrip(scenePt, transform, lineHitRadius)) {
        setState(() {
          _clearSelection();
          _selectedTemplatePart = SelectedTemplatePart.underArchStrip;
        });
        _beginDrag(_CanvasDragMode.dragUnderArchStrip, scenePt);
        return;
      }

      // 7c. Sliding gate bottom cantilever rail
      if (_config.template.isSlidingGate) {
        final railStart = transform.toCanvas(0.0, 0.0);
        final railEnd =
            transform.toCanvas(_config.totalStructureWidthMeters, 0.0);
        if (PlacedMetal.distanceToSegment(scenePt, railStart, railEnd) <=
            lineHitRadius) {
          _pointerHitInteractive = true;
          setState(() {
            _clearSelection();
            _selectedTemplatePart = SelectedTemplatePart.cantileverRail;
          });
          return;
        }
      }

      // 7d. Outer frame side posts / bottom / tail brace
      if (_hitTestTemplateFrameSides(scenePt, transform, lineHitRadius)) {
        _pointerHitInteractive = true;
        setState(() {
          _clearSelection();
          _selectedTemplatePart = SelectedTemplatePart.frame;
        });
        return;
      }

      // 7e. Individual vertical bars
      int? closestBar;
      double bestDist = 14.0 / zoom;
      for (int i = 0; i < summary.verticalBars.length; i++) {
        final bar = summary.verticalBars[i];
        final p1 = transform.toCanvas(bar.xMeters, bar.bottomY);
        final p2 = transform.toCanvas(bar.xMeters, bar.topY);
        final dist = PlacedMetal.distanceToSegment(scenePt, p1, p2);
        if (dist <= bestDist) {
          bestDist = dist;
          closestBar = i;
        }
      }
      if (closestBar != null) {
        _pointerHitInteractive = true;
        setState(() {
          _clearSelection();
          _selectedTemplatePart = SelectedTemplatePart.verticalBar;
          _selectedBarIndex = closestBar;
        });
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

    final downPos = _pointerDownLocalPos;
    if (downPos != null && (event.localPosition - downPos).distance > 7.0) {
      _cancelLongPressTimer();
    }

    final transform = DesignCanvasTransform.fromSize(canvasSize, _config);
    final scenePt = _viewportToScene(event.localPosition);

    switch (_dragMode) {
      case _CanvasDragMode.pendingTopRailBend:
        if (downPos != null &&
            (event.localPosition - downPos).distance >= 6.0 &&
            _pendingTopRailT != null) {
          final created = _insertTopControlPointAt(_pendingTopRailT!);
          _activeTopControlPointId = created.id;
          _dragMode = _CanvasDragMode.topControlPoint;
        }
        break;

      case _CanvasDragMode.topControlPoint:
        final id = _activeTopControlPointId;
        if (id != null) {
          final worldPt = transform.toWorld(scenePt);
          final nextT = (worldPt.dx / _config.widthMeters).clamp(0.06, 0.94);
          final minOffset = -(math.max(0.10, _config.heightMeters - 0.40));
          final rawOffset = (worldPt.dy - _config.heightMeters).clamp(
            minOffset,
            DesignConfig.maxArchOffsetMeters,
          );
          final roundedOffset = (rawOffset * 100).round() / 100.0;
          _updateTopControlPoint(id, t: nextT, offsetMeters: roundedOffset);
        }
        break;

      case _CanvasDragMode.dragUnderArchStrip:
        final worldPt = transform.toWorld(scenePt);
        final topAtX = _config.topHeightAt(worldPt.dx);
        final rawGap = (topAtX - worldPt.dy).clamp(
          DesignConfig.minUnderArchOffsetMeters,
          _config.maxUnderArchOffsetMeters,
        );
        final roundedGap = (rawGap * 100).round() / 100.0;
        if ((roundedGap - _config.underArchOffsetMeters).abs() >= 0.005) {
          setState(() {
            _config = _config.copyWith(underArchOffsetMeters: roundedGap);
          });
        }
        break;

      case _CanvasDragMode.bendMetal:
        final selected = _selectedMetal;
        if (selected != null) {
          final nextBend = selected.bendOffsetFromWorldPoint(
            transform.toWorld(scenePt),
          );
          _replaceSelectedMetal(selected.copyWith(bendOffsetMeters: nextBend));
        }
        break;

      case _CanvasDragMode.dragMetalStart:
        final selected = _selectedMetal;
        if (selected != null) {
          final snapped = PlacedMetal.snapEndpoint(
            anchorWorld: selected.endWorld,
            rawTargetWorld: transform.toWorld(scenePt),
          );
          _isSnappedAxis =
              snapped.snappedHorizontal || snapped.snappedVertical;
          _replaceSelectedMetal(
            selected.copyWith(
              x1Meters: snapped.point.dx,
              y1Meters: snapped.point.dy,
            ),
          );
        }
        break;

      case _CanvasDragMode.dragMetalEnd:
        final selected = _selectedMetal;
        if (selected != null) {
          final snapped = PlacedMetal.snapEndpoint(
            anchorWorld: selected.startWorld,
            rawTargetWorld: transform.toWorld(scenePt),
          );
          _isSnappedAxis =
              snapped.snappedHorizontal || snapped.snappedVertical;
          _replaceSelectedMetal(
            selected.copyWith(
              x2Meters: snapped.point.dx,
              y2Meters: snapped.point.dy,
            ),
          );
        }
        break;

      case _CanvasDragMode.moveMetal:
        final selected = _selectedMetal;
        final prev = _lastScenePoint;
        if (selected != null && prev != null) {
          final deltaWorld =
              transform.toWorld(scenePt) - transform.toWorld(prev);
          _isSnappedAxis = false;
          _replaceSelectedMetal(
            selected.copyWith(
              x1Meters: selected.x1Meters + deltaWorld.dx,
              y1Meters: selected.y1Meters + deltaWorld.dy,
              x2Meters: selected.x2Meters + deltaWorld.dx,
              y2Meters: selected.y2Meters + deltaWorld.dy,
            ),
          );
        }
        break;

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
    _cancelLongPressTimer();
    _activePointers.remove(event.pointer);
    final downPos = _pointerDownLocalPos;
    final wasTap =
        downPos != null && (event.localPosition - downPos).distance < 8.0;

    if (wasTap && _dragMode == _CanvasDragMode.pendingTopRailBend) {
      // Single tap on top rail selects the frame to inspect/change metal
      setState(() {
        _clearSelection();
        _selectedTemplatePart = SelectedTemplatePart.frame;
        _dragMode = _CanvasDragMode.none;
      });
      _pendingTopRailT = null;
      _lastScenePoint = null;
      return;
    }

    if (wasTap && !_pointerHitInteractive) {
      if (_selectedMetalId != null ||
          _selectedOrnamentId != null ||
          _selectedTemplatePart != null ||
          _activeTopControlPointId != null) {
        setState(_clearSelection);
      }
    }

    if (_dragMode != _CanvasDragMode.none || _isSnappedAxis) {
      setState(() {
        _dragMode = _CanvasDragMode.none;
        _isSnappedAxis = false;
      });
    }
    _pendingTopRailT = null;
    _lastScenePoint = null;
  }

  Widget? _buildSelectionInfoCard(DesignSummary summary) {
    final selectedMetal = _selectedMetal;
    if (selectedMetal != null) {
      return Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.accent, width: 1.3),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.straighten_rounded,
                  size: 16,
                  color: AppColors.accent,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    selectedMetal.metalName,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  selectedMetal.isBent
                      ? 'Ilgis: ${formatDecimal(selectedMetal.lengthMeters)} m (lankas)'
                      : 'Ilgis: ${formatDecimal(selectedMetal.lengthMeters)} m',
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.accent,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _QuickActionChip(
                  icon: Icons.swap_horiz_rounded,
                  label: 'Keisti metalą',
                  onTap: _changeSelectedPlacedMetal,
                ),
                _QuickActionChip(
                  icon: Icons.edit_rounded,
                  label: 'Įvesti ilgį',
                  onTap: _enterExactMetalLength,
                ),
                if (selectedMetal.isBent)
                  _QuickActionChip(
                    icon: Icons.horizontal_rule_rounded,
                    label: 'Ištiesinti',
                    onTap: _straightenSelectedMetal,
                  ),
                _QuickActionChip(
                  icon: Icons.copy_rounded,
                  label: 'Kopijuoti',
                  onTap: _duplicateSelectedMetal,
                ),
                _QuickActionChip(
                  icon: Icons.delete_outline_rounded,
                  label: 'Ištrinti',
                  destructive: true,
                  onTap: _deleteSelectedMetal,
                ),
              ],
            ),
          ],
        ),
      );
    }

    final selectedTemplatePart = _selectedTemplatePart;
    if (selectedTemplatePart != null && !_config.template.isBlankSheet) {
      final String metalName;
      final String lengthText;
      switch (selectedTemplatePart) {
        case SelectedTemplatePart.frame:
          metalName = _resolveMetalName(
            _templateFrameMetalId,
            '60x40x2 vamzdis',
          );
          final len = _config.template.isSlidingGate
              ? summary.frameTubeOnlyLengthMeters
              : summary.frameLengthMeters;
          lengthText = 'Ilgis: ${formatDecimal(len)} m (rėmas)';
        case SelectedTemplatePart.cantileverRail:
          metalName = _resolveMetalName(
            _templateRailMetalId,
            'C-profilis 70x70x4',
          );
          lengthText =
              'Ilgis: ${formatDecimal(summary.cantileverRailLengthMeters)} m (bėgis)';
        case SelectedTemplatePart.underArchStrip:
          metalName = _resolveMetalName(
            _underArchStripMetalId,
            'Juosta 40x4',
          );
          final gapCm = (_config.effectiveUnderArchOffsetMeters * 100).round();
          lengthText =
              'Ilgis: ${formatDecimal(summary.underArchStripLengthMeters)} m · Tarpas: $gapCm cm';
        case SelectedTemplatePart.verticalBar:
          metalName = _resolveMetalName(
            _templateBarMetalId,
            'Kvadratas 12x12',
          );
          final idx = _selectedBarIndex;
          final singleLen =
              (idx != null && idx >= 0 && idx < summary.verticalBars.length)
                  ? summary.verticalBars[idx].lengthMeters
                  : _config.heightMeters;
          lengthText =
              'Ilgis: ${formatDecimal(singleLen)} m (visi: ${formatDecimal(summary.verticalBarsTotalLengthMeters)} m)';
      }

      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.accent, width: 1.3),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        metalName,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        lengthText,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.accent,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _QuickActionChip(
                  icon: Icons.swap_horiz_rounded,
                  label: 'Keisti metalą',
                  onTap: _changeSelectedTemplatePartMetal,
                ),
                if (selectedTemplatePart == SelectedTemplatePart.frame &&
                    _config.isTopCurved)
                  _QuickActionChip(
                    icon: Icons.horizontal_rule_rounded,
                    label: 'Ištiesinti',
                    onTap: _straightenTopRail,
                  ),
                if (selectedTemplatePart == SelectedTemplatePart.underArchStrip)
                  _QuickActionChip(
                    icon: Icons.delete_outline_rounded,
                    label: 'Ištrinti',
                    destructive: true,
                    onTap: _removeUnderArchStrip,
                  ),
              ],
            ),
          ],
        ),
      );
    }

    final selectedOrnament = _selectedOrnament;
    if (selectedOrnament != null) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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
            _QuickActionChip(
              icon: Icons.copy_rounded,
              label: 'Kopijuoti',
              onTap: _duplicateSelectedOrnament,
            ),
            const SizedBox(width: 6),
            _QuickActionChip(
              icon: Icons.flip_rounded,
              label: 'Apversti',
              onTap: _flipSelectedOrnament,
            ),
            const SizedBox(width: 6),
            _QuickActionChip(
              icon: Icons.delete_outline_rounded,
              label: 'Ištrinti',
              destructive: true,
              onTap: _deleteSelectedOrnament,
            ),
          ],
        ),
      );
    }

    return null;
  }

  Widget _buildDimensionControlsCard() {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 2,
            children: [
              const Text(
                'Rėmo viršaus forma',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
              Text(
                _config.hasCustomTopBends
                    ? 'Laisva kreivė (${_config.topControlPoints.length} tšk.)'
                    : 'Tempkite viršų arba 2× bakstelėkite',
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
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
                    selected: !_config.hasCustomTopBends &&
                        _config.topShape == TopShape.values[i],
                    onTap: () {
                      setState(() {
                        _config = _config.copyWith(
                          topShape: TopShape.values[i],
                          topControlPoints: const [],
                        );
                        _activeTopControlPointId = null;
                      });
                    },
                  ),
                ),
                if (i < TopShape.values.length - 1) const SizedBox(width: 6),
              ],
            ],
          ),
          const SizedBox(height: 10),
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
            onDecrement: () => _updateWidth(_config.widthMeters - 0.1),
            onIncrement: () => _updateWidth(_config.widthMeters + 0.1),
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
          if (_config.template.isSlidingGate)
            _DimensionSliderRow(
              label: 'Atsvaros uodega (m)',
              valueText: '${formatDecimal(_config.tailLengthMeters)} m',
              value: _config.tailLengthMeters,
              min: DesignConfig.minTailLengthMeters,
              max: DesignConfig.maxTailLengthMeters,
              divisions: 44,
              onChanged: _updateTailLength,
              onDecrement: () =>
                  _updateTailLength(_config.tailLengthMeters - 0.1),
              onIncrement: () =>
                  _updateTailLength(_config.tailLengthMeters + 0.1),
              onValueTap: () => _openExactNumberDialog(
                title: 'Atsvaros uodega',
                unitLabel: 'm',
                currentValue: _config.tailLengthMeters,
                minValue: DesignConfig.minTailLengthMeters,
                maxValue: DesignConfig.maxTailLengthMeters,
                onSubmitted: _updateTailLength,
              ),
            ),
          _DimensionSliderRow(
            label: 'Aukštis (m)',
            valueText: '${formatDecimal(_config.heightMeters)} m',
            value: _config.heightMeters,
            min: DesignConfig.minHeightMeters,
            max: DesignConfig.maxHeightMeters,
            divisions: 38,
            onChanged: _updateHeight,
            onDecrement: () => _updateHeight(_config.heightMeters - 0.1),
            onIncrement: () => _updateHeight(_config.heightMeters + 0.1),
            onValueTap: () => _openExactNumberDialog(
              title: 'Aukštis',
              unitLabel: 'm',
              currentValue: _config.heightMeters,
              minValue: DesignConfig.minHeightMeters,
              maxValue: DesignConfig.maxHeightMeters,
              onSubmitted: _updateHeight,
            ),
          ),
          _DimensionSliderRow(
            label: 'Tarpas tarp strypų (cm)',
            valueText: '${formatCompactNumber(_config.barSpacingCm)} cm',
            value: _config.barSpacingCm,
            min: DesignConfig.minSpacingCm,
            max: DesignConfig.maxSpacingCm,
            divisions: 24,
            onChanged: _updateSpacing,
            onDecrement: () => _updateSpacing(_config.barSpacingCm - 1.0),
            onIncrement: () => _updateSpacing(_config.barSpacingCm + 1.0),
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
    );
  }

  Widget _buildSummaryBarCard({
    required DesignSummary summary,
    required bool isBlank,
    required double placedMeters,
  }) {
    return Container(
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
          if (isBlank)
            Row(
              children: [
                Expanded(
                  child: _SummaryMetric(
                    label: 'Metalai',
                    value: '${_placedMetals.length} det.',
                  ),
                ),
                const _SummaryDivider(),
                Expanded(
                  child: _SummaryMetric(
                    label: 'Bendras ilgis',
                    value: '${formatDecimal(placedMeters)} m',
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
            )
          else
            Row(
              children: [
                Expanded(
                  child: _SummaryMetric(
                    label: 'Rėmo vamzdis',
                    value:
                        '${formatDecimal(summary.frameLengthMeters + summary.underArchStripLengthMeters + placedMeters)} m',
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
    );
  }

  Widget _buildInteractiveCanvasWidget({
    required DesignSummary summary,
    required bool isBlank,
    required bool isDraggingItem,
  }) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Container(
        decoration: BoxDecoration(
          color: _viewMode == DesignCanvasViewMode.blueprint
              ? DesignCanvasPainter.blueprintBackground
              : DesignCanvasPainter.workshopBackground,
          border: Border.all(
            color: _viewMode == DesignCanvasViewMode.blueprint
                ? const Color(0xFF38BDF8)
                : AppColors.border,
          ),
          borderRadius: BorderRadius.circular(18),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final canvasSize = Size(
              constraints.maxWidth,
              constraints.maxHeight,
            );
            return MouseRegion(
              cursor: isDraggingItem
                  ? SystemMouseCursors.grabbing
                  : SystemMouseCursors.grab,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Listener(
                      behavior: HitTestBehavior.translucent,
                      onPointerSignal: _handleCanvasPointerSignal,
                      onPointerDown: (e) =>
                          _handlePointerDown(e, canvasSize, summary),
                      onPointerMove: (e) => _handlePointerMove(e, canvasSize),
                      onPointerUp: _handlePointerUp,
                      onPointerCancel: _handlePointerUp,
                      child: InteractiveViewer(
                        transformationController: _transformationController,
                        panEnabled: !isDraggingItem,
                        scaleEnabled: !isDraggingItem,
                        minScale: 0.6,
                        maxScale: 5.0,
                        boundaryMargin: const EdgeInsets.all(220),
                        child: CustomPaint(
                          painter: DesignCanvasPainter(
                            config: _config,
                            summary: summary,
                            placedMetals: _placedMetals,
                            selectedMetalId: _selectedMetalId,
                            ornaments: _ornaments,
                            selectedOrnamentId: _selectedOrnamentId,
                            selectedTemplatePart: _selectedTemplatePart,
                            selectedBarIndex: _selectedBarIndex,
                            activeTopControlPointId: _activeTopControlPointId,
                            isDraggingArch:
                                _dragMode == _CanvasDragMode.archHandle ||
                                    _dragMode ==
                                        _CanvasDragMode.topControlPoint,
                            isDraggingUnderArchStrip:
                                _dragMode == _CanvasDragMode.dragUnderArchStrip,
                            isSnappedAxis: _isSnappedAxis,
                            viewMode: _viewMode,
                            tracingImage: _tracingImage,
                            showTracingImage: _showTracingImage,
                            tracingOpacity: _tracingOpacity,
                          ),
                          child: const SizedBox.expand(),
                        ),
                      ),
                    ),
                  ),
                  if (isBlank && _placedMetals.isEmpty && _ornaments.isEmpty)
                    const Center(
                      child: IgnorePointer(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'Tuščias lapas\nSpauskite „+ Metalas“ arba „+ Ornamentai“, kad pradėtumėte dėlioti savo gaminį.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13.5,
                              height: 1.5,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final summary = _config.calculateSummary();
    final isBlank = _config.template.isBlankSheet;
    final isDraggingItem = _dragMode != _CanvasDragMode.none;
    final selectionCard = _buildSelectionInfoCard(summary);
    final placedMeters = _placedMetalsTotalLength;
    final desktop = isDesktopLayout(context);

    final templateRow = SizedBox(
      height: 42,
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
    );

    final toolBarRow = SizedBox(
      height: 36,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        children: [
          if (_importedCadBytes != null) ...[
            _CanvasToolButton(
              icon: Icons.architecture_rounded,
              label: '2D CAD brėžinys',
              primary: true,
              onTap: () {
                setState(() {
                  _showImportedCadView = true;
                });
                _resetView();
              },
            ),
            const SizedBox(width: 6),
          ],
          _ViewModeTogglePill(
            viewMode: _viewMode,
            onChanged: (nextMode) {
              setState(() {
                _viewMode = nextMode;
              });
            },
          ),
          const SizedBox(width: 6),
          _CanvasToolButton(
            icon: Icons.straighten_rounded,
            label: '+ Metalas',
            primary: true,
            onTap: _openAddMetalSheet,
          ),
          const SizedBox(width: 6),
          _CanvasToolButton(
            icon: Icons.auto_awesome_rounded,
            label: '+ Ornamentai',
            primary: true,
            onTap: _openOrnamentCatalog,
          ),
          if (!isBlank) ...[
            const SizedBox(width: 6),
            _CanvasToolButton(
              icon: _config.hasUnderArchStrip
                  ? Icons.check_circle_outline_rounded
                  : Icons.waves_rounded,
              label: '+ Juosta po arka',
              primary: false,
              highlighted: _config.hasUnderArchStrip,
              onTap: _addOrSelectUnderArchStrip,
            ),
          ],
          const SizedBox(width: 6),
          _CanvasToolButton(
            icon: Icons.layers_outlined,
            label: '+ Kalkė iš galerijos',
            primary: false,
            highlighted: _tracingImage != null,
            onTap: _pickTracingImageFromGallery,
          ),
          if (!isBlank) ...[
            if (_config.isTopCurved) ...[
              const SizedBox(width: 6),
              _CanvasToolButton(
                icon: Icons.horizontal_rule_rounded,
                label: 'Ištiesinti',
                primary: false,
                onTap: _straightenTopRail,
              ),
            ],
            if (!desktop) ...[
              const SizedBox(width: 6),
              _CanvasToolButton(
                icon: _controlsExpanded
                    ? Icons.fullscreen_rounded
                    : Icons.tune_rounded,
                label: _controlsExpanded ? 'Drobė' : 'Valdikliai',
                primary: false,
                onTap: () {
                  setState(() {
                    _controlsExpanded = !_controlsExpanded;
                  });
                },
              ),
            ],
          ],
        ],
      ),
    );

    final tracingControlBar = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: _showTracingImage ? AppColors.accentSoft : AppColors.border,
          ),
        ),
        child: Row(
          children: [
            IconButton(
              onPressed: () {
                setState(() {
                  _showTracingImage = !_showTracingImage;
                });
              },
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
              tooltip: _showTracingImage ? 'Slėpti kalkę' : 'Rodyti kalkę',
              icon: Icon(
                _showTracingImage
                    ? Icons.visibility_rounded
                    : Icons.visibility_off_outlined,
                size: 18,
                color: _showTracingImage
                    ? AppColors.accent
                    : AppColors.textSecondary,
              ),
            ),
            const SizedBox(width: 4),
            const Text(
              'Kalkė',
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
                  value: _tracingOpacity.clamp(0.10, 0.80),
                  min: 0.10,
                  max: 0.80,
                  divisions: 14,
                  onChanged: _showTracingImage
                      ? (v) {
                          setState(() {
                            _tracingOpacity = v;
                          });
                        }
                      : null,
                ),
              ),
            ),
            Text(
              '${(_tracingOpacity * 100).round()}%',
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: AppColors.accent,
              ),
            ),
            const SizedBox(width: 2),
            IconButton(
              onPressed: _clearTracingImage,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              tooltip: 'Pašalinti kalkę',
              icon: const Icon(
                Icons.close_rounded,
                size: 16,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );

    final importedCadHeader = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.accent, width: 1.2),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.architecture_rounded,
              size: 18,
              color: AppColors.accent,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '2D CAD brėžinys · ${_importedCadTitle ?? _config.template.label}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  Text(
                    '${(_config.widthMeters * 1000).round()} × ${(_config.heightMeters * 1000).round()} mm · Paruošta PDF pasiūlymui',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            _CanvasToolButton(
              icon: Icons.edit_outlined,
              label: '2D redaktorius',
              primary: false,
              onTap: () {
                setState(() {
                  _showImportedCadView = false;
                });
              },
            ),
            const SizedBox(width: 4),
            IconButton(
              onPressed: _clearImportedCad,
              tooltip: 'Pašalinti 2D CAD',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              icon: const Icon(
                Icons.close_rounded,
                size: 18,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );

    final importedCadBytes = _importedCadBytes;
    final importedCadCanvas = importedCadBytes == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFFFF),
                  border: Border.all(color: const Color(0xFF94A3B8), width: 1.3),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Listener(
                  onPointerSignal: _handleCanvasPointerSignal,
                  child: InteractiveViewer(
                    transformationController: _transformationController,
                    minScale: 0.8,
                    maxScale: 5.0,
                    child: Center(
                      child: Image.memory(
                        importedCadBytes,
                        width: double.infinity,
                        fit: BoxFit.contain,
                        filterQuality: FilterQuality.medium,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Dizainas'),
        actions: [
          IconButton(
            onPressed: _resetView,
            tooltip: 'Centruoti brėžinį',
            icon: const Icon(Icons.center_focus_strong_outlined),
          ),
          if (!desktop) const AppToolsButton(compact: true),
          if (!desktop) const AppSettingsButton(),
          if (!desktop) const AppVersionBadge(),
        ],
      ),
      body: SafeArea(
        child: desktop
            // ---------------------------------------------------------------
            // DESKTOP (>= 900px): Full-height Canvas left + Side Panel right
            // ---------------------------------------------------------------
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        templateRow,
                        const SizedBox(height: 6),
                        if (!_showImportedCadView) toolBarRow,
                        if (_showImportedCadView && _importedCadBytes != null) ...[
                          importedCadHeader,
                          const SizedBox(height: 8),
                          Expanded(child: importedCadCanvas),
                          const SizedBox(height: 12),
                        ] else ...[
                          if (_tracingImage != null) ...[
                            const SizedBox(height: 6),
                            tracingControlBar,
                          ],
                          const SizedBox(height: 8),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                              child: _buildInteractiveCanvasWidget(
                                summary: summary,
                                isBlank: isBlank,
                                isDraggingItem: isDraggingItem,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  // Right settings & summary side panel (never covers canvas)
                  Container(
                    key: const Key('dizainas_desktop_panel'),
                    width: 344,
                    decoration: const BoxDecoration(
                      color: AppColors.surface,
                      border: Border(
                        left: BorderSide(color: AppColors.border, width: 1),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const Text(
                                  'PARAMETRAI IR ELEMENTAI',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.7,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                if (!_showImportedCadView &&
                                    selectionCard != null) ...[
                                  selectionCard,
                                  const SizedBox(height: 12),
                                ],
                                if (!_showImportedCadView && !isBlank)
                                  _buildDimensionControlsCard()
                                else if (!_showImportedCadView && isBlank)
                                  Container(
                                    padding: const EdgeInsets.all(14),
                                    decoration: BoxDecoration(
                                      color: AppColors.surfaceElevated,
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: AppColors.border,
                                      ),
                                    ),
                                    child: const Text(
                                      'Tuščio lapo režimas: dėliokite metalus („+ Metalas“) ir ornamentus („+ Ornamentai“). Pelės ratukas priartina brėžinį.',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        height: 1.45,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        const Divider(color: AppColors.border, height: 1),
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: _buildSummaryBarCard(
                            summary: summary,
                            isBlank: isBlank,
                            placedMeters: placedMeters,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              )
            // ---------------------------------------------------------------
            // MOBILE (< 900px): Untouched vertical layout
            // ---------------------------------------------------------------
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  templateRow,
                  const SizedBox(height: 5),
                  if (!_showImportedCadView) toolBarRow,
                  if (_showImportedCadView && _importedCadBytes != null) ...[
                    importedCadHeader,
                    const SizedBox(height: 8),
                    Expanded(child: importedCadCanvas),
                    const SizedBox(height: 8),
                  ],
                  if (!_showImportedCadView && _tracingImage != null) ...[
                    const SizedBox(height: 5),
                    tracingControlBar,
                  ],
                  const SizedBox(height: 6),
                  if (!_showImportedCadView)
                    Expanded(
                      flex: (_controlsExpanded && !isBlank) ? 12 : 22,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: _buildInteractiveCanvasWidget(
                          summary: summary,
                          isBlank: isBlank,
                          isDraggingItem: isDraggingItem,
                        ),
                      ),
                    ),
                  if (!_showImportedCadView && selectionCard != null) ...[
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: selectionCard,
                    ),
                  ],
                  if (!_showImportedCadView &&
                      _controlsExpanded &&
                      !isBlank) ...[
                    const SizedBox(height: 8),
                    Flexible(
                      flex: 10,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: _buildDimensionControlsCard(),
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                    child: _buildSummaryBarCard(
                      summary: summary,
                      isBlank: isBlank,
                      placedMeters: placedMeters,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _ExactNumberDialog extends StatefulWidget {
  const _ExactNumberDialog({
    required this.title,
    required this.fieldLabel,
    required this.helperText,
    required this.unitLabel,
    required this.initialText,
    required this.minValue,
    required this.maxValue,
    this.hintText,
  });

  final String title;
  final String fieldLabel;
  final String helperText;
  final String unitLabel;
  final String initialText;
  final double minValue;
  final double maxValue;
  final String? hintText;

  @override
  State<_ExactNumberDialog> createState() => _ExactNumberDialogState();
}

class _ExactNumberDialogState extends State<_ExactNumberDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialText);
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
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: AppColors.border),
      ),
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: widget.fieldLabel,
          hintText: widget.hintText,
          helperText: widget.helperText,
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
            final parsed = parseNonNegativeDouble(
              _controller.text,
              fallback: -1,
            );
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

class _ViewModeTogglePill extends StatelessWidget {
  const _ViewModeTogglePill({
    required this.viewMode,
    required this.onChanged,
  });

  final DesignCanvasViewMode viewMode;
  final ValueChanged<DesignCanvasViewMode> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget buildSide(DesignCanvasViewMode mode, IconData icon) {
      final isSelected = viewMode == mode;
      final isBlueprint = mode == DesignCanvasViewMode.blueprint;
      return InkWell(
        onTap: () => onChanged(mode),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: isSelected
                ? (isBlueprint ? const Color(0xFF0D2B4E) : AppColors.accentSoft)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: isSelected
                ? Border.all(
                    color:
                        isBlueprint ? const Color(0xFF38BDF8) : AppColors.accent,
                  )
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 13,
                color: isSelected
                    ? (isBlueprint ? const Color(0xFF7DD3FC) : AppColors.accent)
                    : AppColors.textSecondary,
              ),
              const SizedBox(width: 4),
              Text(
                mode.label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: isSelected
                      ? (isBlueprint
                          ? const Color(0xFFF0F9FF)
                          : AppColors.accent)
                      : AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          buildSide(DesignCanvasViewMode.workshop, Icons.handyman_outlined),
          const SizedBox(width: 2),
          buildSide(DesignCanvasViewMode.blueprint, Icons.architecture_rounded),
        ],
      ),
    );
  }
}

class _CanvasToolButton extends StatelessWidget {
  const _CanvasToolButton({
    required this.icon,
    required this.label,
    required this.primary,
    required this.onTap,
    this.highlighted = false,
  });

  final IconData icon;
  final String label;
  final bool primary;
  final VoidCallback onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final bg = primary
        ? AppColors.accent
        : (highlighted ? AppColors.accentSoft : AppColors.surface);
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
              Icon(
                icon,
                size: 14,
                color: primary ? fg : AppColors.accent,
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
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

class _LinearMetalPickerSheet extends StatefulWidget {
  const _LinearMetalPickerSheet({
    required this.title,
    required this.items,
    required this.store,
    this.selectedId,
  });

  final String title;
  final List<MetalItem> items;
  final MetalsStore store;
  final String? selectedId;

  @override
  State<_LinearMetalPickerSheet> createState() =>
      _LinearMetalPickerSheetState();
}

class _LinearMetalPickerSheetState extends State<_LinearMetalPickerSheet> {
  final TextEditingController _searchController = TextEditingController();
  MetalCategory? _selectedCategory;
  String _query = '';

  static const List<MetalCategory> _linearCategories = [
    MetalCategory.pipes,
    MetalCategory.bars,
    MetalCategory.flatsAndAngles,
    MetalCategory.cantileverRails,
  ];

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final filtered = widget.items.where((item) {
      if (_selectedCategory != null && item.category != _selectedCategory) {
        return false;
      }
      if (q.isEmpty) {
        return true;
      }
      return item.name.toLowerCase().contains(q) ||
          item.category.label.toLowerCase().contains(q);
    }).toList();

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          18,
          14,
          18,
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
            const SizedBox(height: 10),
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
            SizedBox(
              height: 36,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  _TemplateChip(
                    label: 'Visi',
                    selected: _selectedCategory == null,
                    onTap: () => setState(() => _selectedCategory = null),
                  ),
                  const SizedBox(width: 6),
                  for (final cat in _linearCategories) ...[
                    _TemplateChip(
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
              constraints: const BoxConstraints(maxHeight: 300),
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

class _QuickActionChip extends StatelessWidget {
  const _QuickActionChip({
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
