import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'settings_service.dart';

enum DesignerProductType {
  doubleGate,
  slidingGate,
  wicketGate,
  fence,
  balcony;

  String get label => switch (this) {
        DesignerProductType.doubleGate => 'Dvivėriai vartai',
        DesignerProductType.slidingGate => 'Stumdomi vartai',
        DesignerProductType.wicketGate => 'Varteliai',
        DesignerProductType.fence => 'Tvora',
        DesignerProductType.balcony => 'Balkonas',
      };

  String get englishName => switch (this) {
        DesignerProductType.doubleGate =>
          'double-leaf wrought iron driveway swing gate',
        DesignerProductType.slidingGate =>
          'cantilever sliding wrought iron driveway gate',
        DesignerProductType.wicketGate =>
          'pedestrian wrought iron wicket garden gate',
        DesignerProductType.fence => 'wrought iron perimeter fence section',
        DesignerProductType.balcony => 'wrought iron architectural balcony railing',
      };

  double get defaultWidthMeters => switch (this) {
        DesignerProductType.doubleGate => 4.0,
        DesignerProductType.slidingGate => 4.0,
        DesignerProductType.wicketGate => 1.0,
        DesignerProductType.fence => 2.5,
        DesignerProductType.balcony => 3.0,
      };

  double get defaultHeightMeters => switch (this) {
        DesignerProductType.doubleGate => 1.8,
        DesignerProductType.slidingGate => 1.8,
        DesignerProductType.wicketGate => 1.8,
        DesignerProductType.fence => 1.5,
        DesignerProductType.balcony => 1.0,
      };
}

enum DesignComplexity {
  economical,
  medium,
  luxury;

  String get label => switch (this) {
        DesignComplexity.economical => 'Ekonomiškas',
        DesignComplexity.medium => 'Vidutinis',
        DesignComplexity.luxury => 'Prabangus',
      };

  String get englishDirective => switch (this) {
        DesignComplexity.economical =>
          'economical clean blacksmith design with crisp straight steel profiles, minimal decorative elements, practical weldable geometry, and balanced spacing',
        DesignComplexity.medium =>
          'classic mid-tier forged ironwork with tasteful C-scrolls, S-scrolls, spearhead finials, clean steel frame tubes, and harmonious proportions',
        DesignComplexity.luxury =>
          'luxury bespoke artisanal wrought ironwork with rich hand-forged rosettes, ornate scroll volutes, hammered leaves, intricate decorative frieze, and prestigious finish',
      };
}

class ImageGenerationException implements Exception {
  const ImageGenerationException({
    required this.providerLabel,
    required this.message,
    this.statusCode,
    this.serverDetail,
    this.isAuthError = false,
  });

  final String providerLabel;
  final String message;
  final int? statusCode;
  final String? serverDetail;
  final bool isAuthError;

  String toDisplayMessage() {
    final buffer = StringBuffer(providerLabel);
    if (statusCode != null) {
      buffer.write(' (HTTP $statusCode)');
    }
    buffer.write(': $message');
    final detail = (serverDetail ?? '').trim();
    if (detail.isNotEmpty && !message.contains(detail)) {
      buffer.write('\nServerio atsakymas: $detail');
    }
    return buffer.toString();
  }

  @override
  String toString() => toDisplayMessage();
}

class GeneratedDesignImage {
  const GeneratedDesignImage({
    required this.jpegBytes,
    required this.fileName,
    required this.provider,
    required this.modelName,
    required this.promptUsed,
    this.widthPixels,
    this.heightPixels,
  });

  final Uint8List jpegBytes;
  final String fileName;
  final ImageGenProvider provider;
  final String modelName;
  final String promptUsed;
  final int? widthPixels;
  final int? heightPixels;
}

class ImageGenerationService {
  ImageGenerationService._();

  static const MethodChannel _mediaChannel =
      MethodChannel('lt.kalviosamata.app/media');

  /// Resizes a client yard photo to max 1024 px on longest edge and encodes as JPEG 80%.
  static Uint8List prepareYardPhotoJpeg(
    Uint8List rawBytes, {
    int maxDimension = 1024,
    int quality = 80,
  }) {
    final decoded = img.decodeImage(rawBytes);
    if (decoded == null) {
      return rawBytes;
    }

    img.Image processed = decoded;
    if (decoded.width > maxDimension || decoded.height > maxDimension) {
      if (decoded.width >= decoded.height) {
        processed = img.copyResize(
          decoded,
          width: maxDimension,
          interpolation: img.Interpolation.linear,
        );
      } else {
        processed = img.copyResize(
          decoded,
          height: maxDimension,
          interpolation: img.Interpolation.linear,
        );
      }
    }

    return Uint8List.fromList(img.encodeJpg(processed, quality: quality));
  }

  /// Ensures output bytes are always valid JPEG (converts PNG/WebP from APIs to JPEG).
  static Uint8List ensureJpegBytes(Uint8List rawBytes, {int quality = 92}) {
    final isAlreadyJpeg = rawBytes.length >= 3 &&
        rawBytes[0] == 0xFF &&
        rawBytes[1] == 0xD8 &&
        rawBytes[2] == 0xFF;
    if (isAlreadyJpeg) {
      return rawBytes;
    }

    final decoded = img.decodeImage(rawBytes);
    if (decoded == null) {
      return rawBytes;
    }
    return Uint8List.fromList(img.encodeJpg(decoded, quality: quality));
  }

  /// Builds a clear, structured English prompt for realistic front-view wrought iron visualization.
  static String buildEnglishPrompt({
    required DesignerProductType productType,
    required double widthMeters,
    required double heightMeters,
    required DesignComplexity complexity,
    required String description,
    bool hasYardPhoto = false,
  }) {
    final w = widthMeters.toStringAsFixed(2);
    final h = heightMeters.toStringAsFixed(2);
    final cleanDesc = description.trim();

    final buffer = StringBuffer();
    if (hasYardPhoto) {
      buffer.write(
        'Photorealistic architectural photo edit: seamlessly install a custom ${productType.englishName} into the driveway/opening shown in the attached client yard photo, keeping the existing pillars, pavement, house, lighting, and perspective natural and accurate. ',
      );
    } else {
      buffer.write(
        'Photorealistic architectural product photograph of a custom ${productType.englishName}, straight-on front elevation view, centered symmetrically against a clean neutral modern European residential background in natural daylight. ',
      );
    }

    buffer.write(
      'Exact proportions: $w meters wide by $h meters high. '
      'Craftsmanship style: ${complexity.englishDirective}. ',
    );

    if (cleanDesc.isNotEmpty) {
      buffer.write(
        'Specific client design details (may include Lithuanian terms, interpret accurately for ironwork): $cleanDesc. ',
      );
    } else {
      buffer.write(
        'Finish: matte black powder-coated steel with subtle wrought iron texture. ',
      );
    }

    buffer.write(
      'Sharp structural steel profiles, crisp geometric lines, realistic welds and forged metal details, no text, no watermarks, no dimension labels, high-resolution realistic photography.',
    );

    return buffer.toString();
  }

  static Map<String, dynamic> buildGeminiImageRequestBody({
    required String prompt,
    Uint8List? yardPhotoJpegBytes,
  }) {
    final parts = <Map<String, dynamic>>[
      {'text': prompt},
      if (yardPhotoJpegBytes != null && yardPhotoJpegBytes.isNotEmpty)
        {
          'inlineData': {
            'mimeType': 'image/jpeg',
            'data': base64Encode(yardPhotoJpegBytes),
          },
        },
    ];

    return {
      'contents': [
        {'parts': parts},
      ],
      'generationConfig': {
        'responseModalities': ['IMAGE', 'TEXT'],
      },
    };
  }

  static Map<String, dynamic> buildFluxRequestBody({
    required String prompt,
  }) {
    return {
      'prompt': prompt,
      'image_size': 'landscape_4_3',
      'num_images': 1,
    };
  }

  static Uint8List parseGeminiImageResponse(String rawBody) {
    final decoded = jsonDecode(rawBody);
    if (decoded is! Map<String, dynamic>) {
      throw const ImageGenerationException(
        providerLabel: 'Google Gemini (Nano Banana)',
        message: 'Netikėtas serverio JSON atsakymo formatas.',
      );
    }

    final candidates = decoded['candidates'] as List<dynamic>? ?? const [];
    String? fallbackText;
    for (final candidate in candidates) {
      if (candidate is! Map<String, dynamic>) {
        continue;
      }
      final content = candidate['content'] as Map<String, dynamic>?;
      final parts = content?['parts'] as List<dynamic>? ?? const [];
      for (final part in parts) {
        if (part is! Map<String, dynamic>) {
          continue;
        }
        final inline = (part['inlineData'] ?? part['inline_data'])
            as Map<String, dynamic>?;
        final b64 = inline?['data'] as String?;
        if (b64 != null && b64.trim().isNotEmpty) {
          return ensureJpegBytes(base64Decode(b64.trim()));
        }
        if (part['text'] is String && (part['text'] as String).trim().isNotEmpty) {
          fallbackText = (part['text'] as String).trim();
        }
      }
    }

    throw ImageGenerationException(
      providerLabel: 'Google Gemini (Nano Banana)',
      message: 'Modelis negrąžino paveikslėlio duomenų (inlineData).',
      serverDetail: fallbackText,
    );
  }

  static String parseFluxImageUrl(String rawBody) {
    final decoded = jsonDecode(rawBody);
    if (decoded is! Map<String, dynamic>) {
      throw const ImageGenerationException(
        providerLabel: 'FLUX (fal.ai)',
        message: 'Netikėtas fal.ai JSON atsakymo formatas.',
      );
    }

    final images = decoded['images'] as List<dynamic>?;
    if (images != null && images.isNotEmpty) {
      final first = images.first;
      if (first is Map<String, dynamic> && first['url'] is String) {
        final url = (first['url'] as String).trim();
        if (url.isNotEmpty) {
          return url;
        }
      }
    }

    final single = decoded['image'];
    if (single is Map<String, dynamic> && single['url'] is String) {
      final url = (single['url'] as String).trim();
      if (url.isNotEmpty) {
        return url;
      }
    }

    throw ImageGenerationException(
      providerLabel: 'FLUX (fal.ai)',
      message: 'fal.ai negrąžino sugeneruoto paveikslėlio nuorodos.',
      serverDetail: _extractServerErrorText(rawBody),
    );
  }

  static String _extractServerErrorText(String rawBody) {
    final trimmed = rawBody.trim();
    if (trimmed.isEmpty) {
      return 'Tuščias serverio atsakymas.';
    }
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) {
        final err = decoded['error'];
        if (err is Map<String, dynamic> && err['message'] is String) {
          return (err['message'] as String).trim();
        }
        if (err is String && err.trim().isNotEmpty) {
          return err.trim();
        }
        if (decoded['detail'] is String) {
          return (decoded['detail'] as String).trim();
        }
        if (decoded['detail'] is List && (decoded['detail'] as List).isNotEmpty) {
          return jsonEncode(decoded['detail']);
        }
        if (decoded['message'] is String) {
          return (decoded['message'] as String).trim();
        }
      }
    } catch (_) {
      // Fallback to raw text snippet
    }
    return trimmed.length > 320 ? '${trimmed.substring(0, 320)}…' : trimmed;
  }

  static Future<GeneratedDesignImage> generateDesign({
    required AiSettings settings,
    required DesignerProductType productType,
    required double widthMeters,
    required double heightMeters,
    required DesignComplexity complexity,
    required String description,
    Uint8List? yardPhotoRawBytes,
    http.Client? client,
  }) async {
    final provider = settings.imageGenProvider;
    final apiKey = settings.activeImageGenApiKey.trim();
    final modelName = settings.activeImageGenModel.trim();

    if (apiKey.isEmpty) {
      final keyHint = provider == ImageGenProvider.geminiNanoBanana
          ? 'Neįvestas Gemini API raktas. Įveskite jį Nustatymuose.'
          : 'Neįvestas fal.ai API raktas. Įveskite jį Nustatymuose.';
      throw ImageGenerationException(
        providerLabel: provider.label,
        message: keyHint,
        isAuthError: true,
      );
    }

    final Uint8List? preparedYardPhoto =
        yardPhotoRawBytes != null && yardPhotoRawBytes.isNotEmpty
            ? prepareYardPhotoJpeg(yardPhotoRawBytes)
            : null;

    final prompt = buildEnglishPrompt(
      productType: productType,
      widthMeters: widthMeters,
      heightMeters: heightMeters,
      complexity: complexity,
      description: description,
      hasYardPhoto: preparedYardPhoto != null &&
          provider == ImageGenProvider.geminiNanoBanana,
    );

    final httpClient = client ?? http.Client();
    try {
      final Uint8List jpegBytes;
      if (provider == ImageGenProvider.geminiNanoBanana) {
        jpegBytes = await _generateWithGemini(
          client: httpClient,
          apiKey: apiKey,
          imageModel: modelName,
          prompt: prompt,
          yardPhotoJpegBytes: preparedYardPhoto,
        );
      } else {
        jpegBytes = await _generateWithFlux(
          client: httpClient,
          falKey: apiKey,
          fluxModel: modelName,
          prompt: prompt,
        );
      }

      final decodedInfo = img.decodeImage(jpegBytes);
      final ts = DateTime.now().millisecondsSinceEpoch;
      final fileName = 'KalvioSamata_${productType.name}_$ts.jpg';

      return GeneratedDesignImage(
        jpegBytes: jpegBytes,
        fileName: fileName,
        provider: provider,
        modelName: modelName,
        promptUsed: prompt,
        widthPixels: decodedInfo?.width,
        heightPixels: decodedInfo?.height,
      );
    } on TimeoutException {
      throw ImageGenerationException(
        providerLabel: provider.label,
        message: 'Vaizdo generavimas užtruko per ilgai. Pabandykite dar kartą.',
      );
    } on ImageGenerationException {
      rethrow;
    } catch (error) {
      throw ImageGenerationException(
        providerLabel: provider.label,
        message: 'Ryšio arba apdorojimo klaida: $error',
      );
    } finally {
      if (client == null) {
        httpClient.close();
      }
    }
  }

  static Future<Uint8List> _generateWithGemini({
    required http.Client client,
    required String apiKey,
    required String imageModel,
    required String prompt,
    Uint8List? yardPhotoJpegBytes,
  }) async {
    final encodedModel = Uri.encodeComponent(imageModel);
    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$encodedModel:generateContent?key=${Uri.encodeQueryComponent(apiKey)}',
    );
    final body = buildGeminiImageRequestBody(
      prompt: prompt,
      yardPhotoJpegBytes: yardPhotoJpegBytes,
    );

    final response = await client
        .post(
          uri,
          headers: const {'Content-Type': 'application/json; charset=utf-8'},
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 90));

    final bodyText = utf8.decode(response.bodyBytes);
    if (response.statusCode == 200) {
      return parseGeminiImageResponse(bodyText);
    }

    throw ImageGenerationException(
      providerLabel: ImageGenProvider.geminiNanoBanana.label,
      statusCode: response.statusCode,
      message: _statusHint(response.statusCode),
      serverDetail: _extractServerErrorText(bodyText),
      isAuthError: response.statusCode == 400 ||
          response.statusCode == 401 ||
          response.statusCode == 403,
    );
  }

  static Future<Uint8List> _generateWithFlux({
    required http.Client client,
    required String falKey,
    required String fluxModel,
    required String prompt,
  }) async {
    final cleanModel = fluxModel.replaceFirst(RegExp(r'^/+'), '');
    final uri = Uri.parse('https://fal.run/$cleanModel');
    final body = buildFluxRequestBody(prompt: prompt);

    final response = await client
        .post(
          uri,
          headers: {
            'Authorization': 'Key $falKey',
            'Content-Type': 'application/json; charset=utf-8',
          },
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 90));

    final bodyText = utf8.decode(response.bodyBytes);
    if (response.statusCode != 200) {
      throw ImageGenerationException(
        providerLabel: ImageGenProvider.fluxFal.label,
        statusCode: response.statusCode,
        message: _statusHint(response.statusCode),
        serverDetail: _extractServerErrorText(bodyText),
        isAuthError: response.statusCode == 401 || response.statusCode == 403,
      );
    }

    final imageUrl = parseFluxImageUrl(bodyText);
    final imageResp = await client
        .get(Uri.parse(imageUrl))
        .timeout(const Duration(seconds: 60));

    if (imageResp.statusCode != 200 || imageResp.bodyBytes.isEmpty) {
      throw ImageGenerationException(
        providerLabel: ImageGenProvider.fluxFal.label,
        statusCode: imageResp.statusCode,
        message: 'Nepavyko parsisiųsti sugeneruoto JPEG iš fal.ai.',
        serverDetail: imageUrl,
      );
    }

    return ensureJpegBytes(imageResp.bodyBytes);
  }

  static String _statusHint(int statusCode) {
    if (statusCode == 401 || statusCode == 403) {
      return 'Neteisingas arba negaliojantis API raktas.';
    }
    if (statusCode == 402) {
      return 'Nepakanka kredito / balanso paskyroje.';
    }
    if (statusCode == 404) {
      return 'Nurodytas modelis nerastas. Patikrinkite modelio pavadinimą Nustatymuose.';
    }
    if (statusCode == 429) {
      return 'Viršytas užklausų limitas. Pabandykite vėliau.';
    }
    return 'Nepavyko sugeneruoti vaizdo.';
  }

  /// Saves JPEG into Android Pictures/KalvioSamata (or downloads in browser on Web).
  static Future<String> saveJpegToDevice({
    required Uint8List jpegBytes,
    required String fileName,
  }) async {
    if (kIsWeb) {
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(jpegBytes, mimeType: 'image/jpeg', name: fileName),
          ],
          subject: 'Kalvio Sąmata – DI dizainas',
        ),
      );
      return fileName;
    }
    try {
      final savedPath = await _mediaChannel.invokeMethod<String>(
        'saveJpegToGallery',
        {
          'bytes': jpegBytes,
          'fileName': fileName,
        },
      );
      if (savedPath != null && savedPath.isNotEmpty) {
        return savedPath;
      }
    } on MissingPluginException {
      // Fallback for non-Android / test environments
    }

    final Directory dir = (!kIsWeb && Platform.isWindows)
        ? (await getDownloadsDirectory() ??
            await getApplicationDocumentsDirectory())
        : await getApplicationDocumentsDirectory();
    final outFile = File('${dir.path}${Platform.pathSeparator}$fileName');
    await outFile.writeAsBytes(jpegBytes, flush: true);
    return outFile.path;
  }

  /// Shares JPEG file via Android Share Sheet or browser on Web.
  static Future<void> shareJpeg({
    required Uint8List jpegBytes,
    required String fileName,
    required String caption,
  }) async {
    if (kIsWeb) {
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(jpegBytes, mimeType: 'image/jpeg', name: fileName),
          ],
          text: caption,
          subject: 'Kalvio Sąmata – DI dizainas',
        ),
      );
      return;
    }
    final tempDir = await getTemporaryDirectory();
    final tempFile = File('${tempDir.path}${Platform.pathSeparator}$fileName');
    await tempFile.writeAsBytes(jpegBytes, flush: true);

    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(tempFile.path, mimeType: 'image/jpeg', name: fileName)],
        text: caption,
        subject: 'Kalvio Sąmata – DI dizainas',
      ),
    );
  }
}
