import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../models/design_config.dart';
import '../models/ornament.dart';
import 'image_generation_service.dart';
import 'settings_service.dart';

class Design2DExtractionException implements Exception {
  const Design2DExtractionException({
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

class Extracted2DDesign {
  const Extracted2DDesign({
    required this.config,
    required this.ornaments,
  });

  final DesignConfig config;
  final List<PlacedOrnament> ornaments;
}

class Design2DExtractorService {
  Design2DExtractorService._();

  static const String systemInstruction =
      'You are a precision wrought-iron CAD layout extractor. Inspect the ironwork image and return ONLY a single valid JSON object (no markdown, no explanation, no extra text).';

  static String buildExtractionPrompt({
    required DesignerProductType hintProductType,
    required double widthMeters,
    required double heightMeters,
  }) {
    final hintKey = switch (hintProductType) {
      DesignerProductType.doubleGate => 'dviveriai',
      DesignerProductType.slidingGate => 'stumdomi',
      DesignerProductType.wicketGate => 'varteliai',
      DesignerProductType.fence => 'tvora',
      DesignerProductType.balcony => 'balkonas',
    };

    return '''
Išanalizuok kalvystės gaminio nuotrauką. Žinomi matmenys: plotis ${widthMeters.toStringAsFixed(2)} m, aukštis ${heightMeters.toStringAsFixed(2)} m, tikėtinas tipas: "$hintKey".
Grąžink TIK vieną galiojantį JSON objektą be jokio papildomo teksto:
{
  "sablonas": "dviveriai" | "stumdomi" | "varteliai" | "tvora" | "balkonas",
  "plotis_m": number,
  "aukstis_m": number,
  "arkos_aukstis_cm": number (0 jei tiesus viršus, teigiamas jei išgaubta arka, neigiamas jei įgaubtas viršus),
  "strypu_tarpas_cm": number (8..20),
  "juosta_po_arka": boolean,
  "juostos_atstumas_cm": number (pvz. 18),
  "ornamentai": [
    {
      "tipas": "C" | "S" | "dvigubas_S" | "ziedas" | "rozete" | "ietigalis" | "krepselis" | "lapelis",
      "x": number (0.0 kairė .. 1.0 dešinė),
      "y": number (0.0 apačia .. 1.0 viršus),
      "mastelis": number (0.5 .. 2.0, kur 1.0 yra standartinis dydis),
      "pasukimas_laipsniais": number (-180 .. 180)
    }
  ]
}
Naudok TIK išvardintus `ornamentai[].tipas` raktus. Dėliok simetriškai, jei gaminys simetriškas (maks. 40 ornamentų).
''';
  }

  static DesignTemplate parseTemplate(
    String? raw, {
    DesignTemplate fallback = DesignTemplate.doubleGate,
  }) {
    final clean = (raw ?? '')
        .trim()
        .toLowerCase()
        .replaceAll('ė', 'e')
        .replaceAll('ū', 'u')
        .replaceAll('į', 'i');
    if (clean.contains('stumdom') || clean.contains('slid')) {
      return DesignTemplate.slidingGate;
    }
    if (clean.contains('vartel') || clean.contains('wicket')) {
      return DesignTemplate.wicketGate;
    }
    if (clean.contains('tvor') || clean.contains('fence')) {
      return DesignTemplate.fenceSegment;
    }
    if (clean.contains('balkon') || clean.contains('balcon')) {
      return DesignTemplate.balconyRailing;
    }
    if (clean.contains('dviver') || clean.contains('double')) {
      return DesignTemplate.doubleGate;
    }
    return fallback;
  }

  static OrnamentType? parseOrnamentType(String? raw) {
    final clean = (raw ?? '')
        .trim()
        .toLowerCase()
        .replaceAll('ž', 'z')
        .replaceAll('ė', 'e')
        .replaceAll('š', 's')
        .replaceAll('-', '_')
        .replaceAll(' ', '_');

    switch (clean) {
      case 'c':
      case 'c_elementas':
      case 'c_scroll':
        return OrnamentType.cScroll;
      case 's':
      case 's_elementas':
      case 's_scroll':
        return OrnamentType.sScroll;
      case 'dvigubas_s':
      case 'banga':
      case 'double_s':
        return OrnamentType.doubleSWave;
      case 'ziedas':
      case 'apskritimas':
      case 'ring':
      case 'circle':
        return OrnamentType.circleRing;
      case 'rozete':
      case 'rosette':
      case 'gele':
        return OrnamentType.rosette;
      case 'ietigalis':
      case 'spearhead':
      case 'spear':
        return OrnamentType.spearhead;
      case 'krepselis':
      case 'kankorezis':
      case 'basket':
        return OrnamentType.basket;
      case 'lapelis':
      case 'kaltinis_lapelis':
      case 'leaf':
        return OrnamentType.forgedLeaf;
      default:
        return null;
    }
  }

  static Extracted2DDesign parseLayoutJson(
    String rawJsonText, {
    required double fallbackWidthMeters,
    required double fallbackHeightMeters,
    DesignTemplate fallbackTemplate = DesignTemplate.doubleGate,
  }) {
    String cleaned = rawJsonText.trim();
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
      throw const FormatException('Netinkamas 2D brėžinio JSON formatas.');
    }

    final template = parseTemplate(
      decoded['sablonas'] as String?,
      fallback: fallbackTemplate,
    );

    final rawW = _toDouble(decoded['plotis_m'], fallback: fallbackWidthMeters);
    final rawH = _toDouble(decoded['aukstis_m'], fallback: fallbackHeightMeters);
    final widthM = (rawW > 0 ? rawW : fallbackWidthMeters)
        .clamp(DesignConfig.minWidthMeters, DesignConfig.maxWidthMeters);
    final heightM = (rawH > 0 ? rawH : fallbackHeightMeters)
        .clamp(DesignConfig.minHeightMeters, DesignConfig.maxHeightMeters);

    final tailM = (((widthM * 0.40) * 10).round() / 10.0)
        .clamp(DesignConfig.minTailLengthMeters, DesignConfig.maxTailLengthMeters);

    final archCm = _toDouble(decoded['arkos_aukstis_cm'], fallback: 0.0);
    final TopShape topShape;
    double archOffsetM = 0.30;
    if (archCm >= 3.0) {
      topShape = TopShape.arch;
      archOffsetM = (archCm / 100.0).clamp(
        DesignConfig.minArchOffsetMeters,
        DesignConfig.maxArchOffsetMeters,
      );
    } else if (archCm <= -3.0) {
      topShape = TopShape.concave;
      archOffsetM = (archCm.abs() / 100.0).clamp(
        DesignConfig.minArchOffsetMeters,
        DesignConfig.maxArchOffsetMeters,
      );
    } else {
      topShape = TopShape.straight;
    }

    final spacingCm = _toDouble(decoded['strypu_tarpas_cm'], fallback: 12.0)
        .clamp(DesignConfig.minSpacingCm, DesignConfig.maxSpacingCm);

    final hasUnderArchStrip = _toBool(decoded['juosta_po_arka']);
    final stripGapCm =
        _toDouble(decoded['juostos_atstumas_cm'], fallback: 18.0);
    final maxGapM = math.max(DesignConfig.minUnderArchOffsetMeters, heightM - 0.25);
    final stripGapM = (stripGapCm / 100.0)
        .clamp(DesignConfig.minUnderArchOffsetMeters, maxGapM);

    final config = DesignConfig(
      template: template,
      widthMeters: (widthM * 100).round() / 100.0,
      heightMeters: (heightM * 100).round() / 100.0,
      tailLengthMeters: tailM,
      barSpacingCm: (spacingCm * 2).round() / 2.0,
      topShape: topShape,
      archOffsetMeters: (archOffsetM * 100).round() / 100.0,
      hasUnderArchStrip: hasUnderArchStrip,
      underArchOffsetMeters: (stripGapM * 100).round() / 100.0,
    );

    final rawOrnaments = decoded['ornamentai'] as List<dynamic>? ?? const [];
    final ornaments = <PlacedOrnament>[];
    final baseTs = DateTime.now().microsecondsSinceEpoch;

    for (int i = 0; i < rawOrnaments.length && ornaments.length < 48; i++) {
      final entry = rawOrnaments[i];
      if (entry is! Map<String, dynamic>) {
        continue;
      }
      final type = parseOrnamentType(entry['tipas'] as String?);
      if (type == null) {
        continue;
      }

      final relX = _toDouble(entry['x'], fallback: 0.5).clamp(0.03, 0.97);
      final relY = _toDouble(entry['y'], fallback: 0.5).clamp(0.04, 0.98);
      final scale = _toDouble(entry['mastelis'], fallback: 1.0).clamp(0.45, 2.4);
      final rotDeg =
          _toDouble(entry['pasukimas_laipsniais'], fallback: 0.0).clamp(-360.0, 360.0);

      final worldX = relX * config.widthMeters;
      final localTopH = config.topHeightAt(worldX);
      final worldY = (relY * localTopH).clamp(0.06, localTopH + 0.15);

      final w = (type.defaultWidthMeters * scale).clamp(
        PlacedOrnament.minSizeMeters,
        PlacedOrnament.maxSizeMeters,
      );
      final h = (type.defaultHeightMeters * scale).clamp(
        PlacedOrnament.minSizeMeters,
        PlacedOrnament.maxSizeMeters,
      );

      ornaments.add(
        PlacedOrnament(
          id: 'ai_orn_${baseTs}_$i',
          type: type,
          centerXMeters: worldX,
          centerYMeters: worldY,
          widthMeters: w,
          heightMeters: h,
          rotationRadians: rotDeg * math.pi / 180.0,
        ),
      );
    }

    return Extracted2DDesign(
      config: config,
      ornaments: ornaments,
    );
  }

  static Future<Extracted2DDesign> extractLayoutFromImage({
    required AiSettings settings,
    required Uint8List imageBytes,
    required DesignerProductType hintProductType,
    required double widthMeters,
    required double heightMeters,
    http.Client? client,
  }) async {
    final provider = settings.analysisProvider;
    final apiKey = settings.activeAnalysisApiKey.trim();
    final modelName = settings.activeAnalysisModel.trim();

    if (apiKey.isEmpty) {
      throw Design2DExtractionException(
        providerLabel: provider.label,
        message: 'Neįvestas ${provider.label} API raktas. Įveskite jį Nustatymuose.',
        isAuthError: true,
      );
    }

    // Resize to max 1024 px JPEG 80% before sending to save tokens & bandwidth
    final resizedJpeg = ImageGenerationService.prepareYardPhotoJpeg(imageBytes);
    final prompt = buildExtractionPrompt(
      hintProductType: hintProductType,
      widthMeters: widthMeters,
      heightMeters: heightMeters,
    );
    final fallbackTemplate = switch (hintProductType) {
      DesignerProductType.doubleGate => DesignTemplate.doubleGate,
      DesignerProductType.slidingGate => DesignTemplate.slidingGate,
      DesignerProductType.wicketGate => DesignTemplate.wicketGate,
      DesignerProductType.fence => DesignTemplate.fenceSegment,
      DesignerProductType.balcony => DesignTemplate.balconyRailing,
    };

    final httpClient = client ?? http.Client();
    try {
      final String rawText;
      switch (provider) {
        case AiAnalysisProvider.gemini:
          rawText = await _callGemini(
            client: httpClient,
            apiKey: apiKey,
            modelName: modelName,
            prompt: prompt,
            jpegBytes: resizedJpeg,
          );
        case AiAnalysisProvider.openai:
          rawText = await _callOpenAi(
            client: httpClient,
            apiKey: apiKey,
            modelName: modelName,
            prompt: prompt,
            jpegBytes: resizedJpeg,
          );
        case AiAnalysisProvider.anthropic:
          rawText = await _callAnthropic(
            client: httpClient,
            apiKey: apiKey,
            modelName: modelName,
            prompt: prompt,
            jpegBytes: resizedJpeg,
          );
      }

      return parseLayoutJson(
        rawText,
        fallbackWidthMeters: widthMeters,
        fallbackHeightMeters: heightMeters,
        fallbackTemplate: fallbackTemplate,
      );
    } on TimeoutException {
      throw Design2DExtractionException(
        providerLabel: provider.label,
        message: '2D brėžinio analizė užtruko per ilgai. Pabandykite dar kartą.',
      );
    } on Design2DExtractionException {
      rethrow;
    } catch (error) {
      throw Design2DExtractionException(
        providerLabel: provider.label,
        message: 'Nepavyko išskaidyti 2D brėžinio: $error',
      );
    } finally {
      if (client == null) {
        httpClient.close();
      }
    }
  }

  static Future<String> _callGemini({
    required http.Client client,
    required String apiKey,
    required String modelName,
    required String prompt,
    required Uint8List jpegBytes,
  }) async {
    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/$modelName:generateContent',
    );
    final response = await client
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json; charset=utf-8',
            'x-goog-api-key': apiKey,
          },
          body: jsonEncode({
            'system_instruction': {
              'parts': [
                {'text': systemInstruction},
              ],
            },
            'contents': [
              {
                'role': 'user',
                'parts': [
                  {'text': prompt},
                  {
                    'inline_data': {
                      'mime_type': 'image/jpeg',
                      'data': base64Encode(jpegBytes),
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

    final bodyText = utf8.decode(response.bodyBytes);
    if (response.statusCode != 200) {
      throw Design2DExtractionException(
        providerLabel: AiAnalysisProvider.gemini.label,
        statusCode: response.statusCode,
        message: 'Nepavyko gauti 2D brėžinio JSON.',
        serverDetail: _extractErrorDetail(bodyText),
        isAuthError: response.statusCode == 400 ||
            response.statusCode == 401 ||
            response.statusCode == 403,
      );
    }

    final decoded = jsonDecode(bodyText) as Map<String, dynamic>;
    final candidates = decoded['candidates'] as List<dynamic>? ?? const [];
    if (candidates.isEmpty) {
      throw const Design2DExtractionException(
        providerLabel: 'Google Gemini',
        message: 'Modelis negrąžino 2D brėžinio duomenų.',
      );
    }
    final content =
        (candidates.first as Map<String, dynamic>)['content'] as Map<String, dynamic>?;
    final parts = content?['parts'] as List<dynamic>? ?? const [];
    for (final part in parts) {
      if (part is Map<String, dynamic> && part['text'] is String) {
        final txt = (part['text'] as String).trim();
        if (txt.isNotEmpty) {
          return txt;
        }
      }
    }
    throw const Design2DExtractionException(
      providerLabel: 'Google Gemini',
      message: 'Tuščias JSON atsakymas.',
    );
  }

  static Future<String> _callOpenAi({
    required http.Client client,
    required String apiKey,
    required String modelName,
    required String prompt,
    required Uint8List jpegBytes,
  }) async {
    final dataUri = 'data:image/jpeg;base64,${base64Encode(jpegBytes)}';
    final response = await client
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
              {'role': 'system', 'content': systemInstruction},
              {
                'role': 'user',
                'content': [
                  {'type': 'text', 'text': prompt},
                  {
                    'type': 'image_url',
                    'image_url': {'url': dataUri},
                  },
                ],
              },
            ],
          }),
        )
        .timeout(const Duration(seconds: 75));

    final bodyText = utf8.decode(response.bodyBytes);
    if (response.statusCode != 200) {
      throw Design2DExtractionException(
        providerLabel: AiAnalysisProvider.openai.label,
        statusCode: response.statusCode,
        message: 'Nepavyko gauti 2D brėžinio JSON.',
        serverDetail: _extractErrorDetail(bodyText),
        isAuthError: response.statusCode == 401 || response.statusCode == 403,
      );
    }

    final decoded = jsonDecode(bodyText) as Map<String, dynamic>;
    final choices = decoded['choices'] as List<dynamic>? ?? const [];
    if (choices.isEmpty) {
      throw const Design2DExtractionException(
        providerLabel: 'OpenAI',
        message: 'Tuščias OpenAI atsakymas.',
      );
    }
    final msg =
        (choices.first as Map<String, dynamic>)['message'] as Map<String, dynamic>?;
    return (msg?['content'] as String?) ?? '';
  }

  static Future<String> _callAnthropic({
    required http.Client client,
    required String apiKey,
    required String modelName,
    required String prompt,
    required Uint8List jpegBytes,
  }) async {
    final response = await client
        .post(
          Uri.parse('https://api.anthropic.com/v1/messages'),
          headers: {
            'Content-Type': 'application/json; charset=utf-8',
            'x-api-key': apiKey,
            'anthropic-version': '2023-06-01',
          },
          body: jsonEncode({
            'model': modelName,
            'max_tokens': 2048,
            'system': systemInstruction,
            'messages': [
              {
                'role': 'user',
                'content': [
                  {
                    'type': 'image',
                    'source': {
                      'type': 'base64',
                      'media_type': 'image/jpeg',
                      'data': base64Encode(jpegBytes),
                    },
                  },
                  {'type': 'text', 'text': prompt},
                ],
              },
            ],
          }),
        )
        .timeout(const Duration(seconds: 75));

    final bodyText = utf8.decode(response.bodyBytes);
    if (response.statusCode != 200) {
      throw Design2DExtractionException(
        providerLabel: AiAnalysisProvider.anthropic.label,
        statusCode: response.statusCode,
        message: 'Nepavyko gauti 2D brėžinio JSON.',
        serverDetail: _extractErrorDetail(bodyText),
        isAuthError: response.statusCode == 401 || response.statusCode == 403,
      );
    }

    final decoded = jsonDecode(bodyText) as Map<String, dynamic>;
    final blocks = decoded['content'] as List<dynamic>? ?? const [];
    final buf = StringBuffer();
    for (final block in blocks) {
      if (block is Map<String, dynamic> && block['type'] == 'text') {
        buf.write(block['text'] ?? '');
      }
    }
    return buf.toString();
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

  static bool _toBool(dynamic value) {
    if (value is bool) {
      return value;
    }
    if (value is String) {
      final lower = value.trim().toLowerCase();
      return lower == 'true' || lower == '1' || lower == 'taip';
    }
    if (value is num) {
      return value != 0;
    }
    return false;
  }
}
