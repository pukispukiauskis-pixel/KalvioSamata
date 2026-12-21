import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../services/blueprint_1to1_service.dart';
import '../services/di_foto_handoff.dart';
import '../services/estimate_storage.dart';
import '../services/gemini_photo_service.dart';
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
import 'samata_editor_screen.dart';
import 'settings_screen.dart';

class DiFotoScreen extends StatefulWidget {
  const DiFotoScreen({super.key});

  @override
  State<DiFotoScreen> createState() => _DiFotoScreenState();
}

class _DiFotoScreenState extends State<DiFotoScreen> {
  final ImagePicker _imagePicker = ImagePicker();
  final TextEditingController _widthController = TextEditingController();
  final TextEditingController _heightController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();

  Uint8List? _imageBytes;
  String? _imageName;
  bool _isAnalyzing = false;
  bool _isExtracting2D = false;
  String? _errorMessage;
  bool _isMissingOrInvalidKeyError = false;
  bool _showLocalBlueprintFallback = false;
  DiPhotoAnalysisResult? _result;

  @override
  void initState() {
    super.initState();
    SettingsService.loadAllSettings();
    MetalsStore.instance.ensureLoaded();
    DiFotoHandoff.pendingPayload.addListener(_handleIncomingHandoff);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _handleIncomingHandoff();
    });
  }

  @override
  void dispose() {
    DiFotoHandoff.pendingPayload.removeListener(_handleIncomingHandoff);
    _widthController.dispose();
    _heightController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  void _handleIncomingHandoff() {
    final payload = DiFotoHandoff.consume();
    if (payload == null || !mounted) {
      return;
    }
    setState(() {
      _imageBytes = payload.imageBytes;
      _imageName = payload.imageName;
      _widthController.text = formatCompactNumber(payload.widthMeters);
      _heightController.text = formatCompactNumber(payload.heightMeters);
      _notesController.text = payload.notes;
      _result = null;
      _errorMessage = null;
      _isMissingOrInvalidKeyError = false;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Dizainas ir matmenys perkelti iš „DI Dizaineris“. Paspauskite „Skaičiuoti preliminarią kainą“.',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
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

  Future<void> _pickImage(ImageSource source) async {
    try {
      final effectiveSource =
          (!kIsWeb &&
                  defaultTargetPlatform == TargetPlatform.windows &&
                  source == ImageSource.camera)
              ? ImageSource.gallery
              : source;
      final picked = await _imagePicker.pickImage(
        source: effectiveSource,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 82,
      );
      if (picked == null) {
        return;
      }

      final bytes = await picked.readAsBytes();
      if (!mounted) {
        return;
      }

      setState(() {
        _imageBytes = bytes;
        _imageName = picked.name;
        _result = null;
        _errorMessage = null;
        _isMissingOrInvalidKeyError = false;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Nepavyko pasirinkti paveikslėlio: $error'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => const SettingsScreen(),
      ),
    );
    await SettingsService.loadAllSettings();
    if (mounted && _isMissingOrInvalidKeyError) {
      setState(() {
        _errorMessage = null;
        _isMissingOrInvalidKeyError = false;
      });
    }
  }

  Future<void> _showMissingApiKeyDialog(AiAnalysisProvider provider) async {
    final openSettings = await showDialog<bool>(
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
            Expanded(child: Text('Reikalingas ${provider.label} API raktas')),
          ],
        ),
        content: Text(
          'Kad DI galėtų analizuoti nuotraukas ir eskizus, pirmiausia įveskite savo ${provider.label} API raktą Nustatymuose.',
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

    if (openSettings == true && mounted) {
      await _openSettings();
    }
  }

  Future<void> _analyzeDesign() async {
    FocusScope.of(context).unfocus();

    if (_imageBytes == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pirmiausia nufotografuokite arba įkelkite paveikslėlį.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final width = _parsePositiveMetric(_widthController.text);
    final height = _parsePositiveMetric(_heightController.text);
    if (width == null || height == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Įveskite privalomus gaminio matmenis: Plotis (m) ir Aukštis (m).'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final settings = await SettingsService.loadAllSettings();
    if (!mounted) {
      return;
    }

    if (settings.activeAnalysisApiKey.isEmpty) {
      setState(() {
        _errorMessage =
            'Neįvestas ${settings.analysisProvider.label} API raktas. Įveskite jį Nustatymuose, kad galėtumėte pradėti analizę.';
        _isMissingOrInvalidKeyError = true;
      });
      await _showMissingApiKeyDialog(settings.analysisProvider);
      return;
    }

    await MetalsStore.instance.ensureLoaded();
    if (!mounted) {
      return;
    }

    setState(() {
      _isAnalyzing = true;
      _errorMessage = null;
      _isMissingOrInvalidKeyError = false;
      _showLocalBlueprintFallback = false;
      _result = null;
    });

    try {
      final mimeType =
          GeminiPhotoService.detectMimeType(_imageName, _imageBytes!);
      final result = await GeminiPhotoService.analyzePhotoWithSettings(
        settings: settings,
        imageBytes: _imageBytes!,
        mimeType: mimeType,
        widthMeters: width,
        heightMeters: height,
        notes: _notesController.text,
        store: MetalsStore.instance,
      );

      if (!mounted) {
        return;
      }
      setState(() {
        _result = result;
      });
    } on GeminiApiException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _errorMessage = error.message;
        _isMissingOrInvalidKeyError = error.isAuthError;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _errorMessage = 'Įvyko klaida analizuojant vaizdą: $error';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isAnalyzing = false;
        });
      }
    }
  }

  Future<void> _transferToEstimate() async {
    final result = _result;
    if (result == null) {
      return;
    }

    await MetalsStore.instance.ensureLoaded();
    final width = _parsePositiveMetric(_widthController.text) ?? 1.0;
    final height = _parsePositiveMetric(_heightController.text) ?? 1.0;

    String? aiVisPath;
    String? aiImageBase64;
    if (_imageBytes != null) {
      aiVisPath = await ProjectMediaService.recordAiDesign(_imageBytes!);
      aiImageBase64 = ProjectMediaService.encodeImageToBase64Jpeg(_imageBytes!);
    }

    final estimate = result
        .toEstimate(
          store: MetalsStore.instance,
          widthMeters: width,
          heightMeters: height,
          notes: _notesController.text,
        )
        .copyWith(
          aiVisualizationPath: aiVisPath,
          imageBase64: aiImageBase64,
        );

    await EstimateStorage().upsertEstimate(estimate);
    if (!mounted) {
      return;
    }

    final editorResult = await Navigator.of(context).push<SamataEditorResult>(
      MaterialPageRoute(
        builder: (context) => SamataEditorScreen(initialEstimate: estimate),
      ),
    );

    if (!mounted || editorResult == null) {
      return;
    }

    final message = editorResult == SamataEditorResult.deleted
        ? 'Sąmata ištrinta.'
        : 'Sąmata išsaugota.';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _openLocalOfflineBlueprint() async {
    if (_imageBytes == null) {
      return;
    }
    final width = _parsePositiveMetric(_widthController.text);
    final height = _parsePositiveMetric(_heightController.text);
    if (width == null || height == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Įveskite privalomus matmenis: Plotis (m) ir Aukštis (m).',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    setState(() {
      _errorMessage = null;
      _showLocalBlueprintFallback = false;
    });
    await openLocalOfflineBlueprintFlow(
      context: context,
      sourceImageBytes: _imageBytes!,
      widthMeters: width,
      heightMeters: height,
      title: _notesController.text.trim().isNotEmpty
          ? _notesController.text.trim()
          : 'Kalvystės gaminys',
    );
  }

  Future<void> _createBlueprint1To1() async {
    if (_imageBytes == null || _isExtracting2D) {
      return;
    }

    final width = _parsePositiveMetric(_widthController.text);
    final height = _parsePositiveMetric(_heightController.text);
    if (width == null || height == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Įveskite privalomus matmenis: Plotis (m) ir Aukštis (m).',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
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
        _isMissingOrInvalidKeyError = true;
        _showLocalBlueprintFallback = true;
      });
      await _showMissingApiKeyDialog(AiAnalysisProvider.gemini);
      return;
    }

    await MetalsStore.instance.ensureLoaded();
    if (!mounted) {
      return;
    }

    setState(() {
      _isExtracting2D = true;
      _errorMessage = null;
      _isMissingOrInvalidKeyError = false;
      _showLocalBlueprintFallback = false;
    });

    try {
      final bpResult = await Blueprint1To1Service.generateBlueprint1To1(
        settings: settings,
        sourceImageBytes: _imageBytes!,
        widthMeters: width,
        heightMeters: height,
        title: _notesController.text.trim().isNotEmpty
            ? _notesController.text.trim()
            : 'Kalvystės gaminys',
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
        _isMissingOrInvalidKeyError = error.isAuthError;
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

  @override
  Widget build(BuildContext context) {
    final width = _parsePositiveMetric(_widthController.text);
    final height = _parsePositiveMetric(_heightController.text);
    final area = (width != null && height != null) ? width * height : null;

    final desktop = isDesktopLayout(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('DI Foto'),
        actions: [
          if (!desktop) const AppToolsButton(),
          if (!desktop) const AppSettingsButton(),
          if (!desktop) const AppVersionBadge(),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
          child: DesktopCenteredBody(
            maxWidth: 900,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
              // Aktyvaus analizės tiekėjo etiketė (paspaudus atidaro Nustatymus)
              ValueListenableBuilder<AiSettings>(
                valueListenable: SettingsService.settingsNotifier,
                builder: (context, settings, _) {
                  return Align(
                    alignment: Alignment.centerLeft,
                    child: InkWell(
                      onTap: _openSettings,
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.tune_rounded,
                              size: 14,
                              color: AppColors.accent,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Analizė: ${settings.analysisProvider.label}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: AppColors.textSecondary,
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 12),

              // 1. Du aiškūs mygtukai viršuje: Fotografuoti ir Įkelti foto / DI dizainą
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _isAnalyzing
                          ? null
                          : () => _pickImage(ImageSource.camera),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 14,
                        ),
                      ),
                      icon: const Icon(Icons.photo_camera_rounded, size: 20),
                      label: const Text(
                        'Fotografuoti',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isAnalyzing
                          ? null
                          : () => _pickImage(ImageSource.gallery),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.accent,
                        side: const BorderSide(color: AppColors.accent),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 14,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      icon: const Icon(Icons.photo_library_rounded, size: 20),
                      label: const Text(
                        'Įkelti foto / DI dizainą',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // 2. Paveikslėlio peržiūra
              Container(
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppColors.border),
                ),
                clipBehavior: Clip.antiAlias,
                child: _imageBytes != null
                    ? Stack(
                        children: [
                          AspectRatio(
                            aspectRatio: 16 / 10,
                            child: Image.memory(
                              _imageBytes!,
                              fit: BoxFit.cover,
                              width: double.infinity,
                            ),
                          ),
                          Positioned(
                            top: 10,
                            right: 10,
                            child: Material(
                              color: const Color(0xCC111317),
                              shape: const CircleBorder(),
                              child: IconButton(
                                onPressed: _isAnalyzing
                                    ? null
                                    : () {
                                        setState(() {
                                          _imageBytes = null;
                                          _imageName = null;
                                          _result = null;
                                        });
                                      },
                                tooltip: 'Pašalinti paveikslėlį',
                                icon: const Icon(
                                  Icons.close_rounded,
                                  color: Colors.white,
                                  size: 20,
                                ),
                              ),
                            ),
                          ),
                        ],
                      )
                    : const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 28,
                        ),
                        child: Column(
                          children: [
                            Icon(
                              Icons.add_photo_alternate_outlined,
                              size: 40,
                              color: AppColors.accent,
                            ),
                            SizedBox(height: 10),
                            Text(
                              'Nufotografuokite esamą gaminį arba įkelkite DI sukurtą eskizą iš galerijos',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13.5,
                                height: 1.4,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
              ),
              const SizedBox(height: 16),

              // 3. Privalomi matmenys ir pasirenkamos pastabos
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Gaminio matmenys ir pastabos',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _widthController,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              onChanged: (_) => setState(() {}),
                              decoration: const InputDecoration(
                                labelText: 'Plotis (m)',
                                hintText: 'pvz., 4,0',
                                suffixText: 'm',
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: _heightController,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              onChanged: (_) => setState(() {}),
                              decoration: const InputDecoration(
                                labelText: 'Aukštis (m)',
                                hintText: 'pvz., 1,8',
                                suffixText: 'm',
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (area != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          'Orientacinis plotas: ${formatDecimal(area)} m²',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.accent,
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      TextField(
                        controller: _notesController,
                        textCapitalization: TextCapitalization.sentences,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'Pastabos',
                          hintText:
                              'pvz., Stumdomi vartai, Dvivėriai, Balkonas, DI dizainas',
                          prefixIcon: Icon(Icons.notes_rounded),
                        ),
                      ),
                      const SizedBox(height: 18),
                      FilledButton.icon(
                        onPressed: _isAnalyzing ? null : _analyzeDesign,
                        icon: const Icon(Icons.auto_awesome_rounded),
                        label: const Text('Skaičiuoti preliminarią kainą'),
                      ),
                    ],
                  ),
                ),
              ),

              // 4. Krovimo būsena
              if (_isAnalyzing) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: AppColors.accentSoft, width: 1.4),
                  ),
                  child: const Column(
                    children: [
                      CircularProgressIndicator(color: AppColors.accent),
                      SizedBox(height: 16),
                      Text(
                        'DI analizuoja dizainą ir skaičiuoja sąmatą...',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      SizedBox(height: 6),
                      Text(
                        'Parenkami profiliai iš jūsų Metalų katalogo ir vertinamas darbo sudėtingumas.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // 5. Klaidos kortelė (su mygtuku į Nustatymus, jei trūksta / blogas API raktas)
              if (_errorMessage != null && !_isAnalyzing) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(16),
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
                            size: 22,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _errorMessage!,
                              style: const TextStyle(
                                fontSize: 13.5,
                                height: 1.4,
                                color: Color(0xFFFCA5A5),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (_showLocalBlueprintFallback && _imageBytes != null) ...[
                        const SizedBox(height: 10),
                        FilledButton.icon(
                          onPressed: _openLocalOfflineBlueprint,
                          icon: const Icon(Icons.bolt_rounded, size: 18),
                          label: const Text('Kurti nemokamą vietinį Blueprint'),
                        ),
                      ],
                      if (_isMissingOrInvalidKeyError) ...[
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: _openSettings,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.accent,
                            side: const BorderSide(color: AppColors.accent),
                          ),
                          icon: const Icon(Icons.settings_outlined, size: 18),
                          label: const Text('Atidaryti nustatymus'),
                        ),
                      ],
                    ],
                  ),
                ),
              ],

              // 6. DI Analizės rezultatai + mygtukai „Perkelti į sąmatą“ ir „Sukurti 1:1 Blueprint brėžinį“
              if (_result != null && !_isAnalyzing) ...[
                const SizedBox(height: 18),
                _AnalysisResultSection(
                  result: _result!,
                  isExtracting2D: _isExtracting2D,
                  onTransferToEstimate: _transferToEstimate,
                  onTransferTo2D: _createBlueprint1To1,
                ),
              ],
            ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AnalysisResultSection extends StatelessWidget {
  const _AnalysisResultSection({
    required this.result,
    required this.isExtracting2D,
    required this.onTransferToEstimate,
    required this.onTransferTo2D,
  });

  final DiPhotoAnalysisResult result;
  final bool isExtracting2D;
  final VoidCallback onTransferToEstimate;
  final VoidCallback onTransferTo2D;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Aprašymo kortelė
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(
                      Icons.auto_awesome_rounded,
                      size: 20,
                      color: AppColors.accent,
                    ),
                    SizedBox(width: 8),
                    Text(
                      'DI įvertinimas',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  result.description.isEmpty
                      ? 'Analizė atlikta pagal pateiktą vaizdą ir matmenis.'
                      : result.description,
                  style: const TextStyle(
                    fontSize: 14,
                    height: 1.45,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        // Medžiagų sąrašo kortelė
        Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Parinktos medžiagos (${result.materials.length})',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 12),
                for (int i = 0; i < result.materials.length; i++) ...[
                  _MaterialResultRow(material: result.materials[i]),
                  if (i < result.materials.length - 1)
                    const Divider(height: 16, color: AppColors.border),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        // Preliminarios kainos ir svorio suvestinė
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.accent, width: 1.3),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SummaryRow(
                label: 'Bendras metalo svoris',
                value: '${formatDecimal(result.totalWeightKg)} kg',
              ),
              const SizedBox(height: 8),
              _SummaryRow(
                label: 'Medžiagų kaina (be atraižų)',
                value: '${formatDecimal(result.totalMaterialsCostEur)} €',
              ),
              const SizedBox(height: 8),
              _SummaryRow(
                label: 'Preliminari darbo kaina',
                value:
                    '${formatDecimal(result.laborCostMin, decimals: 0)} – ${formatDecimal(result.laborCostMax, decimals: 0)} €',
              ),
              const Divider(height: 22, color: AppColors.border),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Galutinė kaina',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  Text(
                    '${formatDecimal(result.totalCostMin, decimals: 0)} – ${formatDecimal(result.totalCostMax, decimals: 0)} €',
                    style: const TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w900,
                      color: AppColors.accent,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: isExtracting2D ? null : onTransferToEstimate,
                icon: const Icon(Icons.calculate_rounded),
                label: const Text('Perkelti į sąmatą'),
              ),
              const SizedBox(height: 10),
              if (isExtracting2D)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceElevated,
                    borderRadius: BorderRadius.circular(14),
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
                OutlinedButton.icon(
                  onPressed: onTransferTo2D,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF7DD3FC),
                    backgroundColor: const Color(0xFF0D2B4E),
                    side: const BorderSide(color: Color(0xFF38BDF8)),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: const Icon(Icons.architecture_rounded, size: 20),
                  label: const Text(
                    'Sukurti 1:1 Blueprint brėžinį',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MaterialResultRow extends StatelessWidget {
  const _MaterialResultRow({required this.material});

  final DiPhotoMaterial material;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                material.name,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '${formatCompactNumber(material.quantity)} ${material.unit}  ·  ${formatDecimal(material.weightKg)} kg',
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Text(
          '${formatDecimal(material.costEur)} €',
          style: const TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w800,
            color: AppColors.accent,
          ),
        ),
      ],
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 13.5,
            color: AppColors.textSecondary,
          ),
        ),
        Text(
          value,
          style: const TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
      ],
    );
  }
}
