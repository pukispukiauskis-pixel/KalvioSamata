import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

    settingsNotifier.value = cleaned;
    hasApiKeyNotifier.value = cleaned.geminiApiKey.isNotEmpty;
    return cleaned;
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
