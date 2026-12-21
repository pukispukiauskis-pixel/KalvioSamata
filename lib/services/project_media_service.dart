import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show Uint8List, kIsWeb;
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

import '../models/design_config.dart';
import '../models/ornament.dart';
import '../models/placed_metal.dart';
import '../widgets/design_canvas_painter.dart';
import 'design_2d_handoff.dart';

class ProjectMediaService {
  ProjectMediaService._();

  static Uint8List? latestAiDesignBytes;
  static String? latestAiDesignPath;

  static Uint8List? latestBlueprintBytes;
  static String? latestBlueprintPath;

  static void resetForTest() {
    latestAiDesignBytes = null;
    latestAiDesignPath = null;
    latestBlueprintBytes = null;
    latestBlueprintPath = null;
  }

  /// Renders the 2D Blueprint view of a design offscreen into crisp PNG bytes.
  static Future<Uint8List?> renderBlueprintPng({
    required DesignConfig config,
    required DesignSummary summary,
    required List<PlacedMetal> placedMetals,
    required List<PlacedOrnament> ornaments,
    double widthPx = 1200,
    double heightPx = 780,
  }) async {
    try {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(
        recorder,
        Rect.fromLTWH(0, 0, widthPx, heightPx),
      );
      final painter = DesignCanvasPainter(
        config: config,
        summary: summary,
        placedMetals: placedMetals,
        ornaments: ornaments,
        viewMode: DesignCanvasViewMode.blueprint,
        showTracingImage: false,
      );
      painter.paint(canvas, Size(widthPx, heightPx));
      final picture = recorder.endRecording();
      final image = await picture.toImage(widthPx.round(), heightPx.round());
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      picture.dispose();
      if (byteData == null) {
        return null;
      }
      return byteData.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  /// Saves bytes into local app storage (`kalvio_media/`) and returns file path (or null in test env).
  static Future<String?> saveMediaBytes(
    Uint8List bytes, {
    required String prefix,
    required String extension,
  }) async {
    if (kIsWeb) {
      return null;
    }
    try {
      final baseDir = await getApplicationDocumentsDirectory();
      final mediaDir = Directory('${baseDir.path}${Platform.pathSeparator}kalvio_media');
      if (!await mediaDir.exists()) {
        await mediaDir.create(recursive: true);
      }
      final fileName = '${prefix}_${DateTime.now().millisecondsSinceEpoch}.$extension';
      final file = File('${mediaDir.path}${Platform.pathSeparator}$fileName');
      await file.writeAsBytes(bytes, flush: true);
      return file.path;
    } catch (_) {
      return null;
    }
  }

  static Future<String?> recordAiDesign(Uint8List jpegBytes) async {
    latestAiDesignBytes = jpegBytes;
    final path = await saveMediaBytes(
      jpegBytes,
      prefix: 'ai_design',
      extension: 'jpg',
    );
    latestAiDesignPath = path;
    return path;
  }

  static Future<String?> recordBlueprint(Uint8List pngBytes) async {
    latestBlueprintBytes = pngBytes;
    final path = await saveMediaBytes(
      pngBytes,
      prefix: 'blueprint',
      extension: 'png',
    );
    latestBlueprintPath = path;
    return path;
  }

  static Future<Uint8List?> readImageBytesFromPath(String? path) async {
    if (kIsWeb || path == null || path.trim().isEmpty) {
      return null;
    }
    try {
      final file = File(path);
      if (await file.exists()) {
        final bytes = await file.readAsBytes();
        return bytes.isNotEmpty ? bytes : null;
      }
    } catch (_) {
      // Ignore missing or unreadable file
    }
    return null;
  }

  /// Compresses an image to JPEG (max [maxDimension] px, quality [quality])
  /// and encodes it as a Base64 string for Supabase cross-device sync.
  static String? encodeImageToBase64Jpeg(
    Uint8List? bytes, {
    int maxDimension = 1024,
    int quality = 78,
  }) {
    if (bytes == null || bytes.isEmpty) {
      return null;
    }
    try {
      final decoded = img.decodeImage(bytes);
      if (decoded == null) {
        // Fallback for synthetic/non-standard bytes if reasonably small
        if (bytes.length <= 512 * 1024) {
          return base64Encode(bytes);
        }
        return null;
      }
      img.Image processed = decoded;
      if (decoded.width > maxDimension || decoded.height > maxDimension) {
        if (decoded.width >= decoded.height) {
          processed = img.copyResize(
            decoded,
            width: maxDimension,
            interpolation: img.Interpolation.average,
          );
        } else {
          processed = img.copyResize(
            decoded,
            height: maxDimension,
            interpolation: img.Interpolation.average,
          );
        }
      }
      final jpegBytes = Uint8List.fromList(
        img.encodeJpg(processed, quality: quality),
      );
      return base64Encode(jpegBytes);
    } catch (_) {
      if (bytes.length <= 512 * 1024) {
        return base64Encode(bytes);
      }
      return null;
    }
  }

  /// Reads a local image file and encodes it as compressed JPEG Base64.
  static Future<String?> encodeImagePathToBase64Jpeg(
    String? path, {
    int maxDimension = 1024,
    int quality = 78,
  }) async {
    final bytes = await readImageBytesFromPath(path);
    if (bytes == null || bytes.isEmpty) {
      return null;
    }
    return encodeImageToBase64Jpeg(
      bytes,
      maxDimension: maxDimension,
      quality: quality,
    );
  }

  /// Safely decodes a Base64 image string into bytes.
  static Uint8List? decodeBase64Image(String? base64Data) {
    if (base64Data == null) {
      return null;
    }
    final trimmed = base64Data.trim();
    if (trimmed.isEmpty) {
      return null;
    }
    try {
      final clean = trimmed.contains(',')
          ? trimmed.substring(trimmed.indexOf(',') + 1)
          : trimmed;
      final bytes = base64Decode(clean);
      return bytes.isNotEmpty ? bytes : null;
    } catch (_) {
      return null;
    }
  }

  /// Resolves image bytes across devices:
  /// 1. Local file path (fastest when on the originating device),
  /// 2. Synced Base64 payload (`imageBase64` / `blueprintBase64`),
  /// 3. Optional in-memory fallback (current session).
  static Future<Uint8List?> resolveEstimateImageBytes({
    String? localPath,
    String? base64Data,
    Uint8List? fallbackMemoryBytes,
  }) async {
    final fromFile = await readImageBytesFromPath(localPath);
    if (fromFile != null && fromFile.isNotEmpty) {
      return fromFile;
    }
    final fromBase64 = decodeBase64Image(base64Data);
    if (fromBase64 != null && fromBase64.isNotEmpty) {
      return fromBase64;
    }
    if (fallbackMemoryBytes != null && fallbackMemoryBytes.isNotEmpty) {
      return fallbackMemoryBytes;
    }
    return null;
  }
}
