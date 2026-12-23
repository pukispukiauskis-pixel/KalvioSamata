import 'dart:io';

import 'package:flutter/foundation.dart' show Uint8List, kIsWeb;
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../models/estimate.dart';
import '../utils/formatters.dart';
import 'settings_service.dart';

enum PdfDetailLevel {
  summaryOnly,
  detailedMaterials;

  String get label => switch (this) {
        PdfDetailLevel.summaryOnly => 'Rodyti tik galutinę kainą ir aprašymą',
        PdfDetailLevel.detailedMaterials =>
          'Rodyti detalizuotą medžiagų sąrašą',
      };
}

class PdfProposalOptions {
  const PdfProposalOptions({
    this.clientName = '',
    this.includeVat = false,
    this.detailLevel = PdfDetailLevel.summaryOnly,
    this.includeAiPhoto = true,
    this.includeBlueprint = true,
    this.includePricing = true,
    this.aiPhotoBytes,
    this.blueprintBytes,
    this.issueDate,
  });

  final String clientName;
  final bool includeVat;
  final PdfDetailLevel detailLevel;
  final bool includeAiPhoto;
  final bool includeBlueprint;
  final bool includePricing;
  final Uint8List? aiPhotoBytes;
  final Uint8List? blueprintBytes;
  final DateTime? issueDate;
}

class PdfProposalService {
  PdfProposalService._();

  static const MethodChannel _mediaChannel =
      MethodChannel('lt.kalviosamata.app/media');

  static const PdfColor _navy = PdfColor.fromInt(0xFF0D2B4E);
  static const PdfColor _navyLight = PdfColor.fromInt(0xFFEFF6FF);
  static const PdfColor _slateBg = PdfColor.fromInt(0xFFF8FAFC);
  static const PdfColor _border = PdfColor.fromInt(0xFFCBD5E1);
  static const PdfColor _textDark = PdfColor.fromInt(0xFF0F172A);
  static const PdfColor _textMuted = PdfColor.fromInt(0xFF475569);

  static pw.Font? _cachedRegularFont;
  static pw.Font? _cachedBoldFont;
  static pw.MemoryImage? _cachedLogoImage;

  /// Loads `assets/logo.png` as a cached crisp 256×256 [pw.MemoryImage]
  /// for the commercial PDF proposal header.
  static Future<pw.MemoryImage?> loadProposalLogo() async {
    if (_cachedLogoImage != null) {
      return _cachedLogoImage;
    }
    try {
      final data = await rootBundle.load('assets/logo.png');
      final rawBytes = data.buffer.asUint8List();
      if (rawBytes.isEmpty) {
        return null;
      }
      Uint8List finalBytes = rawBytes;
      final decoded = img.decodeImage(rawBytes);
      if (decoded != null && (decoded.width > 256 || decoded.height > 256)) {
        final resized = img.copyResize(
          decoded,
          width: 256,
          height: 256,
          interpolation: img.Interpolation.average,
        );
        finalBytes = Uint8List.fromList(img.encodePng(resized));
      }
      _cachedLogoImage = pw.MemoryImage(finalBytes);
      return _cachedLogoImage;
    } catch (_) {
      return null;
    }
  }

  static Future<(pw.Font regular, pw.Font bold)> _loadLithuanianFonts() async {
    if (_cachedRegularFont != null && _cachedBoldFont != null) {
      return (_cachedRegularFont!, _cachedBoldFont!);
    }
    final regularData = await rootBundle.load('assets/fonts/Roboto-Regular.ttf');
    final boldData = await rootBundle.load('assets/fonts/Roboto-Bold.ttf');
    _cachedRegularFont = pw.Font.ttf(regularData);
    _cachedBoldFont = pw.Font.ttf(boldData);
    return (_cachedRegularFont!, _cachedBoldFont!);
  }

  /// Generates a clean ASCII-safe PDF file name, e.g. `Pasiulymas_Dviveriai_vartai_2026-12-15.pdf`.
  static String buildFileName(String title, {DateTime? date}) {
    final d = date ?? DateTime.now();
    final dateStr =
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

    const map = {
      'ą': 'a',
      'č': 'c',
      'ę': 'e',
      'ė': 'e',
      'į': 'i',
      'š': 's',
      'ų': 'u',
      'ū': 'u',
      'ž': 'z',
      'Ą': 'A',
      'Č': 'C',
      'Ę': 'E',
      'Ė': 'E',
      'Į': 'I',
      'Š': 'S',
      'Ų': 'U',
      'Ū': 'U',
      'Ž': 'Z',
    };

    final buf = StringBuffer();
    for (final rune in title.trim().runes) {
      final ch = String.fromCharCode(rune);
      buf.write(map[ch] ?? ch);
    }

    var slug = buf
        .toString()
        .replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_|_$'), '');
    if (slug.isEmpty) {
      slug = 'Gaminys';
    }
    if (slug.length > 32) {
      slug = slug.substring(0, 32).replaceAll(RegExp(r'_$'), '');
    }
    return 'Pasiulymas_${slug}_$dateStr.pdf';
  }

  /// Builds the full 3-in-1 commercial PDF document bytes with Lithuanian UTF-8 fonts.
  static Future<Uint8List> generateProposalPdf({
    required Estimate estimate,
    required AiSettings settings,
    required PdfProposalOptions options,
  }) async {
    final (regularFont, boldFont) = await _loadLithuanianFonts();
    final logoImage = await loadProposalLogo();
    final now = options.issueDate ?? DateTime.now();
    final dateStr =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

    final businessName = settings.businessName.trim().isNotEmpty
        ? settings.businessName.trim()
        : 'Kalvystės dirbtuvės';
    final businessPhone = settings.businessPhone.trim();
    final businessEmail = settings.businessEmail.trim();
    final businessNote = settings.businessCityNote.trim().isNotEmpty
        ? settings.businessCityNote.trim()
        : 'Pasiūlymas galioja 14 dienų';

    final productTitle = estimate.title.trim().isNotEmpty
        ? estimate.title.trim()
        : 'Kalvystės gaminys pagal individualų projektą';
    final clientName = options.clientName.trim();

    final hasAiPhoto = options.includeAiPhoto &&
        options.aiPhotoBytes != null &&
        options.aiPhotoBytes!.isNotEmpty;
    final hasBlueprint = options.includeBlueprint &&
        options.blueprintBytes != null &&
        options.blueprintBytes!.isNotEmpty;

    final netTotal = estimate.finalTotalEur;
    final vatAmount = options.includeVat ? netTotal * 0.21 : 0.0;
    final grandTotal = netTotal + vatAmount;

    final doc = pw.Document(
      title: 'Komercinis pasiūlymas – $productTitle',
      author: businessName,
      theme: pw.ThemeData.withFont(
        base: regularFont,
        bold: boldFont,
      ),
    );

    int sectionNum = 0;
    String nextSection(String title) {
      sectionNum++;
      return '$sectionNum. $title';
    }

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(32, 28, 32, 32),
        footer: (context) => _buildFooter(
          businessName: businessName,
          phone: businessPhone,
          email: businessEmail,
          note: businessNote,
          pageNumber: context.pageNumber,
          pagesCount: context.pagesCount,
        ),
        build: (context) => [
          // -----------------------------------------------------------------
          // VIRŠUS (ANTRAŠTĖ)
          // -----------------------------------------------------------------
          pw.Container(
            padding: const pw.EdgeInsets.fromLTRB(18, 16, 18, 16),
            decoration: const pw.BoxDecoration(
              color: _navy,
              borderRadius: pw.BorderRadius.all(pw.Radius.circular(8)),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                pw.Expanded(
                  child: pw.Row(
                    crossAxisAlignment: pw.CrossAxisAlignment.center,
                    children: [
                      if (logoImage != null) ...[
                        pw.ClipRRect(
                          horizontalRadius: 8,
                          verticalRadius: 8,
                          child: pw.Image(
                            logoImage,
                            width: 56,
                            height: 56,
                            fit: pw.BoxFit.cover,
                          ),
                        ),
                        pw.SizedBox(width: 14),
                      ],
                      pw.Expanded(
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Text(
                              'KOMERCINIS PASIŪLYMAS',
                              style: pw.TextStyle(
                                color: PdfColors.white,
                                fontSize: 18,
                                fontWeight: pw.FontWeight.bold,
                                letterSpacing: 0.6,
                              ),
                            ),
                            pw.SizedBox(height: 3),
                            pw.Text(
                              productTitle,
                              style: const pw.TextStyle(
                                color: PdfColor.fromInt(0xFFBAE6FD),
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                pw.SizedBox(width: 12),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(
                      'Data: $dateStr',
                      style: pw.TextStyle(
                        color: PdfColors.white,
                        fontSize: 10.5,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.SizedBox(height: 2),
                    pw.Text(
                      businessName,
                      style: const pw.TextStyle(
                        color: PdfColor.fromInt(0xFFCBD5E1),
                        fontSize: 9.5,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 14),

          // Kontaktų ir kliento 2 stulpelių blokas
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                child: pw.Container(
                  padding: const pw.EdgeInsets.all(12),
                  decoration: pw.BoxDecoration(
                    color: _slateBg,
                    border: pw.Border.all(color: _border, width: 0.8),
                    borderRadius:
                        const pw.BorderRadius.all(pw.Radius.circular(6)),
                  ),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'PASIŪLYMO RENGĖJAS',
                        style: pw.TextStyle(
                          fontSize: 8.5,
                          fontWeight: pw.FontWeight.bold,
                          color: _navy,
                          letterSpacing: 0.4,
                        ),
                      ),
                      pw.SizedBox(height: 5),
                      pw.Text(
                        businessName,
                        style: pw.TextStyle(
                          fontSize: 11,
                          fontWeight: pw.FontWeight.bold,
                          color: _textDark,
                        ),
                      ),
                      if (businessPhone.isNotEmpty) ...[
                        pw.SizedBox(height: 2),
                        pw.Text(
                          'Tel.: $businessPhone',
                          style: const pw.TextStyle(
                            fontSize: 9.5,
                            color: _textMuted,
                          ),
                        ),
                      ],
                      if (businessEmail.isNotEmpty) ...[
                        pw.SizedBox(height: 2),
                        pw.Text(
                          'El. paštas: $businessEmail',
                          style: const pw.TextStyle(
                            fontSize: 9.5,
                            color: _textMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              pw.SizedBox(width: 12),
              pw.Expanded(
                child: pw.Container(
                  padding: const pw.EdgeInsets.all(12),
                  decoration: pw.BoxDecoration(
                    color: _slateBg,
                    border: pw.Border.all(color: _border, width: 0.8),
                    borderRadius:
                        const pw.BorderRadius.all(pw.Radius.circular(6)),
                  ),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'KLIENTAS / OBJEKTAS',
                        style: pw.TextStyle(
                          fontSize: 8.5,
                          fontWeight: pw.FontWeight.bold,
                          color: _navy,
                          letterSpacing: 0.4,
                        ),
                      ),
                      pw.SizedBox(height: 5),
                      pw.Text(
                        clientName.isNotEmpty ? clientName : 'Individualus užsakymas',
                        style: pw.TextStyle(
                          fontSize: 11,
                          fontWeight: pw.FontWeight.bold,
                          color: _textDark,
                        ),
                      ),
                      pw.SizedBox(height: 2),
                      pw.Text(
                        'Gaminys: $productTitle',
                        style: const pw.TextStyle(
                          fontSize: 9.5,
                          color: _textMuted,
                        ),
                      ),
                      if (estimate.totalWeightKg > 0) ...[
                        pw.SizedBox(height: 2),
                        pw.Text(
                          'Orientacinis konstrukcijos svoris: ${formatDecimal(estimate.totalWeightKg)} kg',
                          style: const pw.TextStyle(
                            fontSize: 9.5,
                            color: _textMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),

          // -----------------------------------------------------------------
          // 1 DALIS – VIZUALIZACIJA (DI Dizainerio / objekto nuotrauka)
          // Wrapped in an indivisible Row so MultiPage never splits a frame across pages.
          // -----------------------------------------------------------------
          if (hasAiPhoto) ...[
            pw.SizedBox(height: 14),
            pw.Row(
              children: [
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                    children: [
                      _buildSectionHeader(nextSection('VIZUALIZACIJA')),
                      pw.SizedBox(height: 8),
                      pw.Container(
                        padding: const pw.EdgeInsets.all(6),
                        decoration: pw.BoxDecoration(
                          color: PdfColors.white,
                          border: pw.Border.all(color: _border, width: 0.9),
                          borderRadius:
                              const pw.BorderRadius.all(pw.Radius.circular(6)),
                        ),
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                          children: [
                            pw.ConstrainedBox(
                              constraints:
                                  const pw.BoxConstraints(maxHeight: 220),
                              child: pw.Center(
                                child: pw.Image(
                                  pw.MemoryImage(options.aiPhotoBytes!),
                                  fit: pw.BoxFit.contain,
                                ),
                              ),
                            ),
                            pw.SizedBox(height: 5),
                            pw.Text(
                              'Dizaino vizualizacija · $productTitle',
                              textAlign: pw.TextAlign.center,
                              style: const pw.TextStyle(
                                fontSize: 9,
                                color: _textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],

          // -----------------------------------------------------------------
          // 2 DALIS – TECHNINIS BRĖŽINYS (2D CAD BRĖŽINYS)
          // Single full-width B&W 2D CAD inside an indivisible Row so MultiPage
          // NEVER leaves an empty white box on Page 1 or duplicates it on Page 2.
          // -----------------------------------------------------------------
          if (hasBlueprint) ...[
            pw.SizedBox(height: 14),
            pw.Row(
              children: [
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                    children: [
                      _buildSectionHeader(
                        nextSection('TECHNINIS BRĖŽINYS (2D CAD BRĖŽINYS)'),
                      ),
                      pw.SizedBox(height: 8),
                      pw.Container(
                        padding: const pw.EdgeInsets.all(6),
                        decoration: pw.BoxDecoration(
                          color: PdfColors.white,
                          border: pw.Border.all(color: _border, width: 0.9),
                          borderRadius:
                              const pw.BorderRadius.all(pw.Radius.circular(6)),
                        ),
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                          children: [
                            pw.ConstrainedBox(
                              constraints:
                                  const pw.BoxConstraints(maxHeight: 265),
                              child: pw.Image(
                                pw.MemoryImage(options.blueprintBytes!),
                                fit: pw.BoxFit.contain,
                              ),
                            ),
                            pw.SizedBox(height: 5),
                            pw.Text(
                              '2D CAD techninis brėžinys (1:1) su matmenimis milimetrais',
                              textAlign: pw.TextAlign.center,
                              style: const pw.TextStyle(
                                fontSize: 9,
                                color: _textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],

          // -----------------------------------------------------------------
          // 3 DALIS – KAINA IR SĄLYGOS
          // -----------------------------------------------------------------
          if (options.includePricing) ...[
            pw.SizedBox(height: 14),
            _buildSectionHeader(nextSection('KAINA IR SĄLYGOS')),
            pw.SizedBox(height: 8),

            if (options.detailLevel == PdfDetailLevel.summaryOnly)
              _buildSummaryPricingTable(
                productTitle: productTitle,
                estimate: estimate,
                netTotal: netTotal,
              )
            else
              _buildDetailedMaterialsTable(
                productTitle: productTitle,
                estimate: estimate,
                netTotal: netTotal,
              ),

            pw.SizedBox(height: 12),

            // Galutinės kainos blokas
            pw.Align(
              alignment: pw.Alignment.centerRight,
              child: pw.Container(
                width: 260,
                padding: const pw.EdgeInsets.all(12),
                decoration: pw.BoxDecoration(
                  color: _navyLight,
                  border: pw.Border.all(color: _navy, width: 1.1),
                  borderRadius:
                      const pw.BorderRadius.all(pw.Radius.circular(6)),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                  children: [
                    if (options.includeVat) ...[
                      _priceRow(
                        'Suma be PVM:',
                        '${formatDecimal(netTotal)} €',
                        bold: false,
                      ),
                      pw.SizedBox(height: 4),
                      _priceRow(
                        'PVM (21%):',
                        '${formatDecimal(vatAmount)} €',
                        bold: false,
                      ),
                      pw.Divider(color: _border, height: 12),
                      _priceRow(
                        'GALUTINĖ SUMA SU PVM:',
                        '${formatDecimal(grandTotal)} €',
                        bold: true,
                        highlight: true,
                      ),
                    ] else
                      _priceRow(
                        'GALUTINĖ KAINA (be PVM):',
                        '${formatDecimal(netTotal)} €',
                        bold: true,
                        highlight: true,
                      ),
                  ],
                ),
              ),
            ),
            pw.SizedBox(height: 12),

            // Galiojimo ir pastabų blokas
            pw.Container(
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                color: _slateBg,
                border: pw.Border.all(color: _border, width: 0.7),
                borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'Sąlygos ir pastabos:',
                    style: pw.TextStyle(
                      fontSize: 9.5,
                      fontWeight: pw.FontWeight.bold,
                      color: _navy,
                    ),
                  ),
                  pw.SizedBox(height: 3),
                  pw.Text(
                    businessNote,
                    style: const pw.TextStyle(fontSize: 9.5, color: _textDark),
                  ),
                  if (estimate.galvanizingEnabled) ...[
                    pw.SizedBox(height: 2),
                    pw.Text(
                      '• Į kainą įskaičiuotas antikorozinis karštas cinkavimas.',
                      style:
                          const pw.TextStyle(fontSize: 9, color: _textMuted),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );

    return doc.save();
  }

  static pw.Widget _buildSectionHeader(String title) {
    return pw.Container(
      padding: const pw.EdgeInsets.only(bottom: 4),
      decoration: const pw.BoxDecoration(
        border: pw.Border(
          bottom: pw.BorderSide(color: _navy, width: 1.2),
        ),
      ),
      child: pw.Text(
        title,
        style: pw.TextStyle(
          fontSize: 11.5,
          fontWeight: pw.FontWeight.bold,
          color: _navy,
          letterSpacing: 0.4,
        ),
      ),
    );
  }

  static pw.Widget _buildSummaryPricingTable({
    required String productTitle,
    required Estimate estimate,
    required double netTotal,
  }) {
    final scopeParts = <String>[
      'Plieninės konstrukcijos gamyba ir suvirinimas pagal projektą',
      if (estimate.galvanizingEnabled) 'Karštas cinkavimas',
      if (estimate.paintPrimerCost > 0) 'Gruntavimas ir dažymas',
    ];

    return pw.Table(
      border: pw.TableBorder.all(color: _border, width: 0.7),
      columnWidths: const {
        0: pw.FlexColumnWidth(4.5),
        1: pw.FlexColumnWidth(1.2),
        2: pw.FlexColumnWidth(1.8),
      },
      children: [
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: _navy),
          children: [
            _tableHeaderCell('Gaminys ir darbų apimtis'),
            _tableHeaderCell('Kiekis', align: pw.TextAlign.center),
            _tableHeaderCell('Kaina (be PVM)', align: pw.TextAlign.right),
          ],
        ),
        pw.TableRow(
          children: [
            pw.Padding(
              padding: const pw.EdgeInsets.all(8),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    productTitle,
                    style: pw.TextStyle(
                      fontSize: 10.5,
                      fontWeight: pw.FontWeight.bold,
                      color: _textDark,
                    ),
                  ),
                  pw.SizedBox(height: 3),
                  pw.Text(
                    scopeParts.join(' · '),
                    style: const pw.TextStyle(
                      fontSize: 9,
                      color: _textMuted,
                    ),
                  ),
                ],
              ),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.all(8),
              child: pw.Text(
                '1 kompl.',
                textAlign: pw.TextAlign.center,
                style: const pw.TextStyle(fontSize: 9.5, color: _textDark),
              ),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.all(8),
              child: pw.Text(
                '${formatDecimal(netTotal)} €',
                textAlign: pw.TextAlign.right,
                style: pw.TextStyle(
                  fontSize: 10.5,
                  fontWeight: pw.FontWeight.bold,
                  color: _textDark,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Builds the client-facing extra scope labels for detailed PDF tables.
  /// Welding consumables (discs, wire, gas) are NEVER shown as a separate line —
  /// they are folded into manufacturing & labor (`clientManufacturingAndLaborCostEur`).
  static List<String> buildDetailedExtrasList(Estimate estimate) {
    return <String>[
      if (estimate.galvanizingEnabled) 'Karštas cinkavimas',
      if (estimate.paintPrimerCost > 0) 'Dažai / gruntas',
      if (estimate.clientManufacturingAndLaborCostEur > 0)
        'Kalvystės ir gamybos darbai',
    ];
  }

  static pw.Widget _buildDetailedMaterialsTable({
    required String productTitle,
    required Estimate estimate,
    required double netTotal,
  }) {
    final rows = <pw.TableRow>[
      pw.TableRow(
        decoration: const pw.BoxDecoration(color: _navy),
        children: [
          _tableHeaderCell('Medžiaga / komponentas'),
          _tableHeaderCell('Kiekis', align: pw.TextAlign.right),
          _tableHeaderCell('Svoris (kg)', align: pw.TextAlign.right),
        ],
      ),
    ];

    for (final line in estimate.metals) {
      rows.add(
        pw.TableRow(
          children: [
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: pw.Text(
                line.metalName,
                style: const pw.TextStyle(fontSize: 9.5, color: _textDark),
              ),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: pw.Text(
                '${formatCompactNumber(line.quantity)} ${line.unit.shortLabel}',
                textAlign: pw.TextAlign.right,
                style: const pw.TextStyle(fontSize: 9.5, color: _textDark),
              ),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: pw.Text(
                '${formatDecimal(line.weightKg)} kg',
                textAlign: pw.TextAlign.right,
                style: const pw.TextStyle(fontSize: 9.5, color: _textMuted),
              ),
            ),
          ],
        ),
      );
    }

    final extras = buildDetailedExtrasList(estimate);
    if (extras.isNotEmpty) {
      rows.add(
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: _slateBg),
          children: [
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: pw.Text(
                'Papildomi darbai ir padengimas: ${extras.join(', ')}',
                style: pw.TextStyle(
                  fontSize: 9,
                  fontWeight: pw.FontWeight.bold,
                  color: _textDark,
                ),
              ),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: pw.Text(
                '1 kompl.',
                textAlign: pw.TextAlign.right,
                style: const pw.TextStyle(fontSize: 9, color: _textMuted),
              ),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: pw.Text(
                '${formatDecimal(netTotal)} €',
                textAlign: pw.TextAlign.right,
                style: pw.TextStyle(
                  fontSize: 9.5,
                  fontWeight: pw.FontWeight.bold,
                  color: _navy,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return pw.Table(
      border: pw.TableBorder.all(color: _border, width: 0.7),
      columnWidths: const {
        0: pw.FlexColumnWidth(4.2),
        1: pw.FlexColumnWidth(1.5),
        2: pw.FlexColumnWidth(1.6),
      },
      children: rows,
    );
  }

  static pw.Widget _tableHeaderCell(
    String text, {
    pw.TextAlign align = pw.TextAlign.left,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      child: pw.Text(
        text,
        textAlign: align,
        style: pw.TextStyle(
          fontSize: 9.5,
          fontWeight: pw.FontWeight.bold,
          color: PdfColors.white,
        ),
      ),
    );
  }

  static pw.Widget _priceRow(
    String label,
    String value, {
    required bool bold,
    bool highlight = false,
  }) {
    return pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(
          label,
          style: pw.TextStyle(
            fontSize: highlight ? 10.5 : 9.5,
            fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
            color: highlight ? _navy : _textMuted,
          ),
        ),
        pw.Text(
          value,
          style: pw.TextStyle(
            fontSize: highlight ? 13 : 10,
            fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
            color: highlight ? _navy : _textDark,
          ),
        ),
      ],
    );
  }

  static pw.Widget _buildFooter({
    required String businessName,
    required String phone,
    required String email,
    required String note,
    required int pageNumber,
    required int pagesCount,
  }) {
    final contacts = [
      businessName,
      if (phone.isNotEmpty) phone,
      if (email.isNotEmpty) email,
    ].join(' · ');

    return pw.Container(
      margin: const pw.EdgeInsets.only(top: 10),
      padding: const pw.EdgeInsets.only(top: 6),
      decoration: const pw.BoxDecoration(
        border: pw.Border(top: pw.BorderSide(color: _border, width: 0.7)),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Expanded(
            child: pw.Text(
              contacts,
              style: const pw.TextStyle(fontSize: 8.5, color: _textMuted),
            ),
          ),
          pw.Text(
            'Puslapis $pageNumber / $pagesCount',
            style: const pw.TextStyle(fontSize: 8.5, color: _textMuted),
          ),
        ],
      ),
    );
  }

  /// Saves PDF directly into Android Downloads/KalvioSamata via MediaStore (or downloads in browser on Web).
  static Future<String> savePdfToDevice({
    required Uint8List pdfBytes,
    required String fileName,
  }) async {
    if (kIsWeb) {
      await Printing.sharePdf(bytes: pdfBytes, filename: fileName);
      return fileName;
    }
    try {
      final saved = await _mediaChannel.invokeMethod<String>(
        'savePdfToDownloads',
        {
          'bytes': pdfBytes,
          'fileName': fileName,
        },
      );
      if (saved != null && saved.isNotEmpty) {
        return saved;
      }
    } on MissingPluginException {
      // Fallback for non-Android / tests
    }

    final Directory dir = (!kIsWeb && Platform.isWindows)
        ? (await getDownloadsDirectory() ??
            await getApplicationDocumentsDirectory())
        : await getApplicationDocumentsDirectory();
    final outFile = File('${dir.path}${Platform.pathSeparator}$fileName');
    await outFile.writeAsBytes(pdfBytes, flush: true);
    return outFile.path;
  }

  /// Shares PDF via Android Share Sheet or browser download on Web.
  static Future<void> sharePdf({
    required Uint8List pdfBytes,
    required String fileName,
    required String caption,
  }) async {
    if (kIsWeb) {
      await Printing.sharePdf(bytes: pdfBytes, filename: fileName);
      return;
    }
    final tempDir = await getTemporaryDirectory();
    final tempFile = File('${tempDir.path}${Platform.pathSeparator}$fileName');
    await tempFile.writeAsBytes(pdfBytes, flush: true);

    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile(tempFile.path, mimeType: 'application/pdf', name: fileName),
        ],
        text: caption,
        subject: 'Komercinis pasiūlymas – Kalvio Sąmata',
      ),
    );
  }
}
