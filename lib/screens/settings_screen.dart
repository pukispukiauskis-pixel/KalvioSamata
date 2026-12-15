import 'package:flutter/material.dart';

import '../services/settings_service.dart';
import '../theme/app_theme.dart';
import '../widgets/app_version_badge.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final TextEditingController _apiKeyController = TextEditingController();
  bool _obscureKey = true;
  bool _isLoading = true;
  bool _hasSavedKey = false;

  @override
  void initState() {
    super.initState();
    _loadKey();
  }

  @override
  void dispose() {
    _apiKeyController.dispose();
    super.dispose();
  }

  Future<void> _loadKey() async {
    final key = await SettingsService.loadGeminiApiKey();
    if (!mounted) {
      return;
    }
    setState(() {
      _apiKeyController.text = key;
      _hasSavedKey = key.isNotEmpty;
      _isLoading = false;
    });
  }

  Future<void> _saveKey() async {
    final key = _apiKeyController.text.trim();
    await SettingsService.saveGeminiApiKey(key);
    if (!mounted) {
      return;
    }
    setState(() {
      _hasSavedKey = key.isNotEmpty;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          key.isEmpty
              ? 'Gemini API raktas pašalintas.'
              : 'Gemini API raktas išsaugotas telefone.',
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _clearKey() async {
    _apiKeyController.clear();
    await SettingsService.clearGeminiApiKey();
    if (!mounted) {
      return;
    }
    setState(() {
      _hasSavedKey = false;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Gemini API raktas išvalytas.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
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
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 42,
                                  height: 42,
                                  decoration: BoxDecoration(
                                    color: AppColors.accentSoft,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: const Icon(
                                    Icons.key_rounded,
                                    color: AppColors.accent,
                                    size: 22,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Dirbtinio intelekto ryšys',
                                        style: TextStyle(
                                          fontSize: 17,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        _hasSavedKey
                                            ? 'API raktas išsaugotas telefone'
                                            : 'API raktas dar neįvestas',
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: _hasSavedKey
                                              ? const Color(0xFF4ADE80)
                                              : AppColors.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            const Text(
                              'Įveskite savo Google AI Studio (Gemini) API raktą. Jis saugomas tik jūsų telefone ir naudojamas skiltyje „DI Foto“ analizuoti nuotraukas bei eskizus.',
                              style: TextStyle(
                                fontSize: 13.5,
                                height: 1.45,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 18),
                            TextField(
                              controller: _apiKeyController,
                              obscureText: _obscureKey,
                              autocorrect: false,
                              enableSuggestions: false,
                              decoration: InputDecoration(
                                labelText: 'Gemini API raktas',
                                hintText: 'AIza...',
                                prefixIcon: const Icon(Icons.vpn_key_outlined),
                                suffixIcon: IconButton(
                                  onPressed: () {
                                    setState(() {
                                      _obscureKey = !_obscureKey;
                                    });
                                  },
                                  tooltip: _obscureKey
                                      ? 'Rodyti raktą'
                                      : 'Slėpti raktą',
                                  icon: Icon(
                                    _obscureKey
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              onPressed: _saveKey,
                              icon: const Icon(Icons.save_rounded),
                              label: const Text('Išsaugoti'),
                            ),
                            if (_hasSavedKey) ...[
                              const SizedBox(height: 10),
                              OutlinedButton.icon(
                                onPressed: _clearKey,
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFFF87171),
                                  side: const BorderSide(
                                    color: Color(0x4DF87171),
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 13,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                icon: const Icon(Icons.delete_outline_rounded),
                                label: const Text('Išvalyti raktą'),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: const Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.info_outline_rounded,
                            size: 20,
                            color: AppColors.accent,
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Nemokamą API raktą galite susikurti svetainėje aistudio.google.com („Get API key“). Raktas niekada nesiunčiamas niekam kitam, išskyrus tiesiogines užklausas į Google Gemini API.',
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
    );
  }
}
