import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SettingsService {
  SettingsService._();

  static const String _geminiApiKeyPref = 'kalvio_samata_gemini_api_key_v1';

  static final ValueNotifier<bool> hasApiKeyNotifier = ValueNotifier<bool>(false);

  static Future<String> loadGeminiApiKey() async {
    final prefs = await SharedPreferences.getInstance();
    final key = (prefs.getString(_geminiApiKeyPref) ?? '').trim();
    hasApiKeyNotifier.value = key.isNotEmpty;
    return key;
  }

  static Future<void> saveGeminiApiKey(String apiKey) async {
    final trimmed = apiKey.trim();
    final prefs = await SharedPreferences.getInstance();
    if (trimmed.isEmpty) {
      await prefs.remove(_geminiApiKeyPref);
      hasApiKeyNotifier.value = false;
    } else {
      await prefs.setString(_geminiApiKeyPref, trimmed);
      hasApiKeyNotifier.value = true;
    }
  }

  static Future<void> clearGeminiApiKey() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_geminiApiKeyPref);
    hasApiKeyNotifier.value = false;
  }
}
