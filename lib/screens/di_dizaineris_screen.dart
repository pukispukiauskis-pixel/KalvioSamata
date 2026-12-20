import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../services/blueprint_1to1_service.dart';
import '../services/di_foto_handoff.dart';
import '../services/image_generation_service.dart';
import '../services/metals_store.dart';
import '../services/project_media_service.dart';
import '../services/settings_service.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../utils/responsive.dart';
import '../widgets/app_settings_button.dart';
import '../widgets/app_tools_button.dart';
import '../widgets/app_version_badge.dart';
import '../widgets/blueprint_mode_picker_sheet.dart';
import 'blueprint_1to1_screen.dart';
import 'settings_screen.dart';

class DiDizainerisScreen extends StatefulWidget {
  const DiDizainerisScreen({super.key});

  @override
  State<DiDizainerisScreen> createState() => _DiDizainerisScreenState();
}

class _DiDizainerisScreenState extends State<DiDizainerisScreen> {
  final ImagePicker _imagePicker = ImagePicker();
  final TextEditingController _widthController =
      TextEditingController(text: '4,0');
  final TextEditingController _heightController =
      TextEditingController(text: '1,8');
  final TextEditingController _descriptionController = TextEditingController();

  DesignerProductType _productType = DesignerProductType.doubleGate;
  DesignComplexity _complexity = DesignComplexity.medium;

  Uint8List? _yardPhotoJpegBytes;
  String? _yardPhotoName;

  bool _isGenerating = false;
  bool _isExtracting2D = false;
  bool _isSaving = false;
  bool _isSharing = false;
  String? _errorMessage;
  bool _isAuthError = false;
  bool _showLocalBlueprintFallback = false;
  GeneratedDesignImage? _generatedImage;

  @override
  void initState() {
    super.initState();
    SettingsService.loadAllSettings();
  }

  @override
  void dispose() {
    _widthController.dispose();
    _heightController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  double? _parsePositiveMetric(String raw) {
    final normalized = raw.trim().replaceAll(',', '.');
    if (normalized.isEmpty) {
      return null;
    }
    final value = double.tryParse(normalized);
    if (value == null || value <= 0) {
      return null;
    }
    return value;
  }

  void _selectProductType(DesignerProductType type) {
    setState(() {
      _productType = type;
      _widthController.text = formatCompactNumber(type.defaultWidthMeters);
      _heightController.text = formatCompactNumber(type.defaultHeightMeters);
    });
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => const SettingsScreen(),
      ),
    );
    await SettingsService.loadAllSettings();
    if (mounted && _isAuthError) {
      setState(() {
        _errorMessage = null;
        _isAuthError = false;
      });
    }
  }

  Future<void> _showYardPhotoSourceSheet() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Kliento kiemo nuotrauka',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Nuotrauka bus automatiškai sumažinta (max 1024 px, JPEG 80%), kad taupytų duomenis ir tokenus.',
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: () => Navigator.of(context).pop(ImageSource.camera),
                icon: const Icon(Icons.photo_camera_rounded),
                label: const Text('Fotografuoti kiemą'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).pop(ImageSource.gallery),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.accent,
                  side: const BorderSide(color: AppColors.accent),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: const Icon(Icons.photo_library_rounded),
                label: const Text('Pasirinkti iš galerijos'),
              ),
            ],
          ),
        ),
      ),
    );

    if (source == null || !mounted) {
      return;
    }

    await _pickYardPhoto(source);
  }

  Future<void> _pickYardPhoto(ImageSource source) async {
    try {
      final picked = await _imagePicker.pickImage(
        source: source,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 80,
      );
      if (picked == null) {
        return;
      }

      final rawBytes = await picked.readAsBytes();
      final resizedJpeg = ImageGenerationService.prepareYardPhotoJpeg(rawBytes);

      if (!mounted) {
        return;
      }
      setState(() {
        _yardPhotoJpegBytes = resizedJpeg;
        _yardPhotoName = picked.name;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Nepavyko įkelti kiemo nuotraukos: $error'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _showMissingKeyDialog(ImageGenProvider provider) async {
    final open = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: AppColors.border),
        ),
        title: Row(
          children: [
            const Icon(Icons.key_rounded, color: AppColors.accent),
            const SizedBox(width: 10),
            Expanded(
              child: Text('Trūksta API rakto (${provider.label})'),
            ),
          ],
        ),
        content: Text(
          provider == ImageGenProvider.geminiNanoBanana
              ? 'Norėdami generuoti vaizdus su Google Gemini (Nano Banana), įveskite Gemini API raktą Nustatymuose.'
              : 'Norėdami generuoti vaizdus su FLUX (fal.ai), įveskite fal.ai API raktą Nustatymuose.',
          style: const TextStyle(
            fontSize: 14,
            height: 1.45,
            color: AppColors.textSecondary,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Vėliau'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.of(context).pop(true),
            icon: const Icon(Icons.settings_outlined, size: 18),
            label: const Text('Atidaryti nustatymus'),
          ),
        ],
      ),
    );

    if (open == true && mounted) {
      await _openSettings();
    }
  }

  Future<void> _generateDesign() async {
    FocusScope.of(context).unfocus();

    final width = _parsePositiveMetric(_widthController.text);
    final height = _parsePositiveMetric(_heightController.text);
    if (width == null || height == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Įveskite teisingus matmenis: Plotis (m) ir Aukštis (m).'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final settings = await SettingsService.loadAllSettings();
    if (!mounted) {
      return;
    }

    if (settings.activeImageGenApiKey.isEmpty) {
      setState(() {
        _errorMessage =
            '${settings.imageGenProvider.label}: neįvestas API raktas. Įveskite jį Nustatymuose.';
        _isAuthError = true;
      });
      await _showMissingKeyDialog(settings.imageGenProvider);
      return;
    }

    setState(() {
      _isGenerating = true;
      _errorMessage = null;
      _isAuthError = false;
      _showLocalBlueprintFallback = false;
    });

    try {
      final result = await ImageGenerationService.generateDesign(
        settings: settings,
        productType: _productType,
        widthMeters: width,
        heightMeters: height,
        complexity: _complexity,
        description: _descriptionController.text,
        yardPhotoRawBytes: _yardPhotoJpegBytes,
      );

      if (!mounted) {
        return;
      }
      await ProjectMediaService.recordAiDesign(result.jpegBytes);
      if (!mounted) {
        return;
      }
      setState(() {
        _generatedImage = result;
      });
    } on ImageGenerationException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _errorMessage = error.toDisplayMessage();
        _isAuthError = error.isAuthError;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _errorMessage =
            '${settings.imageGenProvider.label}: netikėta klaida – $error';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isGenerating = false;
        });
      }
    }
  }

  Future<void> _saveJpeg() async {
    final generated = _generatedImage;
    if (generated == null || _isSaving) {
      return;
    }
    setState(() => _isSaving = true);
    try {
      final savedLocation = await ImageGenerationService.saveJpegToDevice(
        jpegBytes: generated.jpegBytes,
        fileName: generated.fileName,
      );
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('JPEG išsaugotas: $savedLocation'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Nepavyko išsaugoti JPEG: $error'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  Future<void> _shareJpeg() async {
    final generated = _generatedImage;
    if (generated == null || _isSharing) {
      return;
    }
    setState(() => _isSharing = true);
    try {
      final width = _parsePositiveMetric(_widthController.text) ??
          _productType.defaultWidthMeters;
      final height = _parsePositiveMetric(_heightController.text) ??
          _productType.defaultHeightMeters;
      final caption =
          '${_productType.label} (${formatCompactNumber(width)} × ${formatCompactNumber(height)} m) – ${_complexity.label} · Kalvio Sąmata';
      await ImageGenerationService.shareJpeg(
        jpegBytes: generated.jpegBytes,
        fileName: generated.fileName,
        caption: caption,
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Nepavyko pasidalinti nuotrauka: $error'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isSharing = false);
      }
    }
  }

  void _sendToDiFoto() {
    final generated = _generatedImage;
    if (generated == null) {
      return;
    }
    final width = _parsePositiveMetric(_widthController.text) ??
        _productType.defaultWidthMeters;
    final height = _parsePositiveMetric(_heightController.text) ??
        _productType.defaultHeightMeters;
    final desc = _descriptionController.text.trim();
    final notes = desc.isNotEmpty
        ? '${_productType.label}, ${_complexity.label.toLowerCase()} – $desc'
        : '${_productType.label} (${_complexity.label.toLowerCase()}, DI dizainas)';

    DiFotoHandoff.sendToDiFoto(
      DiFotoTransferPayload(
        imageBytes: generated.jpegBytes,
        imageName: generated.fileName,
        widthMeters: width,
        heightMeters: height,
        notes: notes,
      ),
    );
  }

  Future<void> _openLocalOfflineBlueprint() async {
    final generated = _generatedImage;
    if (generated == null) {
      return;
    }
    final width = _parsePositiveMetric(_widthController.text) ??
        _productType.defaultWidthMeters;
    final height = _parsePositiveMetric(_heightController.text) ??
        _productType.defaultHeightMeters;

    setState(() {
      _errorMessage = null;
      _showLocalBlueprintFallback = false;
    });

    await openLocalOfflineBlueprintFlow(
      context: context,
      sourceImageBytes: generated.jpegBytes,
      widthMeters: width,
      heightMeters: height,
      title: _productType.label,
    );
  }

  Future<void> _createBlueprint1To1() async {
    final generated = _generatedImage;
    if (generated == null || _isExtracting2D) {
      return;
    }

    final mode = await showBlueprintModePickerSheet(context);
    if (mode == null || !mounted) {
      return;
    }

    if (mode == BlueprintCreationMode.localOffline) {
      await _openLocalOfflineBlueprint();
      return;
    }

    final settings = await SettingsService.loadAllSettings();
    if (!mounted) {
      return;
    }

    if (settings.geminiApiKey.trim().isEmpty) {
      setState(() {
        _errorMessage =
            '1:1 DI Blueprint generavimui reikalingas Gemini API raktas (Nano Banana). Įveskite jį Nustatymuose arba rinkitės nemokamą vietinį Blueprint.';
        _isAuthError = true;
        _showLocalBlueprintFallback = true;
      });
      await _showMissingKeyDialog(ImageGenProvider.geminiNanoBanana);
      return;
    }

    await MetalsStore.instance.ensureLoaded();
    if (!mounted) {
      return;
    }

    final width = _parsePositiveMetric(_widthController.text) ??
        _productType.defaultWidthMeters;
    final height = _parsePositiveMetric(_heightController.text) ??
        _productType.defaultHeightMeters;

    setState(() {
      _isExtracting2D = true;
      _errorMessage = null;
      _isAuthError = false;
      _showLocalBlueprintFallback = false;
    });

    try {
      final bpResult = await Blueprint1To1Service.generateBlueprint1To1(
        settings: settings,
        sourceImageBytes: generated.jpegBytes,
        widthMeters: width,
        heightMeters: height,
        title: _productType.label,
        store: MetalsStore.instance,
      );

      if (!mounted) {
        return;
      }

      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (context) => Blueprint1To1Screen(result: bpResult),
        ),
      );
    } on Blueprint1To1Exception catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _errorMessage = error.toDisplayMessage();
        _isAuthError = error.isAuthError;
        _showLocalBlueprintFallback = error.statusCode == 429 ||
            error.toDisplayMessage().toLowerCase().contains('quota') ||
            error.toDisplayMessage().toLowerCase().contains('limit');
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _errorMessage = 'Nepavyko sukurti 1:1 Blueprint brėžinio: $error';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isExtracting2D = false;
        });
      }
    }
  }

  void _openFullScreenZoom(Uint8List jpegBytes) {
    showDialog<void>(
      context: context,
      barrierColor: const Color(0xEB090B0E),
      builder: (context) => Dialog.fullscreen(
        backgroundColor: const Color(0xFF090B0E),
        child: Stack(
          children: [
            Positioned.fill(
              child: InteractiveViewer(
                minScale: 0.8,
                maxScale: 5.0,
                child: Center(
                  child: Image.memory(
                    jpegBytes,
                    fit: BoxFit.contain,
                  ),
                ),
              ),
            ),
            Positioned(
              top: 16,
              right: 16,
              child: SafeArea(
                child: Material(
                  color: const Color(0xCC181C22),
                  shape: const CircleBorder(),
                  child: IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    tooltip: 'Uždaryti',
                    icon: const Icon(
                      Icons.close_rounded,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final desktop = isDesktopLayout(context);

    final generatorChip = ValueListenableBuilder<AiSettings>(
      valueListenable: SettingsService.settingsNotifier,
      builder: (context, settings, _) {
        return Align(
          alignment: Alignment.centerLeft,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: InkWell(
              onTap: _openSettings,
              borderRadius: BorderRadius.circular(999),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: AppColors.accentSoft),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.auto_awesome_rounded,
                      size: 14,
                      color: AppColors.accent,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Generatorius: ${settings.imageGenProvider.label}',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(
                      Icons.settings_outlined,
                      size: 14,
                      color: AppColors.accent,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );

    final parametersCard = Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Gaminio tipas',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final type in DesignerProductType.values)
                  _DesignerChoiceChip(
                    label: type.label,
                    selected: _productType == type,
                    onTap: _isGenerating
                        ? null
                        : () => _selectProductType(type),
                  ),
              ],
            ),
            const SizedBox(height: 16),

            // Plotis ir aukštis
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _widthController,
                    enabled: !_isGenerating,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Plotis (m)',
                      hintText: '4,0',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _heightController,
                    enabled: !_isGenerating,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Aukštis (m)',
                      hintText: '1,8',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Sudėtingumo / biudžeto pasirinkimas (3 mygtukai)
            const Text(
              'Sudėtingumas / biudžetas',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                for (int i = 0; i < DesignComplexity.values.length; i++) ...[
                  Expanded(
                    child: _ComplexityButton(
                      label: DesignComplexity.values[i].label,
                      selected: _complexity == DesignComplexity.values[i],
                      onTap: _isGenerating
                          ? null
                          : () {
                              setState(() {
                                _complexity = DesignComplexity.values[i];
                              });
                            },
                    ),
                  ),
                  if (i < DesignComplexity.values.length - 1)
                    const SizedBox(width: 8),
                ],
              ],
            ),
            const SizedBox(height: 16),

            // Dizaino aprašymas
            TextField(
              controller: _descriptionController,
              enabled: !_isGenerating,
              minLines: 2,
              maxLines: 4,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: const InputDecoration(
                          labelText: 'Dizaino aprašymas',
                          hintText:
                              'pvz., su arka, viduryje rozetės, viršuje ietigaliai, juoda matinė spalva',
                          alignLabelWithHint: true,
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Pasirenkama kliento kiemo nuotrauka
                      if (_yardPhotoJpegBytes == null)
                        OutlinedButton.icon(
                          onPressed:
                              _isGenerating ? null : _showYardPhotoSourceSheet,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.textPrimary,
                            side: const BorderSide(color: AppColors.border),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          icon: const Icon(
                            Icons.add_a_photo_outlined,
                            size: 18,
                            color: AppColors.accent,
                          ),
                          label: const Text(
                            '+ Kliento kiemo foto (nebūtina)',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        )
                      else
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceElevated,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppColors.accentSoft),
                          ),
                          child: Row(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: Image.memory(
                                  _yardPhotoJpegBytes!,
                                  width: 62,
                                  height: 48,
                                  fit: BoxFit.cover,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _yardPhotoName ?? 'Kliento kiemo foto',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Optimizuota: max 1024 px · JPEG 80% (${(_yardPhotoJpegBytes!.length / 1024).round()} KB)',
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                onPressed: _isGenerating
                                    ? null
                                    : () {
                                        setState(() {
                                          _yardPhotoJpegBytes = null;
                                          _yardPhotoName = null;
                                        });
                                      },
                                tooltip: 'Pašalinti kiemo nuotrauką',
                                icon: const Icon(
                                  Icons.close_rounded,
                                  size: 20,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 16),

                      // Pagrindinis generavimo mygtukas
                      FilledButton.icon(
                        onPressed: _isGenerating ? null : _generateDesign,
                        icon: _isGenerating
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  color: Color(0xFF111317),
                                ),
                              )
                            : const Icon(Icons.auto_awesome_rounded),
                        label: Text(
                          _isGenerating
                              ? 'Generuojamas dizainas...'
                              : 'Generuoti dizainą (JPEG)',
                        ),
                      ),
                    ],
                  ),
                ),
              );

    final statusWidgets = <Widget>[
      if (_isGenerating) ...[
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.accentSoft),
          ),
          child: const Row(
            children: [
              CircularProgressIndicator(
                color: AppColors.accent,
                strokeWidth: 2.8,
              ),
              SizedBox(width: 14),
              Expanded(
                child: Text(
                  'DI kuria realistišką kalvystės dizaino vizualizaciją (JPEG)... Tai gali užtrukti 10–30 sekundžių.',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
      if (_errorMessage != null) ...[
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0x1FF87171),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0x66F87171)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.error_outline_rounded,
                    color: Color(0xFFF87171),
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _errorMessage!,
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 1.45,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              if (_showLocalBlueprintFallback && _generatedImage != null) ...[
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: _openLocalOfflineBlueprint,
                  icon: const Icon(Icons.bolt_rounded, size: 18),
                  label: const Text('Kurti nemokamą vietinį Blueprint'),
                ),
              ],
              if (_isAuthError) ...[
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: _openSettings,
                    icon: const Icon(Icons.settings_outlined, size: 17),
                    label: const Text('Atidaryti nustatymus'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    ];

    final Widget? resultCard = _generatedImage == null
        ? null
        : Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 12, 10),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.image_rounded,
                        size: 18,
                        color: AppColors.accent,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Sugeneruotas dizainas (JPEG)',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            Text(
                              '${_generatedImage!.provider.label} · ${_generatedImage!.modelName}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () =>
                            _openFullScreenZoom(_generatedImage!.jpegBytes),
                        tooltip: 'Padidinti per visą ekraną',
                        icon: const Icon(
                          Icons.fullscreen_rounded,
                          color: AppColors.accent,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  color: const Color(0xFF0A0D12),
                  child: AspectRatio(
                    aspectRatio: 4 / 3,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: InteractiveViewer(
                            minScale: 1.0,
                            maxScale: 4.0,
                            child: Image.memory(
                              _generatedImage!.jpegBytes,
                              fit: BoxFit.contain,
                              width: double.infinity,
                            ),
                          ),
                        ),
                        Positioned(
                          bottom: 8,
                          right: 8,
                          child: IgnorePointer(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xB3111317),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                desktop
                                    ? 'Priartinkite pelės ratuku'
                                    : 'Priartinkite dviem pirštais',
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _isSaving ? null : _saveJpeg,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.textPrimary,
                                side: const BorderSide(color: AppColors.border),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 12,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              icon: const Icon(
                                Icons.download_rounded,
                                size: 18,
                                color: AppColors.accent,
                              ),
                              label: Text(
                                _isSaving ? 'Saugoma...' : 'Išsaugoti JPEG',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _isSharing ? null : _shareJpeg,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.textPrimary,
                                side: const BorderSide(color: AppColors.border),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 12,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              icon: const Icon(
                                Icons.share_rounded,
                                size: 18,
                                color: AppColors.accent,
                              ),
                              label: Text(
                                _isSharing ? 'Ruošiama...' : 'Dalintis',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (_isExtracting2D)
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceElevated,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppColors.accentSoft),
                          ),
                          child: const Row(
                            children: [
                              SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.3,
                                  color: AppColors.accent,
                                ),
                              ),
                              SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  'Kuriamas 1:1 techninis brėžinys...',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        FilledButton.icon(
                          onPressed: _createBlueprint1To1,
                          icon: const Icon(
                            Icons.architecture_rounded,
                            size: 19,
                          ),
                          label:
                              const Text('Sukurti 1:1 Blueprint brėžinį'),
                        ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: _isExtracting2D ? null : _sendToDiFoto,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.accent,
                          side: const BorderSide(color: AppColors.accent),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 14,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        icon: const Icon(Icons.calculate_rounded, size: 19),
                        label: const Text(
                          'Skaičiuoti kainą (DI Foto)',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );

    return Scaffold(
      appBar: AppBar(
        title: const Text('DI Dizaineris'),
        actions: [
          if (!desktop) const AppToolsButton(compact: true),
          if (!desktop) const AppSettingsButton(),
          if (!desktop) const AppVersionBadge(),
        ],
      ),
      body: SafeArea(
        child: desktop
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 920),
                          child: resultCard ??
                              Container(
                                height: 460,
                                padding: const EdgeInsets.all(32),
                                decoration: BoxDecoration(
                                  color: AppColors.surface,
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(color: AppColors.border),
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(16),
                                      decoration: BoxDecoration(
                                        color: AppColors.accentSoft,
                                        borderRadius: BorderRadius.circular(18),
                                      ),
                                      child: const Icon(
                                        Icons.auto_awesome_rounded,
                                        size: 38,
                                        color: AppColors.accent,
                                      ),
                                    ),
                                    const SizedBox(height: 18),
                                    const Text(
                                      'DI kalvystės dizaino studija',
                                      style: TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    const Text(
                                      'Dešiniajame skydelyje pasirinkite gaminio tipą, matmenis bei aprašymą ir paspauskite „Generuoti dizainą (JPEG)“.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 14,
                                        height: 1.45,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                    ...statusWidgets,
                                  ],
                                ),
                              ),
                        ),
                      ),
                    ),
                  ),
                  Container(
                    key: const Key('di_dizaineris_desktop_panel'),
                    width: 400,
                    decoration: const BoxDecoration(
                      color: AppColors.surface,
                      border: Border(
                        left: BorderSide(color: AppColors.border, width: 1),
                      ),
                    ),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          generatorChip,
                          const SizedBox(height: 14),
                          parametersCard,
                          if (resultCard != null) ...statusWidgets,
                        ],
                      ),
                    ),
                  ),
                ],
              )
            : SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    generatorChip,
                    const SizedBox(height: 14),
                    parametersCard,
                    ...statusWidgets,
                    if (resultCard != null) ...[
                      const SizedBox(height: 18),
                      resultCard,
                    ],
                  ],
                ),
              ),
      ),
    );
  }
}

class _DesignerChoiceChip extends StatelessWidget {
  const _DesignerChoiceChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? AppColors.accent : AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? AppColors.accent : AppColors.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: selected ? const Color(0xFF111317) : AppColors.textPrimary,
          ),
        ),
      ),
    );
  }
}

class _ComplexityButton extends StatelessWidget {
  const _ComplexityButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? AppColors.accentSoft : AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? AppColors.accent : AppColors.border,
            width: selected ? 1.4 : 1.0,
          ),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: selected ? AppColors.accent : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}
