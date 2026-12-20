import 'package:flutter/foundation.dart';

/// Supabase cloud sync configuration for Kalvio Sąmata.
///
/// Supports build-time overrides via `--dart-define=SUPABASE_URL=...` /
/// `--dart-define=VITE_SUPABASE_URL=...` and `--dart-define=SUPABASE_ANON_KEY=...` /
/// `--dart-define=VITE_SUPABASE_ANON_KEY=...`, falling back to the public
/// Supabase project URL and publishable client key (protected by PostgreSQL RLS).
class SupabaseConfig {
  SupabaseConfig._();

  static const String _defaultUrl = 'https://gpokpscjenwehwrtedvu.supabase.co';
  static const String _defaultPublishableKey =
      'sb_publishable_U5MKhKWZrmaDUpVwTH108w_X51djU5O';

  static const String _envUrl = String.fromEnvironment('SUPABASE_URL');
  static const String _viteUrl = String.fromEnvironment('VITE_SUPABASE_URL');
  static const String _envAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static const String _viteAnonKey =
      String.fromEnvironment('VITE_SUPABASE_ANON_KEY');

  static String get url {
    if (_envUrl.isNotEmpty) {
      return _envUrl;
    }
    if (_viteUrl.isNotEmpty) {
      return _viteUrl;
    }
    return _defaultUrl;
  }

  static String get anonKey {
    if (_envAnonKey.isNotEmpty) {
      return _envAnonKey;
    }
    if (_viteAnonKey.isNotEmpty) {
      return _viteAnonKey;
    }
    return _defaultPublishableKey;
  }

  static bool get isConfigured => url.isNotEmpty && anonKey.isNotEmpty;

  /// Deep-link scheme for Android & Desktop OAuth callback.
  static const String mobileRedirectUrl =
      'lt.kalviosamata.app://login-callback/';

  /// Dynamic OAuth redirect URL:
  /// - Web: uses current origin + base path (`Uri.base.origin + Uri.base.path`,
  ///   so both GitHub Pages `/KalvioSamata/` and root domains/localhost work seamlessly)
  /// - Android / Desktop: uses custom deep link `lt.kalviosamata.app://login-callback/`
  static String get oauthRedirectUrl {
    if (!kIsWeb) {
      return mobileRedirectUrl;
    }
    final path = Uri.base.path;
    final cleanPath = path.isEmpty ? '/' : path;
    return '${Uri.base.origin}$cleanPath';
  }
}
