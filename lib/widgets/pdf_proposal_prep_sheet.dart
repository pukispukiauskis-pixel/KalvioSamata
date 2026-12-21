import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models/estimate.dart';
import '../screens/pdf_preview_screen.dart';
import '../screens/settings_screen.dart';
import '../services/image_generation_service.dart';
import '../services/pdf_proposal_service.dart';
import '../services/project_media_service.dart';
import '../services/settings_service.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';

Future<void> showPdfProposalPrepSheet({
  required BuildContext context,
  required Estimate estimate,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) => _PdfProposalPrepSheet(estimate: estimate),
  );
}

class _PdfProposalPrepSheet extends StatefulWidget {
  const _PdfProposalPrepSheet({required this.estimate});

  final Estimate estimate;

  @override
  State<_PdfProposalPrepSheet> createState() => _PdfProposalPrepSheetState();
}

class _PdfProposalPrepSheetState extends State<_PdfProposalPrepSheet> {
  final TextEditingController _clientNameController = TextEditingController();
  final ImagePicker _imagePicker = ImagePicker();

  bool _includeVat = false;
  PdfDetailLevel _detailLevel = PdfDetailLevel.summaryOnly;
  bool _includeAiPhoto = true;
  bool _includeBlueprint = true;
  bool _includePricing = true;

  Uint8List? _aiPhotoBytes;
  Uint8List? _blueprintBytes;
  AiSettings _settings = const AiSettings();
  bool _isLoadingMedia = true;
  bool _isGenerating = false;

  @override
  void initState() {
    super.initState();
    _loadMediaAndSettings();
  }

  @override
  void dispose() {
    _clientNameController.dispose();
    super.dispose();
  }

  Future<void> _loadMediaAndSettings() async {
    final settings = await SettingsService.loadAllSettings();

    final aiBytes = await ProjectMediaService.resolveEstimateImageBytes(
      localPath: widget.estimate.aiVisualizationPath,
      base64Data: widget.estimate.imageBase64,
      fallbackMemoryBytes: ProjectMediaService.latestAiDesignBytes,
    );

    final bpBytes = await ProjectMediaService.resolveEstimateImageBytes(
      localPath: widget.estimate.blueprintImagePath,
      base64Data: widget.estimate.blueprintBase64,
      fallbackMemoryBytes: ProjectMediaService.latestBlueprintBytes,
    );

    if (!mounted) {
      return;
    }
    setState(() {
      _settings = settings;
      _aiPhotoBytes = aiBytes;
      _blueprintBytes = bpBytes;
      _includeAiPhoto = aiBytes != null;
      _includeBlueprint = bpBytes != null;
      _isLoadingMedia = false;
    });
  }

  Future<void> _pickManualAiPhoto() async {
    try {
      final picked = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1200,
        maxHeight: 1200,
        imageQuality: 85,
      );
      if (picked == null) {
        return;
      }
      final raw = await picked.readAsBytes();
      final prepared = ImageGenerationService.prepareYardPhotoJpeg(
        raw,
        maxDimension: 1200,
        quality: 85,
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _aiPhotoBytes = prepared;
        _includeAiPhoto = true;
      });
    } catch (_) {
      // Ignore picker cancel/error
    }
  }

  Future<void> _openContactsSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => const SettingsScreen(),
      ),
    );
    final updated = await SettingsService.loadAllSettings();
    if (mounted) {
      setState(() => _settings = updated);
    }
  }

  Future<void> _generateAndOpenPreview() async {
    if (_isGenerating) {
      return;
    }
    if (!_includeAiPhoto && !_includeBlueprint && !_includePricing) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pažymėkite bent vieną dalį, kurią įtraukti į PDF.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() => _isGenerating = true);
    try {
      final now = DateTime.now();
      final pdfBytes = await PdfProposalService.generateProposalPdf(
        estimate: widget.estimate,
        settings: _settings,
        options: PdfProposalOptions(
          clientName: _clientNameController.text.trim(),
          includeVat: _includeVat,
          detailLevel: _detailLevel,
          includeAiPhoto: _includeAiPhoto && _aiPhotoBytes != null,
          includeBlueprint: _includeBlueprint && _blueprintBytes != null,
          includePricing: _includePricing,
          aiPhotoBytes: _aiPhotoBytes,
          blueprintBytes: _blueprintBytes,
          issueDate: now,
        ),
      );

      final fileName = PdfProposalService.buildFileName(
        widget.estimate.title,
        date: now,
      );

      if (!mounted) {
        return;
      }

      final nav = Navigator.of(context);
      nav.pop();
      await nav.push<void>(
        MaterialPageRoute(
          builder: (context) => PdfPreviewScreen(
            pdfBytes: pdfBytes,
            fileName: fileName,
            proposalTitle: widget.estimate.title.isNotEmpty
                ? widget.estimate.title
                : 'Kalvystės gaminys',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _isGenerating = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Nepavyko sugeneruoti PDF: $error'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final netTotal = widget.estimate.finalTotalEur;
    final displayTotal = _includeVat ? netTotal * 1.21 : netTotal;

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
                const Expanded(
                  child: Text(
                    'PDF pasiūlymas klientui',
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: _openContactsSettings,
                  icon: const Icon(Icons.badge_outlined, size: 17),
                  label: const Text('Kontaktai'),
                ),
              ],
            ),
            Text(
              _settings.businessName.isNotEmpty
                  ? 'Rengėjas: ${_settings.businessName}'
                  : 'Patarimas: įveskite savo kontaktus Nustatymuose',
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 14),

            // 1. Kliento vardas / objekto pavadinimas
            TextField(
              controller: _clientNameController,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Kliento vardas / objekto pavadinimas (nebūtina)',
                hintText: 'pvz., Jonas Jonaitis · Kaunas',
                prefixIcon: Icon(Icons.person_outline_rounded),
              ),
            ),
            const SizedBox(height: 14),

            // 2. PVM pasirinkimas
            const Text(
              'PVM pasirinkimas',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: _PrepChoiceButton(
                    label: 'Be PVM',
                    selected: !_includeVat,
                    onTap: () => setState(() => _includeVat = false),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _PrepChoiceButton(
                    label: 'Rodyti su PVM (21%)',
                    selected: _includeVat,
                    onTap: () => setState(() => _includeVat = true),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // 3. Detalumo pasirinkimas
            const Text(
              'Kainos ir medžiagų detalumas',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 6),
            for (final level in PdfDetailLevel.values) ...[
              Material(
                color: _detailLevel == level
                    ? AppColors.accentSoft
                    : AppColors.surfaceElevated,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(
                    color: _detailLevel == level
                        ? AppColors.accent
                        : AppColors.border,
                  ),
                ),
                child: InkWell(
                  onTap: () => setState(() => _detailLevel = level),
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          _detailLevel == level
                              ? Icons.radio_button_checked_rounded
                              : Icons.radio_button_off_rounded,
                          size: 19,
                          color: _detailLevel == level
                              ? AppColors.accent
                              : AppColors.textSecondary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            level.label,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: _detailLevel == level
                                  ? AppColors.accent
                                  : AppColors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
            ],
            const SizedBox(height: 8),

            // 4. Ką įtraukti į PDF (varnelės)
            const Text(
              'Ką įtraukti į PDF (3 viename)',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 6),
            if (_isLoadingMedia)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 14),
                child: Center(
                  child: CircularProgressIndicator(
                    color: AppColors.accent,
                    strokeWidth: 2.5,
                  ),
                ),
              )
            else ...[
              _IncludeCheckTile(
                title: 'DI Dizainerio nuotrauka (JPEG)',
                subtitle: _aiPhotoBytes != null
                    ? 'Paruošta įtraukimui'
                    : 'Nesugeneruota šiam projektui (galite prisegti iš galerijos)',
                value: _includeAiPhoto && _aiPhotoBytes != null,
                onChanged: _aiPhotoBytes != null
                    ? (v) => setState(() => _includeAiPhoto = v)
                    : null,
                trailing: TextButton(
                  onPressed: _pickManualAiPhoto,
                  child: Text(_aiPhotoBytes != null ? 'Keisti' : 'Įkelti'),
                ),
              ),
              const SizedBox(height: 6),
              _IncludeCheckTile(
                title: '2D Blueprint techninis brėžinys',
                subtitle: _blueprintBytes != null
                    ? 'Automatiškai užfiksuotas iš 2D drobės'
                    : 'Sukurkite arba perkelkite brėžinį iš skilties „Dizainas“',
                value: _includeBlueprint && _blueprintBytes != null,
                onChanged: _blueprintBytes != null
                    ? (v) => setState(() => _includeBlueprint = v)
                    : null,
              ),
              const SizedBox(height: 6),
              _IncludeCheckTile(
                title: 'Sąmata ir kaina',
                subtitle: _includeVat
                    ? 'Galutinė suma su PVM (21%): ${formatDecimal(displayTotal)} €'
                    : 'Galutinė kaina (be PVM): ${formatDecimal(displayTotal)} €',
                value: _includePricing,
                onChanged: (v) => setState(() => _includePricing = v),
              ),
            ],
            const SizedBox(height: 16),

            FilledButton.icon(
              onPressed:
                  (_isLoadingMedia || _isGenerating) ? null : _generateAndOpenPreview,
              icon: _isGenerating
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Color(0xFF111317),
                      ),
                    )
                  : const Icon(Icons.picture_as_pdf_rounded),
              label: Text(
                _isGenerating
                    ? 'Generuojamas PDF...'
                    : 'Generuoti PDF pasiūlymą',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PrepChoiceButton extends StatelessWidget {
  const _PrepChoiceButton({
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
      borderRadius: BorderRadius.circular(11),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? AppColors.accent : AppColors.surfaceElevated,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: selected ? AppColors.accent : AppColors.border,
          ),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            color: selected ? const Color(0xFF111317) : AppColors.textPrimary,
          ),
        ),
      ),
    );
  }
}

class _IncludeCheckTile extends StatelessWidget {
  const _IncludeCheckTile({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    this.trailing,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surfaceElevated,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: value ? AppColors.accentSoft : AppColors.border,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          children: [
            Checkbox(
              value: value,
              onChanged:
                  onChanged != null ? (v) => onChanged!(v ?? false) : null,
              activeColor: AppColors.accent,
              checkColor: const Color(0xFF111317),
            ),
            Expanded(
              child: InkWell(
                onTap: onChanged != null ? () => onChanged!(!value) : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: onChanged != null
                              ? AppColors.textPrimary
                              : AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (trailing != null) trailing!,
          ],
        ),
      ),
    );
  }
}
