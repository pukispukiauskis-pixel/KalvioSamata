import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/cutting_plan.dart';
import '../models/estimate.dart';
import '../models/project_tracking.dart';
import 'supabase_sync_service.dart';

enum AiAnalysisProvider {
  gemini,
  openai,
  anthropic;

  String get id => name;

  String get label => switch (this) {
        AiAnalysisProvider.gemini => 'Google Gemini',
        AiAnalysisProvider.openai => 'OpenAI',
        AiAnalysisProvider.anthropic => 'Anthropic Claude',
      };

  String get defaultModel => switch (this) {
        AiAnalysisProvider.gemini => 'gemini-2.5-flash',
        AiAnalysisProvider.openai => 'gpt-4o-mini',
        AiAnalysisProvider.anthropic => 'claude-3-5-sonnet-latest',
      };

  static AiAnalysisProvider fromId(String? raw) {
    for (final value in values) {
      if (value.id == raw) {
        return value;
      }
    }
    return AiAnalysisProvider.gemini;
  }
}

enum ImageGenProvider {
  geminiNanoBanana,
  fluxFal;

  String get id => name;

  String get label => switch (this) {
        ImageGenProvider.geminiNanoBanana => 'Google Gemini (Nano Banana)',
        ImageGenProvider.fluxFal => 'FLUX (fal.ai)',
      };

  String get defaultModel => switch (this) {
        ImageGenProvider.geminiNanoBanana => 'gemini-2.5-flash-image',
        ImageGenProvider.fluxFal => 'fal-ai/flux/schnell',
      };

  static ImageGenProvider fromId(String? raw) {
    for (final value in values) {
      if (value.id == raw) {
        return value;
      }
    }
    return ImageGenProvider.geminiNanoBanana;
  }
}

class AiSettings {
  const AiSettings({
    this.analysisProvider = AiAnalysisProvider.gemini,
    this.geminiApiKey = '',
    this.geminiAnalysisModel = 'gemini-2.5-flash',
    this.openaiApiKey = '',
    this.openaiAnalysisModel = 'gpt-4o-mini',
    this.anthropicApiKey = '',
    this.anthropicAnalysisModel = 'claude-3-5-sonnet-latest',
    this.imageGenProvider = ImageGenProvider.geminiNanoBanana,
    this.geminiImageModel = 'gemini-2.5-flash-image',
    this.falApiKey = '',
    this.fluxModel = 'fal-ai/flux/schnell',
    this.businessName = '',
    this.businessPhone = '',
    this.businessEmail = '',
    this.businessCityNote = 'Pasiūlymas galioja 14 dienų',
    this.defaultJointType = FrameJointType.butt90,
    this.defaultHingeGapMm = 25.0,
    this.defaultCenterGapMm = 20.0,
    this.defaultWeldingCostMode = WeldingCostMode.percentOfMetal,
    this.defaultWeldingPercent = 5.0,
    this.defaultWeldingFixedEur = 25.0,
    this.targetHourlyRateEur = 25.0,
    this.defaultOverheadMode = OverheadMode.percentOfMetal,
    this.defaultOverheadPercent = 7.0,
    this.defaultOverheadPerHourEur = 2.50,
  });

  final AiAnalysisProvider analysisProvider;
  final String geminiApiKey;
  final String geminiAnalysisModel;
  final String openaiApiKey;
  final String openaiAnalysisModel;
  final String anthropicApiKey;
  final String anthropicAnalysisModel;

  final ImageGenProvider imageGenProvider;
  final String geminiImageModel;
  final String falApiKey;
  final String fluxModel;

  // Master / Company contacts for client PDF proposals
  final String businessName;
  final String businessPhone;
  final String businessEmail;
  final String businessCityNote;

  // Workshop cutting standards ("Gamybos standartai")
  final FrameJointType defaultJointType;
  final double defaultHingeGapMm;
  final double defaultCenterGapMm;

  // Welding & grinding consumables defaults ("Suvirinimo ir šlifavimo sąnaudos")
  final WeldingCostMode defaultWeldingCostMode;
  final double defaultWeldingPercent;
  final double defaultWeldingFixedEur;

  // Planas vs. Faktas defaults ("Uždarbio tikslas ir sąnaudos")
  final double targetHourlyRateEur;
  final OverheadMode defaultOverheadMode;
  final double defaultOverheadPercent;
  final double defaultOverheadPerHourEur;

  String get activeAnalysisApiKey => switch (analysisProvider) {
        AiAnalysisProvider.gemini => geminiApiKey.trim(),
        AiAnalysisProvider.openai => openaiApiKey.trim(),
        AiAnalysisProvider.anthropic => anthropicApiKey.trim(),
      };

  String get activeAnalysisModel {
    final custom = switch (analysisProvider) {
      AiAnalysisProvider.gemini => geminiAnalysisModel.trim(),
      AiAnalysisProvider.openai => openaiAnalysisModel.trim(),
      AiAnalysisProvider.anthropic => anthropicAnalysisModel.trim(),
    };
    return custom.isNotEmpty ? custom : analysisProvider.defaultModel;
  }

  String get activeImageGenApiKey => switch (imageGenProvider) {
        ImageGenProvider.geminiNanoBanana => geminiApiKey.trim(),
        ImageGenProvider.fluxFal => falApiKey.trim(),
      };

  String get activeImageGenModel {
    final custom = switch (imageGenProvider) {
      ImageGenProvider.geminiNanoBanana => geminiImageModel.trim(),
      ImageGenProvider.fluxFal => fluxModel.trim(),
    };
    return custom.isNotEmpty ? custom : imageGenProvider.defaultModel;
  }

  AiSettings copyWith({
    AiAnalysisProvider? analysisProvider,
    String? geminiApiKey,
    String? geminiAnalysisModel,
    String? openaiApiKey,
    String? openaiAnalysisModel,
    String? anthropicApiKey,
    String? anthropicAnalysisModel,
    ImageGenProvider? imageGenProvider,
    String? geminiImageModel,
    String? falApiKey,
    String? fluxModel,
    String? businessName,
    String? businessPhone,
    String? businessEmail,
    String? businessCityNote,
    FrameJointType? defaultJointType,
    double? defaultHingeGapMm,
    double? defaultCenterGapMm,
    WeldingCostMode? defaultWeldingCostMode,
    double? defaultWeldingPercent,
    double? defaultWeldingFixedEur,
    double? targetHourlyRateEur,
    OverheadMode? defaultOverheadMode,
    double? defaultOverheadPercent,
    double? defaultOverheadPerHourEur,
  }) {
    return AiSettings(
      analysisProvider: analysisProvider ?? this.analysisProvider,
      geminiApiKey: geminiApiKey ?? this.geminiApiKey,
      geminiAnalysisModel: geminiAnalysisModel ?? this.geminiAnalysisModel,
      openaiApiKey: openaiApiKey ?? this.openaiApiKey,
      openaiAnalysisModel: openaiAnalysisModel ?? this.openaiAnalysisModel,
      anthropicApiKey: anthropicApiKey ?? this.anthropicApiKey,
      anthropicAnalysisModel:
          anthropicAnalysisModel ?? this.anthropicAnalysisModel,
      imageGenProvider: imageGenProvider ?? this.imageGenProvider,
      geminiImageModel: geminiImageModel ?? this.geminiImageModel,
      falApiKey: falApiKey ?? this.falApiKey,
      fluxModel: fluxModel ?? this.fluxModel,
      businessName: businessName ?? this.businessName,
      businessPhone: businessPhone ?? this.businessPhone,
      businessEmail: businessEmail ?? this.businessEmail,
      businessCityNote: businessCityNote ?? this.businessCityNote,
      defaultJointType: defaultJointType ?? this.defaultJointType,
      defaultHingeGapMm: defaultHingeGapMm ?? this.defaultHingeGapMm,
      defaultCenterGapMm: defaultCenterGapMm ?? this.defaultCenterGapMm,
      defaultWeldingCostMode:
          defaultWeldingCostMode ?? this.defaultWeldingCostMode,
      defaultWeldingPercent:
          defaultWeldingPercent ?? this.defaultWeldingPercent,
      defaultWeldingFixedEur:
          defaultWeldingFixedEur ?? this.defaultWeldingFixedEur,
      targetHourlyRateEur: targetHourlyRateEur ?? this.targetHourlyRateEur,
      defaultOverheadMode: defaultOverheadMode ?? this.defaultOverheadMode,
      defaultOverheadPercent:
          defaultOverheadPercent ?? this.defaultOverheadPercent,
      defaultOverheadPerHourEur:
          defaultOverheadPerHourEur ?? this.defaultOverheadPerHourEur,
    );
  }
}

class SettingsService {
  SettingsService._();

  static const String _geminiApiKeyPref = 'kalvio_samata_gemini_api_key_v1';
  static const String _analysisProviderPref =
      'kalvio_samata_analysis_provider_v1';
  static const String _geminiAnalysisModelPref =
      'kalvio_samata_gemini_analysis_model_v1';
  static const String _openaiApiKeyPref = 'kalvio_samata_openai_api_key_v1';
  static const String _openaiAnalysisModelPref =
      'kalvio_samata_openai_analysis_model_v1';
  static const String _anthropicApiKeyPref =
      'kalvio_samata_anthropic_api_key_v1';
  static const String _anthropicAnalysisModelPref =
      'kalvio_samata_anthropic_analysis_model_v1';

  static const String _imageGenProviderPref =
      'kalvio_samata_image_gen_provider_v1';
  static const String _geminiImageModelPref =
      'kalvio_samata_gemini_image_model_v1';
  static const String _falApiKeyPref = 'kalvio_samata_fal_api_key_v1';
  static const String _fluxModelPref = 'kalvio_samata_flux_model_v1';

  static const String _businessNamePref = 'kalvio_samata_business_name_v1';
  static const String _businessPhonePref = 'kalvio_samata_business_phone_v1';
  static const String _businessEmailPref = 'kalvio_samata_business_email_v1';
  static const String _businessCityNotePref =
      'kalvio_samata_business_city_note_v1';

  static const String _defaultJointTypePref =
      'kalvio_samata_default_joint_type_v1';
  static const String _defaultHingeGapMmPref =
      'kalvio_samata_default_hinge_gap_mm_v1';
  static const String _defaultCenterGapMmPref =
      'kalvio_samata_default_center_gap_mm_v1';
  static const String _defaultWeldingModePref =
      'kalvio_samata_default_welding_mode_v1';
  static const String _defaultWeldingPercentPref =
      'kalvio_samata_default_welding_percent_v1';
  static const String _defaultWeldingFixedEurPref =
      'kalvio_samata_default_welding_fixed_eur_v1';
  static const String _targetHourlyRateEurPref =
      'kalvio_samata_target_hourly_rate_eur_v1';
  static const String _defaultOverheadModePref =
      'kalvio_samata_default_overhead_mode_v1';
  static const String _defaultOverheadPercentPref =
      'kalvio_samata_default_overhead_percent_v1';
  static const String _defaultOverheadPerHourEurPref =
      'kalvio_samata_default_overhead_per_hour_eur_v1';

  static final ValueNotifier<bool> hasApiKeyNotifier =
      ValueNotifier<bool>(false);
  static final ValueNotifier<AiSettings> settingsNotifier =
      ValueNotifier<AiSettings>(const AiSettings());

  static String _nonEmptyOrDefault(String? raw, String fallback) {
    final trimmed = (raw ?? '').trim();
    return trimmed.isNotEmpty ? trimmed : fallback;
  }

  static Future<AiSettings> loadAllSettings() async {
    final prefs = await SharedPreferences.getInstance();

    final settings = AiSettings(
      analysisProvider: AiAnalysisProvider.fromId(
        prefs.getString(_analysisProviderPref),
      ),
      geminiApiKey: (prefs.getString(_geminiApiKeyPref) ?? '').trim(),
      geminiAnalysisModel: _nonEmptyOrDefault(
        prefs.getString(_geminiAnalysisModelPref),
        AiAnalysisProvider.gemini.defaultModel,
      ),
      openaiApiKey: (prefs.getString(_openaiApiKeyPref) ?? '').trim(),
      openaiAnalysisModel: _nonEmptyOrDefault(
        prefs.getString(_openaiAnalysisModelPref),
        AiAnalysisProvider.openai.defaultModel,
      ),
      anthropicApiKey: (prefs.getString(_anthropicApiKeyPref) ?? '').trim(),
      anthropicAnalysisModel: _nonEmptyOrDefault(
        prefs.getString(_anthropicAnalysisModelPref),
        AiAnalysisProvider.anthropic.defaultModel,
      ),
      imageGenProvider: ImageGenProvider.fromId(
        prefs.getString(_imageGenProviderPref),
      ),
      geminiImageModel: _nonEmptyOrDefault(
        prefs.getString(_geminiImageModelPref),
        ImageGenProvider.geminiNanoBanana.defaultModel,
      ),
      falApiKey: (prefs.getString(_falApiKeyPref) ?? '').trim(),
      fluxModel: _nonEmptyOrDefault(
        prefs.getString(_fluxModelPref),
        ImageGenProvider.fluxFal.defaultModel,
      ),
      businessName: (prefs.getString(_businessNamePref) ?? '').trim(),
      businessPhone: (prefs.getString(_businessPhonePref) ?? '').trim(),
      businessEmail: (prefs.getString(_businessEmailPref) ?? '').trim(),
      businessCityNote: (prefs.getString(_businessCityNotePref) ??
              'Pasiūlymas galioja 14 dienų')
          .trim(),
      defaultJointType: FrameJointType.fromName(
        prefs.getString(_defaultJointTypePref),
      ),
      defaultHingeGapMm:
          (prefs.getDouble(_defaultHingeGapMmPref) ?? 25.0).clamp(0.0, 150.0),
      defaultCenterGapMm:
          (prefs.getDouble(_defaultCenterGapMmPref) ?? 20.0).clamp(0.0, 150.0),
      defaultWeldingCostMode: WeldingCostMode.fromName(
        prefs.getString(_defaultWeldingModePref),
      ),
      defaultWeldingPercent:
          (prefs.getDouble(_defaultWeldingPercentPref) ?? 5.0).clamp(0.0, 100.0),
      defaultWeldingFixedEur:
          (prefs.getDouble(_defaultWeldingFixedEurPref) ?? 25.0)
              .clamp(0.0, 10000.0),
      targetHourlyRateEur:
          (prefs.getDouble(_targetHourlyRateEurPref) ?? 25.0)
              .clamp(1.0, 1000.0),
      defaultOverheadMode: OverheadMode.fromName(
        prefs.getString(_defaultOverheadModePref),
      ),
      defaultOverheadPercent:
          (prefs.getDouble(_defaultOverheadPercentPref) ?? 7.0)
              .clamp(0.0, 100.0),
      defaultOverheadPerHourEur:
          (prefs.getDouble(_defaultOverheadPerHourEurPref) ?? 2.50)
              .clamp(0.0, 500.0),
    );

    settingsNotifier.value = settings;
    hasApiKeyNotifier.value = settings.geminiApiKey.isNotEmpty;
    return settings;
  }

  static Future<AiSettings> saveAllSettings(AiSettings raw) async {
    final cleaned = AiSettings(
      analysisProvider: raw.analysisProvider,
      geminiApiKey: raw.geminiApiKey.trim(),
      geminiAnalysisModel: _nonEmptyOrDefault(
        raw.geminiAnalysisModel,
        AiAnalysisProvider.gemini.defaultModel,
      ),
      openaiApiKey: raw.openaiApiKey.trim(),
      openaiAnalysisModel: _nonEmptyOrDefault(
        raw.openaiAnalysisModel,
        AiAnalysisProvider.openai.defaultModel,
      ),
      anthropicApiKey: raw.anthropicApiKey.trim(),
      anthropicAnalysisModel: _nonEmptyOrDefault(
        raw.anthropicAnalysisModel,
        AiAnalysisProvider.anthropic.defaultModel,
      ),
      imageGenProvider: raw.imageGenProvider,
      geminiImageModel: _nonEmptyOrDefault(
        raw.geminiImageModel,
        ImageGenProvider.geminiNanoBanana.defaultModel,
      ),
      falApiKey: raw.falApiKey.trim(),
      fluxModel: _nonEmptyOrDefault(
        raw.fluxModel,
        ImageGenProvider.fluxFal.defaultModel,
      ),
      businessName: raw.businessName.trim(),
      businessPhone: raw.businessPhone.trim(),
      businessEmail: raw.businessEmail.trim(),
      businessCityNote: raw.businessCityNote.trim(),
      defaultJointType: raw.defaultJointType,
      defaultHingeGapMm: raw.defaultHingeGapMm.clamp(0.0, 150.0),
      defaultCenterGapMm: raw.defaultCenterGapMm.clamp(0.0, 150.0),
      defaultWeldingCostMode: raw.defaultWeldingCostMode,
      defaultWeldingPercent: raw.defaultWeldingPercent.clamp(0.0, 100.0),
      defaultWeldingFixedEur: raw.defaultWeldingFixedEur.clamp(0.0, 10000.0),
      targetHourlyRateEur: raw.targetHourlyRateEur.clamp(1.0, 1000.0),
      defaultOverheadMode: raw.defaultOverheadMode,
      defaultOverheadPercent: raw.defaultOverheadPercent.clamp(0.0, 100.0),
      defaultOverheadPerHourEur: raw.defaultOverheadPerHourEur.clamp(0.0, 500.0),
    );

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_analysisProviderPref, cleaned.analysisProvider.id);
    await _saveOrRemove(prefs, _geminiApiKeyPref, cleaned.geminiApiKey);
    await prefs.setString(
      _geminiAnalysisModelPref,
      cleaned.geminiAnalysisModel,
    );
    await _saveOrRemove(prefs, _openaiApiKeyPref, cleaned.openaiApiKey);
    await prefs.setString(
      _openaiAnalysisModelPref,
      cleaned.openaiAnalysisModel,
    );
    await _saveOrRemove(prefs, _anthropicApiKeyPref, cleaned.anthropicApiKey);
    await prefs.setString(
      _anthropicAnalysisModelPref,
      cleaned.anthropicAnalysisModel,
    );

    await prefs.setString(_imageGenProviderPref, cleaned.imageGenProvider.id);
    await prefs.setString(_geminiImageModelPref, cleaned.geminiImageModel);
    await _saveOrRemove(prefs, _falApiKeyPref, cleaned.falApiKey);
    await prefs.setString(_fluxModelPref, cleaned.fluxModel);

    await _saveOrRemove(prefs, _businessNamePref, cleaned.businessName);
    await _saveOrRemove(prefs, _businessPhonePref, cleaned.businessPhone);
    await _saveOrRemove(prefs, _businessEmailPref, cleaned.businessEmail);
    await prefs.setString(_businessCityNotePref, cleaned.businessCityNote);

    await prefs.setString(_defaultJointTypePref, cleaned.defaultJointType.name);
    await prefs.setDouble(_defaultHingeGapMmPref, cleaned.defaultHingeGapMm);
    await prefs.setDouble(_defaultCenterGapMmPref, cleaned.defaultCenterGapMm);
    await prefs.setString(
      _defaultWeldingModePref,
      cleaned.defaultWeldingCostMode.name,
    );
    await prefs.setDouble(
      _defaultWeldingPercentPref,
      cleaned.defaultWeldingPercent,
    );
    await prefs.setDouble(
      _defaultWeldingFixedEurPref,
      cleaned.defaultWeldingFixedEur,
    );
    await prefs.setDouble(
      _targetHourlyRateEurPref,
      cleaned.targetHourlyRateEur,
    );
    await prefs.setString(
      _defaultOverheadModePref,
      cleaned.defaultOverheadMode.name,
    );
    await prefs.setDouble(
      _defaultOverheadPercentPref,
      cleaned.defaultOverheadPercent,
    );
    await prefs.setDouble(
      _defaultOverheadPerHourEurPref,
      cleaned.defaultOverheadPerHourEur,
    );

    settingsNotifier.value = cleaned;
    hasApiKeyNotifier.value = cleaned.geminiApiKey.isNotEmpty;
    unawaited(
      SupabaseSyncService.instance
          .recordLocalDocUpdated(SupabaseSyncService.docKeySettings),
    );
    return cleaned;
  }

  static Map<String, dynamic> exportForSync() {
    final s = settingsNotifier.value;
    return {
      'analysisProvider': s.analysisProvider.id,
      'geminiApiKey': s.geminiApiKey,
      'geminiAnalysisModel': s.geminiAnalysisModel,
      'openaiApiKey': s.openaiApiKey,
      'openaiAnalysisModel': s.openaiAnalysisModel,
      'anthropicApiKey': s.anthropicApiKey,
      'anthropicAnalysisModel': s.anthropicAnalysisModel,
      'imageGenProvider': s.imageGenProvider.id,
      'geminiImageModel': s.geminiImageModel,
      'falApiKey': s.falApiKey,
      'fluxModel': s.fluxModel,
      'businessName': s.businessName,
      'businessPhone': s.businessPhone,
      'businessEmail': s.businessEmail,
      'businessCityNote': s.businessCityNote,
      'defaultJointType': s.defaultJointType.name,
      'defaultHingeGapMm': s.defaultHingeGapMm,
      'defaultCenterGapMm': s.defaultCenterGapMm,
      'defaultWeldingCostMode': s.defaultWeldingCostMode.name,
      'defaultWeldingPercent': s.defaultWeldingPercent,
      'defaultWeldingFixedEur': s.defaultWeldingFixedEur,
      'targetHourlyRateEur': s.targetHourlyRateEur,
      'defaultOverheadMode': s.defaultOverheadMode.name,
      'defaultOverheadPercent': s.defaultOverheadPercent,
      'defaultOverheadPerHourEur': s.defaultOverheadPerHourEur,
    };
  }

  static Future<void> applyFromSync(Map<String, dynamic> payload) async {
    final cur = settingsNotifier.value;
    String str(String k, String fb) =>
        payload[k] is String ? (payload[k] as String) : fb;
    double dbl(String k, double fb) =>
        (payload[k] as num?)?.toDouble() ?? fb;

    final merged = AiSettings(
      analysisProvider: payload['analysisProvider'] is String
          ? AiAnalysisProvider.fromId(payload['analysisProvider'] as String)
          : cur.analysisProvider,
      geminiApiKey: str('geminiApiKey', cur.geminiApiKey),
      geminiAnalysisModel: str('geminiAnalysisModel', cur.geminiAnalysisModel),
      openaiApiKey: str('openaiApiKey', cur.openaiApiKey),
      openaiAnalysisModel: str('openaiAnalysisModel', cur.openaiAnalysisModel),
      anthropicApiKey: str('anthropicApiKey', cur.anthropicApiKey),
      anthropicAnalysisModel:
          str('anthropicAnalysisModel', cur.anthropicAnalysisModel),
      imageGenProvider: payload['imageGenProvider'] is String
          ? ImageGenProvider.fromId(payload['imageGenProvider'] as String)
          : cur.imageGenProvider,
      geminiImageModel: str('geminiImageModel', cur.geminiImageModel),
      falApiKey: str('falApiKey', cur.falApiKey),
      fluxModel: str('fluxModel', cur.fluxModel),
      businessName: str('businessName', cur.businessName),
      businessPhone: str('businessPhone', cur.businessPhone),
      businessEmail: str('businessEmail', cur.businessEmail),
      businessCityNote: str('businessCityNote', cur.businessCityNote),
      defaultJointType: payload['defaultJointType'] is String
          ? FrameJointType.fromName(payload['defaultJointType'] as String)
          : cur.defaultJointType,
      defaultHingeGapMm: dbl('defaultHingeGapMm', cur.defaultHingeGapMm),
      defaultCenterGapMm: dbl('defaultCenterGapMm', cur.defaultCenterGapMm),
      defaultWeldingCostMode: payload['defaultWeldingCostMode'] is String
          ? WeldingCostMode.fromName(payload['defaultWeldingCostMode'] as String)
          : cur.defaultWeldingCostMode,
      defaultWeldingPercent:
          dbl('defaultWeldingPercent', cur.defaultWeldingPercent),
      defaultWeldingFixedEur:
          dbl('defaultWeldingFixedEur', cur.defaultWeldingFixedEur),
      targetHourlyRateEur: dbl('targetHourlyRateEur', cur.targetHourlyRateEur),
      defaultOverheadMode: payload['defaultOverheadMode'] is String
          ? OverheadMode.fromName(payload['defaultOverheadMode'] as String)
          : cur.defaultOverheadMode,
      defaultOverheadPercent:
          dbl('defaultOverheadPercent', cur.defaultOverheadPercent),
      defaultOverheadPerHourEur:
          dbl('defaultOverheadPerHourEur', cur.defaultOverheadPerHourEur),
    );

    await saveAllSettings(merged);
  }

  static Future<void> _saveOrRemove(
    SharedPreferences prefs,
    String key,
    String value,
  ) async {
    if (value.isEmpty) {
      await prefs.remove(key);
    } else {
      await prefs.setString(key, value);
    }
  }

  // Backward-compatible Gemini helpers
  static Future<String> loadGeminiApiKey() async {
    final settings = await loadAllSettings();
    return settings.geminiApiKey;
  }

  static Future<void> saveGeminiApiKey(String apiKey) async {
    final current = await loadAllSettings();
    await saveAllSettings(current.copyWith(geminiApiKey: apiKey.trim()));
  }

  static Future<void> clearGeminiApiKey() async {
    final current = await loadAllSettings();
    await saveAllSettings(current.copyWith(geminiApiKey: ''));
  }
}
