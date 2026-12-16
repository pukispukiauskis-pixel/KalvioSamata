import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'image_generation_service.dart';
import 'metals_store.dart';
import 'settings_service.dart';

class BlueprintHotspot {
  const BlueprintHotspot({
    required this.id,
    required this.name,
    required this.dimensionMm,
    required this.metal,
    required this.relX,
    required this.relY,
  });

  final String id;
  final String name;
  final int dimensionMm;
  final String metal;

  /// Normalized coordinates (0.0 .. 1.0) inside the 1:1 blueprint frame:
  /// relX: 0.0 left -> 1.0 right, relY: 0.0 top -> 1.0 bottom.
  final double relX;
  final double relY;

  String get formattedSummary {
    final cleanMetal = metal.trim();
    if (cleanMetal.isNotEmpty) {
      return '$name: $cleanMetal | $dimensionMm mm';
    }
    return '$name: $dimensionMm mm';
  }
}

class PinnedBlueprintMeasurement {
  const PinnedBlueprintMeasurement({
    required this.id,
    required this.x1,
    required this.y1,
    required this.x2,
    required this.y2,
    required this.distanceMm,
  });

  final String id;

  /// Normalized coordinates (0.0 .. 1.0) inside the 1:1 blueprint frame.
  final double x1;
  final double y1;
  final double x2;
  final double y2;
  final int distanceMm;
}

class Blueprint1To1Result {
  const Blueprint1To1Result({
    required this.blueprintImageBytes,
    required this.originalPhotoBytes,
    required this.widthMeters,
    required this.heightMeters,
    required this.title,
    required this.hotspots,
    this.linkedEstimateId,
  });

  final Uint8List blueprintImageBytes;
  final Uint8List originalPhotoBytes;
  final double widthMeters;
  final double heightMeters;
  final String title;
  final List<BlueprintHotspot> hotspots;
  final String? linkedEstimateId;

  int get widthMm => (widthMeters * 1000).round();
  int get heightMm => (heightMeters * 1000).round();
}

class Blueprint1To1Exception implements Exception {
  const Blueprint1To1Exception({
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
    final buf = StringBuffer(providerLabel);
    if (statusCode != null) {
      buf.write(' (HTTP $statusCode)');
    }
    buf.write(': $message');
    final detail = (serverDetail ?? '').trim();
    if (detail.isNotEmpty && !message.contains(detail)) {
      buf.write('\nServerio atsakymas: $detail');
    }
    return buf.toString();
  }

  @override
  String toString() => toDisplayMessage();
}

class Blueprint1To1Service {
  Blueprint1To1Service._();

  /// Computes exact 1:1 distance in millimeters between two normalized points
  /// `(x1, y1)` and `(x2, y2)` inside a blueprint representing `widthMeters` x `heightMeters`.
  static int computeDistanceMm({
    required double x1,
    required double y1,
    required double x2,
    required double y2,
    required double widthMeters,
    required double heightMeters,
  }) {
    final dxMm = (x2 - x1) * widthMeters * 1000.0;
    final dyMm = (y2 - y1) * heightMeters * 1000.0;
    return math.sqrt(dxMm * dxMm + dyMm * dyMm).round();
  }

  /// Strict English 1:1 B&W 2D CAD technical drawing prompt for Gemini Nano Banana.
  static String buildCadBlueprintPrompt({
    required double widthMeters,
    required double heightMeters,
  }) {
    final wMm = (widthMeters * 1000).round();
    final hMm = (heightMeters * 1000).round();
    return 'Trace the exact wrought iron gate, fence, or railing shown in the attached photograph 1:1 into a clean, professional black-and-white 2D CAD technical engineering drawing. '
        'MANDATORY STRICT 1:1 TRACE RULES: '
        '1. STRICT 1:1 FIDELITY — DO NOT REDESIGN, SIMPLIFY, OMIT, OR ALTER ANY PART OF THE IRONWORK. You MUST trace the original photograph 1:1 with exact fidelity: preserve the exact original lower gate panel pattern and infill, every single S-scroll, C-scroll, ring, rosette, the exact count and spacing of vertical bars, every top spearhead, every horizontal rail/strip, the lock box, and the exact arch/top curvature. '
        '2. REMOVE ONLY THE BACKGROUND: completely erase the surrounding fence, trees, shrubs, grass, pavement, driveway, brick/concrete pillars, house, sky, and cast shadows so ONLY the metalwork structure remains. '
        '3. RECTIFY PERSPECTIVE into a strictly flat, dead-straight 2D orthographic front elevation with a perfectly horizontal bottom edge and perfectly vertical side edges, filling the full horizontal width edge-to-edge with no empty margins ($wMm mm wide by $hMm mm high). '
        '4. STYLE: pure crisp jet-black technical CAD vector-like lines (#000000) on a solid pure white background (#FFFFFF). No gray shading, no photographic textures, no gradients, no blue blueprint background. '
        '5. DO NOT draw any text, numbers, dimension arrows, labels, titles, grid lines, or watermarks anywhere on the image.';
  }

  static String buildHotspotsPrompt({
    required double widthMeters,
    required double heightMeters,
    required MetalsStore store,
  }) {
    final wMm = (widthMeters * 1000).round();
    final hMm = (heightMeters * 1000).round();
    final sampleProfiles = store.items
        .take(28)
        .map((i) => i.name)
        .join(', ');

    return '''
Išanalizuok pateiktą kalvystės gaminio nuotrauką. Žinomi realūs gaminio matmenys: plotis $wMm mm (${widthMeters.toStringAsFixed(2)} m), aukštis $hMm mm (${heightMeters.toStringAsFixed(2)} m).
Orientaciniai metalų pavadinimai iš katalogo: $sampleProfiles.

Grąžink TIK vieną galiojantį JSON objektą be jokio papildomo teksto su 5–8 pagrindiniais interaktyviais brėžinio taškais (`taskai`), apimančiais svarbiausias vietas (pvz., Rėmas, Arka / viršus, Vertikalūs strypai, Horizontali juosta, Pagrindinis ornamentas, Spyna / furnitūra):
{
  "taskai": [
    {
      "pavadinimas": "Rėmas",
      "matmuo_mm": 2000,
      "metalas": "60x40x2 vamzdis",
      "x": 0.08,
      "y": 0.50
    }
  ]
}
Taisyklės:
- `x` yra horizontali pozicija gaminio rėme nuo 0.0 (kairė) iki 1.0 (dešinė).
- `y` yra vertikali pozicija gaminio rėme nuo 0.0 (viršus) iki 1.0 (apačia).
- `matmuo_mm` – tikslus to elemento matmuo milimetrais (pvz., varčios plotis, strypo ilgis, tarpas tarp strypų, ornamento aukštis, spynos dėžutės aukštis).
- Rašyk lietuvių kalba.
''';
  }

  static List<BlueprintHotspot> parseHotspotsJson(
    String rawText, {
    required double widthMeters,
    required double heightMeters,
  }) {
    String cleaned = rawText.trim();
    if (cleaned.startsWith('```')) {
      cleaned = cleaned
          .replaceFirst(RegExp(r'^```(?:json)?\s*', caseSensitive: false), '')
          .replaceFirst(RegExp(r'\s*```$'), '')
          .trim();
    }
    final firstBrace = cleaned.indexOf('{');
    final lastBrace = cleaned.lastIndexOf('}');
    if (firstBrace >= 0 && lastBrace > firstBrace) {
      cleaned = cleaned.substring(firstBrace, lastBrace + 1);
    }

    final decoded = jsonDecode(cleaned);
    if (decoded is! Map<String, dynamic>) {
      return buildFallbackHotspots(widthMeters, heightMeters);
    }

    final rawList = decoded['taskai'] as List<dynamic>? ?? const [];
    final parsed = <BlueprintHotspot>[];
    for (int i = 0; i < rawList.length && parsed.length < 10; i++) {
      final item = rawList[i];
      if (item is! Map<String, dynamic>) {
        continue;
      }
      final name = (item['pavadinimas'] as String?)?.trim() ?? '';
      if (name.isEmpty) {
        continue;
      }
      final dimMm = _toInt(item['matmuo_mm']);
      final metal = (item['metalas'] as String?)?.trim() ?? '';
      final relX = _toDouble(item['x'], fallback: 0.5).clamp(0.05, 0.95);
      final relY = _toDouble(item['y'], fallback: 0.5).clamp(0.05, 0.95);

      parsed.add(
        BlueprintHotspot(
          id: 'hs_$i',
          name: name,
          dimensionMm: dimMm > 0 ? dimMm : (heightMeters * 1000).round(),
          metal: metal,
          relX: relX,
          relY: relY,
        ),
      );
    }

    if (parsed.isEmpty) {
      return buildFallbackHotspots(widthMeters, heightMeters);
    }
    return parsed;
  }

  static List<BlueprintHotspot> buildFallbackHotspots(
    double widthMeters,
    double heightMeters,
  ) {
    final wMm = (widthMeters * 1000).round();
    final hMm = (heightMeters * 1000).round();
    return [
      BlueprintHotspot(
        id: 'hs_frame',
        name: 'Rėmas (aukštis)',
        dimensionMm: hMm,
        metal: '60x40x2 vamzdis',
        relX: 0.08,
        relY: 0.50,
      ),
      BlueprintHotspot(
        id: 'hs_top',
        name: 'Viršutinė linija / arka',
        dimensionMm: wMm,
        metal: '60x40x2 vamzdis',
        relX: 0.50,
        relY: 0.12,
      ),
      BlueprintHotspot(
        id: 'hs_bars',
        name: 'Vertikalūs strypai',
        dimensionMm: math.max(100, hMm - 80),
        metal: 'Kvadratas 12x12',
        relX: 0.30,
        relY: 0.55,
      ),
      BlueprintHotspot(
        id: 'hs_strip',
        name: 'Horizontali juosta',
        dimensionMm: math.max(100, wMm - 80),
        metal: 'Juosta 40x4',
        relX: 0.70,
        relY: 0.28,
      ),
      BlueprintHotspot(
        id: 'hs_lock',
        name: 'Spynos zona',
        dimensionMm: 1000,
        metal: 'Vartelių spynos komplektas',
        relX: 0.52,
        relY: 0.58,
      ),
    ];
  }

  /// Two-step 1:1 CAD Blueprint pipeline:
  /// 1) Gemini Nano Banana converts the resized JPEG into a clean 1:1 orthographic CAD blueprint.
  /// 2) Active analysis AI extracts 5–8 interactive millimeter hotspots with steel profiles.
  static Future<Blueprint1To1Result> generateBlueprint1To1({
    required AiSettings settings,
    required Uint8List sourceImageBytes,
    required double widthMeters,
    required double heightMeters,
    required String title,
    required MetalsStore store,
    String? linkedEstimateId,
    http.Client? client,
  }) async {
    final geminiKey = settings.geminiApiKey.trim();
    if (geminiKey.isEmpty) {
      throw const Blueprint1To1Exception(
        providerLabel: 'Google Gemini (Nano Banana)',
        message:
            '1:1 Blueprint generavimui reikalingas Gemini API raktas. Įveskite jį Nustatymuose.',
        isAuthError: true,
      );
    }

    final resizedJpeg =
        ImageGenerationService.prepareYardPhotoJpeg(sourceImageBytes);
    final imageModel = settings.geminiImageModel.trim().isNotEmpty
        ? settings.geminiImageModel.trim()
        : ImageGenProvider.geminiNanoBanana.defaultModel;

    final httpClient = client ?? http.Client();
    try {
      // Run Step 1 (1:1 CAD image via Gemini Nano Banana) and Step 2 (hotspots via active analysis AI) in parallel!
      final blueprintFuture = _generateCadImageWithGemini(
        client: httpClient,
        geminiKey: geminiKey,
        imageModel: imageModel,
        sourceJpeg: resizedJpeg,
        widthMeters: widthMeters,
        heightMeters: heightMeters,
      );

      final hotspotsFuture = _extractHotspotsSafely(
        client: httpClient,
        settings: settings,
        sourceJpeg: resizedJpeg,
        widthMeters: widthMeters,
        heightMeters: heightMeters,
        store: store,
      );

      final blueprintBytes = await blueprintFuture;
      final hotspots = await hotspotsFuture;

      return Blueprint1To1Result(
        blueprintImageBytes: blueprintBytes,
        originalPhotoBytes: resizedJpeg,
        widthMeters: widthMeters,
        heightMeters: heightMeters,
        title: title.trim().isNotEmpty ? title.trim() : 'Kalvystės gaminys',
        hotspots: hotspots,
        linkedEstimateId: linkedEstimateId,
      );
    } on TimeoutException {
      throw const Blueprint1To1Exception(
        providerLabel: 'Google Gemini (Nano Banana)',
        message: '1:1 brėžinio kūrimas užtruko per ilgai. Pabandykite dar kartą.',
      );
    } on Blueprint1To1Exception {
      rethrow;
    } catch (error) {
      throw Blueprint1To1Exception(
        providerLabel: 'Google Gemini (Nano Banana)',
        message: 'Nepavyko sukurti 1:1 brėžinio: $error',
      );
    } finally {
      if (client == null) {
        httpClient.close();
      }
    }
  }

  static Future<Uint8List> _generateCadImageWithGemini({
    required http.Client client,
    required String geminiKey,
    required String imageModel,
    required Uint8List sourceJpeg,
    required double widthMeters,
    required double heightMeters,
  }) async {
    final encodedModel = Uri.encodeComponent(imageModel);
    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$encodedModel:generateContent?key=${Uri.encodeQueryComponent(geminiKey)}',
    );

    final prompt = buildCadBlueprintPrompt(
      widthMeters: widthMeters,
      heightMeters: heightMeters,
    );

    final body = ImageGenerationService.buildGeminiImageRequestBody(
      prompt: prompt,
      yardPhotoJpegBytes: sourceJpeg,
    );

    final response = await client
        .post(
          uri,
          headers: const {'Content-Type': 'application/json; charset=utf-8'},
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 90));

    final bodyText = utf8.decode(response.bodyBytes);
    if (response.statusCode != 200) {
      throw Blueprint1To1Exception(
        providerLabel: ImageGenProvider.geminiNanoBanana.label,
        statusCode: response.statusCode,
        message: 'Nepavyko sugeneruoti 1:1 CAD Blueprint vaizdo.',
        serverDetail: _extractErrorDetail(bodyText),
        isAuthError: response.statusCode == 400 ||
            response.statusCode == 401 ||
            response.statusCode == 403,
      );
    }

    try {
      return ImageGenerationService.parseGeminiImageResponse(bodyText);
    } on ImageGenerationException catch (e) {
      throw Blueprint1To1Exception(
        providerLabel: e.providerLabel,
        message: e.message,
        serverDetail: e.serverDetail,
      );
    }
  }

  /// Non-throwing public helper for extracting interactive hotspots in the background
  /// (used by the free Local Offline Blueprint mode when an analysis AI key is configured).
  static Future<List<BlueprintHotspot>> extractHotspotsInBackground({
    required AiSettings settings,
    required Uint8List sourceJpeg,
    required double widthMeters,
    required double heightMeters,
    required MetalsStore store,
    http.Client? client,
  }) async {
    final httpClient = client ?? http.Client();
    try {
      return await _extractHotspotsSafely(
        client: httpClient,
        settings: settings,
        sourceJpeg: sourceJpeg,
        widthMeters: widthMeters,
        heightMeters: heightMeters,
        store: store,
      );
    } finally {
      if (client == null) {
        httpClient.close();
      }
    }
  }

  static Future<List<BlueprintHotspot>> _extractHotspotsSafely({
    required http.Client client,
    required AiSettings settings,
    required Uint8List sourceJpeg,
    required double widthMeters,
    required double heightMeters,
    required MetalsStore store,
  }) async {
    final apiKey = settings.activeAnalysisApiKey.trim();
    if (apiKey.isEmpty) {
      return buildFallbackHotspots(widthMeters, heightMeters);
    }

    final prompt = buildHotspotsPrompt(
      widthMeters: widthMeters,
      heightMeters: heightMeters,
      store: store,
    );
    final modelName = settings.activeAnalysisModel.trim();

    try {
      final String rawText;
      switch (settings.analysisProvider) {
        case AiAnalysisProvider.gemini:
          final resp = await client
              .post(
                Uri.parse(
                  'https://generativelanguage.googleapis.com/v1beta/models/$modelName:generateContent',
                ),
                headers: {
                  'Content-Type': 'application/json; charset=utf-8',
                  'x-goog-api-key': apiKey,
                },
                body: jsonEncode({
                  'contents': [
                    {
                      'role': 'user',
                      'parts': [
                        {'text': prompt},
                        {
                          'inline_data': {
                            'mime_type': 'image/jpeg',
                            'data': base64Encode(sourceJpeg),
                          },
                        },
                      ],
                    },
                  ],
                  'generationConfig': {
                    'temperature': 0.1,
                    'responseMimeType': 'application/json',
                  },
                }),
              )
              .timeout(const Duration(seconds: 60));
          if (resp.statusCode != 200) {
            return buildFallbackHotspots(widthMeters, heightMeters);
          }
          final decoded =
              jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
          final cands = decoded['candidates'] as List<dynamic>? ?? const [];
          if (cands.isEmpty) {
            return buildFallbackHotspots(widthMeters, heightMeters);
          }
          final parts = ((cands.first as Map<String, dynamic>)['content']
                  as Map<String, dynamic>?)?['parts'] as List<dynamic>? ??
              const [];
          rawText = parts
              .whereType<Map<String, dynamic>>()
              .map((p) => p['text'])
              .whereType<String>()
              .join('\n');

        case AiAnalysisProvider.openai:
          final resp = await client
              .post(
                Uri.parse('https://api.openai.com/v1/chat/completions'),
                headers: {
                  'Content-Type': 'application/json; charset=utf-8',
                  'Authorization': 'Bearer $apiKey',
                },
                body: jsonEncode({
                  'model': modelName,
                  'response_format': {'type': 'json_object'},
                  'temperature': 0.1,
                  'messages': [
                    {
                      'role': 'user',
                      'content': [
                        {'type': 'text', 'text': prompt},
                        {
                          'type': 'image_url',
                          'image_url': {
                            'url':
                                'data:image/jpeg;base64,${base64Encode(sourceJpeg)}',
                          },
                        },
                      ],
                    },
                  ],
                }),
              )
              .timeout(const Duration(seconds: 60));
          if (resp.statusCode != 200) {
            return buildFallbackHotspots(widthMeters, heightMeters);
          }
          final decoded =
              jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
          final choices = decoded['choices'] as List<dynamic>? ?? const [];
          rawText = choices.isEmpty
              ? ''
              : (((choices.first as Map<String, dynamic>)['message']
                      as Map<String, dynamic>?)?['content'] as String?) ??
                  '';

        case AiAnalysisProvider.anthropic:
          final resp = await client
              .post(
                Uri.parse('https://api.anthropic.com/v1/messages'),
                headers: {
                  'Content-Type': 'application/json; charset=utf-8',
                  'x-api-key': apiKey,
                  'anthropic-version': '2023-06-01',
                },
                body: jsonEncode({
                  'model': modelName,
                  'max_tokens': 1024,
                  'messages': [
                    {
                      'role': 'user',
                      'content': [
                        {
                          'type': 'image',
                          'source': {
                            'type': 'base64',
                            'media_type': 'image/jpeg',
                            'data': base64Encode(sourceJpeg),
                          },
                        },
                        {'type': 'text', 'text': prompt},
                      ],
                    },
                  ],
                }),
              )
              .timeout(const Duration(seconds: 60));
          if (resp.statusCode != 200) {
            return buildFallbackHotspots(widthMeters, heightMeters);
          }
          final decoded =
              jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
          final blocks = decoded['content'] as List<dynamic>? ?? const [];
          rawText = blocks
              .whereType<Map<String, dynamic>>()
              .where((b) => b['type'] == 'text')
              .map((b) => b['text'])
              .whereType<String>()
              .join('\n');
      }

      return parseHotspotsJson(
        rawText,
        widthMeters: widthMeters,
        heightMeters: heightMeters,
      );
    } catch (_) {
      return buildFallbackHotspots(widthMeters, heightMeters);
    }
  }

  static String _extractErrorDetail(String rawBody) {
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
        if (decoded['message'] is String) {
          return (decoded['message'] as String).trim();
        }
      }
    } catch (_) {
      // Raw snippet below
    }
    return trimmed.length > 260 ? '${trimmed.substring(0, 260)}…' : trimmed;
  }

  static double _toDouble(dynamic value, {required double fallback}) {
    if (value is num) {
      return value.toDouble();
    }
    if (value is String) {
      return double.tryParse(value.trim().replaceAll(',', '.')) ?? fallback;
    }
    return fallback;
  }

  static int _toInt(dynamic value) {
    if (value is num) {
      return value.round();
    }
    if (value is String) {
      return double.tryParse(value.trim().replaceAll(',', '.'))?.round() ?? 0;
    }
    return 0;
  }
}
