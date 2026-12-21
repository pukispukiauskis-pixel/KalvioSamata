import 'package:flutter/material.dart';

import '../models/cutting_plan.dart';
import '../models/estimate.dart';
import '../models/project_tracking.dart';
import '../services/settings_service.dart';
import '../services/supabase_sync_service.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../utils/responsive.dart';
import '../widgets/app_version_badge.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  // Block 1: DI Analizė ir Sąmata
  AiAnalysisProvider _analysisProvider = AiAnalysisProvider.gemini;
  final TextEditingController _geminiKeyController = TextEditingController();
  final TextEditingController _geminiAnalysisModelController =
      TextEditingController();
  final TextEditingController _openaiKeyController = TextEditingController();
  final TextEditingController _openaiModelController = TextEditingController();
  final TextEditingController _anthropicKeyController = TextEditingController();
  final TextEditingController _anthropicModelController =
      TextEditingController();

  // Block 2: DI Dizaineris (vaizdų generavimas)
  ImageGenProvider _imageGenProvider = ImageGenProvider.geminiNanoBanana;
  final TextEditingController _geminiImageModelController =
      TextEditingController();
  final TextEditingController _falKeyController = TextEditingController();
  final TextEditingController _fluxModelController = TextEditingController();

  // Block 3: Mano kontaktai (PDF pasiūlymams)
  final TextEditingController _businessNameController = TextEditingController();
  final TextEditingController _businessPhoneController = TextEditingController();
  final TextEditingController _businessEmailController = TextEditingController();
  final TextEditingController _businessCityNoteController =
      TextEditingController();

  // Block 4: Gamybos standartai (Pjovimo schemai)
  FrameJointType _defaultJointType = FrameJointType.butt90;
  final TextEditingController _defaultHingeGapController =
      TextEditingController(text: '25');
  final TextEditingController _defaultCenterGapController =
      TextEditingController(text: '20');

  // Block 5: Suvirinimo ir šlifavimo sąnaudos
  WeldingCostMode _defaultWeldingCostMode = WeldingCostMode.percentOfMetal;
  final TextEditingController _defaultWeldingPercentController =
      TextEditingController(text: '5');
  final TextEditingController _defaultWeldingFixedController =
      TextEditingController(text: '25');

  // Block 6: Uždarbio tikslas ir sąnaudos (Planas vs. Faktas)
  final TextEditingController _targetHourlyRateController =
      TextEditingController(text: '25');
  OverheadMode _defaultOverheadMode = OverheadMode.percentOfMetal;
  final TextEditingController _defaultOverheadPercentController =
      TextEditingController(text: '7');
  final TextEditingController _defaultOverheadPerHourController =
      TextEditingController(text: '2,5');

  bool _obscureGeminiKey = true;
  bool _obscureOpenaiKey = true;
  bool _obscureAnthropicKey = true;
  bool _obscureFalKey = true;
  bool _isLoading = true;
  DateTime? _lastObservedSyncAt;

  @override
  void initState() {
    super.initState();
    _lastObservedSyncAt =
        SupabaseSyncService.instance.stateNotifier.value.lastSyncedAt;
    SupabaseSyncService.instance.stateNotifier.addListener(_onCloudSyncChanged);
    _loadSettings();
  }

  void _onCloudSyncChanged() {
    final syncState = SupabaseSyncService.instance.stateNotifier.value;
    if (syncState.status == CloudSyncStatus.synced &&
        syncState.lastSyncedAt != null &&
        syncState.lastSyncedAt != _lastObservedSyncAt) {
      _lastObservedSyncAt = syncState.lastSyncedAt;
      _loadSettings();
    }
  }

  @override
  void dispose() {
    SupabaseSyncService.instance.stateNotifier
        .removeListener(_onCloudSyncChanged);
    _geminiKeyController.dispose();
    _geminiAnalysisModelController.dispose();
    _openaiKeyController.dispose();
    _openaiModelController.dispose();
    _anthropicKeyController.dispose();
    _anthropicModelController.dispose();
    _geminiImageModelController.dispose();
    _falKeyController.dispose();
    _fluxModelController.dispose();
    _businessNameController.dispose();
    _businessPhoneController.dispose();
    _businessEmailController.dispose();
    _businessCityNoteController.dispose();
    _defaultHingeGapController.dispose();
    _defaultCenterGapController.dispose();
    _defaultWeldingPercentController.dispose();
    _defaultWeldingFixedController.dispose();
    _targetHourlyRateController.dispose();
    _defaultOverheadPercentController.dispose();
    _defaultOverheadPerHourController.dispose();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    final settings = await SettingsService.loadAllSettings();
    if (!mounted) {
      return;
    }
    setState(() {
      _analysisProvider = settings.analysisProvider;
      _geminiKeyController.text = settings.geminiApiKey;
      _geminiAnalysisModelController.text = settings.geminiAnalysisModel;
      _openaiKeyController.text = settings.openaiApiKey;
      _openaiModelController.text = settings.openaiAnalysisModel;
      _anthropicKeyController.text = settings.anthropicApiKey;
      _anthropicModelController.text = settings.anthropicAnalysisModel;

      _imageGenProvider = settings.imageGenProvider;
      _geminiImageModelController.text = settings.geminiImageModel;
      _falKeyController.text = settings.falApiKey;
      _fluxModelController.text = settings.fluxModel;

      _businessNameController.text = settings.businessName;
      _businessPhoneController.text = settings.businessPhone;
      _businessEmailController.text = settings.businessEmail;
      _businessCityNoteController.text = settings.businessCityNote;

      _defaultJointType = settings.defaultJointType;
      _defaultHingeGapController.text =
          formatCompactNumber(settings.defaultHingeGapMm);
      _defaultCenterGapController.text =
          formatCompactNumber(settings.defaultCenterGapMm);

      _defaultWeldingCostMode = settings.defaultWeldingCostMode;
      _defaultWeldingPercentController.text =
          formatCompactNumber(settings.defaultWeldingPercent);
      _defaultWeldingFixedController.text =
          formatCompactNumber(settings.defaultWeldingFixedEur);

      _targetHourlyRateController.text =
          formatCompactNumber(settings.targetHourlyRateEur);
      _defaultOverheadMode = settings.defaultOverheadMode;
      _defaultOverheadPercentController.text =
          formatCompactNumber(settings.defaultOverheadPercent);
      _defaultOverheadPerHourController.text =
          formatCompactNumber(settings.defaultOverheadPerHourEur);
      _isLoading = false;
    });
  }

  Future<void> _saveSettings() async {
    FocusScope.of(context).unfocus();

    final saved = await SettingsService.saveAllSettings(
      AiSettings(
        analysisProvider: _analysisProvider,
        geminiApiKey: _geminiKeyController.text.trim(),
        geminiAnalysisModel: _geminiAnalysisModelController.text.trim(),
        openaiApiKey: _openaiKeyController.text.trim(),
        openaiAnalysisModel: _openaiModelController.text.trim(),
        anthropicApiKey: _anthropicKeyController.text.trim(),
        anthropicAnalysisModel: _anthropicModelController.text.trim(),
        imageGenProvider: _imageGenProvider,
        geminiImageModel: _geminiImageModelController.text.trim(),
        falApiKey: _falKeyController.text.trim(),
        fluxModel: _fluxModelController.text.trim(),
        businessName: _businessNameController.text.trim(),
        businessPhone: _businessPhoneController.text.trim(),
        businessEmail: _businessEmailController.text.trim(),
        businessCityNote: _businessCityNoteController.text.trim(),
        defaultJointType: _defaultJointType,
        defaultHingeGapMm: parseNonNegativeDouble(
          _defaultHingeGapController.text,
          fallback: 25.0,
        ),
        defaultCenterGapMm: parseNonNegativeDouble(
          _defaultCenterGapController.text,
          fallback: 20.0,
        ),
        defaultWeldingCostMode: _defaultWeldingCostMode,
        defaultWeldingPercent: parseNonNegativeDouble(
          _defaultWeldingPercentController.text,
          fallback: 5.0,
        ),
        defaultWeldingFixedEur: parseNonNegativeDouble(
          _defaultWeldingFixedController.text,
          fallback: 25.0,
        ),
        targetHourlyRateEur: parseNonNegativeDouble(
          _targetHourlyRateController.text,
          fallback: 25.0,
        ).clamp(1.0, 1000.0),
        defaultOverheadMode: _defaultOverheadMode,
        defaultOverheadPercent: parseNonNegativeDouble(
          _defaultOverheadPercentController.text,
          fallback: 7.0,
        ),
        defaultOverheadPerHourEur: parseNonNegativeDouble(
          _defaultOverheadPerHourController.text,
          fallback: 2.50,
        ),
      ),
    );

    if (!mounted) {
      return;
    }
    setState(() {
      _geminiKeyController.text = saved.geminiApiKey;
      _geminiAnalysisModelController.text = saved.geminiAnalysisModel;
      _openaiKeyController.text = saved.openaiApiKey;
      _openaiModelController.text = saved.openaiAnalysisModel;
      _anthropicKeyController.text = saved.anthropicApiKey;
      _anthropicModelController.text = saved.anthropicAnalysisModel;
      _geminiImageModelController.text = saved.geminiImageModel;
      _falKeyController.text = saved.falApiKey;
      _fluxModelController.text = saved.fluxModel;
      _businessNameController.text = saved.businessName;
      _businessPhoneController.text = saved.businessPhone;
      _businessEmailController.text = saved.businessEmail;
      _businessCityNoteController.text = saved.businessCityNote;
      _defaultJointType = saved.defaultJointType;
      _defaultHingeGapController.text =
          formatCompactNumber(saved.defaultHingeGapMm);
      _defaultCenterGapController.text =
          formatCompactNumber(saved.defaultCenterGapMm);
      _defaultWeldingCostMode = saved.defaultWeldingCostMode;
      _defaultWeldingPercentController.text =
          formatCompactNumber(saved.defaultWeldingPercent);
      _defaultWeldingFixedController.text =
          formatCompactNumber(saved.defaultWeldingFixedEur);
      _targetHourlyRateController.text =
          formatCompactNumber(saved.targetHourlyRateEur);
      _defaultOverheadMode = saved.defaultOverheadMode;
      _defaultOverheadPercentController.text =
          formatCompactNumber(saved.defaultOverheadPercent);
      _defaultOverheadPerHourController.text =
          formatCompactNumber(saved.defaultOverheadPerHourEur);
    });

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Nustatymai, kontaktai ir API raktai išsaugoti telefone.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Widget _buildSecretField({
    required TextEditingController controller,
    required String label,
    required String hint,
    required bool obscure,
    required VoidCallback onToggleObscure,
  }) {
    return TextField(
      controller: controller,
      obscureText: obscure,
      autocorrect: false,
      enableSuggestions: false,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: const Icon(Icons.vpn_key_outlined, size: 20),
        suffixIcon: IconButton(
          onPressed: onToggleObscure,
          tooltip: obscure ? 'Rodyti raktą' : 'Slėpti raktą',
          icon: Icon(
            obscure
                ? Icons.visibility_outlined
                : Icons.visibility_off_outlined,
          ),
        ),
      ),
    );
  }

  Widget _buildModelField({
    required TextEditingController controller,
    required String label,
    required String hint,
  }) {
    return TextField(
      controller: controller,
      autocorrect: false,
      enableSuggestions: false,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: const Icon(Icons.memory_rounded, size: 20),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasGeminiKey = _geminiKeyController.text.trim().isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        leading: Navigator.of(context).canPop()
            ? IconButton(
                tooltip: 'Atgal',
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () => Navigator.of(context).maybePop(),
              )
            : null,
        title: const Text('Nustatymai'),
        actions: const [
          AppVersionBadge(),
        ],
      ),
      body: SafeArea(
        child: _isLoading
            ? const Center(
                child: CircularProgressIndicator(color: AppColors.accent),
              )
            : SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
                child: DesktopCenteredBody(
                  maxWidth: 900,
                  shrinkWrapHeight: true,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                    // -------------------------------------------------------
                    // 0 BLOKAS – Sinchronizacija (Debesis / Supabase + Google)
                    // -------------------------------------------------------
                    _CloudSyncCard(
                      onSyncedSettingsReload: _loadSettings,
                    ),
                    const SizedBox(height: 16),

                    // -------------------------------------------------------
                    // 1 BLOKAS – DI Analizė ir Sąmata
                    // -------------------------------------------------------
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const _BlockHeader(
                              icon: Icons.analytics_outlined,
                              title: 'DI Analizė ir Sąmata',
                              subtitle:
                                  'Pasirinkite aktyvų DI tiekėją skilties „DI Foto“ sąmatos skaičiavimui',
                            ),
                            const SizedBox(height: 14),
                            const Text(
                              'Aktyvus analizės tiekėjas',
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
                                for (final provider
                                    in AiAnalysisProvider.values)
                                  _ProviderSelectChip(
                                    label: provider.label,
                                    selected: _analysisProvider == provider,
                                    onTap: () {
                                      setState(() {
                                        _analysisProvider = provider;
                                      });
                                    },
                                  ),
                              ],
                            ),
                            const SizedBox(height: 16),

                            // Google Gemini section
                            _ProviderSubCard(
                              title: 'Google Gemini',
                              badge: _analysisProvider ==
                                      AiAnalysisProvider.gemini
                                  ? 'Aktyvus'
                                  : null,
                              children: [
                                _buildSecretField(
                                  controller: _geminiKeyController,
                                  label: 'Gemini API raktas',
                                  hint: 'AIza...',
                                  obscure: _obscureGeminiKey,
                                  onToggleObscure: () => setState(() {
                                    _obscureGeminiKey = !_obscureGeminiKey;
                                  }),
                                ),
                                const SizedBox(height: 10),
                                _buildModelField(
                                  controller: _geminiAnalysisModelController,
                                  label: 'Gemini analizės modelis',
                                  hint: AiAnalysisProvider.gemini.defaultModel,
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),

                            // OpenAI section
                            _ProviderSubCard(
                              title: 'OpenAI',
                              badge: _analysisProvider ==
                                      AiAnalysisProvider.openai
                                  ? 'Aktyvus'
                                  : null,
                              children: [
                                _buildSecretField(
                                  controller: _openaiKeyController,
                                  label: 'OpenAI API raktas',
                                  hint: 'sk-...',
                                  obscure: _obscureOpenaiKey,
                                  onToggleObscure: () => setState(() {
                                    _obscureOpenaiKey = !_obscureOpenaiKey;
                                  }),
                                ),
                                const SizedBox(height: 10),
                                _buildModelField(
                                  controller: _openaiModelController,
                                  label: 'OpenAI modelis',
                                  hint: AiAnalysisProvider.openai.defaultModel,
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),

                            // Anthropic Claude section
                            _ProviderSubCard(
                              title: 'Anthropic Claude',
                              badge: _analysisProvider ==
                                      AiAnalysisProvider.anthropic
                                  ? 'Aktyvus'
                                  : null,
                              children: [
                                _buildSecretField(
                                  controller: _anthropicKeyController,
                                  label: 'Anthropic Claude API raktas',
                                  hint: 'sk-ant-...',
                                  obscure: _obscureAnthropicKey,
                                  onToggleObscure: () => setState(() {
                                    _obscureAnthropicKey =
                                        !_obscureAnthropicKey;
                                  }),
                                ),
                                const SizedBox(height: 10),
                                _buildModelField(
                                  controller: _anthropicModelController,
                                  label: 'Claude modelis',
                                  hint:
                                      AiAnalysisProvider.anthropic.defaultModel,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // -------------------------------------------------------
                    // 2 BLOKAS – DI Dizaineris (vaizdų generavimas)
                    // -------------------------------------------------------
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const _BlockHeader(
                              icon: Icons.auto_awesome_rounded,
                              title: 'DI Dizaineris (vaizdų generavimas)',
                              subtitle:
                                  'Pasirinkite, kuris generatorius kurs kalvystės gaminių vizualizacijas (JPEG)',
                            ),
                            const SizedBox(height: 14),
                            const Text(
                              'Aktyvus vaizdų generatorius',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 8),
                            for (final gen in ImageGenProvider.values) ...[
                              _GeneratorOptionTile(
                                title: gen.label,
                                subtitle: gen ==
                                        ImageGenProvider.geminiNanoBanana
                                    ? 'Naudoja aukščiau įvestą Gemini API raktą, palaiko kliento kiemo nuotrauką'
                                    : 'Greitas fotorealistinis FLUX generavimas per fal.ai API raktą',
                                selected: _imageGenProvider == gen,
                                onTap: () {
                                  setState(() {
                                    _imageGenProvider = gen;
                                  });
                                },
                              ),
                              const SizedBox(height: 8),
                            ],
                            const SizedBox(height: 8),

                            // Nano Banana model sub-card
                            _ProviderSubCard(
                              title: 'Google Gemini (Nano Banana)',
                              badge: _imageGenProvider ==
                                      ImageGenProvider.geminiNanoBanana
                                  ? 'Aktyvus'
                                  : null,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      hasGeminiKey
                                          ? Icons.check_circle_outline_rounded
                                          : Icons.info_outline_rounded,
                                      size: 16,
                                      color: hasGeminiKey
                                          ? const Color(0xFF4ADE80)
                                          : AppColors.accent,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        hasGeminiKey
                                            ? 'Automatiškai naudojamas įvestas Gemini API raktas.'
                                            : 'Įveskite Gemini API raktą pirmajame bloke viršuje.',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: AppColors.textSecondary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                _buildModelField(
                                  controller: _geminiImageModelController,
                                  label: 'Gemini vaizdų modelis',
                                  hint: ImageGenProvider
                                      .geminiNanoBanana.defaultModel,
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),

                            // FLUX (fal.ai) sub-card
                            _ProviderSubCard(
                              title: 'FLUX (fal.ai)',
                              badge: _imageGenProvider ==
                                      ImageGenProvider.fluxFal
                                  ? 'Aktyvus'
                                  : null,
                              children: [
                                _buildSecretField(
                                  controller: _falKeyController,
                                  label: 'fal.ai API raktas',
                                  hint: 'fal_... arba key_id:key_secret',
                                  obscure: _obscureFalKey,
                                  onToggleObscure: () => setState(() {
                                    _obscureFalKey = !_obscureFalKey;
                                  }),
                                ),
                                const SizedBox(height: 10),
                                _buildModelField(
                                  controller: _fluxModelController,
                                  label: 'FLUX modelis',
                                  hint: ImageGenProvider.fluxFal.defaultModel,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // -------------------------------------------------------
                    // 3 BLOKAS – Mano kontaktai (PDF pasiūlymams)
                    // -------------------------------------------------------
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const _BlockHeader(
                              icon: Icons.badge_outlined,
                              title: 'Mano kontaktai (PDF pasiūlymams)',
                              subtitle:
                                  'Šie duomenys bus automatiškai įrašomi į klientui siunčiamo komercinio PDF pasiūlymo antraštę ir poraštę',
                            ),
                            const SizedBox(height: 14),
                            TextField(
                              controller: _businessNameController,
                              textCapitalization: TextCapitalization.sentences,
                              decoration: const InputDecoration(
                                labelText:
                                    'Meistro vardas arba įmonės pavadinimas',
                                hintText: 'pvz., Kalvystės dirbtuvės',
                                prefixIcon: Icon(Icons.storefront_outlined),
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: _businessPhoneController,
                              keyboardType: TextInputType.phone,
                              decoration: const InputDecoration(
                                labelText: 'Telefonas',
                                hintText: '+370 600 00000',
                                prefixIcon: Icon(Icons.phone_outlined),
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: _businessEmailController,
                              keyboardType: TextInputType.emailAddress,
                              autocorrect: false,
                              decoration: const InputDecoration(
                                labelText: 'El. paštas',
                                hintText: 'info@kalvyste.lt',
                                prefixIcon: Icon(Icons.email_outlined),
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: _businessCityNoteController,
                              textCapitalization: TextCapitalization.sentences,
                              minLines: 1,
                              maxLines: 3,
                              decoration: const InputDecoration(
                                labelText: 'Miestas / papildoma pastaba',
                                hintText:
                                    'pvz., Vilnius · Pasiūlymas galioja 14 dienų',
                                prefixIcon: Icon(Icons.location_on_outlined),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // -------------------------------------------------------
                    // 4 BLOKAS – Gamybos standartai (Pjovimo schemai)
                    // -------------------------------------------------------
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const _BlockHeader(
                              icon: Icons.precision_manufacturing_outlined,
                              title: 'Gamybos standartai (Pjovimo schemai)',
                              subtitle:
                                  'Numatytieji technologiniai tarpai ir rėmo virinimo būdas, pagal kuriuos automatiškai atimami milimetrai',
                            ),
                            const SizedBox(height: 14),
                            const Text(
                              'Rėmo virinimo būdas',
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
                                for (final joint in FrameJointType.values)
                                  _ProviderSelectChip(
                                    label: joint.label,
                                    selected: _defaultJointType == joint,
                                    onTap: () {
                                      setState(() {
                                        _defaultJointType = joint;
                                      });
                                    },
                                  ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _defaultHingeGapController,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                    decoration: const InputDecoration(
                                      labelText:
                                          'Tarpas prie vyrių (vienai pusei, mm)',
                                      hintText: '25',
                                      suffixText: 'mm',
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _defaultCenterGapController,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                    decoration: const InputDecoration(
                                      labelText:
                                          'Vidurinis / spynos tarpas (mm)',
                                      hintText: '20',
                                      suffixText: 'mm',
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // -------------------------------------------------------
                    // 5 BLOKAS – Suvirinimo ir šlifavimo sąnaudos
                    // -------------------------------------------------------
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const _BlockHeader(
                              icon: Icons.whatshot_outlined,
                              title: 'Suvirinimo ir šlifavimo sąnaudos',
                              subtitle:
                                  'Numatytosios diskų, vielos ir dujų sąnaudos naujoms sąmatoms (PDF pasiūlyme įskaičiuojamos į gamybos kainą)',
                            ),
                            const SizedBox(height: 14),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final mode in WeldingCostMode.values)
                                  _ProviderSelectChip(
                                    label: mode.label,
                                    selected: _defaultWeldingCostMode == mode,
                                    onTap: () {
                                      setState(() {
                                        _defaultWeldingCostMode = mode;
                                      });
                                    },
                                  ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            if (_defaultWeldingCostMode ==
                                WeldingCostMode.percentOfMetal)
                              TextField(
                                controller: _defaultWeldingPercentController,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
                                decoration: const InputDecoration(
                                  labelText: 'Procentas nuo metalo kainos (%)',
                                  hintText: '5',
                                  suffixText: '%',
                                ),
                              )
                            else
                              TextField(
                                controller: _defaultWeldingFixedController,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
                                decoration: const InputDecoration(
                                  labelText: 'Fiksuota suma (€)',
                                  hintText: '25',
                                  suffixText: '€',
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // -------------------------------------------------------
                    // 6 BLOKAS – Uždarbio tikslas ir sąnaudos (Planas vs. Faktas)
                    // -------------------------------------------------------
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const _BlockHeader(
                              icon: Icons.trending_up_rounded,
                              title: 'Uždarbio tikslas ir sąnaudos',
                              subtitle:
                                  'Numatytieji įkainiai „Planas vs. Faktas“ realaus uždarbio apskaitai (tik vidiniam naudojimui)',
                            ),
                            const SizedBox(height: 14),
                            TextField(
                              controller: _targetHourlyRateController,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                              decoration: const InputDecoration(
                                labelText: 'Tikslinis valandinis įkainis (€/val.)',
                                hintText: '25',
                                suffixText: '€/val.',
                              ),
                            ),
                            const SizedBox(height: 14),
                            const Text(
                              'Numatytasis dirbtuvių sąnaudų režimas',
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
                                for (final mode in OverheadMode.values)
                                  _ProviderSelectChip(
                                    label: mode.label,
                                    selected: _defaultOverheadMode == mode,
                                    onTap: () {
                                      setState(() {
                                        _defaultOverheadMode = mode;
                                      });
                                    },
                                  ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            if (_defaultOverheadMode ==
                                OverheadMode.percentOfMetal)
                              TextField(
                                controller: _defaultOverheadPercentController,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
                                decoration: const InputDecoration(
                                  labelText:
                                      'Dirbtuvių sąnaudos (% nuo gryno metalo)',
                                  hintText: '7',
                                  suffixText: '%',
                                ),
                              )
                            else
                              TextField(
                                controller: _defaultOverheadPerHourController,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
                                decoration: const InputDecoration(
                                  labelText:
                                      'Dirbtuvių sąnaudos (€/val. gamybos)',
                                  hintText: '2,50',
                                  suffixText: '€/val.',
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: const Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.lock_outline_rounded,
                            size: 18,
                            color: AppColors.accent,
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Visi API raktai ir modelių nustatymai saugomi tik lokaliai jūsų telefone ir siunčiami tik tiesiogiai jūsų pasirinktam DI tiekėjui.',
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
                  ],
                ),
                ),
              ),
      ),
      bottomNavigationBar: _isLoading
          ? null
          : Container(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
              decoration: const BoxDecoration(
                color: AppColors.surface,
                border: Border(
                  top: BorderSide(color: AppColors.border),
                ),
              ),
              child: SafeArea(
                top: false,
                child: DesktopCenteredBody(
                  maxWidth: 900,
                  shrinkWrapHeight: true,
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _saveSettings,
                      icon: const Icon(Icons.save_rounded),
                      label: const Text('Išsaugoti'),
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

class _BlockHeader extends StatelessWidget {
  const _BlockHeader({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: AppColors.accentSoft,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: AppColors.accent, size: 22),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                subtitle,
                style: const TextStyle(
                  fontSize: 12.5,
                  height: 1.35,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ProviderSelectChip extends StatelessWidget {
  const _ProviderSelectChip({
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
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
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

class _CloudSyncCard extends StatelessWidget {
  const _CloudSyncCard({
    required this.onSyncedSettingsReload,
  });

  final Future<void> Function() onSyncedSettingsReload;

  Color _statusColor(CloudSyncStatus status) => switch (status) {
        CloudSyncStatus.synced => const Color(0xFF4ADE80),
        CloudSyncStatus.syncing => AppColors.accent,
        CloudSyncStatus.offline => const Color(0xFF94A3B8),
        CloudSyncStatus.error => const Color(0xFFF87171),
        CloudSyncStatus.signedOut => AppColors.textSecondary,
      };

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<CloudSyncState>(
      valueListenable: SupabaseSyncService.instance.stateNotifier,
      builder: (context, syncState, _) {
        final statusColor = _statusColor(syncState.status);
        final isSyncing = syncState.status == CloudSyncStatus.syncing;

        return Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _BlockHeader(
                  icon: Icons.cloud_sync_outlined,
                  title: 'Sinchronizacija (Debesis)',
                  subtitle:
                      'Automatinis dviejų krypčių sinchronizavimas tarp telefono ir kompiuterio per Supabase',
                ),
                const SizedBox(height: 14),
                if (!syncState.isSignedIn) ...[
                  const Text(
                    'Programėlė pilnai veikia ir neprisijungus. Prisijungus pirmą kartą, visi esami vietiniai duomenys išliks ir bus saugiai įkelti į debesį.',
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.4,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () async {
                      await SupabaseSyncService.instance.signInWithGoogle();
                      if (SupabaseSyncService.instance.isSignedIn) {
                        await onSyncedSettingsReload();
                      }
                    },
                    icon: const Icon(Icons.login_rounded, size: 19),
                    label: const Text('Prisijungti su Google'),
                  ),
                ] else ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: statusColor.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            Icons.person_outline_rounded,
                            color: statusColor,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                (syncState.userEmail ?? '').isNotEmpty
                                    ? syncState.userEmail!
                                    : 'Google paskyra',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                syncState.status.label,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: statusColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: isSyncing
                              ? null
                              : () async {
                                  final ok = await SupabaseSyncService.instance
                                      .syncNow();
                                  if (ok) {
                                    await onSyncedSettingsReload();
                                  }
                                },
                          icon: isSyncing
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.0,
                                    color: Color(0xFF111317),
                                  ),
                                )
                              : const Icon(Icons.sync_rounded, size: 18),
                          label: const Text(
                            'Sinchronizuoti dabar',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      OutlinedButton.icon(
                        onPressed: isSyncing
                            ? null
                            : () async {
                                await SupabaseSyncService.instance.signOut();
                              },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFFCA5A5),
                          side: const BorderSide(color: Color(0x66F87171)),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        icon: const Icon(Icons.logout_rounded, size: 17),
                        label: const Text('Atsijungti'),
                      ),
                    ],
                  ),
                ],
                if (syncState.lastError != null &&
                    syncState.lastError!.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    syncState.lastError!,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.35,
                      color: syncState.status == CloudSyncStatus.offline
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFFFCA5A5),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _GeneratorOptionTile extends StatelessWidget {
  const _GeneratorOptionTile({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.accentSoft : AppColors.surfaceElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: selected ? AppColors.accent : AppColors.border,
          width: selected ? 1.4 : 1.0,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                color: selected ? AppColors.accent : AppColors.textSecondary,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color:
                            selected ? AppColors.accent : AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProviderSubCard extends StatelessWidget {
  const _ProviderSubCard({
    required this.title,
    required this.children,
    this.badge,
  });

  final String title;
  final String? badge;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: badge != null ? AppColors.accentSoft : AppColors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              if (badge != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.accentSoft,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    badge!,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.accent,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }
}
