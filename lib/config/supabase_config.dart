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

  /// Deep-link scheme for Android APK OAuth callback.
  /// Must match `<data android:scheme="kalviosamata" android:host="login-callback" />`
  /// in `android/app/src/main/AndroidManifest.xml` and Supabase Dashboard Redirect URLs.
  static const String mobileRedirectUrl = 'kalviosamata://login-callback';

  /// Localhost HTTP loopback redirect for Windows desktop (.exe) OAuth callback.
  /// Must be added to Supabase Dashboard Redirect URLs: `http://localhost:8923/callback`.
  static const int windowsOAuthPort = 8923;
  static const String windowsRedirectUrl = 'http://localhost:8923/callback';

  /// Dynamic Web redirect URL using current origin + base path
  /// (so both GitHub Pages `/KalvioSamata/` and root domains/localhost work seamlessly).
  static String webRedirectUrlFor(Uri baseUri) {
    final path = baseUri.path;
    final cleanPath = path.isEmpty ? '/' : path;
    return '${baseUri.origin}$cleanPath';
  }

  static String get webRedirectUrl => webRedirectUrlFor(Uri.base);

  /// Resolves the appropriate OAuth `redirectTo` URL for Web, Windows (.exe), or Android APK.
  static String resolveOAuthRedirectUrl({
    required bool isWeb,
    bool isWindows = false,
    Uri? webBaseUri,
  }) {
    if (isWeb) {
      return webRedirectUrlFor(webBaseUri ?? Uri.base);
    }
    if (isWindows) {
      return windowsRedirectUrl;
    }
    return mobileRedirectUrl;
  }

  /// Platform-aware OAuth redirect URL (Web vs Mobile fallback; Windows uses [windowsRedirectUrl]).
  static String get oauthRedirectUrl => resolveOAuthRedirectUrl(isWeb: kIsWeb);
}
