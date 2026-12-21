import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

class UpdateInfo {
  const UpdateInfo({
    required this.currentVersion,
    required this.latestVersion,
    required this.apkDownloadUrl,
    required this.apkFileName,
    this.releaseNotes = '',
  });

  final String currentVersion;
  final String latestVersion;
  final String apkDownloadUrl;
  final String apkFileName;
  final String releaseNotes;
}

class AppUpdateService {
  AppUpdateService._();

  static const String latestReleaseUrl =
      'https://api.github.com/repos/pukispukiauskis-pixel/KalvioSamata/releases/latest';

  static final ValueNotifier<String> currentVersionNotifier =
      ValueNotifier<String>('');

  static String normalizeTag(String version) {
    final trimmed = version.trim();
    if (trimmed.isEmpty) {
      return 'v0.0.0';
    }
    final withoutBuild = trimmed.split('+').first;
    final clean = withoutBuild.startsWith('v') || withoutBuild.startsWith('V')
        ? withoutBuild.substring(1)
        : withoutBuild;
    return 'v$clean';
  }

  static List<int> parseVersionParts(String version) {
    final normalized = normalizeTag(version).substring(1);
    final core = normalized.split('-').first;
    return core
        .split('.')
        .map((segment) => int.tryParse(segment.trim()) ?? 0)
        .toList();
  }

  static bool isNewerVersion({
    required String current,
    required String latest,
  }) {
    final currentParts = parseVersionParts(current);
    final latestParts = parseVersionParts(latest);
    final maxLen = currentParts.length > latestParts.length
        ? currentParts.length
        : latestParts.length;

    for (int i = 0; i < maxLen; i++) {
      final currentVal = i < currentParts.length ? currentParts[i] : 0;
      final latestVal = i < latestParts.length ? latestParts[i] : 0;
      if (latestVal > currentVal) {
        return true;
      }
      if (latestVal < currentVal) {
        return false;
      }
    }
    return false;
  }

  static UpdateInfo? parseLatestReleaseJson(
    Map<String, dynamic> json,
    String currentVersion,
  ) {
    final rawTag = (json['tag_name'] as String?)?.trim() ?? '';
    if (rawTag.isEmpty) {
      return null;
    }

    final currentTag = normalizeTag(currentVersion);
    final latestTag = normalizeTag(rawTag);

    if (!isNewerVersion(current: currentTag, latest: latestTag)) {
      return null;
    }

    final assets = json['assets'] as List<dynamic>? ?? const [];
    String? apkUrl;
    String? apkName;

    for (final rawAsset in assets) {
      if (rawAsset is! Map<String, dynamic>) {
        continue;
      }
      final name = (rawAsset['name'] as String?) ?? '';
      final url = (rawAsset['browser_download_url'] as String?) ?? '';
      if (name.toLowerCase().endsWith('.apk') && url.isNotEmpty) {
        apkName = name;
        apkUrl = url;
        break;
      }
    }

    if (apkUrl == null || apkName == null) {
      return null;
    }

    return UpdateInfo(
      currentVersion: currentTag,
      latestVersion: latestTag,
      apkDownloadUrl: apkUrl,
      apkFileName: apkName,
      releaseNotes: (json['body'] as String?)?.trim() ?? '',
    );
  }

  static Future<String> loadCurrentVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final tag = normalizeTag(info.version);
      currentVersionNotifier.value = tag;
      return tag;
    } catch (_) {
      if (currentVersionNotifier.value.isEmpty) {
        currentVersionNotifier.value = 'v1.0.0';
      }
      return currentVersionNotifier.value;
    }
  }

  static Future<UpdateInfo?> checkForUpdate() async {
    if (kIsWeb || !Platform.isAndroid) {
      return null;
    }
    final currentVersion = currentVersionNotifier.value.isNotEmpty
        ? currentVersionNotifier.value
        : await loadCurrentVersion();

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);

    try {
      final request = await client
          .getUrl(Uri.parse(latestReleaseUrl))
          .timeout(const Duration(seconds: 10));
      request.headers.set(HttpHeaders.userAgentHeader, 'KalvioSamata-App');
      request.headers.set(
        HttpHeaders.acceptHeader,
        'application/vnd.github+json',
      );

      final response =
          await request.close().timeout(const Duration(seconds: 10));
      if (response.statusCode != HttpStatus.ok) {
        return null;
      }

      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 10));
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        return null;
      }

      return parseLatestReleaseJson(decoded, currentVersion);
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static Future<File> downloadApk({
    required UpdateInfo updateInfo,
    required void Function(double? progress, int receivedBytes, int totalBytes)
        onProgress,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);

    try {
      final request = await client.getUrl(Uri.parse(updateInfo.apkDownloadUrl));
      request.headers.set(HttpHeaders.userAgentHeader, 'KalvioSamata-App');
      request.followRedirects = true;
      request.maxRedirects = 5;

      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException(
          'Nepavyko atsisiųsti failo (HTTP ${response.statusCode})',
        );
      }

      final tempDir = await getTemporaryDirectory();
      final safeName = updateInfo.apkFileName.replaceAll(
        RegExp(r'[^a-zA-Z0-9._-]'),
        '_',
      );
      final file = File('${tempDir.path}/$safeName');
      if (await file.exists()) {
        await file.delete();
      }

      final totalBytes = response.contentLength;
      int receivedBytes = 0;
      final sink = file.openWrite();

      try {
        await for (final chunk in response) {
          sink.add(chunk);
          receivedBytes += chunk.length;
          final progress =
              totalBytes > 0 ? (receivedBytes / totalBytes).clamp(0.0, 1.0) : null;
          onProgress(progress, receivedBytes, totalBytes);
        }
        await sink.flush();
      } finally {
        await sink.close();
      }

      return file;
    } finally {
      client.close(force: true);
    }
  }

  static Future<OpenResult> installApk(String filePath) {
    return OpenFilex.open(
      filePath,
      type: 'application/vnd.android.package-archive',
    );
  }
}
