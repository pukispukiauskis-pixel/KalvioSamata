import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:kalvio_samata/config/supabase_config.dart';
import 'package:kalvio_samata/data/metals_catalog.dart';
import 'package:kalvio_samata/main.dart';
import 'package:kalvio_samata/models/cutting_plan.dart';
import 'package:kalvio_samata/models/design_config.dart';
import 'package:kalvio_samata/models/estimate.dart';
import 'package:kalvio_samata/models/hardware_kit.dart';
import 'package:kalvio_samata/models/metal_item.dart';
import 'package:kalvio_samata/models/offcut_item.dart';
import 'package:kalvio_samata/models/ornament.dart';
import 'package:kalvio_samata/models/placed_metal.dart';
import 'package:kalvio_samata/models/project_tracking.dart';
import 'package:kalvio_samata/screens/blueprint_1to1_screen.dart';
import 'package:kalvio_samata/screens/irankiai_screen.dart';
import 'package:kalvio_samata/screens/pjovimo_ziniarastis_screen.dart';
import 'package:kalvio_samata/screens/planas_vs_faktas_screen.dart';
import 'package:kalvio_samata/screens/samata_editor_screen.dart';
import 'package:kalvio_samata/services/app_update_service.dart';
import 'package:kalvio_samata/services/blueprint_1to1_service.dart';
import 'package:kalvio_samata/services/cutting_optimizer.dart';
import 'package:kalvio_samata/services/design_2d_extractor_service.dart';
import 'package:kalvio_samata/services/design_2d_handoff.dart';
import 'package:kalvio_samata/services/design_to_estimate_builder.dart';
import 'package:kalvio_samata/services/di_foto_handoff.dart';
import 'package:kalvio_samata/services/estimate_storage.dart';
import 'package:kalvio_samata/services/gemini_photo_service.dart';
import 'package:kalvio_samata/services/hardware_kits_store.dart';
import 'package:kalvio_samata/services/image_generation_service.dart';
import 'package:kalvio_samata/services/local_blueprint_processor.dart';
import 'package:kalvio_samata/services/metals_store.dart';
import 'package:kalvio_samata/services/offcuts_store.dart';
import 'package:kalvio_samata/services/pdf_proposal_service.dart';
import 'package:kalvio_samata/services/project_media_service.dart';
import 'package:kalvio_samata/services/project_tracking_store.dart';
import 'package:kalvio_samata/services/settings_service.dart';
import 'package:kalvio_samata/services/supabase_sync_service.dart';
import 'package:kalvio_samata/services/windows_oauth_server.dart';
import 'package:kalvio_samata/services/workshop_calculators.dart';
import 'package:kalvio_samata/widgets/cutting_part_map.dart';
import 'package:kalvio_samata/widgets/blueprint_mode_picker_sheet.dart';
import 'package:kalvio_samata/widgets/ornament_painter.dart';
import 'package:kalvio_samata/widgets/update_dialog.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'Kalvio Sąmata',
      packageName: 'lt.kalviosamata.app',
      version: '1.0.6',
      buildNumber: '6',
      buildSignature: '',
    );
    AppUpdateService.currentVersionNotifier.value = '';
    SettingsService.settingsNotifier.value = const AiSettings();
    SettingsService.hasApiKeyNotifier.value = false;
    DiFotoHandoff.pendingPayload.value = null;
    Design2DHandoff.pendingPayload.value = null;
    ProjectMediaService.resetForTest();
    MetalsStore.instance.resetForTest();
    OffcutsStore.instance.resetForTest();
    HardwareKitsStore.instance.resetForTest();
    ProjectTrackingStore.instance.resetForTest();
    SupabaseSyncService.instance.resetForTest();
  });

  test('MetalsCatalog contains all 52 default items and computes €/m & €/kg', () {
    expect(MetalsCatalog.defaultItems.length, 52);

    final pipe60x40x2 = MetalsCatalog.defaultItems.firstWhere(
      (item) => item.id == 'pipe_60x40x2',
    );
    expect(pipe60x40x2.weightPerUnit, 2.93);
    expect(pipe60x40x2.pricingMode, MetalPricingMode.perKg);
    // 2.93 * 1.30 = 3.809 €/m -> 3,81 €/m
    expect(pipe60x40x2.effectiveUnitPrice(1.30), closeTo(3.809, 0.0001));
    expect(pipe60x40x2.effectivePricePerKg(1.30), closeTo(1.30, 0.0001));

    final spearhead = MetalsCatalog.defaultItems.firstWhere(
      (item) => item.id == 'forged_spearhead',
    );
    expect(spearhead.unit, MetalUnit.piece);
    expect(spearhead.pricingMode, MetalPricingMode.fixed);
    expect(spearhead.effectiveUnitPrice(1.30), closeTo(1.50, 0.001));
    expect(spearhead.effectivePricePerKg(1.30), closeTo(10.0, 0.001));

    final sheet2mm = MetalsCatalog.defaultItems.firstWhere(
      (item) => item.id == 'sheet_2mm',
    );
    expect(sheet2mm.unit, MetalUnit.squareMeter);
    expect(sheet2mm.effectiveUnitPrice(1.30), closeTo(20.41, 0.001));
  });

  test('MetalsStore gently merges missing default items into legacy short list', () async {
    final legacyList = [
      const MetalItem(
        id: 'pipe_60x40x2',
        name: '60x40x2 vamzdis',
        category: MetalCategory.pipes,
        unit: MetalUnit.meter,
        weightPerUnit: 2.93,
        pricingMode: MetalPricingMode.fixed,
        fixedUnitPrice: 5.50,
      ).toJson(),
      const MetalItem(
        id: 'custom_user_part',
        name: 'Mano speciali detalė',
        category: MetalCategory.hardware,
        unit: MetalUnit.piece,
        weightPerUnit: 0.75,
        pricingMode: MetalPricingMode.fixed,
        fixedUnitPrice: 9.00,
      ).toJson(),
    ];

    SharedPreferences.setMockInitialValues({
      'kalvio_samata_metals_v1': jsonEncode(legacyList),
      'kalvio_samata_base_price_per_kg_v1': 1.45,
    });
    MetalsStore.instance.resetForTest();

    await MetalsStore.instance.reload();

    expect(MetalsStore.instance.basePricePerKg, closeTo(1.45, 0.001));
    // 52 defaults + 1 custom item = 53 total
    expect(MetalsStore.instance.items.length, 53);

    // User's customized price for 60x40x2 must remain untouched
    final userPipe = MetalsStore.instance.findById('pipe_60x40x2');
    expect(userPipe, isNotNull);
    expect(userPipe!.pricingMode, MetalPricingMode.fixed);
    expect(userPipe.fixedUnitPrice, closeTo(5.50, 0.001));

    // User's custom item must remain
    expect(MetalsStore.instance.findById('custom_user_part'), isNotNull);

    // Newly added default items (e.g. C-profilis, Skarda, Furnitūra) must be merged
    expect(MetalsStore.instance.findById('c_rail_80x80x5'), isNotNull);
    expect(MetalsStore.instance.findById('sheet_3mm'), isNotNull);
    expect(MetalsStore.instance.findById('hw_sliding_gate_rollers'), isNotNull);
  });

  test('Estimate calculates weight, waste, galvanizing, and multi-unit totals', () {
    final now = DateTime(2026, 12, 14);
    final estimate = Estimate(
      id: 'test_1',
      title: 'Dvivėriai vartai 4x1.8m',
      createdAt: now,
      updatedAt: now,
      metals: const [
        EstimateMetalLine(
          id: 'l1',
          metalId: 'pipe_60x40x2',
          metalName: '60x40x2 vamzdis',
          metalUnit: MetalUnit.meter,
          weightPerUnit: 2.93,
          pricePerUnit: 3.809,
          unit: QuantityUnit.meters,
          quantity: 10.0,
        ),
        EstimateMetalLine(
          id: 'l2',
          metalId: 'sheet_2mm',
          metalName: 'Skarda 2 mm',
          metalUnit: MetalUnit.squareMeter,
          weightPerUnit: 15.70,
          pricePerUnit: 20.41,
          unit: QuantityUnit.squareMeters,
          quantity: 2.0,
        ),
        EstimateMetalLine(
          id: 'l3',
          metalId: 'forged_spearhead',
          metalName: 'Ietigalis',
          metalUnit: MetalUnit.piece,
          weightPerUnit: 0.15,
          pricePerUnit: 1.50,
          unit: QuantityUnit.pieces,
          quantity: 20.0,
        ),
      ],
      wastePercent: 10.0,
      galvanizingEnabled: true,
      galvanizingPricePerKg: 1.50,
      paintPrimerCost: 45.0,
      weldingConsumablesCost: 25.0,
      laborCost: 300.0,
    );

    // Base weight: 29.30 + 31.40 + 3.00 = 63.70 kg
    expect(estimate.baseMetalWeightKg, closeTo(63.70, 0.001));
    // Base cost: 38.09 + 40.82 + 30.00 = 108.91 €
    expect(estimate.baseMetalCostEur, closeTo(108.91, 0.001));
    // +10% waste
    expect(estimate.totalWeightKg, closeTo(70.07, 0.001));
    expect(estimate.totalMetalCostEur, closeTo(119.801, 0.001));
    // Galvanizing: 70.07 * 1.50 = 105.105 €
    expect(estimate.galvanizingCostEur, closeTo(105.105, 0.001));
    // Final total: 119.801 + 105.105 + 370 = 594.906 €
    expect(estimate.finalTotalEur, closeTo(594.906, 0.001));

    final restored = Estimate.fromJson(estimate.toJson());
    expect(restored.title, estimate.title);
    expect(restored.metals.length, 3);
    expect(restored.finalTotalEur, closeTo(estimate.finalTotalEur, 0.001));
  });

  test('AppUpdateService compares versions and parses GitHub Release JSON', () {
    expect(
      AppUpdateService.isNewerVersion(current: 'v1.0.5', latest: 'v1.0.6'),
      isTrue,
    );
    expect(
      AppUpdateService.isNewerVersion(current: '1.0.9', latest: 'v1.0.10'),
      isTrue,
    );
    expect(
      AppUpdateService.isNewerVersion(current: 'v1.0.6', latest: 'v1.0.6'),
      isFalse,
    );

    final releaseJson = <String, dynamic>{
      'tag_name': 'v1.0.6',
      'body': 'Nauja versija',
      'assets': [
        {
          'name': 'KalvioSamata-v1.0.6.apk',
          'browser_download_url':
              'https://github.com/pukispukiauskis-pixel/KalvioSamata/releases/download/v1.0.6/KalvioSamata-v1.0.6.apk',
        },
      ],
    };

    final info = AppUpdateService.parseLatestReleaseJson(releaseJson, 'v1.0.5');
    expect(info, isNotNull);
    expect(info!.latestVersion, 'v1.0.6');
  });

  testWidgets('Renders all 4 tabs, AppBar version, and Metalai catalog filters', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const KalvioSamataApp(enableAutoUpdateCheck: false),
    );
    await tester.pumpAndSettle();

    Finder navTab(String label) => find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(label),
        );

    // 1. Sąmata + AppBar version badge
    expect(find.text('Sąmatos skaičiuoklė'), findsOneWidget);
    expect(find.text('+ Nauja sąmata'), findsOneWidget);
    expect(find.text('v1.0.6'), findsOneWidget);

    // 2. Metalai + base price card + categories + search
    await tester.tap(navTab('Metalai'));
    await tester.pumpAndSettle();
    expect(find.text('v1.0.6'), findsOneWidget);
    expect(find.text('Bazinė juodojo metalo kaina (€/kg)'), findsOneWidget);
    expect(find.text('1,30 €/kg'), findsOneWidget);

    // Search for 60x40x2 and verify both €/m and €/kg | kg/m are shown
    await tester.enterText(
      find.widgetWithText(TextField, 'Ieškoti metalo ar detalės...'),
      '60x40x2',
    );
    await tester.pumpAndSettle();
    expect(find.text('60x40x2 vamzdis'), findsOneWidget);
    expect(find.text('3,81 €/m'), findsOneWidget);
    expect(find.text('1,30 €/kg | 2,93 kg/m'), findsOneWidget);

    // 3. DI Foto
    await tester.tap(navTab('DI Foto'));
    await tester.pumpAndSettle();
    expect(find.text('Fotografuoti'), findsOneWidget);
    expect(find.text('Įkelti foto / DI dizainą'), findsOneWidget);
    expect(find.text('Plotis (m)'), findsOneWidget);
    expect(find.text('Aukštis (m)'), findsOneWidget);
    expect(find.text('Pastabos'), findsOneWidget);
    expect(find.text('Skaičiuoti preliminarią kainą'), findsOneWidget);

    // 4. Dizainas
    await tester.tap(navTab('Dizainas'));
    await tester.pumpAndSettle();
    expect(find.text('Dvivėriai vartai'), findsOneWidget);
    expect(find.text('Stumdomi (gembiniai) vartai'), findsOneWidget);
    expect(find.text('Varteliai'), findsOneWidget);
    await tester.drag(
      find.text('Stumdomi (gembiniai) vartai'),
      const Offset(-350, 0),
    );
    await tester.pumpAndSettle();
    expect(find.text('Balkono turėklas'), findsOneWidget);
    await tester.drag(
      find.text('Balkono turėklas'),
      const Offset(350, 0),
    );
    await tester.pumpAndSettle();
    expect(find.text('Rėmo vamzdis'), findsOneWidget);
    expect(find.text('Strypai'), findsOneWidget);
    expect(find.text('Strypų ilgis'), findsOneWidget);
    expect(find.text('Ornamentai'), findsOneWidget);
    expect(find.text('0 vnt.'), findsOneWidget);

    // Switch to sliding gate template (4.0 m + 1.6 m tail)
    await tester.tap(find.text('Stumdomi (gembiniai) vartai'));
    await tester.pumpAndSettle();
    expect(find.text('Atsvaros uodega (m)'), findsOneWidget);
    expect(find.text('1,60 m'), findsOneWidget);

    // Open ornament catalog, insert C-elementas, duplicate, flip, and delete
    await tester.tap(find.text('+ Ornamentai'));
    await tester.pumpAndSettle();
    expect(find.text('C-elementas'), findsOneWidget);
    expect(find.text('S-elementas'), findsOneWidget);
    expect(find.text('Rozetė'), findsOneWidget);
    expect(find.text('Ietigalis'), findsOneWidget);

    await tester.tap(find.text('C-elementas'));
    await tester.pumpAndSettle();
    expect(find.text('1 vnt.'), findsOneWidget);
    expect(find.text('Kopijuoti'), findsOneWidget);
    expect(find.text('Apversti'), findsOneWidget);
    expect(find.text('Ištrinti'), findsOneWidget);

    await tester.tap(find.text('Kopijuoti'));
    await tester.pumpAndSettle();
    expect(find.text('2 vnt.'), findsOneWidget);

    await tester.tap(find.text('Apversti'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Ištrinti'));
    await tester.pumpAndSettle();
    expect(find.text('1 vnt.'), findsOneWidget);
  });

  test('DesignConfig computes sliding gate, arch drag offset, and ornament paths', () {
    const doubleGate = DesignConfig();
    final straightSummary = doubleGate.calculateSummary();
    expect(straightSummary.frameLengthMeters, greaterThan(15.0));
    expect(straightSummary.verticalBarCount, greaterThan(20));

    // Tighter spacing yields more bars
    final denseSummary =
        doubleGate.copyWith(barSpacingCm: 8.0).calculateSummary();
    expect(
      denseSummary.verticalBarCount,
      greaterThan(straightSummary.verticalBarCount),
    );

    // Dragging arch higher raises center height and lengthens vertical bars
    final archLow = doubleGate
        .copyWith(topShape: TopShape.arch, archOffsetMeters: 0.15)
        .calculateSummary();
    final archHigh = doubleGate
        .copyWith(topShape: TopShape.arch, archOffsetMeters: 0.45)
        .calculateSummary();
    expect(archHigh.centerHeightMeters, greaterThan(archLow.centerHeightMeters));
    expect(
      archHigh.verticalBarsTotalLengthMeters,
      greaterThan(archLow.verticalBarsTotalLengthMeters),
    );

    // Concave makes center lower than edges
    final concaveSummary = doubleGate
        .copyWith(topShape: TopShape.concave, archOffsetMeters: 0.25)
        .calculateSummary();
    expect(
      concaveSummary.centerHeightMeters,
      lessThan(concaveSummary.edgeHeightMeters),
    );

    // Sliding gate template defaults (4.0 m opening + 1.6 m tail = 5.6 m)
    final sliding = doubleGate.selectTemplate(DesignTemplate.slidingGate);
    expect(sliding.widthMeters, 4.0);
    expect(sliding.heightMeters, 1.8);
    expect(sliding.tailLengthMeters, 1.6);
    expect(sliding.totalStructureWidthMeters, closeTo(5.6, 0.001));
    final slidingSummary = sliding.calculateSummary();
    expect(slidingSummary.frameLengthMeters, greaterThan(15.0));

    // All 8 vector ornaments build valid non-empty paths
    expect(OrnamentType.values.length, 8);
    for (final type in OrnamentType.values) {
      final normalPath = buildOrnamentPath(type, 80, 100);
      final flippedPath = buildOrnamentPath(type, 80, 100, flippedX: true);
      expect(normalPath.getBounds().isEmpty, isFalse);
      expect(flippedPath.getBounds().isEmpty, isFalse);
    }
  });

  testWidgets('Sąmata uses updated base steel price from Metalai store', (
    WidgetTester tester,
  ) async {
    await MetalsStore.instance.ensureLoaded();
    // Change base price from 1.30 to 2.00 €/kg
    await MetalsStore.instance.setBasePricePerKg(2.00);

    await tester.pumpWidget(
      const KalvioSamataApp(enableAutoUpdateCheck: false),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('+ Nauja sąmata'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Pavadinimas'),
      'Vartai su nauja kaina',
    );

    await tester.tap(find.text('+ Pridėti metalą'));
    await tester.pumpAndSettle();

    // Search for 60x40x2 (2.93 kg/m * 2.00 €/kg = 5.86 €/m)
    await tester.enterText(
      find.widgetWithText(TextField, 'Ieškoti metalo...'),
      '60x40x2',
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('60x40x2 vamzdis'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Kiekis (m)'),
      '10',
    );
    await tester.pumpAndSettle();

    final addMetalButton = find.text('Pridėti prie sąmatos');
    await tester.ensureVisible(addMetalButton);
    await tester.tap(addMetalButton);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Išsaugoti sąmatą'));
    await tester.pumpAndSettle();

    // 10m * 2.93 = 29.30 kg -> +10% waste = 32.23 kg
    // 10m * 5.86 = 58.60 € -> +10% waste = 64.46 € -> +5% default welding consumables (3.22 €) = 67.68 €
    expect(find.text('Vartai su nauja kaina'), findsOneWidget);
    expect(find.text('32,23 kg'), findsOneWidget);
    expect(find.text('67,68 €'), findsOneWidget);
  });

  test('DesignToEstimateBuilder converts sliding gate + ornaments into Estimate', () async {
    await MetalsStore.instance.ensureLoaded();
    final store = MetalsStore.instance;
    final config = const DesignConfig().selectTemplate(DesignTemplate.slidingGate);
    final summary = config.calculateSummary();

    const ornaments = [
      PlacedOrnament(
        id: 'o1',
        type: OrnamentType.cScroll,
        centerXMeters: 1.0,
        centerYMeters: 0.9,
        widthMeters: 0.3,
        heightMeters: 0.4,
      ),
      PlacedOrnament(
        id: 'o2',
        type: OrnamentType.cScroll,
        centerXMeters: 2.0,
        centerYMeters: 0.9,
        widthMeters: 0.3,
        heightMeters: 0.4,
      ),
      PlacedOrnament(
        id: 'o3',
        type: OrnamentType.spearhead,
        centerXMeters: 1.5,
        centerYMeters: 1.8,
        widthMeters: 0.14,
        heightMeters: 0.24,
      ),
    ];

    final estimate = DesignToEstimateBuilder.buildEstimate(
      config: config,
      summary: summary,
      ornaments: ornaments,
      store: store,
      frameMetal: store.findById('pipe_60x40x2')!,
      barMetal: store.findById('solid_bar_12x12')!,
      cantileverRailMetal: store.findById('c_rail_70x70x4')!,
      includeSlidingRollers: true,
    );

    expect(estimate.title, 'Stumdomi vartai 4.0 x 1.8 m');
    // Frame + vertical bars + C-rail + roller kit + C-elementas + Ietigalis = 6 lines
    expect(estimate.metals.length, 6);

    final railLine =
        estimate.metals.firstWhere((l) => l.metalId == 'c_rail_70x70x4');
    expect(railLine.quantity, closeTo(5.6, 0.01));

    final rollerLine = estimate.metals
        .firstWhere((l) => l.metalId == 'hw_sliding_gate_rollers');
    expect(rollerLine.quantity, 1.0);

    final cScrollLine =
        estimate.metals.firstWhere((l) => l.metalId == 'forged_c_element');
    expect(cScrollLine.quantity, 2.0);

    final spearLine =
        estimate.metals.firstWhere((l) => l.metalId == 'forged_spearhead');
    expect(spearLine.quantity, 1.0);

    expect(estimate.totalWeightKg, greaterThan(100.0));
    expect(estimate.finalTotalEur, greaterThan(200.0));
  });

  testWidgets('Transfers 2D sliding gate design with ornaments into Sąmata editor', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const KalvioSamataApp(enableAutoUpdateCheck: false),
    );
    await tester.pumpAndSettle();

    // Go to Dizainas tab
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Dizainas'),
      ),
    );
    await tester.pumpAndSettle();

    // Select sliding gate and add one C-elementas
    await tester.tap(find.text('Stumdomi (gembiniai) vartai'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('+ Ornamentai'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('C-elementas'));
    await tester.pumpAndSettle();

    // Tap "Į sąmatą" -> opens quick metal selection sheet
    await tester.tap(find.text('Į sąmatą'));
    await tester.pumpAndSettle();
    expect(find.text('Perkelti į sąmatą'), findsOneWidget);
    expect(find.text('Rėmo metalas'), findsOneWidget);
    expect(find.text('Vertikalių strypų metalas'), findsOneWidget);
    expect(find.text('Pridėti ratukų komplektą'), findsOneWidget);

    // Create estimate -> opens SamataEditorScreen directly
    final createBtn = find.text('Sukurti sąmatą');
    await tester.ensureVisible(createBtn);
    await tester.tap(createBtn);
    await tester.pumpAndSettle();

    expect(find.text('Redaguoti sąmatą'), findsOneWidget);
    expect(find.text('Stumdomi vartai 4.0 x 1.8 m'), findsOneWidget);
    expect(find.text('C-profilis 70x70x4'), findsOneWidget);
    expect(find.text('Slenkančių vartų ratukų komplektas'), findsOneWidget);
    expect(find.text('C-elementas'), findsOneWidget);
  });

  test('GeminiPhotoService builds request, parses JSON, and creates Estimate', () async {
    await MetalsStore.instance.ensureLoaded();
    final store = MetalsStore.instance;
    final sampleBytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0x01]);

    final request = GeminiPhotoService.buildRequestBody(
      imageBytes: sampleBytes,
      mimeType: 'image/jpeg',
      widthMeters: 4.0,
      heightMeters: 1.8,
      notes: 'Dvivėriai vartai',
      store: store,
    );

    final genCfg = request['generationConfig'] as Map<String, dynamic>;
    expect(genCfg['responseMimeType'], 'application/json');

    final geminiJson = jsonEncode({
      'candidates': [
        {
          'content': {
            'parts': [
              {
                'text': jsonEncode({
                  'aprasymas':
                      'Dvivėriai kaltiniai vartai su C-elementais, vidutinio sudėtingumo.',
                  'medziagos': [
                    {
                      'pavadinimas': '60x40x2 vamzdis',
                      'kiekis': 16.0,
                      'vienetas': 'm',
                      'svoris_kg': 46.88,
                      'kaina_eur': 60.94,
                    },
                    {
                      'pavadinimas': 'Kvadratas 12x12',
                      'kiekis': 45.0,
                      'vienetas': 'm',
                      'svoris_kg': 50.85,
                      'kaina_eur': 66.11,
                    },
                    {
                      'pavadinimas': 'C-elementas',
                      'kiekis': 12.0,
                      'vienetas': 'vnt.',
                      'svoris_kg': 4.20,
                      'kaina_eur': 26.40,
                    },
                  ],
                  'darbo_kaina_nuo': 400.0,
                  'darbo_kaina_iki': 600.0,
                  'bendra_kaina_nuo': 570.0,
                  'bendra_kaina_iki': 770.0,
                }),
              },
            ],
          },
        },
      ],
    });

    final parsed = GeminiPhotoService.parseGeminiResponse(geminiJson);
    expect(parsed.materials.length, 3);
    expect(parsed.totalWeightKg, closeTo(101.93, 0.01));
    expect(parsed.averageLaborCostEur, closeTo(500.0, 0.01));

    final estimate = parsed.toEstimate(
      store: store,
      widthMeters: 4.0,
      heightMeters: 1.8,
      notes: 'Dvivėriai vartai',
    );
    expect(estimate.title, 'Dvivėriai vartai (4.0 x 1.8 m)');
    expect(estimate.laborCost, closeTo(500.0, 0.01));
    expect(estimate.metals.length, 3);
    expect(estimate.metals.first.metalId, 'pipe_60x40x2');
    expect(estimate.metals.last.metalId, 'forged_c_element');
    expect(estimate.metals.last.quantity, 12.0);
  });

  testWidgets('Settings screen saves Gemini API key locally', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const KalvioSamataApp(enableAutoUpdateCheck: false),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Nustatymai').first);
    await tester.pumpAndSettle();

    expect(find.text('Nustatymai'), findsOneWidget);
    expect(find.text('Gemini API raktas'), findsOneWidget);

    final geminiField = find.widgetWithText(TextField, 'Gemini API raktas');
    await tester.ensureVisible(geminiField);
    await tester.pumpAndSettle();
    await tester.enterText(geminiField, 'test-gemini-key-12345');
    await tester.tap(find.text('Išsaugoti'));
    await tester.pumpAndSettle();

    final stored = await SettingsService.loadGeminiApiKey();
    expect(stored, 'test-gemini-key-12345');
  });

  test('PlacedMetal snaps to horizontal/vertical axes and sets exact length', () {
    const bar = PlacedMetal(
      id: 'm1',
      metalId: 'flat_40x4',
      metalName: 'Juosta 40x4',
      x1Meters: 1.0,
      y1Meters: 1.0,
      x2Meters: 2.0,
      y2Meters: 1.0,
    );
    expect(bar.lengthMeters, closeTo(1.0, 0.0001));

    final exact = bar.withExactLength(1.455);
    expect(exact.lengthMeters, closeTo(1.455, 0.0001));

    // Nearly horizontal (~3 deg) snaps to exact horizontal
    final horiz = PlacedMetal.snapEndpoint(
      anchorWorld: const Offset(1.0, 1.0),
      rawTargetWorld: const Offset(2.0, 1.05),
    );
    expect(horiz.snappedHorizontal, isTrue);
    expect(horiz.point.dy, closeTo(1.0, 0.0001));

    // Nearly vertical (~87 deg) snaps to exact vertical
    final vert = PlacedMetal.snapEndpoint(
      anchorWorld: const Offset(1.0, 1.0),
      rawTargetWorld: const Offset(1.04, 2.2),
    );
    expect(vert.snappedVertical, isTrue);
    expect(vert.point.dx, closeTo(1.0, 0.0001));

    // 45-degree diagonal stays free (unsnapped)
    final diag = PlacedMetal.snapEndpoint(
      anchorWorld: const Offset(0.0, 0.0),
      rawTargetWorld: const Offset(1.0, 1.0),
    );
    expect(diag.snappedHorizontal, isFalse);
    expect(diag.snappedVertical, isFalse);
  });

  testWidgets('Blank sheet allows placing metals, editing length, duplicating, and transferring to Sąmata', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const KalvioSamataApp(enableAutoUpdateCheck: false),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Dizainas'),
      ),
    );
    await tester.pumpAndSettle();

    // Scroll template bar to reveal "Tuščias lapas"
    await tester.dragFrom(const Offset(720, 78), const Offset(-600, 0));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Tuščias lapas'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Tuščias lapas'));
    await tester.pumpAndSettle();
    expect(find.text('0 det.'), findsOneWidget);

    // Add "Juosta 40x4" via "+ Metalas"
    await tester.tap(find.text('+ Metalas'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextField, 'Ieškoti metalo...'),
      '40x4',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Juosta 40x4'));
    await tester.pumpAndSettle();

    // Verify info card with name, length, and quick buttons
    expect(find.text('Juosta 40x4'), findsOneWidget);
    expect(find.text('Ilgis: 1,00 m'), findsOneWidget);
    expect(find.text('Keisti metalą'), findsOneWidget);
    expect(find.text('Įvesti ilgį'), findsOneWidget);
    expect(find.text('Kopijuoti'), findsOneWidget);
    expect(find.text('Ištrinti'), findsOneWidget);

    // Enter exact length 1.45 m
    await tester.tap(find.text('Įvesti ilgį'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Ilgis (m)'),
      '1,45',
    );
    await tester.tap(find.text('Taikyti'));
    await tester.pumpAndSettle();
    expect(find.text('Ilgis: 1,45 m'), findsOneWidget);

    // Duplicate -> 2 det., total 2,90 m
    await tester.tap(find.text('Kopijuoti'));
    await tester.pumpAndSettle();
    expect(find.text('2 det.'), findsOneWidget);
    expect(find.text('2,90 m'), findsOneWidget);

    // Transfer blank sheet directly into Sąmata
    await tester.tap(find.text('Į sąmatą'));
    await tester.pumpAndSettle();
    expect(find.text('Perkelti į sąmatą'), findsOneWidget);
    expect(find.text('Juosta 40x4 (2 vnt.)'), findsOneWidget);

    final createBtn = find.text('Sukurti sąmatą');
    await tester.ensureVisible(createBtn);
    await tester.tap(createBtn);
    await tester.pumpAndSettle();

    expect(find.text('Redaguoti sąmatą'), findsOneWidget);
    expect(find.text('Individualus gaminys'), findsOneWidget);
    expect(find.text('Juosta 40x4'), findsOneWidget);
  });

  test('PlacedMetal bends into an arc and reports true curved arc length', () {
    const straight = PlacedMetal(
      id: 'bend1',
      metalId: 'flat_40x4',
      metalName: 'Juosta 40x4',
      x1Meters: 0.0,
      y1Meters: 1.0,
      x2Meters: 1.0,
      y2Meters: 1.0,
    );
    expect(straight.isBent, isFalse);
    expect(straight.lengthMeters, closeTo(1.0, 0.0001));

    final bent = straight.copyWith(bendOffsetMeters: 0.25);
    expect(bent.isBent, isTrue);
    expect(bent.chordLengthMeters, closeTo(1.0, 0.0001));
    // True quadratic Bezier arc length for chord=1.0, mid-height=0.25 is ~1.1478 m
    expect(bent.lengthMeters, greaterThan(1.14));
    expect(bent.lengthMeters, lessThan(1.16));
    expect(bent.curveMidWorld.dx, closeTo(0.5, 0.001));
    expect(bent.curveMidWorld.dy, closeTo(1.25, 0.001));

    // Small pull near chord snaps back to completely straight (0.0)
    final snappedStraight = straight.bendOffsetFromWorldPoint(
      const Offset(0.5, 1.015),
    );
    expect(snappedStraight, 0.0);

    // Larger pull computes exact bend offset
    final pulledBend = straight.bendOffsetFromWorldPoint(
      const Offset(0.5, 1.25),
    );
    expect(pulledBend, closeTo(0.25, 0.01));

    // Exact length setter preserves curved arc shape and reaches target arc length
    final resized = bent.withExactLength(2.0);
    expect(resized.isBent, isTrue);
    expect(resized.lengthMeters, closeTo(2.0, 0.01));
  });

  test(
    'DesignConfig multi-point spline, under-arch strip, and bent metals transfer exact lengths to Sąmata',
    () async {
      await MetalsStore.instance.ensureLoaded();
      final store = MetalsStore.instance;

      const straightCfg = DesignConfig(
        template: DesignTemplate.doubleGate,
        widthMeters: 4.0,
        heightMeters: 1.8,
        barSpacingCm: 12.0,
        hasUnderArchStrip: true,
        underArchOffsetMeters: 0.18,
      );
      final straightSummary = straightCfg.calculateSummary();

      final waveCfg = straightCfg.copyWith(
        topControlPoints: const [
          TopControlPoint(id: 'p1', t: 0.25, offsetMeters: 0.25),
          TopControlPoint(id: 'p2', t: 0.75, offsetMeters: -0.15),
        ],
      );

      // Curve passes through both control points & anchors at edges
      expect(waveCfg.topHeightAt(0.0), closeTo(1.8, 0.001));
      expect(waveCfg.topHeightAt(1.0), closeTo(2.05, 0.005));
      expect(waveCfg.topHeightAt(3.0), closeTo(1.65, 0.005));
      expect(waveCfg.topHeightAt(4.0), closeTo(1.8, 0.001));

      // Under-arch strip stays parallel at 18 cm below top curve everywhere
      expect(waveCfg.underArchStripHeightAt(1.0), closeTo(2.05 - 0.18, 0.005));
      expect(waveCfg.underArchStripHeightAt(3.0), closeTo(1.65 - 0.18, 0.005));

      final waveSummary = waveCfg.calculateSummary();
      expect(
        waveSummary.frameLengthMeters,
        greaterThan(straightSummary.frameLengthMeters),
      );
      // Curved under-arch strip is strictly longer than straight inner leaf span (~3.82 m)
      expect(
        waveSummary.underArchStripLengthMeters,
        greaterThan(straightSummary.underArchStripLengthMeters),
      );
      expect(waveSummary.underArchStripLengthMeters, greaterThan(3.90));

      // Vertical bars adapt to wave peak (left) vs valley (right)
      final leftBar = waveSummary.verticalBars.firstWhere(
        (b) => (b.xMeters - 1.0).abs() < 0.12,
      );
      final rightBar = waveSummary.verticalBars.firstWhere(
        (b) => (b.xMeters - 3.0).abs() < 0.12,
      );
      expect(leftBar.topY, greaterThan(rightBar.topY + 0.30));

      // Straighten resets bends cleanly
      final reset = waveCfg.straightenTop();
      expect(reset.hasCustomTopBends, isFalse);
      expect(reset.topShape, TopShape.straight);
      expect(reset.topHeightAt(1.0), closeTo(1.8, 0.001));

      // Transfer to Sąmata includes curved under-arch strip + bent placed metal arc length
      const bentExtra = PlacedMetal(
        id: 'bent_extra',
        metalId: 'flat_30x4',
        metalName: 'Juosta 30x4',
        x1Meters: 0.0,
        y1Meters: 0.8,
        x2Meters: 1.0,
        y2Meters: 0.8,
        bendOffsetMeters: 0.25,
      );

      final estimate = DesignToEstimateBuilder.buildEstimate(
        config: waveCfg,
        summary: waveSummary,
        ornaments: const [],
        placedMetals: const [bentExtra],
        store: store,
        frameMetal: store.findById('pipe_60x40x2')!,
        barMetal: store.findById('solid_bar_12x12')!,
        underArchStripMetal: store.findById('flat_40x4')!,
      );

      final stripLine =
          estimate.metals.firstWhere((l) => l.metalId == 'flat_40x4');
      expect(
        stripLine.quantity,
        closeTo(waveSummary.underArchStripLengthMeters, 0.02),
      );

      final bentLine =
          estimate.metals.firstWhere((l) => l.metalId == 'flat_30x4');
      expect(bentLine.quantity, closeTo(bentExtra.lengthMeters, 0.02));
      expect(bentLine.quantity, greaterThan(1.14));
    },
  );

  testWidgets('Adds parallel "Juosta po arka" strip and transfers it into Sąmata', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const KalvioSamataApp(enableAutoUpdateCheck: false),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Dizainas'),
      ),
    );
    await tester.pumpAndSettle();

    // Tap "+ Juosta po arka"
    await tester.tap(find.text('+ Juosta po arka'));
    await tester.pumpAndSettle();

    // Info card shows default Juosta 40x4 with 18 cm gap
    expect(find.text('Juosta 40x4'), findsOneWidget);
    expect(find.textContaining('Tarpas: 18 cm'), findsOneWidget);

    // Open transfer sheet and verify strip selector appears
    await tester.tap(find.text('Į sąmatą'));
    await tester.pumpAndSettle();
    expect(find.text('Juosta po arka (tarpas 18 cm)'), findsOneWidget);

    final createBtn = find.text('Sukurti sąmatą');
    await tester.ensureVisible(createBtn);
    await tester.tap(createBtn);
    await tester.pumpAndSettle();

    expect(find.text('Redaguoti sąmatą'), findsOneWidget);
    expect(find.text('Juosta 40x4'), findsOneWidget);
  });

  test('SettingsService persists both AI blocks, trims keys, and applies defaults', () async {
    final defaults = await SettingsService.loadAllSettings();
    expect(defaults.analysisProvider, AiAnalysisProvider.gemini);
    expect(defaults.geminiAnalysisModel, 'gemini-2.5-flash');
    expect(defaults.imageGenProvider, ImageGenProvider.geminiNanoBanana);
    expect(defaults.geminiImageModel, 'gemini-2.5-flash-image');
    expect(defaults.fluxModel, 'fal-ai/flux/schnell');

    await SettingsService.saveAllSettings(
      const AiSettings(
        analysisProvider: AiAnalysisProvider.openai,
        geminiApiKey: '  AIza-test-key  ',
        geminiAnalysisModel: 'gemini-2.5-pro',
        openaiApiKey: '  sk-openai-123  ',
        openaiAnalysisModel: 'gpt-4o',
        anthropicApiKey: '  sk-ant-999  ',
        anthropicAnalysisModel: 'claude-sonnet-4-20250514',
        imageGenProvider: ImageGenProvider.fluxFal,
        geminiImageModel: 'gemini-2.5-flash-image',
        falApiKey: '  fal-secret-key  ',
        fluxModel: 'fal-ai/flux/dev',
      ),
    );

    final loaded = await SettingsService.loadAllSettings();
    expect(loaded.analysisProvider, AiAnalysisProvider.openai);
    expect(loaded.geminiApiKey, 'AIza-test-key');
    expect(loaded.openaiApiKey, 'sk-openai-123');
    expect(loaded.anthropicApiKey, 'sk-ant-999');
    expect(loaded.imageGenProvider, ImageGenProvider.fluxFal);
    expect(loaded.falApiKey, 'fal-secret-key');
    expect(loaded.fluxModel, 'fal-ai/flux/dev');
    expect(loaded.activeImageGenApiKey, 'fal-secret-key');
    expect(loaded.activeImageGenModel, 'fal-ai/flux/dev');
  });

  test(
    'ImageGenerationService resizes yard photo <=1024px JPEG, calls Gemini Nano Banana and FLUX fal.ai, and formats errors',
    () async {
      // 1. Yard photo resize test (1600x800 PNG -> <=1024px JPEG)
      final bigImage = img.Image(width: 1600, height: 800);
      img.fill(bigImage, color: img.ColorRgb8(40, 60, 90));
      final rawPng = Uint8List.fromList(img.encodePng(bigImage));

      final resizedJpeg = ImageGenerationService.prepareYardPhotoJpeg(rawPng);
      expect(resizedJpeg[0], 0xFF);
      expect(resizedJpeg[1], 0xD8);
      final decodedResized = img.decodeImage(resizedJpeg)!;
      expect(decodedResized.width, 1024);
      expect(decodedResized.height, 512);

      // Small sample PNG to simulate API image output
      final tinyImg = img.Image(width: 32, height: 24);
      img.fill(tinyImg, color: img.ColorRgb8(20, 20, 20));
      final tinyPng = Uint8List.fromList(img.encodePng(tinyImg));

      // 2. Gemini Nano Banana HTTP POST test (with yard photo inlineData)
      Uri? capturedGeminiUri;
      Map<String, dynamic>? capturedGeminiBody;
      final geminiMock = MockClient((request) async {
        capturedGeminiUri = request.url;
        capturedGeminiBody =
            jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {
                      'inlineData': {
                        'mimeType': 'image/png',
                        'data': base64Encode(tinyPng),
                      },
                    },
                  ],
                },
              },
            ],
          }),
          200,
        );
      });

      final geminiResult = await ImageGenerationService.generateDesign(
        settings: const AiSettings(
          geminiApiKey: 'AIza-demo',
          imageGenProvider: ImageGenProvider.geminiNanoBanana,
          geminiImageModel: 'gemini-2.5-flash-image',
        ),
        productType: DesignerProductType.doubleGate,
        widthMeters: 4.0,
        heightMeters: 1.8,
        complexity: DesignComplexity.luxury,
        description: 'su arka, rozetės, ietigaliai',
        yardPhotoRawBytes: rawPng,
        client: geminiMock,
      );

      expect(
        capturedGeminiUri.toString(),
        contains('models/gemini-2.5-flash-image:generateContent?key=AIza-demo'),
      );
      final genConfig =
          capturedGeminiBody!['generationConfig'] as Map<String, dynamic>;
      expect(genConfig['responseModalities'], ['IMAGE', 'TEXT']);
      final contents = capturedGeminiBody!['contents'] as List<dynamic>;
      final parts =
          (contents.first as Map<String, dynamic>)['parts'] as List<dynamic>;
      expect(parts.length, 2); // text + inlineData yard photo
      expect(geminiResult.jpegBytes[0], 0xFF);
      expect(geminiResult.jpegBytes[1], 0xD8);
      expect(geminiResult.fileName.endsWith('.jpg'), isTrue);

      // 3. FLUX (fal.ai) HTTP POST + JPEG download test
      Uri? capturedFalUri;
      String? capturedAuthHeader;
      Map<String, dynamic>? capturedFalBody;
      final falMock = MockClient((request) async {
        if (request.method == 'POST') {
          capturedFalUri = request.url;
          capturedAuthHeader = request.headers['Authorization'];
          capturedFalBody = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'images': [
                {'url': 'https://cdn.fal.media/generated_gate.png'},
              ],
            }),
            200,
          );
        }
        return http.Response.bytes(tinyPng, 200);
      });

      final fluxResult = await ImageGenerationService.generateDesign(
        settings: const AiSettings(
          imageGenProvider: ImageGenProvider.fluxFal,
          falApiKey: 'fal-key-777',
          fluxModel: 'fal-ai/flux/schnell',
        ),
        productType: DesignerProductType.slidingGate,
        widthMeters: 4.5,
        heightMeters: 1.8,
        complexity: DesignComplexity.economical,
        description: 'juoda matinė spalva',
        client: falMock,
      );

      expect(
        capturedFalUri.toString(),
        'https://fal.run/fal-ai/flux/schnell',
      );
      expect(capturedAuthHeader, 'Key fal-key-777');
      expect(capturedFalBody!['image_size'], 'landscape_4_3');
      expect(capturedFalBody!['num_images'], 1);
      expect(fluxResult.jpegBytes[0], 0xFF);
      expect(fluxResult.jpegBytes[1], 0xD8);

      // 4. Error formatting includes provider name, HTTP status code, and server message
      final errMock = MockClient((request) async {
        return http.Response(
          jsonEncode({'detail': 'Invalid fal.ai API key'}),
          401,
        );
      });
      expect(
        () => ImageGenerationService.generateDesign(
          settings: const AiSettings(
            imageGenProvider: ImageGenProvider.fluxFal,
            falApiKey: 'bad-key',
          ),
          productType: DesignerProductType.fence,
          widthMeters: 2.5,
          heightMeters: 1.5,
          complexity: DesignComplexity.medium,
          description: '',
          client: errMock,
        ),
        throwsA(
          isA<ImageGenerationException>().having(
            (e) => e.toDisplayMessage(),
            'displayMessage',
            allOf(
              contains('FLUX (fal.ai)'),
              contains('HTTP 401'),
              contains('Invalid fal.ai API key'),
            ),
          ),
        ),
      );
    },
  );

  testWidgets('DI Dizaineris displays active generator chip and syncs with Settings blocks', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const KalvioSamataApp(enableAutoUpdateCheck: false),
    );
    await tester.pumpAndSettle();

    // Open DI Dizaineris tab
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('DI Dizaineris'),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Generatorius: Google Gemini (Nano Banana)'),
      findsOneWidget,
    );
    expect(find.text('Dvivėriai vartai'), findsOneWidget);
    expect(find.text('Stumdomi vartai'), findsOneWidget);
    expect(find.text('Ekonomiškas'), findsOneWidget);
    expect(find.text('Vidutinis'), findsOneWidget);
    expect(find.text('Prabangus'), findsOneWidget);
    expect(find.text('+ Kliento kiemo foto (nebūtina)'), findsOneWidget);
    expect(find.text('Generuoti dizainą (JPEG)'), findsOneWidget);

    // Tap active generator chip -> opens SettingsScreen directly
    await tester.tap(find.text('Generatorius: Google Gemini (Nano Banana)'));
    await tester.pumpAndSettle();

    expect(find.text('DI Analizė ir Sąmata'), findsOneWidget);

    // Scroll down to Block 2 and switch active generator to FLUX (fal.ai)
    final fluxOption = find.text('FLUX (fal.ai)').first;
    await tester.ensureVisible(fluxOption);
    await tester.pumpAndSettle();
    await tester.tap(fluxOption);
    await tester.pumpAndSettle();

    final falKeyField = find.widgetWithText(TextField, 'fal.ai API raktas');
    await tester.ensureVisible(falKeyField);
    await tester.pumpAndSettle();
    await tester.enterText(falKeyField, 'fal-live-test-key');
    await tester.tap(find.text('Išsaugoti'));
    await tester.pumpAndSettle();

    // Return to DI Dizaineris and verify generator badge updated live
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Generatorius: FLUX (fal.ai)'), findsOneWidget);
  });

  test(
    'Design2DExtractorService parses strict JSON (arch, under-arch strip, all 8 ornaments) and calls active analysis provider',
    () async {
      final rawJson = jsonEncode({
        'sablonas': 'dviveriai',
        'plotis_m': 4.0,
        'aukstis_m': 1.8,
        'arkos_aukstis_cm': 28,
        'strypu_tarpas_cm': 12,
        'juosta_po_arka': true,
        'juostos_atstumas_cm': 18,
        'ornamentai': [
          {'tipas': 'C', 'x': 0.25, 'y': 0.5, 'mastelis': 1.0, 'pasukimas_laipsniais': 0},
          {'tipas': 'S', 'x': 0.75, 'y': 0.5, 'mastelis': 1.1, 'pasukimas_laipsniais': 15},
          {'tipas': 'dvigubas_S', 'x': 0.5, 'y': 0.85, 'mastelis': 1.0, 'pasukimas_laipsniais': 0},
          {'tipas': 'ziedas', 'x': 0.2, 'y': 0.88, 'mastelis': 0.9, 'pasukimas_laipsniais': 0},
          {'tipas': 'rozete', 'x': 0.5, 'y': 0.5, 'mastelis': 1.2, 'pasukimas_laipsniais': 0},
          {'tipas': 'ietigalis', 'x': 0.1, 'y': 0.96, 'mastelis': 1.0, 'pasukimas_laipsniais': 0},
          {'tipas': 'krepselis', 'x': 0.3, 'y': 0.45, 'mastelis': 1.0, 'pasukimas_laipsniais': 0},
          {'tipas': 'lapelis', 'x': 0.8, 'y': 0.6, 'mastelis': 0.8, 'pasukimas_laipsniais': -30},
        ],
      });

      final parsed = Design2DExtractorService.parseLayoutJson(
        rawJson,
        fallbackWidthMeters: 4.0,
        fallbackHeightMeters: 1.8,
      );

      expect(parsed.config.template, DesignTemplate.doubleGate);
      expect(parsed.config.widthMeters, closeTo(4.0, 0.01));
      expect(parsed.config.heightMeters, closeTo(1.8, 0.01));
      expect(parsed.config.topShape, TopShape.arch);
      expect(parsed.config.archOffsetMeters, closeTo(0.28, 0.01));
      expect(parsed.config.barSpacingCm, closeTo(12.0, 0.1));
      expect(parsed.config.hasUnderArchStrip, isTrue);
      expect(parsed.config.underArchOffsetMeters, closeTo(0.18, 0.01));
      expect(parsed.ornaments.length, 8);
      expect(
        parsed.ornaments.map((o) => o.type).toSet(),
        OrnamentType.values.toSet(),
      );

      // Concave test (negative arch height)
      final concave = Design2DExtractorService.parseLayoutJson(
        jsonEncode({
          'sablonas': 'tvora',
          'plotis_m': 2.5,
          'aukstis_m': 1.5,
          'arkos_aukstis_cm': -20,
          'strypu_tarpas_cm': 14,
          'juosta_po_arka': false,
          'juostos_atstumas_cm': 18,
          'ornamentai': [],
        }),
        fallbackWidthMeters: 2.5,
        fallbackHeightMeters: 1.5,
      );
      expect(concave.config.template, DesignTemplate.fenceSegment);
      expect(concave.config.topShape, TopShape.concave);
      expect(concave.config.archOffsetMeters, closeTo(0.20, 0.01));

      // HTTP call test via Gemini analysis provider
      final tinyImg = img.Image(width: 64, height: 48);
      img.fill(tinyImg, color: img.ColorRgb8(30, 30, 30));
      final tinyJpeg = Uint8List.fromList(img.encodeJpg(tinyImg, quality: 80));

      final geminiMock = MockClient((request) async {
        expect(
          request.url.toString(),
          contains('generativelanguage.googleapis.com'),
        );
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {'text': rawJson},
                  ],
                },
              },
            ],
          }),
          200,
        );
      });

      final extracted = await Design2DExtractorService.extractLayoutFromImage(
        settings: const AiSettings(
          analysisProvider: AiAnalysisProvider.gemini,
          geminiApiKey: 'AIza-demo',
          geminiAnalysisModel: 'gemini-2.5-flash',
        ),
        imageBytes: tinyJpeg,
        hintProductType: DesignerProductType.doubleGate,
        widthMeters: 4.0,
        heightMeters: 1.8,
        client: geminiMock,
      );
      expect(extracted.ornaments.length, 8);
      expect(extracted.config.hasUnderArchStrip, isTrue);
    },
  );

  testWidgets(
    'Dizainas toggles Dirbtuvė / Blueprint modes while preserving ornaments',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        const KalvioSamataApp(enableAutoUpdateCheck: false),
      );
      await tester.pumpAndSettle();

      // Switch to Dizainas tab
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Dizainas'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Dirbtuvė'), findsOneWidget);
      expect(find.text('Blueprint'), findsOneWidget);

      // Add an ornament, toggle to Blueprint and back -> ornament remains intact
      await tester.tap(find.text('+ Ornamentai'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rozetė'));
      await tester.pumpAndSettle();
      expect(find.text('1 vnt.'), findsOneWidget);

      await tester.tap(find.text('Blueprint'));
      await tester.pumpAndSettle();
      expect(find.text('1 vnt.'), findsOneWidget);

      await tester.tap(find.text('Dirbtuvė'));
      await tester.pumpAndSettle();
      expect(find.text('1 vnt.'), findsOneWidget);
    },
  );

  test(
    'CuttingOptimizer computes ornament unfolded blanks, FFD packing, kerf, splices, and toggle modes',
    () async {
      await MetalsStore.instance.ensureLoaded();
      final store = MetalsStore.instance;

      // Circle ring blank length must equal pi * diameter (~0.8796 m for d=0.28 m)
      expect(
        OrnamentUnfoldedMath.unfoldedLengthMeters(
          OrnamentType.circleRing,
          0.28,
          0.28,
        ),
        closeTo(3.14159265 * 0.28, 0.002),
      );
      expect(
        OrnamentUnfoldedMath.unfoldedLengthMeters(
          OrnamentType.cScroll,
          0.28,
          0.38,
        ),
        greaterThan(0.55),
      );
      expect(
        OrnamentProductionMode.defaultFor(OrnamentType.cScroll),
        OrnamentProductionMode.selfForged,
      );
      expect(
        OrnamentProductionMode.defaultFor(OrnamentType.spearhead),
        OrnamentProductionMode.bought,
      );

      // Build arched double gate with under-arch strip, 4 C-scrolls, 4 spearheads, and an oversized 6.5m beam
      const config = DesignConfig(
        template: DesignTemplate.doubleGate,
        widthMeters: 4.0,
        heightMeters: 1.8,
        topShape: TopShape.arch,
        archOffsetMeters: 0.30,
        barSpacingCm: 14.0,
        hasUnderArchStrip: true,
        underArchOffsetMeters: 0.18,
      );
      final summary = config.calculateSummary();
      final ornaments = [
        for (int i = 0; i < 4; i++)
          PlacedOrnament(
            id: 'c$i',
            type: OrnamentType.cScroll,
            centerXMeters: 0.5 + i * 0.8,
            centerYMeters: 0.9,
            widthMeters: 0.28,
            heightMeters: 0.38,
          ),
        for (int i = 0; i < 4; i++)
          PlacedOrnament(
            id: 'sp$i',
            type: OrnamentType.spearhead,
            centerXMeters: 0.5 + i * 0.8,
            centerYMeters: 1.85,
            widthMeters: 0.14,
            heightMeters: 0.24,
          ),
      ];
      const oversizedBeam = PlacedMetal(
        id: 'beam_long',
        metalId: 'c_rail_70x70x4',
        metalName: 'C-profilis 70x70x4',
        x1Meters: 0.0,
        y1Meters: 0.0,
        x2Meters: 6.5,
        y2Meters: 0.0,
      );

      final estimate = DesignToEstimateBuilder.buildEstimate(
        config: config,
        summary: summary,
        ornaments: ornaments,
        placedMetals: const [oversizedBeam],
        store: store,
        frameMetal: store.findById('pipe_60x40x2')!,
        barMetal: store.findById('solid_bar_12x12')!,
        underArchStripMetal: store.findById('flat_40x4')!,
      );

      // Exact cuts preserved on Estimate + JSON round-trip
      expect(estimate.cutParts.length, greaterThan(summary.verticalBarCount + 8));
      expect(estimate.ornamentSpecs.length, 2);
      final restored = Estimate.fromJson(estimate.toJson());
      expect(restored.cutParts.length, estimate.cutParts.length);
      expect(restored.ornamentSpecs.length, estimate.ornamentSpecs.length);

      // Run 1D FFD optimizer (6.0 m stock, 3 mm kerf)
      final plan = CuttingOptimizer.optimize(
        estimate: estimate,
        store: store,
        stockLengthMeters: 6.0,
        kerfMm: 3.0,
      );

      // C-scrolls ("Lankstau pats") must be included as ornamentBlank cuts in solid_bar_12x12!
      final barProfile = plan.profiles.firstWhere(
        (p) => p.metalId == 'solid_bar_12x12',
      );
      final blankCuts = barProfile.bars
          .expand((b) => b.cuts)
          .where((c) => c.category == CutPartCategory.ornamentBlank)
          .toList();
      expect(blankCuts.length, 4);

      // Oversized 6.5m C-rail must be flagged for splicing!
      final railProfile = plan.profiles.firstWhere(
        (p) => p.metalId == 'c_rail_70x70x4',
      );
      expect(railProfile.hasSplicedParts, isTrue);
      expect(railProfile.barsToBuy, 2);

      // Bought elements contain spearheads (4 vnt.) but NOT self-forged C-scrolls
      expect(
        plan.boughtElements.any((b) => b.metalId == 'forged_spearhead'),
        isTrue,
      );
      expect(
        plan.boughtElements.any((b) => b.metalId == 'forged_c_element'),
        isFalse,
      );

      // Toggling C-scroll to "Perku gatavą" moves it to boughtElements
      final boughtSpecs = estimate.ornamentSpecs
          .map(
            (s) => s.type == OrnamentType.cScroll
                ? s.copyWith(mode: OrnamentProductionMode.bought)
                : s,
          )
          .toList();
      final planBought = CuttingOptimizer.optimize(
        estimate: estimate.copyWith(ornamentSpecs: boughtSpecs),
        store: store,
      );
      expect(
        planBought.boughtElements.any((b) => b.metalId == 'forged_c_element'),
        isTrue,
      );

      // Formatted supplier text includes bars & bought elements
      final supplierText = CuttingOptimizer.formatPurchaseListText(
        estimateTitle: estimate.title,
        result: plan,
      );
      expect(supplierText, contains('PIRKIMO SĄRAŠAS'));
      expect(supplierText, contains('60x40x2 vamzdis'));
      expect(supplierText, contains('Ietigalis'));
    },
  );

  testWidgets(
    'Transfers 2D design to Sąmata and opens Pjovimo žiniaraštis with both tabs',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        const KalvioSamataApp(enableAutoUpdateCheck: false),
      );
      await tester.pumpAndSettle();

      // Open Dizainas tab
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Dizainas'),
        ),
      );
      await tester.pumpAndSettle();

      // Add a C-elementas and an Ietigalis
      await tester.tap(find.text('+ Ornamentai'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('C-elementas'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('+ Ornamentai'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ietigalis'));
      await tester.pumpAndSettle();

      // Transfer to Sąmata
      await tester.tap(find.text('Į sąmatą'));
      await tester.pumpAndSettle();
      final createBtn = find.text('Sukurti sąmatą');
      await tester.ensureVisible(createBtn);
      await tester.tap(createBtn);
      await tester.pumpAndSettle();

      // Open Pjovimo žiniaraštis right from SamataEditorScreen
      final cuttingBtn = find.textContaining('Pjovimo žiniaraštis');
      expect(cuttingBtn, findsOneWidget);
      await tester.tap(cuttingBtn);
      await tester.pumpAndSettle();

      // Tab 1: Pirkimo sąrašas
      expect(find.text('Pirkimo sąrašas'), findsOneWidget);
      expect(find.text('Pjovimo schema'), findsOneWidget);
      expect(find.text('Bendra pirkimo kaina'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Kopijuoti pirkimo sąrašą'),
        220,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Perkami elementai (vnt.)'), findsOneWidget);
      expect(find.text('Ietigalis'), findsOneWidget);
      expect(find.text('Kopijuoti pirkimo sąrašą'), findsOneWidget);

      // Tab 2: Pjovimo schema with workshop checkboxes
      await tester.tap(find.text('Pjovimo schema'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Strypas #1'), findsWidgets);
      final firstCheckbox = find.byType(Checkbox).first;
      await tester.tap(firstCheckbox);
      await tester.pumpAndSettle();
      expect(tester.widget<Checkbox>(firstCheckbox).value, isTrue);
    },
  );

  test(
    'PdfProposalService generates valid 3-in-1 Lithuanian UTF-8 PDF with Roboto fonts, VAT, and detail modes',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();

      // Save master contacts via SettingsService
      final savedSettings = await SettingsService.saveAllSettings(
        const AiSettings(
          businessName: 'Kalvystės dirbtuvės „Ąžuolas“',
          businessPhone: '+370 600 12345',
          businessEmail: 'info@kalvyste.lt',
          businessCityNote: 'Vilnius · Pasiūlymas galioja 14 dienų',
        ),
      );
      expect(savedSettings.businessName, 'Kalvystės dirbtuvės „Ąžuolas“');
      expect(
        PdfProposalService.buildFileName(
          'Dvivėriai vartai 4x1.8m',
          date: DateTime(2026, 12, 15),
        ),
        'Pasiulymas_Dviveriai_vartai_4x1_8m_2026-12-15.pdf',
      );

      final estimate = Estimate(
        id: 'est_pdf_1',
        title: 'Dvivėriai kaltiniai vartai 4.0 x 1.8 m',
        createdAt: DateTime(2026, 12, 15),
        updatedAt: DateTime(2026, 12, 15),
        galvanizingEnabled: true,
        paintPrimerCost: 90.0,
        laborCost: 450.0,
        metals: const [
          EstimateMetalLine(
            id: 'l1',
            metalId: 'pipe_60x40x2',
            metalName: '60x40x2 vamzdis',
            weightPerUnit: 2.93,
            pricePerUnit: 3.81,
            unit: QuantityUnit.meters,
            quantity: 16.0,
          ),
          EstimateMetalLine(
            id: 'l2',
            metalId: 'forged_rosette',
            metalName: 'Rozetė',
            metalUnit: MetalUnit.piece,
            weightPerUnit: 0.80,
            pricePerUnit: 6.50,
            unit: QuantityUnit.pieces,
            quantity: 4.0,
          ),
        ],
      );

      // Tiny sample JPEG + PNG images simulating AI visualization + 2D Blueprint
      final imgA = img.Image(width: 48, height: 32);
      img.fill(imgA, color: img.ColorRgb8(40, 45, 55));
      final sampleJpeg = Uint8List.fromList(img.encodeJpg(imgA));

      final imgB = img.Image(width: 48, height: 32);
      img.fill(imgB, color: img.ColorRgb8(13, 43, 78));
      final samplePng = Uint8List.fromList(img.encodePng(imgB));

      // Mode 1: Summary-only (Be PVM) + 3-in-1 media
      final pdfSummary = await PdfProposalService.generateProposalPdf(
        estimate: estimate,
        settings: savedSettings,
        options: PdfProposalOptions(
          clientName: 'Jonas Žukauskas (Kaunas)',
          includeVat: false,
          detailLevel: PdfDetailLevel.summaryOnly,
          includeAiPhoto: true,
          includeBlueprint: true,
          includePricing: true,
          aiPhotoBytes: sampleJpeg,
          blueprintBytes: samplePng,
          issueDate: DateTime(2026, 12, 15),
        ),
      );
      expect(pdfSummary.length, greaterThan(5000));
      expect(String.fromCharCodes(pdfSummary.take(5)), '%PDF-');

      // Mode 2: Detailed materials + Su PVM (21%)
      final pdfDetailed = await PdfProposalService.generateProposalPdf(
        estimate: estimate,
        settings: savedSettings,
        options: PdfProposalOptions(
          clientName: 'UAB „Šiaurės statyba“',
          includeVat: true,
          detailLevel: PdfDetailLevel.detailedMaterials,
          includeAiPhoto: false,
          includeBlueprint: true,
          includePricing: true,
          blueprintBytes: samplePng,
          issueDate: DateTime(2026, 12, 15),
        ),
      );
      expect(pdfDetailed.length, greaterThan(5000));
      expect(String.fromCharCodes(pdfDetailed.take(5)), '%PDF-');
    },
  );

  testWidgets(
    'Settings saves business contacts and Sąmata opens PDF proposal prep sheet',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        const KalvioSamataApp(enableAutoUpdateCheck: false),
      );
      await tester.pumpAndSettle();

      // Open Settings and save Business Contacts block
      await tester.tap(find.byTooltip('Nustatymai').first);
      await tester.pumpAndSettle();

      final nameField = find.widgetWithText(
        TextField,
        'Meistro vardas arba įmonės pavadinimas',
      );
      await tester.ensureVisible(nameField);
      await tester.pumpAndSettle();
      expect(find.text('Mano kontaktai (PDF pasiūlymams)'), findsOneWidget);
      await tester.enterText(nameField, 'Kalvystės dirbtuvės');
      await tester.tap(find.text('Išsaugoti'));
      await tester.pumpAndSettle();

      await tester.pageBack();
      await tester.pumpAndSettle();

      // Open PDF proposal prep sheet directly from Sąmata
      await tester.tap(find.text('PDF pasiūlymas klientui'));
      await tester.pumpAndSettle();

      expect(find.text('Rengėjas: Kalvystės dirbtuvės'), findsOneWidget);
      expect(find.text('Be PVM'), findsOneWidget);
      expect(find.text('Rodyti su PVM (21%)'), findsOneWidget);
      expect(
        find.text('Rodyti tik galutinę kainą ir aprašymą'),
        findsOneWidget,
      );
      expect(find.text('Rodyti detalizuotą medžiagų sąrašą'), findsOneWidget);
      expect(find.text('DI Dizainerio nuotrauka (JPEG)'), findsOneWidget);
      expect(find.text('2D Blueprint techninis brėžinys'), findsOneWidget);
      expect(find.text('Sąmata ir kaina'), findsOneWidget);
      expect(find.text('Generuoti PDF pasiūlymą'), findsOneWidget);
    },
  );

  test(
    'DI Foto parses atkarpos cuts and CuttingOptimizer failsafe hydrates legacy/manual estimates with linear metals and ornaments',
    () async {
      await MetalsStore.instance.ensureLoaded();
      final store = MetalsStore.instance;

      // 1. DI Foto JSON with `atkarpos` array + C-elementas ornament
      final geminiJson = jsonEncode({
        'candidates': [
          {
            'content': {
              'parts': [
                {
                  'text': jsonEncode({
                    'aprasymas': 'Dvivėriai vartai su C ornamentais.',
                    'medziagos': [
                      {
                        'pavadinimas': '60x40x2 vamzdis',
                        'kiekis': 13.2,
                        'vienetas': 'm',
                        'svoris_kg': 38.68,
                        'kaina_eur': 50.28,
                        'atkarpos': [2.0, 2.0, 2.0, 2.0, 1.3, 1.3, 1.3, 1.3],
                      },
                      {
                        'pavadinimas': 'C-elementas',
                        'kiekis': 8.0,
                        'vienetas': 'vnt.',
                        'svoris_kg': 2.8,
                        'kaina_eur': 17.6,
                        'atkarpos': [],
                      },
                    ],
                    'darbo_kaina_nuo': 350.0,
                    'darbo_kaina_iki': 450.0,
                    'bendra_kaina_nuo': 450.0,
                    'bendra_kaina_iki': 550.0,
                  }),
                },
              ],
            },
          },
        ],
      });

      final parsed = GeminiPhotoService.parseGeminiResponse(geminiJson);
      expect(parsed.materials.first.cutLengthsMeters.length, 8);

      final diEstimate = parsed.toEstimate(
        store: store,
        widthMeters: 4.0,
        heightMeters: 1.3,
        notes: 'Dvivėriai vartai',
      );
      expect(diEstimate.cutParts, isNotEmpty);
      expect(diEstimate.ornamentSpecs.length, 1);
      expect(diEstimate.ornamentSpecs.first.type, OrnamentType.cScroll);

      // 2. Manual/legacy estimate with EMPTY cutParts & EMPTY ornamentSpecs -> failsafe MUST populate!
      final manualEstimate = Estimate(
        id: 'est_manual_failsafe',
        title: 'Tvora 3.0 x 1.5 m',
        createdAt: DateTime(2026, 12, 15),
        updatedAt: DateTime(2026, 12, 15),
        metals: const [
          EstimateMetalLine(
            id: 'm1',
            metalId: 'pipe_60x40x2',
            metalName: '60x40x2 vamzdis',
            weightPerUnit: 2.93,
            pricePerUnit: 3.81,
            unit: QuantityUnit.meters,
            quantity: 14.0,
          ),
          EstimateMetalLine(
            id: 'm2',
            metalId: 'forged_s_element',
            metalName: 'S-elementas',
            metalUnit: MetalUnit.piece,
            weightPerUnit: 0.45,
            pricePerUnit: 2.80,
            unit: QuantityUnit.pieces,
            quantity: 6.0,
          ),
        ],
      );

      final plan = CuttingOptimizer.optimize(
        estimate: manualEstimate,
        store: store,
        stockLengthMeters: 6.0,
        kerfMm: 3.0,
      );

      // 14.0 m of 60x40x2 must require at least ceil(14/6) = 3 full 6m bars
      final pipeProfile =
          plan.profiles.firstWhere((p) => p.metalId == 'pipe_60x40x2');
      expect(pipeProfile.barsToBuy, greaterThanOrEqualTo(3));
      expect(pipeProfile.totalUsefulMeters, closeTo(14.0, 0.05));
      expect(pipeProfile.totalPurchaseCostEur, greaterThan(50.0));

      // S-elementas auto-hydrated as selfForged into Kvadratas 12x12 cutting bars
      final forgedProfile =
          plan.profiles.firstWhere((p) => p.metalId == 'solid_bar_12x12');
      expect(forgedProfile.barsToBuy, greaterThanOrEqualTo(1));
    },
  );

  testWidgets(
    'Pjovimo žiniaraštis auto-hydrates manual estimate cuts, fixes single plus button, and toggles Lankstau pats / Perku inline',
    (WidgetTester tester) async {
      await MetalsStore.instance.ensureLoaded();
      final manualEstimate = Estimate(
        id: 'est_manual_ui',
        title: 'Varteliai 1.0 x 1.8 m',
        createdAt: DateTime(2026, 12, 15),
        updatedAt: DateTime(2026, 12, 15),
        metals: const [
          EstimateMetalLine(
            id: 'm1',
            metalId: 'pipe_40x40x2',
            metalName: '40x40x2 vamzdis',
            weightPerUnit: 2.31,
            pricePerUnit: 3.00,
            unit: QuantityUnit.meters,
            quantity: 10.0,
          ),
          EstimateMetalLine(
            id: 'm2',
            metalId: 'forged_c_element',
            metalName: 'C-elementas',
            metalUnit: MetalUnit.piece,
            weightPerUnit: 0.35,
            pricePerUnit: 2.20,
            unit: QuantityUnit.pieces,
            quantity: 4.0,
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: PjovimoZiniarastisScreen(
            estimate: manualEstimate,
            persistChanges: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Must NOT show "Atkarpos (0)"
      expect(find.text('Atkarpos (0)'), findsNothing);
      expect(find.text('+ Pridėti atkarpą'), findsOneWidget);
      expect(find.text('40x40x2 vamzdis'), findsOneWidget);

      // Inline "Lankstau pats" / "Perku" toggle in Tab 1 (Pirkimo sąrašas)
      await tester.scrollUntilVisible(
        find.text('Perku'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.drag(find.byType(Scrollable).last, const Offset(0, -100));
      await tester.pumpAndSettle();
      expect(find.text('Lankstau pats'), findsOneWidget);
      expect(find.text('Perku'), findsOneWidget);

      // Toggle C-elementas from "Lankstau pats" to "Perku" -> appears in Perkami elementai
      await tester.tap(find.text('Perku'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Perkami elementai (vnt.)'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Perkami elementai (vnt.)'), findsOneWidget);
    },
  );

  test(
    'DI Foto computes final price mathematically in code (materials + labor) ignoring faulty AI totals',
    () {
      final responseJson = jsonEncode({
        'candidates': [
          {
            'content': {
              'parts': [
                {
                  'text': jsonEncode({
                    'aprasymas': 'Varteliai su spyna.',
                    'medziagos': [
                      {
                        'pavadinimas': '40x40x2 vamzdis',
                        'kiekis': 6.0,
                        'vienetas': 'm',
                        'svoris_kg': 13.86,
                        'kaina_eur': 18.00,
                      },
                      {
                        'pavadinimas': 'Vartelių spynos komplektas su dėžute',
                        'kiekis': 1.0,
                        'vienetas': 'vnt.',
                        'svoris_kg': 1.50,
                        'kaina_eur': 65.00,
                      },
                    ],
                    'darbo_kaina_nuo': 150.0,
                    'darbo_kaina_iki': 200.0,
                    // Intentionally faulty AI totals that forgot the 65 € lock!
                    'bendra_kaina_nuo': 168.0,
                    'bendra_kaina_iki': 218.0,
                  }),
                },
              ],
            },
          },
        ],
      });

      final parsed = GeminiPhotoService.parseGeminiResponse(responseJson);
      expect(parsed.totalMaterialsCostEur, closeTo(83.0, 0.01));
      expect(parsed.totalCostMin, closeTo(233.0, 0.01));
      expect(parsed.totalCostMax, closeTo(283.0, 0.01));
    },
  );

  test(
    'Blueprint1To1Service computes 1:1 mm ruler distances and calls Nano Banana + active AI hotspots',
    () async {
      await MetalsStore.instance.ensureLoaded();

      // Exact 1:1 millimeter math: 0.25 of 4.0m = 1000 mm, 0.50 of 1.5m = 750 mm -> hypot = 1250 mm
      expect(
        Blueprint1To1Service.computeDistanceMm(
          x1: 0.10,
          y1: 0.20,
          x2: 0.35,
          y2: 0.70,
          widthMeters: 4.0,
          heightMeters: 1.5,
        ),
        1250,
      );

      final sampleImg = img.Image(width: 48, height: 32);
      img.fill(sampleImg, color: img.ColorRgb8(13, 43, 78));
      final samplePng = Uint8List.fromList(img.encodePng(sampleImg));
      final sampleJpeg = Uint8List.fromList(img.encodeJpg(sampleImg));

      final mockClient = MockClient((request) async {
        final url = request.url.toString();
        if (url.contains('gemini-2.5-flash-image')) {
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {
                        'inlineData': {
                          'mimeType': 'image/png',
                          'data': base64Encode(samplePng),
                        },
                      },
                    ],
                  },
                },
              ],
            }),
            200,
          );
        }
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {
                        'text': jsonEncode({
                          'taskai': [
                            {
                              'pavadinimas': 'Rėmas',
                              'matmuo_mm': 2000,
                              'metalas': '50x50x2 vamzdis',
                              'x': 0.10,
                              'y': 0.50,
                            },
                            {
                              'pavadinimas': 'Spyna',
                              'matmuo_mm': 1000,
                              'metalas': 'Spynos dėžutė',
                              'x': 0.52,
                              'y': 0.55,
                            },
                          ],
                        }),
                      },
                    ],
                  },
                },
              ],
            }),
          ),
          200,
        );
      });

      final result = await Blueprint1To1Service.generateBlueprint1To1(
        settings: const AiSettings(
          geminiApiKey: 'AIza-demo',
          geminiImageModel: 'gemini-2.5-flash-image',
          analysisProvider: AiAnalysisProvider.gemini,
          geminiAnalysisModel: 'gemini-2.5-flash',
        ),
        sourceImageBytes: sampleJpeg,
        widthMeters: 4.0,
        heightMeters: 1.5,
        title: 'Dvivėriai vartai',
        store: MetalsStore.instance,
        client: mockClient,
      );

      expect(result.widthMm, 4000);
      expect(result.heightMm, 1500);
      expect(result.hotspots.length, 2);
      expect(result.hotspots.first.formattedSummary, 'Rėmas: 50x50x2 vamzdis | 2000 mm');
    },
  );

  testWidgets(
    'Blueprint1To1Screen displays 1:1 scale, toggles Finger Ruler & hotspots, and pins measurements',
    (WidgetTester tester) async {
      final sampleImg = img.Image(width: 64, height: 32);
      img.fill(sampleImg, color: img.ColorRgb8(13, 43, 78));
      final samplePng = Uint8List.fromList(img.encodePng(sampleImg));

      final bpResult = Blueprint1To1Result(
        blueprintImageBytes: samplePng,
        originalPhotoBytes: samplePng,
        widthMeters: 4.0,
        heightMeters: 1.5,
        title: 'Dvivėriai vartai',
        hotspots: const [
          BlueprintHotspot(
            id: 'h1',
            name: 'Rėmas',
            dimensionMm: 2000,
            metal: '50x50x2 vamzdis',
            relX: 0.15,
            relY: 0.50,
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Blueprint1To1Screen(result: bpResult),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('1:1 2D CAD brėžinys'), findsOneWidget);
      expect(find.textContaining('4000 mm × 1500 mm'), findsOneWidget);
      expect(find.text('Liniuotė'), findsOneWidget);
      expect(find.text('Taškai įjungti'), findsOneWidget);
      expect(find.text('Perkelti į Dizaino skyrių'), findsOneWidget);
      expect(find.text('Išsaugoti brėžinį PDF pasiūlymui'), findsOneWidget);

      // Toggle hotspots off & on
      await tester.tap(find.text('Taškai įjungti'));
      await tester.pumpAndSettle();
      expect(find.text('Taškai paslėpti'), findsOneWidget);

      // Enable Finger Ruler and drag between two points on canvas
      await tester.tap(find.text('Liniuotė'));
      await tester.pumpAndSettle();
      await tester.dragFrom(const Offset(220, 260), const Offset(160, 0));
      await tester.pumpAndSettle();

      expect(find.text('Prisegti ant brėžinio'), findsOneWidget);
      expect(find.text('+ Į pjovimo žiniaraštį'), findsOneWidget);

      // Pin measurement -> "Išvalyti prisegtus matmenis" appears
      await tester.tap(find.text('Prisegti ant brėžinio'));
      await tester.pumpAndSettle();
      expect(find.text('Išvalyti prisegtus matmenis'), findsOneWidget);

      await tester.tap(find.text('Išvalyti prisegtus matmenis'));
      await tester.pumpAndSettle();
      expect(find.text('Išvalyti prisegtus matmenis'), findsNothing);
    },
  );

  test(
    'LocalBlueprintProcessor crops accurately and draws crisp black 2D CAD lines on pure #FFFFFF white background',
    () {
      // Synthetic photo: bright background with bold dark iron gate frame & vertical bar
      final photo = img.Image(width: 200, height: 100);
      img.fill(photo, color: img.ColorRgb8(230, 235, 240));
      // Dark vertical iron bar in center (x = 96..104)
      for (int y = 10; y < 90; y++) {
        for (int x = 96; x <= 104; x++) {
          photo.setPixelRgb(x, y, 22, 24, 28);
        }
      }
      final rawJpeg = Uint8List.fromList(img.encodeJpg(photo, quality: 90));

      final buffer = LocalBlueprintProcessor.prepareBuffer(
        rawJpeg,
        cropRect: const Rect.fromLTRB(0.10, 0.10, 0.90, 0.90),
      );
      expect(buffer.width, closeTo(160, 2));
      expect(buffer.height, closeTo(80, 2));

      final bpBytes = LocalBlueprintProcessor.renderFromBuffer(
        buffer,
        sensitivity: 0.60,
      );
      expect(bpBytes[0], 0xFF);
      expect(bpBytes[1], 0xD8);

      final decodedBp = img.decodeImage(bpBytes)!;
      // Plain background pixel (far left) must be pure white (#FFFFFF)
      final bgPixel = decodedBp.getPixel(12, 40);
      expect(bgPixel.r.toInt(), greaterThan(235));
      expect(bgPixel.g.toInt(), greaterThan(235));
      expect(bgPixel.b.toInt(), greaterThan(235));

      // Edge pixel on the iron bar boundary must be crisp dark black CAD line!
      final edgePixel = decodedBp.getPixel(buffer.width ~/ 2 - 4, 40);
      expect(edgePixel.r.toInt(), lessThan(110));
      expect(edgePixel.g.toInt(), lessThan(110));
      expect(edgePixel.b.toInt(), lessThan(110));
    },
  );

  testWidgets(
    'Blueprint mode picker opens free local offline Crop -> 1:1 Blueprint with live contour slider',
    (WidgetTester tester) async {
      final sampleImg = img.Image(width: 120, height: 80);
      img.fill(sampleImg, color: img.ColorRgb8(210, 220, 230));
      for (int y = 10; y < 70; y++) {
        sampleImg.setPixelRgb(60, y, 20, 20, 20);
      }
      final sampleJpeg = Uint8List.fromList(img.encodeJpg(sampleImg));

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () async {
                    final mode = await showBlueprintModePickerSheet(context);
                    if (mode == BlueprintCreationMode.localOffline &&
                        context.mounted) {
                      await openLocalOfflineBlueprintFlow(
                        context: context,
                        sourceImageBytes: sampleJpeg,
                        widthMeters: 4.0,
                        heightMeters: 1.5,
                        title: 'Dvivėriai vartai',
                      );
                    }
                  },
                  child: const Text('Sukurti 1:1 Blueprint brėžinį'),
                ),
              ),
            ),
          ),
        ),
      );

      // 1. Open mode picker sheet
      await tester.tap(find.text('Sukurti 1:1 Blueprint brėžinį'));
      await tester.pumpAndSettle();

      expect(find.text('DI Blueprint (Gemini Nano Banana)'), findsOneWidget);
      expect(find.text('Nemokamas vietinis Blueprint (0 €)'), findsOneWidget);

      // 2. Choose free local offline mode -> opens Crop screen
      await tester.tap(find.text('Nemokamas vietinis Blueprint (0 €)'));
      await tester.pumpAndSettle();

      expect(find.text('Apkirpti iki vartų rėmo'), findsOneWidget);
      expect(find.text('Visas kadras'), findsOneWidget);

      // 3. Confirm crop -> opens 1:1 Blueprint screen with live "Kontūrų ryškumas" slider
      await tester.tap(find.text('Kurti Blueprint (0 €)'));
      await tester.pumpAndSettle();

      expect(find.text('1:1 2D CAD brėžinys'), findsOneWidget);
      expect(find.text('Kontūrų ryškumas'), findsOneWidget);
      expect(find.text('55%'), findsOneWidget);
      expect(find.text('Liniuotė'), findsOneWidget);
      expect(find.text('Perkelti į Dizaino skyrių'), findsOneWidget);
      expect(find.text('Išsaugoti brėžinį PDF pasiūlymui'), findsOneWidget);
    },
  );

  test(
    'Workshop cutting standards compute exact mm clearances & 90°/45° profile deductions for 2D & DI Foto',
    () async {
      await MetalsStore.instance.ensureLoaded();
      final store = MetalsStore.instance;

      // 1. SettingsService defaults & persistence for Gamybos standartai
      final defaults = await SettingsService.loadAllSettings();
      expect(defaults.defaultJointType, FrameJointType.butt90);
      expect(defaults.defaultHingeGapMm, 25.0);
      expect(defaults.defaultCenterGapMm, 20.0);

      await SettingsService.saveAllSettings(
        defaults.copyWith(
          defaultJointType: FrameJointType.miter45,
          defaultHingeGapMm: 30.0,
          defaultCenterGapMm: 15.0,
        ),
      );
      final customLoaded = await SettingsService.loadAllSettings();
      expect(customLoaded.defaultJointType, FrameJointType.miter45);
      expect(customLoaded.defaultHingeGapMm, 30.0);
      expect(customLoaded.defaultCenterGapMm, 15.0);

      // Reset back to workshop defaults (90°, 25 mm, 20 mm) for formula check
      await SettingsService.saveAllSettings(
        customLoaded.copyWith(
          defaultJointType: FrameJointType.butt90,
          defaultHingeGapMm: 25.0,
          defaultCenterGapMm: 20.0,
        ),
      );

      // 2. Profile width parsing & leaf outer width formulas
      expect(CuttingOptimizer.extractProfileWidthMm('50x50x2 vamzdis'), 50.0);
      expect(CuttingOptimizer.extractProfileWidthMm('60x40x2 vamzdis'), 40.0);
      expect(
        CuttingOptimizer.computeLeafOuterWidthMm(
          openingWidthMm: 5200.0,
          gateType: GateCuttingType.doubleGate,
          hingeGapMm: 25.0,
          centerGapMm: 20.0,
        ),
        closeTo(2565.0, 0.01),
      );
      expect(
        CuttingOptimizer.computeLeafOuterWidthMm(
          openingWidthMm: 1000.0,
          gateType: GateCuttingType.wicketGate,
          hingeGapMm: 25.0,
          centerGapMm: 20.0,
        ),
        closeTo(955.0, 0.01),
      );
      expect(
        CuttingOptimizer.computeLeafOuterWidthMm(
          openingWidthMm: 4000.0,
          gateType: GateCuttingType.slidingGate,
          hingeGapMm: 25.0,
          centerGapMm: 20.0,
        ),
        closeTo(4000.0, 0.01),
      );

      // 3. DI Foto JSON with structural `role` tags -> exact mm calculation in code!
      final diJson = jsonEncode({
        'candidates': [
          {
            'content': {
              'parts': [
                {
                  'text': jsonEncode({
                    'aprasymas': 'Dvivėriai kaltiniai vartai su arka.',
                    'medziagos': [
                      {
                        'pavadinimas': '50x50x2 vamzdis',
                        'kiekis': 5.0,
                        'vienetas': 'm',
                        'svoris_kg': 14.65,
                        'kaina_eur': 19.05,
                        'role': 'remo_horizontali',
                        'detaliu_kiekis': 2,
                      },
                      {
                        'pavadinimas': '50x50x2 vamzdis',
                        'kiekis': 6.0,
                        'vienetas': 'm',
                        'svoris_kg': 17.58,
                        'kaina_eur': 22.86,
                        'role': 'remo_vertikali',
                        'detaliu_kiekis': 4,
                      },
                      {
                        'pavadinimas': '50x50x2 vamzdis',
                        'kiekis': 5.1,
                        'vienetas': 'm',
                        'svoris_kg': 14.94,
                        'kaina_eur': 19.43,
                        'role': 'arka',
                        'detaliu_kiekis': 2,
                      },
                      {
                        'pavadinimas': 'Juosta 40x4',
                        'kiekis': 5.0,
                        'vienetas': 'm',
                        'svoris_kg': 6.3,
                        'kaina_eur': 8.2,
                        'role': 'skersine',
                        'detaliu_kiekis': 2,
                      },
                      {
                        'pavadinimas': 'Kvadratas 12x12',
                        'kiekis': 28.0,
                        'vienetas': 'm',
                        'svoris_kg': 31.64,
                        'kaina_eur': 41.13,
                        'role': 'strypas',
                        'detaliu_kiekis': 20,
                      },
                    ],
                    'darbo_kaina_nuo': 500.0,
                    'darbo_kaina_iki': 700.0,
                    'bendra_kaina_nuo': 610.0,
                    'bendra_kaina_iki': 810.0,
                  }),
                },
              ],
            },
          },
        ],
      });

      final parsed = GeminiPhotoService.parseGeminiResponse(diJson);
      final estimate = parsed.toEstimate(
        store: store,
        widthMeters: 5.20,
        heightMeters: 1.50,
        notes: 'Dvivėriai vartai',
      );

      // No generic "DI atkarpa" labels!
      expect(
        estimate.cutParts.any((p) => p.label.contains('DI atkarpa')),
        isFalse,
      );

      // 90° butt-welded (5200 - 2*25 - 20)/2 = 2565 mm -> - 2*50 mm = 2465 mm = 2.465 m
      final plan90 = CuttingOptimizer.optimize(
        estimate: estimate,
        store: store,
        gateType: GateCuttingType.doubleGate,
        jointType: FrameJointType.butt90,
        hingeGapMm: 25.0,
        centerGapMm: 20.0,
      );
      expect(plan90.leafOuterWidthMm, closeTo(2565.0, 0.01));
      expect(plan90.frameProfileWidthMm, closeTo(50.0, 0.01));

      final cuts90 = plan90.profiles
          .expand((p) => p.bars)
          .expand((b) => b.cuts)
          .toList();
      final bottom90 = cuts90.firstWhere((c) => c.label == 'Rėmo apačia');
      final side90 = cuts90.firstWhere((c) => c.label == 'Rėmo šonas');
      final crossbar90 = cuts90.firstWhere((c) => c.label == 'Skersinė juosta');
      final arch90 = cuts90.firstWhere((c) => c.label == 'Viršutinė arka');
      expect(bottom90.lengthMeters, closeTo(2.465, 0.001));
      expect(side90.lengthMeters, closeTo(1.500, 0.001));
      expect(crossbar90.lengthMeters, closeTo(2.465, 0.001));
      expect(arch90.lengthMeters, closeTo(2.550, 0.002));

      // 45° miter: outer frame bottom becomes full leaf width 2.565 m,
      // while internal crossbar STILL deducts 2*50 mm -> 2.465 m!
      final plan45 = CuttingOptimizer.optimize(
        estimate: estimate,
        store: store,
        gateType: GateCuttingType.doubleGate,
        jointType: FrameJointType.miter45,
        hingeGapMm: 25.0,
        centerGapMm: 20.0,
      );
      final cuts45 = plan45.profiles
          .expand((p) => p.bars)
          .expand((b) => b.cuts)
          .toList();
      final bottom45 = cuts45.firstWhere((c) => c.label == 'Rėmo apačia');
      final crossbar45 = cuts45.firstWhere((c) => c.label == 'Skersinė juosta');
      expect(bottom45.lengthMeters, closeTo(2.565, 0.001));
      expect(crossbar45.lengthMeters, closeTo(2.465, 0.001));
    },
  );

  testWidgets(
    'Pjovimo žiniaraštis displays Tarpai ir sujungimas block and recalculates 3-decimal mm cuts live on 90°/45° switch',
    (WidgetTester tester) async {
      await MetalsStore.instance.ensureLoaded();
      final estimate = Estimate(
        id: 'est_mm_live',
        title: 'Dvivėriai vartai 5.2 x 1.5 m',
        createdAt: DateTime(2026, 12, 16),
        updatedAt: DateTime(2026, 12, 16),
        metals: const [
          EstimateMetalLine(
            id: 'm1',
            metalId: 'pipe_50x50x2',
            metalName: '50x50x2 vamzdis',
            weightPerUnit: 2.93,
            pricePerUnit: 3.81,
            unit: QuantityUnit.meters,
            quantity: 11.0,
          ),
          EstimateMetalLine(
            id: 'm2',
            metalId: 'flat_40x4',
            metalName: 'Juosta 40x4',
            weightPerUnit: 1.26,
            pricePerUnit: 1.64,
            unit: QuantityUnit.meters,
            quantity: 5.0,
          ),
        ],
        cutParts: const [
          CutPartSpec(
            id: 'c1',
            metalId: 'pipe_50x50x2',
            metalName: '50x50x2 vamzdis',
            lengthMeters: 2.465,
            quantity: 2,
            label: 'Rėmo apačia',
            category: CutPartCategory.frame,
            role: CutPartRole.frameHorizontal,
          ),
          CutPartSpec(
            id: 'c2',
            metalId: 'pipe_50x50x2',
            metalName: '50x50x2 vamzdis',
            lengthMeters: 1.500,
            quantity: 4,
            label: 'Rėmo šonas',
            category: CutPartCategory.frame,
            role: CutPartRole.frameVertical,
          ),
          CutPartSpec(
            id: 'c3',
            metalId: 'flat_40x4',
            metalName: 'Juosta 40x4',
            lengthMeters: 2.465,
            quantity: 2,
            label: 'Skersinė juosta',
            category: CutPartCategory.underArchStrip,
            role: CutPartRole.crossbar,
          ),
        ],
        cuttingSettings: const EstimateCuttingSettings(
          gateType: GateCuttingType.doubleGate,
          jointType: FrameJointType.butt90,
          hingeGapMm: 25.0,
          centerGapMm: 20.0,
          openingWidthMeters: 5.20,
          openingHeightMeters: 1.50,
          hasCustomWorkshopOverrides: true,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: PjovimoZiniarastisScreen(
            estimate: estimate,
            persistChanges: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify compact "Tarpai ir sujungimas" controls & live formula readout + diagonal
      expect(find.text('Tarpai ir sujungimas'), findsOneWidget);
      expect(find.text('Varčia: 2565 mm · Prof.: 50 mm'), findsOneWidget);
      expect(find.text('Varčios įstrižainė (90° patikrai): 2971,4 mm'), findsOneWidget);
      expect(find.text('Dvivėriai'), findsOneWidget);
      expect(find.text('Varteliai'), findsOneWidget);
      expect(find.text('Stumdomi'), findsOneWidget);
      expect(find.text('90°'), findsOneWidget);
      expect(find.text('45°'), findsOneWidget);
      expect(find.text('Vyriai: 25 mm'), findsOneWidget);
      expect(find.text('Vidurys: 20 mm'), findsOneWidget);

      // Switch to Pjovimo schema tab -> verify 3-decimal labels at 90°
      await tester.tap(find.text('Pjovimo schema'));
      await tester.pumpAndSettle();

      expect(find.text('2,465 m (Rėmo apačia)'), findsWidgets);
      await tester.drag(find.byType(Scrollable).last, const Offset(0, -180));
      await tester.pumpAndSettle();
      expect(find.text('1,500 m (Rėmo šonas)'), findsWidgets);

      await tester.scrollUntilVisible(
        find.text('Juosta 40x4'),
        180,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.drag(find.byType(Scrollable).last, const Offset(0, -220));
      await tester.pumpAndSettle();
      expect(find.text('2,465 m (Skersinė juosta)'), findsWidgets);

      // Tap 45° -> Rėmo apačia recalculates live to 2,565 m, Skersinė juosta stays 2,465 m!
      await tester.tap(find.text('45°'));
      await tester.pumpAndSettle();

      expect(find.text('2,465 m (Skersinė juosta)'), findsWidgets);
      await tester.scrollUntilVisible(
        find.text('50x50x2 vamzdis'),
        -180,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.drag(find.byType(Scrollable).last, const Offset(0, 220));
      await tester.pumpAndSettle();
      expect(find.text('2,565 m (Rėmo apačia)'), findsWidgets);
    },
  );

  test(
    'WorkshopCalculators compute exact bar spacing, diagonal, and circular arch roll lengths',
    () {
      // 1. Strypų tarpų skaičiuoklė
      final bars = WorkshopCalculators.calculateBarSpacing(
        innerFrameWidthMm: 1000.0,
        barThicknessMm: 12.0,
        desiredGapMm: 100.0,
      )!;
      expect(bars.barCount, 8);
      expect(bars.spaceCount, 9);
      expect(bars.exactGapMm, closeTo(100.444, 0.01));
      expect(bars.centerToCenterMm, closeTo(112.444, 0.01));
      expect(
        bars.barCount * bars.barThicknessMm + bars.spaceCount * bars.exactGapMm,
        closeTo(1000.0, 0.001),
      );

      // 2. Įstrižainės skaičiuoklė: sqrt(2565^2 + 1500^2) = 2971.401 mm
      final diag = WorkshopCalculators.calculateDiagonal(
        widthMm: 2565.0,
        heightMm: 1500.0,
      )!;
      expect(diag.diagonalMm, closeTo(2971.401, 0.05));

      // 3. Arkos ilgio skaičiuoklė (semicircle c=2000, h=1000 -> R=1000, L=pi*1000)
      final semi = WorkshopCalculators.calculateArchRoll(
        chordMm: 2000.0,
        riseMm: 1000.0,
        bendAllowanceMm: 100.0,
      )!;
      expect(semi.radiusMm, closeTo(1000.0, 0.01));
      expect(semi.netArcLengthMm, closeTo(3141.59, 0.1));
      expect(semi.fullCutLengthMm, closeTo(3241.59, 0.1));

      // Standard gate arch (c=2465, h=250, allowance=100)
      final gateArch = WorkshopCalculators.calculateArchRoll(
        chordMm: 2465.0,
        riseMm: 250.0,
        bendAllowanceMm: 100.0,
      )!;
      expect(gateArch.radiusMm, closeTo(3163.11, 0.5));
      expect(gateArch.netArcLengthMm, greaterThan(2530.0));
      expect(
        gateArch.fullCutLengthMm,
        closeTo(gateArch.netArcLengthMm + 100.0, 0.01),
      );
    },
  );

  test(
    'Welding consumables default to 5% of metal cost, toggle cleanly on Estimate, and fold into manufacturing in PDF',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();

      // 1. SettingsService defaults & persistence
      final defaults = await SettingsService.loadAllSettings();
      expect(defaults.defaultWeldingCostMode, WeldingCostMode.percentOfMetal);
      expect(defaults.defaultWeldingPercent, 5.0);

      await SettingsService.saveAllSettings(
        defaults.copyWith(
          defaultWeldingCostMode: WeldingCostMode.fixedEur,
          defaultWeldingFixedEur: 35.0,
        ),
      );
      final saved = await SettingsService.loadAllSettings();
      expect(saved.defaultWeldingCostMode, WeldingCostMode.fixedEur);
      expect(saved.defaultWeldingFixedEur, 35.0);

      // 2. Estimate % of metal cost math + toggle OFF
      final est = Estimate(
        id: 'est_weld_1',
        title: 'Dvivėriai vartai 4.0 x 1.8 m',
        createdAt: DateTime(2026, 12, 16),
        updatedAt: DateTime(2026, 12, 16),
        wastePercent: 10.0,
        weldingConsumablesEnabled: true,
        weldingCostMode: WeldingCostMode.percentOfMetal,
        weldingPercent: 5.0,
        laborCost: 300.0,
        metals: const [
          EstimateMetalLine(
            id: 'l1',
            metalId: 'pipe_50x50x2',
            metalName: '50x50x2 vamzdis',
            weightPerUnit: 2.93,
            pricePerUnit: 10.0,
            unit: QuantityUnit.meters,
            quantity: 20.0, // base = 200 €, +10% waste = 220 €
          ),
        ],
      );
      expect(est.totalMetalCostEur, closeTo(220.0, 0.01));
      // 5% of 220 € = 11.00 €
      expect(est.effectiveWeldingConsumablesCostEur, closeTo(11.0, 0.01));
      expect(est.finalTotalEur, closeTo(220.0 + 11.0 + 300.0, 0.01));
      expect(est.clientManufacturingAndLaborCostEur, closeTo(311.0, 0.01));

      // Disabled -> 0 €
      final estDisabled = est.copyWith(weldingConsumablesEnabled: false);
      expect(estDisabled.effectiveWeldingConsumablesCostEur, 0.0);
      expect(estDisabled.finalTotalEur, closeTo(220.0 + 300.0, 0.01));

      // JSON round-trip preserves mode, percent, and enabled flag
      final restored = Estimate.fromJson(est.toJson());
      expect(restored.weldingConsumablesEnabled, isTrue);
      expect(restored.weldingCostMode, WeldingCostMode.percentOfMetal);
      expect(restored.weldingPercent, 5.0);
      expect(restored.effectiveWeldingConsumablesCostEur, closeTo(11.0, 0.01));

      // 3. PDF extras NEVER show welding consumables as a separate line (folded into manufacturing/labor)
      final extras = PdfProposalService.buildDetailedExtrasList(est);
      expect(
        extras.any(
          (line) =>
              line.toLowerCase().contains('suvirin') ||
              line.toLowerCase().contains('disk') ||
              line.toLowerCase().contains('viel'),
        ),
        isFalse,
      );
      expect(extras, contains('Kalvystės ir gamybos darbai'));

      final pdfBytes = await PdfProposalService.generateProposalPdf(
        estimate: est,
        settings: const AiSettings(businessName: 'Kalvystės dirbtuvės'),
        options: const PdfProposalOptions(
          detailLevel: PdfDetailLevel.detailedMaterials,
          includeAiPhoto: false,
          includeBlueprint: false,
        ),
      );
      expect(pdfBytes.length, greaterThan(1000));
    },
  );

  testWidgets(
    'Įrankiai screen opens from top AppBar, computes all 3 calculators, adds rolled arch to cutting plan, and SamataEditor toggles welding consumables',
    (WidgetTester tester) async {
      await MetalsStore.instance.ensureLoaded();

      await tester.pumpWidget(
        const KalvioSamataApp(enableAutoUpdateCheck: false),
      );
      await tester.pumpAndSettle();

      // 1. Open "Įrankiai" right from top AppBar
      expect(find.text('Įrankiai'), findsWidgets);
      await tester.tap(find.text('Įrankiai').first);
      await tester.pumpAndSettle();

      expect(find.byType(IrankiaiScreen), findsOneWidget);
      expect(find.text('Dirbtuvių įrankiai'), findsOneWidget);
      expect(find.text('Strypų tarpai'), findsOneWidget);
      expect(find.text('Įstrižainė'), findsOneWidget);
      expect(find.text('Arkos ilgis'), findsOneWidget);

      // Default bar spacing (2465 mm inner, 12 mm bar, 100 mm gap -> 21 bars, 100,6 mm gap)
      expect(find.text('100,6 mm'), findsOneWidget);
      expect(find.text('21 vnt.'), findsOneWidget);

      // Switch to Įstrižainė tab (2565 × 1500 mm -> 2971,4 mm)
      await tester.tap(find.text('Įstrižainė'));
      await tester.pumpAndSettle();
      expect(find.text('2971,4 mm'), findsOneWidget);

      // Switch to Arkos ilgis tab -> add rolled arch to Pjovimo žiniaraštis
      await tester.tap(find.text('Arkos ilgis'));
      await tester.pumpAndSettle();
      expect(find.text('Pilnas pjovimo ilgis su atsarga'), findsOneWidget);

      final addArchBtn = find.text('Pridėti arkos vamzdį į Pjovimo žiniaraštį');
      final archTabScroll = find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      );
      await tester.scrollUntilVisible(
        addArchBtn,
        180,
        scrollable: archTabScroll,
      );
      await tester.ensureVisible(addArchBtn);
      await tester.pumpAndSettle();
      await tester.tap(addArchBtn);
      await tester.pumpAndSettle();

      expect(
        find.text('Pridėti arkos vamzdį į Pjovimo žiniaraštį'),
        findsWidgets,
      );
      await tester.tap(find.text('Įkelti į Pjovimo žiniaraštį'));
      await tester.pumpAndSettle();

      // Opens Pjovimo žiniaraštis with the rolled arch cut!
      expect(find.text('Pjovimo žiniaraštis'), findsOneWidget);
      expect(find.text('Atkarpos (1)'), findsOneWidget);

      // 2. Verify automatic leaf diagonal in Pjovimo žiniaraštis + welding toggle in SamataEditor
      await tester.pumpWidget(
        MaterialApp(
          home: SamataEditorScreen(
            initialEstimate: Estimate(
              id: 'est_weld_ui',
              title: 'Vartai 5.2 x 1.5 m',
              createdAt: DateTime(2026, 12, 16),
              updatedAt: DateTime(2026, 12, 16),
              weldingConsumablesEnabled: true,
              weldingCostMode: WeldingCostMode.percentOfMetal,
              weldingPercent: 5.0,
              metals: const [
                EstimateMetalLine(
                  id: 'm1',
                  metalId: 'pipe_50x50x2',
                  metalName: '50x50x2 vamzdis',
                  weightPerUnit: 2.93,
                  pricePerUnit: 10.0,
                  unit: QuantityUnit.meters,
                  quantity: 10.0,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Suvirinimo sąnaudos (diskai, viela, dujos)'),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.text('Suvirinimo sąnaudos (diskai, viela, dujos)'),
        findsOneWidget,
      );
      expect(
        find.text('5,50 € · PDF faile įskaičiuojama į gamybą'),
        findsOneWidget,
      );
      expect(find.text('115,50 €'), findsOneWidget);
    },
  );

  test(
    'OffcutsStore persists offcuts and CuttingOptimizer prioritizes warehouse offcuts before new 6m bars',
    () async {
      await MetalsStore.instance.ensureLoaded();
      final store = MetalsStore.instance;
      final offcuts = OffcutsStore.instance;

      final o1 = await offcuts.addOffcut(
        metalId: 'pipe_50x50x2',
        metalName: '50x50x2 vamzdis',
        lengthMeters: 1.60,
        quantity: 1,
      );
      final o2 = await offcuts.addOffcut(
        metalId: 'pipe_50x50x2',
        metalName: '50x50x2 vamzdis',
        lengthMeters: 2.60,
        quantity: 1,
      );
      expect(offcuts.totalPieces, 2);

      // Reload from SharedPreferences to verify local persistence
      await offcuts.reload();
      expect(offcuts.items.length, 2);
      expect(offcuts.totalMeters, closeTo(4.20, 0.01));

      final estimate = Estimate(
        id: 'est_offcut_opt',
        title: 'Dvivėriai vartai',
        createdAt: DateTime(2026, 12, 16),
        updatedAt: DateTime(2026, 12, 16),
        metals: const [
          EstimateMetalLine(
            id: 'm1',
            metalId: 'pipe_50x50x2',
            metalName: '50x50x2 vamzdis',
            weightPerUnit: 2.93,
            pricePerUnit: 3.81,
            unit: QuantityUnit.meters,
            quantity: 7.93,
          ),
        ],
        cutParts: const [
          CutPartSpec(
            id: 'c1',
            metalId: 'pipe_50x50x2',
            metalName: '50x50x2 vamzdis',
            lengthMeters: 2.465,
            quantity: 2,
            label: 'Rėmo apačia',
            category: CutPartCategory.frame,
          ),
          CutPartSpec(
            id: 'c2',
            metalId: 'pipe_50x50x2',
            metalName: '50x50x2 vamzdis',
            lengthMeters: 1.500,
            quantity: 2,
            label: 'Rėmo šonas',
            category: CutPartCategory.frame,
          ),
        ],
      );

      // Without warehouse offcuts: needs 2 new 6 m bars
      final planNoOffcuts = CuttingOptimizer.optimize(
        estimate: estimate,
        store: store,
        stockLengthMeters: 6.0,
        kerfMm: 3.0,
        useWarehouseOffcuts: false,
      );
      final profNo = planNoOffcuts.profiles.first;
      expect(profNo.barsToBuy, 2);
      expect(profNo.warehouseOffcutsUsed, 0);

      // With warehouse offcuts: fits 2.465 m into 2.60 m offcut and 1.500 m into 1.60 m offcut,
      // leaving only 1 new 6 m bar to buy (half the purchase cost!)
      final planWithOffcuts = CuttingOptimizer.optimize(
        estimate: estimate,
        store: store,
        stockLengthMeters: 6.0,
        kerfMm: 3.0,
        useWarehouseOffcuts: true,
        warehouseOffcuts: offcuts.items,
      );
      final profWith = planWithOffcuts.profiles.first;
      expect(profWith.warehouseOffcutsUsed, 2);
      expect(profWith.barsToBuy, 1);
      expect(planWithOffcuts.totalWarehouseOffcutsUsed, 2);
      expect(planWithOffcuts.totalBarsToBuy, 1);
      expect(
        profWith.totalPurchaseCostEur,
        closeTo(profNo.totalPurchaseCostEur / 2.0, 0.05),
      );
      expect(
        profWith.bars.where((b) => b.isWarehouseOffcut).map((b) => b.sourceOffcutId).toSet(),
        {o1.id, o2.id},
      );

      // Write off one used offcut -> only 1 remains
      await offcuts.decrementOrRemove(o1.id);
      expect(offcuts.totalPieces, 1);
      expect(offcuts.items.single.id, o2.id);

      // Unused OffcutItem JSON round-trip check
      final rt = OffcutItem.fromJson(o2.toJson());
      expect(rt.metalId, 'pipe_50x50x2');
      expect(rt.lengthMeters, closeTo(2.60, 0.001));
    },
  );

  testWidgets(
    'Atraižų sandėliukas tab manages offcuts, Pjovimo schema saves >=0.50m remainders, reuses warehouse offcuts, and writes them off on check',
    (WidgetTester tester) async {
      await MetalsStore.instance.ensureLoaded();
      await OffcutsStore.instance.ensureLoaded();

      // 1. Add a 1.60 m offcut manually in Metalai -> Atraižos tab
      await tester.pumpWidget(
        const KalvioSamataApp(enableAutoUpdateCheck: false),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Metalai'),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Atraižos'));
      await tester.pumpAndSettle();
      expect(find.text('Atraižų sandėliukas'), findsOneWidget);

      await tester.tap(find.text('+ Pridėti atraižą'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'Ilgis (m)'),
        '1,60',
      );
      await tester.tap(find.text('Išsaugoti atraižą'));
      await tester.pumpAndSettle();

      expect(find.text('1,60 m (1600 mm) · 1 vnt.'), findsOneWidget);

      // 2. Open PjovimoZiniarastisScreen on a 50x50x2 estimate with a >=0.50 m remainder
      final estimate = Estimate(
        id: 'est_warehouse_ui',
        title: 'Varteliai',
        createdAt: DateTime(2026, 12, 16),
        updatedAt: DateTime(2026, 12, 16),
        metals: const [
          EstimateMetalLine(
            id: 'm1',
            metalId: 'pipe_50x50x2',
            metalName: '50x50x2 vamzdis',
            weightPerUnit: 2.93,
            pricePerUnit: 3.81,
            unit: QuantityUnit.meters,
            quantity: 3.5,
          ),
        ],
        cutParts: const [
          CutPartSpec(
            id: 'c1',
            metalId: 'pipe_50x50x2',
            metalName: '50x50x2 vamzdis',
            lengthMeters: 2.0,
            quantity: 1,
            label: 'Rėmo apačia',
            category: CutPartCategory.frame,
          ),
          CutPartSpec(
            id: 'c2',
            metalId: 'pipe_50x50x2',
            metalName: '50x50x2 vamzdis',
            lengthMeters: 1.5,
            quantity: 1,
            label: 'Rėmo šonas',
            category: CutPartCategory.frame,
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: PjovimoZiniarastisScreen(
            estimate: estimate,
            persistChanges: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to Pjovimo schema -> verify "+ Į sandėliuką" on >= 0.50 m remainder
      await tester.tap(find.text('Pjovimo schema'));
      await tester.pumpAndSettle();

      expect(find.text('+ Į sandėliuką'), findsOneWidget);
      await tester.tap(find.text('+ Į sandėliuką'));
      await tester.pumpAndSettle();

      expect(find.text('Išsaugota ✓'), findsOneWidget);
      expect(OffcutsStore.instance.totalPieces, 2);

      // Enable "Naudoti sandėlio atraižas" -> 1.60 m offcut is used for 1.50 m cut!
      await tester.tap(find.textContaining('Naudoti sandėlio atraižas'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Sandėlio atraiža (1,60 m)'),
        150,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Iš sandėliuko'), findsWidgets);
      expect(find.text('Sandėlio atraiža (1,60 m)'), findsOneWidget);

      // Check off the warehouse offcut -> prompts 1-tap write-off dialog
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();

      expect(find.text('Nurašyti atraižą iš sandėliuko?'), findsOneWidget);
      await tester.tap(find.text('Nurašyti iš sandėliuko'));
      await tester.pumpAndSettle();

      expect(OffcutsStore.instance.totalPieces, 1);
    },
  );

  test(
    'WorkshopCalculators compute stair railing slope, sliding gate geometry, horizontal slats, and neutral-axis ring blanks',
    () {
      // 1. Laiptų turėklų skaičiuoklė (H=2040, L=3000 -> 34.2°, 3627.9 mm, post cut 55.8°)
      final stair = WorkshopCalculators.calculateStairRailing(
        totalRiseMm: 2040.0,
        totalRunMm: 3000.0,
      )!;
      expect(stair.slopeAngleDeg, closeTo(34.22, 0.05));
      expect(stair.handrailLengthMm, closeTo(3627.89, 0.1));
      expect(stair.verticalPostCutAngleDeg, closeTo(55.78, 0.05));

      // 2. Stumdomų (gembinių) vartų geometrija (4500 mm, 35%, 1500 mm)
      final sg = WorkshopCalculators.calculateSlidingGateGeometry(
        openingWidthMm: 4500.0,
        tailPercent: 35.0,
        gateHeightMm: 1500.0,
      )!;
      expect(sg.tailLengthMm, closeTo(1575.0, 0.01));
      expect(sg.totalRailLengthMm, closeTo(6075.0, 0.01));
      expect(sg.recommendedRollerSpacingMm, closeTo(1275.0, 0.01));
      expect(sg.tailDiagonalLengthMm, closeTo(2175.0, 0.05));
      expect(
        sg.diagonalBottomAngleDeg + sg.diagonalTopAngleDeg,
        closeTo(90.0, 0.01),
      );

      // 3. Horizontalių profilių (žaliuzių) užpildas (1400 × 2465 mm, 80 mm profilis, ~15 mm tarpelis)
      final slats = WorkshopCalculators.calculateHorizontalSlats(
        innerFrameHeightMm: 1400.0,
        innerFrameWidthMm: 2465.0,
        slatWidthMm: 80.0,
        desiredGapMm: 15.0,
      )!;
      expect(slats.slatCount, 15);
      expect(slats.exactGapMm, closeTo(12.5, 0.05));
      expect(slats.totalLinearMeters, closeTo(36.975, 0.01));
      expect(
        slats.slatCount * slats.slatWidthMm + slats.spaceCount * slats.exactGapMm,
        closeTo(1400.0, 0.001),
      );

      // 4. Žiedų ir lankstomų ruošinių ilgis (neutrali linija)
      final outerRing = WorkshopCalculators.calculateRingBlank(
        diameterMm: 150.0,
        diameterMode: RingDiameterMode.outer,
        materialThicknessMm: 12.0,
      )!;
      expect(outerRing.neutralDiameterMm, closeTo(138.0, 0.01));
      expect(outerRing.cutLengthMm, closeTo(3.14159265 * 138.0, 0.05));

      final innerRing = WorkshopCalculators.calculateRingBlank(
        diameterMm: 150.0,
        diameterMode: RingDiameterMode.inner,
        materialThicknessMm: 12.0,
      )!;
      expect(innerRing.neutralDiameterMm, closeTo(162.0, 0.01));
      expect(innerRing.cutLengthMm, closeTo(3.14159265 * 162.0, 0.05));

      // Invalid outer diameter <= thickness returns null
      expect(
        WorkshopCalculators.calculateRingBlank(
          diameterMm: 10.0,
          diameterMode: RingDiameterMode.outer,
          materialThicknessMm: 12.0,
        ),
        isNull,
      );
    },
  );

  testWidgets(
    'IrankiaiScreen displays all 4 new calculators (Laiptai, Stumdomi, Žaliuzės, Žiedai) and exports cuts to Pjovimo žiniaraštis',
    (WidgetTester tester) async {
      await MetalsStore.instance.ensureLoaded();

      // Open directly on Laiptų turėklai (tab index 3)
      await tester.pumpWidget(
        const MaterialApp(
          home: IrankiaiScreen(initialTabIndex: 3),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Laiptų turėklai
      expect(find.text('34,2°'), findsOneWidget);
      expect(find.text('55,8°'), findsOneWidget);
      expect(
        find.text('Pridėti porankį į Pjovimo žiniaraštį'),
        findsOneWidget,
      );

      // 2. Stumdomi vartai (tab index 4)
      await tester.tap(find.text('Stumdomi vartai'));
      await tester.pumpAndSettle();
      expect(find.text('6075 mm (6,075 m)'), findsOneWidget);
      expect(find.text('1575 mm'), findsOneWidget);
      expect(find.text('1275 mm'), findsOneWidget);
      final verticalListScroll = find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      );
      await tester.scrollUntilVisible(
        find.text('Pridėti detales į Pjovimo žiniaraštį'),
        160,
        scrollable: verticalListScroll,
      );
      expect(
        find.text('Pridėti detales į Pjovimo žiniaraštį'),
        findsOneWidget,
      );

      // 3. Žaliuzės / lentos (tab index 5)
      await tester.tap(find.text('Žaliuzės / lentos'));
      await tester.pumpAndSettle();
      expect(find.text('12,5 mm'), findsOneWidget);
      expect(find.text('15 vnt.'), findsOneWidget);
      expect(find.text('36,98 m'), findsOneWidget);

      // 4. Žiedai / ruošiniai (tab index 6) -> test Išorinis D vs Vidinis D toggle + export!
      await tester.drag(find.byType(TabBar), const Offset(-260, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Žiedai / ruošiniai'));
      await tester.pumpAndSettle();

      // Default: Outer D=150, S=12 -> pi * 138 = 433,5 mm
      expect(find.text('433,5 mm'), findsOneWidget);

      // Switch to Vidinis D -> pi * 162 = 508,9 mm
      await tester.tap(find.text('Vidinis D'));
      await tester.pumpAndSettle();
      expect(find.text('508,9 mm'), findsOneWidget);

      // Export ring blank to Pjovimo žiniaraštis
      final addRingBtn = find.text('Pridėti į Pjovimo žiniaraštį');
      await tester.scrollUntilVisible(
        addRingBtn,
        160,
        scrollable: verticalListScroll,
      );
      await tester.drag(verticalListScroll, const Offset(0, -120));
      await tester.pumpAndSettle();
      await tester.tap(addRingBtn);
      await tester.pumpAndSettle();

      expect(
        find.text('Pridėti žiedo ruošinį į Pjovimo žiniaraštį'),
        findsOneWidget,
      );
      await tester.tap(find.text('Įkelti į Pjovimo žiniaraštį'));
      await tester.pumpAndSettle();

      expect(find.text('Pjovimo žiniaraštis'), findsOneWidget);
      expect(find.text('Atkarpos (1)'), findsOneWidget);
    },
  );

  test(
    'HardwareKitsStore provides 3 default templates and persists custom/edited kits locally',
    () async {
      final store = HardwareKitsStore.instance;
      await store.ensureLoaded();

      expect(store.kits.length, 3);
      expect(store.kits[0].name, 'Dvivėrių vartų komplektas');
      expect(store.kits[0].items.length, 4);
      expect(store.kits[1].name, 'Vartelių komplektas');
      expect(store.kits[1].items.length, 3);
      expect(store.kits[2].name, 'Stumdomų vartų komplektas (400 kg)');
      expect(store.kits[2].items.length, 5);

      // Default double gate kit total: 4*9 + 1*48 + 1*14 + 1*16 = 114.0 €
      expect(store.kits[0].totalPriceEur, closeTo(114.0, 0.01));

      // Create custom kit & verify SharedPreferences persistence
      const custom = HardwareKit(
        id: 'kit_custom_balcony',
        name: 'Balkono tvirtinimo komplektas',
        items: [
          HardwareKitItem(
            id: 'cb1',
            name: 'Ankeriai M12',
            quantity: 8,
            unitLabel: 'vnt.',
            unitPriceEur: 2.50,
            weightPerUnitKg: 0.15,
          ),
        ],
      );
      await store.upsertKit(custom);
      await store.reload();
      expect(store.kits.length, 4);
      expect(
        store.kits.any((k) => k.id == 'kit_custom_balcony' && k.totalPriceEur == 20.0),
        isTrue,
      );

      // Delete custom kit
      await store.deleteKit('kit_custom_balcony');
      await store.reload();
      expect(store.kits.length, 3);
    },
  );

  testWidgets(
    'Metalai Komplektai tab manages hardware kits and Sąmata loads full kit in 1 tap',
    (WidgetTester tester) async {
      await MetalsStore.instance.ensureLoaded();
      await HardwareKitsStore.instance.ensureLoaded();

      // 1. Verify 3 templates in Metalai -> Komplektai tab
      await tester.pumpWidget(
        const KalvioSamataApp(enableAutoUpdateCheck: false),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Metalai'),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Komplektai'));
      await tester.pumpAndSettle();

      expect(find.text('Furnitūros komplektai'), findsOneWidget);
      expect(find.text('+ Naujas komplektas'), findsOneWidget);
      expect(find.text('Dvivėrių vartų komplektas'), findsOneWidget);

      // 2. Load a full hardware kit in 1 tap inside SamataEditorScreen
      await tester.pumpWidget(
        const MaterialApp(
          home: SamataEditorScreen(),
        ),
      );
      await tester.pumpAndSettle();

      final kitBtn = find.text('+ Furnitūros komplektas');
      final editorScroll = find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      );
      await tester.drag(editorScroll, const Offset(0, -260));
      await tester.pumpAndSettle();

      await tester.tap(kitBtn);
      await tester.pumpAndSettle();

      expect(find.text('Pasirinkite furnitūros komplektą'), findsOneWidget);
      expect(find.text('Vartelių komplektas'), findsOneWidget);

      // Tap "Vartelių komplektas" (2*9 + 48 + 12 = 78.00 €)
      await tester.tap(find.text('Vartelių komplektas'));
      await tester.pumpAndSettle();

      expect(find.text('Reguliuojami vyriai'), findsOneWidget);
      expect(find.text('Spyna su rankena ir cilindru'), findsOneWidget);
      expect(find.text('Atsakomoji spynos dalis'), findsOneWidget);
    },
  );

  test(
    'Strict 1:1 B&W 2D CAD prompt enforces black-on-white tracing and PDF builds cleanly without split-frame errors',
    () async {
      final prompt = Blueprint1To1Service.buildCadBlueprintPrompt(
        widthMeters: 4.0,
        heightMeters: 1.5,
      );
      expect(prompt, contains('#000000'));
      expect(prompt, contains('#FFFFFF'));
      expect(prompt, contains('1:1'));
      expect(prompt, contains('lower gate panel'));
      expect(prompt, contains('S-scroll'));
      expect(prompt, contains('C-scroll'));
      expect(prompt, contains('spearhead'));
      expect(prompt, contains('4000 mm'));
      expect(prompt, contains('1500 mm'));

      // Verify PDF proposal with BOTH visualization JPEG and full-width horizontal B&W 2D CAD PNG
      final visImg = img.Image(width: 400, height: 260);
      img.fill(visImg, color: img.ColorRgb8(200, 210, 220));
      final visBytes = Uint8List.fromList(img.encodeJpg(visImg, quality: 80));

      final cadImg = img.Image(width: 600, height: 240);
      img.fill(cadImg, color: img.ColorRgb8(255, 255, 255));
      for (int x = 20; x < 580; x++) {
        cadImg.setPixelRgb(x, 40, 10, 10, 10);
        cadImg.setPixelRgb(x, 200, 10, 10, 10);
      }
      final cadBytes = Uint8List.fromList(img.encodePng(cadImg));

      final now = DateTime(2026, 12, 16);
      final estimate = Estimate(
        id: 'est_cad_pdf',
        title: 'Dvivėriai vartai 4.0 x 1.5 m',
        createdAt: now,
        updatedAt: now,
        metals: const [
          EstimateMetalLine(
            id: 'l1',
            metalId: 'pipe_60x40x2',
            metalName: '60x40x2 vamzdis',
            metalUnit: MetalUnit.meter,
            weightPerUnit: 2.93,
            pricePerUnit: 3.81,
            unit: QuantityUnit.meters,
            quantity: 14.0,
          ),
        ],
        laborCost: 650.0,
      );

      final pdfBytes = await PdfProposalService.generateProposalPdf(
        estimate: estimate,
        settings: const AiSettings(
          businessName: 'Kalvystės dirbtuvės',
          businessPhone: '+370 600 12345',
        ),
        options: PdfProposalOptions(
          clientName: 'Jonas Jonaitis',
          includeVat: false,
          detailLevel: PdfDetailLevel.summaryOnly,
          includeAiPhoto: true,
          includeBlueprint: true,
          includePricing: true,
          aiPhotoBytes: visBytes,
          blueprintBytes: cadBytes,
          issueDate: now,
        ),
      );

      expect(pdfBytes.length, greaterThan(4000));
      expect(String.fromCharCodes(pdfBytes.take(4)), '%PDF');
    },
  );

  testWidgets(
    'Design2DHandoff transfers 1:1 B&W 2D CAD drawing directly into Dizainas tab',
    (WidgetTester tester) async {
      final cadImg = img.Image(width: 200, height: 90);
      img.fill(cadImg, color: img.ColorRgb8(255, 255, 255));
      final cadBytes = Uint8List.fromList(img.encodePng(cadImg));

      await tester.pumpWidget(
        const KalvioSamataApp(enableAutoUpdateCheck: false),
      );
      await tester.pumpAndSettle();

      Design2DHandoff.sendToDizainas(
        Design2DTransferPayload(
          config: const DesignConfig(
            template: DesignTemplate.doubleGate,
            widthMeters: 4.0,
            heightMeters: 1.5,
          ),
          ornaments: const [],
          tracingImageBytes: cadBytes,
          viewMode: DesignCanvasViewMode.blueprint,
          sourceLabel: 'Dvivėriai vartai',
          isCadBlueprint: true,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('2D CAD brėžinys · Dvivėriai vartai'), findsOneWidget);
      expect(find.textContaining('4000 × 1500 mm'), findsOneWidget);
      expect(find.text('2D redaktorius'), findsOneWidget);

      // Toggle back to 2D editor and verify quick return chip
      await tester.tap(find.text('2D redaktorius'));
      await tester.pumpAndSettle();
      expect(find.text('2D CAD brėžinys'), findsOneWidget);
    },
  );

  test(
    'WorkshopCalculators compute S-curve double-bend arch and exact variable vertical bars under simple & S arches',
    () {
      // 1. S-curve arch exact quarter-circle check: W=1000, H=1000 -> R_S=500, L_net=500*pi
      final quarterS = WorkshopCalculators.calculateArchRoll(
        chordMm: 1000.0,
        riseMm: 1000.0,
        bendAllowanceMm: 100.0,
        archType: ArchType.sCurve,
      )!;
      expect(quarterS.archType, ArchType.sCurve);
      expect(quarterS.radiusMm, closeTo(500.0, 0.01));
      expect(quarterS.netArcLengthMm, closeTo(1570.796, 0.2));
      expect(quarterS.fullCutLengthMm, closeTo(1670.796, 0.2));
      expect(quarterS.inflectionPointXmm, closeTo(500.0, 0.01));
      expect(quarterS.rollerFlipMarkMm, closeTo(quarterS.fullCutLengthMm / 2, 0.01));

      // 2. Realistic double-leaf gate S-arch: W=2465, H=250 -> R_S=(2465^2+250^2)/(4*250)=6138.725
      final gateS = WorkshopCalculators.calculateArchRoll(
        chordMm: 2465.0,
        riseMm: 250.0,
        bendAllowanceMm: 100.0,
        archType: ArchType.sCurve,
      )!;
      expect(gateS.radiusMm, closeTo(6138.725, 0.2));
      expect(gateS.netArcLengthMm, greaterThan(2465.0));
      expect(gateS.inflectionPointXmm, closeTo(1232.5, 0.01));

      // 3. Vertical bars under SIMPLE arch: symmetric left-to-right, tallest in center
      final simpleBars = WorkshopCalculators.calculateArchVerticalBars(
        archType: ArchType.simple,
        innerWidthMm: 2000.0,
        archRiseMm: 200.0,
        barThicknessMm: 12.0,
        desiredGapMm: 110.0,
        baseBarHeightMm: 1100.0,
        trimAllowanceMm: 5.0,
        leafCount: 2,
      )!;
      expect(simpleBars.barsPerLeaf, simpleBars.bars.length);
      expect(simpleBars.totalBarCount, simpleBars.barsPerLeaf * 2);
      expect(
        simpleBars.barsPerLeaf * 12.0 +
            (simpleBars.barsPerLeaf + 1) * simpleBars.exactGapMm,
        closeTo(2000.0, 0.01),
      );
      expect(
        simpleBars.bars.first.cutLengthMm,
        closeTo(simpleBars.bars.last.cutLengthMm, 0.01),
      );
      final midBar = simpleBars.bars[simpleBars.bars.length ~/ 2];
      expect(midBar.cutLengthMm, greaterThan(simpleBars.bars.first.cutLengthMm));
      expect(midBar.cutLengthMm, lessThanOrEqualTo(1100.0 + 200.0 + 5.0 + 0.01));

      // 4. Vertical bars under S-CURVE arch: strictly monotonically rising from hinge to center
      final sBars = WorkshopCalculators.calculateArchVerticalBars(
        archType: ArchType.sCurve,
        innerWidthMm: 2000.0,
        archRiseMm: 300.0,
        barThicknessMm: 12.0,
        desiredGapMm: 110.0,
        baseBarHeightMm: 1000.0,
        trimAllowanceMm: 0.0,
        leafCount: 2,
      )!;
      for (int i = 1; i < sBars.bars.length; i++) {
        expect(
          sBars.bars[i].cutLengthMm,
          greaterThan(sBars.bars[i - 1].cutLengthMm),
        );
      }
      expect(sBars.bars.first.cutLengthMm, greaterThan(1000.0));
      expect(sBars.bars.last.cutLengthMm, lessThan(1300.0));
      expect(sBars.bars.first.quantity, 2);

      // Single leaf (x1) check
      final singleLeafBars = WorkshopCalculators.calculateArchVerticalBars(
        archType: ArchType.sCurve,
        innerWidthMm: 2000.0,
        archRiseMm: 300.0,
        barThicknessMm: 12.0,
        desiredGapMm: 110.0,
        baseBarHeightMm: 1000.0,
        leafCount: 1,
      )!;
      expect(singleLeafBars.totalBarCount, singleLeafBars.barsPerLeaf);
      expect(singleLeafBars.bars.first.quantity, 1);
      expect(
        singleLeafBars.totalLinearMeters * 2,
        closeTo(sBars.totalLinearMeters, 0.01),
      );
    },
  );

  testWidgets(
    'IrankiaiScreen Arch tab toggles S-curve arch, calculates variable bars, and exports all bars to Pjovimo žiniaraštis',
    (WidgetTester tester) async {
      await MetalsStore.instance.ensureLoaded();

      await tester.pumpWidget(
        const MaterialApp(
          home: IrankiaiScreen(initialTabIndex: 2),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Toggle to S formos arka (dvigubo linkio)
      expect(find.text('Paprasta arka'), findsOneWidget);
      expect(find.text('S formos arka (dvigubo linkio)'), findsOneWidget);

      await tester.tap(find.text('S formos arka (dvigubo linkio)'));
      await tester.pumpAndSettle();

      expect(find.text('Lenkimo spindulys R_S (kiekvienai pusei)'), findsOneWidget);
      expect(find.text('Perėjimo (apvertimo) taškas (W / 2)'), findsOneWidget);

      // 2. Scroll to Vertikalūs strypai po arka & verify numbered list + export button
      final vScroll = find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      );
      final exportBarsBtn =
          find.text('Perkelti visus strypus į Pjovimo žiniaraštį');
      await tester.scrollUntilVisible(
        exportBarsBtn,
        240,
        scrollable: vScroll,
      );
      await tester.drag(vScroll, const Offset(0, -160));
      await tester.pumpAndSettle();

      expect(find.textContaining('#1:'), findsOneWidget);
      expect(find.textContaining('(2 vnt.)'), findsWidgets);

      // 3. Export all variable bars into Pjovimo žiniaraštis
      await tester.tap(exportBarsBtn);
      await tester.pumpAndSettle();

      expect(find.text('Pjovimo žiniaraštis'), findsOneWidget);
      expect(find.text('Atkarpos (19)'), findsOneWidget);
      await tester.tap(find.text('Pjovimo schema'));
      await tester.pumpAndSettle();
      expect(find.textContaining('(S-arka)'), findsWidgets);
    },
  );

  test(
    'ProjectTracking computes background timer, overhead modes, earnings tiers, tips, and persists locally',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();

      // 1. Settings defaults & persistence for "Uždarbio tikslas ir sąnaudos"
      final defaults = await SettingsService.loadAllSettings();
      expect(defaults.targetHourlyRateEur, 25.0);
      expect(defaults.defaultOverheadMode, OverheadMode.percentOfMetal);
      expect(defaults.defaultOverheadPercent, 7.0);
      expect(defaults.defaultOverheadPerHourEur, 2.50);

      await SettingsService.saveAllSettings(
        defaults.copyWith(
          targetHourlyRateEur: 30.0,
          defaultOverheadMode: OverheadMode.perProductionHour,
          defaultOverheadPerHourEur: 3.0,
        ),
      );
      final reloadedSettings = await SettingsService.loadAllSettings();
      expect(reloadedSettings.targetHourlyRateEur, 30.0);
      expect(
        reloadedSettings.defaultOverheadMode,
        OverheadMode.perProductionHour,
      );
      expect(reloadedSettings.defaultOverheadPerHourEur, 3.0);

      // 2. Auto-population from Estimate + pure metal cost separation
      final now = DateTime(2026, 12, 16, 8, 0);
      final estimate = Estimate(
        id: 'est_pvf_1',
        title: 'Dvivėriai vartai 4.0 x 1.8 m',
        createdAt: now,
        updatedAt: now,
        wastePercent: 10.0,
        paintPrimerCost: 50.0,
        laborCost: 500.0,
        metals: const [
          EstimateMetalLine(
            id: 'm1',
            metalId: 'pipe_60x40x2',
            metalName: '60x40x2 vamzdis',
            metalUnit: MetalUnit.meter,
            weightPerUnit: 2.93,
            pricePerUnit: 10.0,
            unit: QuantityUnit.meters,
            quantity: 30.0, // pure metal = 300 €
          ),
          EstimateMetalLine(
            id: 'm2',
            metalId: 'hw_lock',
            metalName: 'Spyna',
            metalUnit: MetalUnit.piece,
            weightPerUnit: 1.5,
            pricePerUnit: 50.0,
            unit: QuantityUnit.pieces,
            quantity: 1.0, // piece hardware = 50 €
          ),
        ],
      );

      final store = ProjectTrackingStore.instance;
      var rec = store.getOrCreateForEstimate(
        estimate,
        const AiSettings(), // defaults: 25 €/h, 7% pure metal, 2.50 €/h
      );
      expect(rec.pureMetalCostEur, closeTo(300.0, 0.01));
      expect(rec.plannedHours, closeTo(20.0, 0.01)); // 500 / 25 = 20 h
      expect(rec.overheadCostEur(now), closeTo(21.0, 0.01)); // 7% of 300 €

      // 3. Background timestamp timer survives app close / lock (3 hours elapsed)
      rec = rec.startTimer(now);
      expect(rec.status, ProjectStatus.inProgress);
      expect(rec.isTimerRunning, isTrue);

      final threeHoursLater = now.add(const Duration(hours: 3));
      expect(rec.productionHours(threeHoursLater), closeTo(3.0, 0.001));

      rec = rec.pauseTimer(threeHoursLater);
      expect(rec.isTimerRunning, isFalse);
      expect(rec.productionSeconds, 3 * 3600);

      // Add 7 more production hours (= 10 h prod) and 2 installation hours (= 12 h total)
      rec = rec
          .addSeconds(TimeBucket.production, 7 * 3600, threeHoursLater)
          .addSeconds(TimeBucket.installation, 2 * 3600, threeHoursLater);
      expect(rec.totalHours(threeHoursLater), closeTo(12.0, 0.001));

      // Switch overhead to €/val. gamybos -> 10 h * 2.50 = 25.00 € (NOT 12 h!)
      rec = rec.copyWith(overheadMode: OverheadMode.perProductionHour);
      expect(rec.overheadCostEur(threeHoursLater), closeTo(25.0, 0.01));

      // Profit = finalTotal (385 + 50 + 500 = 935) - (materials 435 + overhead 25) = 475 €
      // 475 / 12 h = 39.58 €/h >= 25 €/h -> EarningsTier.good
      expect(rec.netProfitEur(threeHoursLater), closeTo(475.0, 0.01));
      expect(rec.realHourlyRateEur(threeHoursLater), closeTo(39.583, 0.01));
      expect(rec.tier(threeHoursLater), EarningsTier.good);
      expect(rec.suggestedLaborIncreaseEur(threeHoursLater), 0.0);

      // Push hours to 22 h total + 35 € fuel -> profit 440 / 22 = 20.0 €/h (80% of 25 -> warning!)
      // Needed to hit 25 €/h at 22 h = 550 - 440 = 110 €
      rec = rec
          .addSeconds(TimeBucket.installation, 10 * 3600, threeHoursLater)
          .copyWith(fuelExtraCostEur: 35.0);
      expect(rec.realHourlyRateEur(threeHoursLater), closeTo(20.0, 0.05));
      expect(rec.tier(threeHoursLater), EarningsTier.warning);
      expect(rec.suggestedLaborIncreaseEur(threeHoursLater), closeTo(110.0, 0.5));

      // Persist & reload from SharedPreferences
      await store.upsert(rec);
      await store.reload();
      final persisted = store.getForEstimate('est_pvf_1');
      expect(persisted, isNotNull);
      expect(persisted!.productionSeconds, 10 * 3600);
      expect(persisted.installationSeconds, 12 * 3600);
      expect(persisted.overheadMode, OverheadMode.perProductionHour);
      expect(store.findActiveProject([estimate])?.estimate.id, 'est_pvf_1');
    },
  );

  testWidgets(
    'Planas vs. Faktas opens from Sąmata history, tracks time & overhead toggle, shows active bar and completed badge',
    (WidgetTester tester) async {
      final now = DateTime(2026, 12, 16, 10, 0);
      final estimate = Estimate(
        id: 'est_pvf_ui',
        title: 'Vartai 4.0 x 1.8 m',
        createdAt: now,
        updatedAt: now,
        wastePercent: 10.0,
        paintPrimerCost: 40.0,
        laborCost: 500.0,
        metals: const [
          EstimateMetalLine(
            id: 'm1',
            metalId: 'pipe_60x40x2',
            metalName: '60x40x2 vamzdis',
            metalUnit: MetalUnit.meter,
            weightPerUnit: 2.93,
            pricePerUnit: 10.0,
            unit: QuantityUnit.meters,
            quantity: 20.0,
          ),
        ],
      );
      await EstimateStorage().upsertEstimate(estimate);

      await tester.pumpWidget(
        const KalvioSamataApp(enableAutoUpdateCheck: false),
      );
      await tester.pumpAndSettle();

      // Bottom navigation must keep the exact 5 tabs (no extra tab added)
      expect(find.byType(NavigationDestination), findsNWidgets(5));

      // Scroll to saved card & tap "Planas vs. Faktas"
      final vScroll = find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      );
      final pvfBtn = find.text('Planas vs. Faktas');
      await tester.scrollUntilVisible(pvfBtn, 180, scrollable: vScroll);
      await tester.ensureVisible(pvfBtn);
      await tester.pumpAndSettle();
      await tester.tap(pvfBtn);
      await tester.pumpAndSettle();

      expect(find.byType(PlanasVsFaktasScreen), findsOneWidget);
      expect(find.text('LAIKO APSKAITA'), findsOneWidget);
      expect(find.text('Gamyba (dirbtuvėse)'), findsOneWidget);
      expect(find.text('Montavimas ir kelionė'), findsOneWidget);

      // Add +8 val. to Gamyba, switch to Montavimas, add +4 val. -> 67% / 33%
      await tester.tap(find.text('+8 val.'));
      await tester.pumpAndSettle();
      expect(find.text('8,0 val.'), findsOneWidget);

      await tester.tap(find.text('Montavimas ir kelionė'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('+4 val.'));
      await tester.pumpAndSettle();
      expect(find.text('4,0 val.'), findsOneWidget);

      // Scroll to Dirbtuvių sąnaudos & toggle % <-> €/val. gamybos
      final pvfScroll = find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      );
      final overheadToggle = find.byKey(const Key('overhead_mode_toggle'));
      await tester.scrollUntilVisible(
        overheadToggle,
        180,
        scrollable: pvfScroll,
      );
      await tester.ensureVisible(overheadToggle);
      await tester.pumpAndSettle();

      expect(find.text('% nuo metalo'), findsOneWidget);
      await tester.tap(overheadToggle);
      await tester.pumpAndSettle();
      expect(find.text('€/val. gamybos'), findsOneWidget);

      // Scroll to TIKRASIS UŽDARBIS card -> verify Gamyba 67% · Montavimas 33%
      final summaryHeading = find.text('TIKRASIS UŽDARBIS');
      await tester.scrollUntilVisible(
        summaryHeading,
        180,
        scrollable: pvfScroll,
      );
      await tester.pumpAndSettle();
      expect(find.text('Gamyba 67% · Montavimas 33%'), findsOneWidget);

      // Navigate back to Sąmata -> active project quick bar appears at the top!
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.drag(
        find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ),
        const Offset(0, 400),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('active_bar_timer_toggle')), findsOneWidget);

      // Tap active quick bar -> re-opens Planas vs. Faktas -> tap "Užbaigti projektą"
      await tester.tap(find.textContaining('Iš viso: 12,0 val.'));
      await tester.pumpAndSettle();

      final completeBtn = find.text('Užbaigti projektą');
      final pvfScroll2 = find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      );
      await tester.scrollUntilVisible(
        completeBtn,
        220,
        scrollable: pvfScroll2,
      );
      await tester.ensureVisible(completeBtn);
      await tester.pumpAndSettle();
      await tester.tap(completeBtn);
      await tester.pumpAndSettle();

      expect(find.text('Grąžinti į vykdomus'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('✓ Užbaigtas'),
        -240,
        scrollable: pvfScroll2,
      );
      expect(find.text('✓ Užbaigtas'), findsOneWidget);

      // Return to Sąmata -> quick bar gone, completed €/val. badge visible on card!
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('active_bar_timer_toggle')), findsNothing);
      expect(find.textContaining('€/val.'), findsWidgets);
    },
  );

  test(
    'SupabaseSyncService preserves local data on first login, merges two-way by updated_at, and handles offline mode',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();

      final backend = _FakeCloudSyncBackend();
      SupabaseSyncService.instance.setBackendForTest(backend);

      // 1. Create local data BEFORE signing in (offline-first)
      final t1 = DateTime.utc(2026, 12, 20, 10, 0);
      final localEst = Estimate(
        id: 'est_phone_1',
        title: 'Telefono vartai 4.0 x 1.8 m',
        createdAt: t1,
        updatedAt: t1,
        laborCost: 450.0,
        metals: const [
          EstimateMetalLine(
            id: 'm1',
            metalId: 'pipe_60x40x2',
            metalName: '60x40x2 vamzdis',
            metalUnit: MetalUnit.meter,
            weightPerUnit: 2.93,
            pricePerUnit: 4.0,
            unit: QuantityUnit.meters,
            quantity: 20.0,
          ),
        ],
      );
      await EstimateStorage().upsertEstimate(localEst);

      final localTracking = ProjectTracking(
        estimateId: 'est_phone_1',
        status: ProjectStatus.inProgress,
        productionSeconds: 7200,
        timerStartedAt: t1,
        updatedAt: t1,
        clientPriceEur: 538.0,
      );
      await ProjectTrackingStore.instance.upsert(localTracking);
      await MetalsStore.instance.setBasePricePerKg(1.55);

      // 2. First sign-in with Google -> local data MUST NOT be deleted; uploaded to cloud!
      await SupabaseSyncService.instance.signInWithGoogle();
      expect(SupabaseSyncService.instance.isSignedIn, isTrue);
      expect(
        SupabaseSyncService.instance.stateNotifier.value.status,
        CloudSyncStatus.synced,
      );
      expect(backend.estimates['est_phone_1']?.deleted, isFalse);
      expect(backend.tracking['est_phone_1']?.deleted, isFalse);
      expect(
        backend.workspaceDocs[SupabaseSyncService.docKeyMetals]
            ?.payload['basePricePerKg'],
        1.55,
      );

      // 3. Simulate Windows PC making newer edits & adding a new estimate
      final t2 = DateTime.now().toUtc().add(const Duration(minutes: 5));
      backend.estimates['est_phone_1'] = CloudEstimateRow(
        id: 'est_phone_1',
        payload: localEst
            .copyWith(title: 'Telefono vartai (PC redaguota)', updatedAt: t2)
            .toJson(),
        updatedAt: t2,
      );
      backend.estimates['est_pc_2'] = CloudEstimateRow(
        id: 'est_pc_2',
        payload: Estimate(
          id: 'est_pc_2',
          title: 'Kompiuterio balkonas 3.0 x 1.0 m',
          createdAt: t2,
          updatedAt: t2,
          metals: const [],
        ).toJson(),
        updatedAt: t2,
      );
      backend.workspaceDocs[SupabaseSyncService.docKeyMetals] =
          CloudWorkspaceDoc(
        docKey: SupabaseSyncService.docKeyMetals,
        payload: {
          ...MetalsStore.instance.exportForSync(),
          'basePricePerKg': 1.75,
        },
        updatedAt: t2,
      );

      final ok = await SupabaseSyncService.instance.syncNow();
      expect(ok, isTrue);

      final mergedEstimates = await EstimateStorage().loadEstimates();
      expect(mergedEstimates.length, 2);
      expect(
        mergedEstimates.firstWhere((e) => e.id == 'est_phone_1').title,
        'Telefono vartai (PC redaguota)',
      );
      expect(mergedEstimates.any((e) => e.id == 'est_pc_2'), isTrue);
      expect(MetalsStore.instance.basePricePerKg, 1.75);

      // 4. Simulate offline network error -> status becomes ○ Be interneto, local data untouched
      backend.throwOffline = true;
      final offlineOk = await SupabaseSyncService.instance.syncNow();
      expect(offlineOk, isFalse);
      expect(
        SupabaseSyncService.instance.stateNotifier.value.status,
        CloudSyncStatus.offline,
      );
      expect((await EstimateStorage().loadEstimates()).length, 2);
    },
  );

  testWidgets(
    'SettingsScreen Cloud Sync block signs in with Google, shows status & email, syncs, and signs out',
    (WidgetTester tester) async {
      final backend = _FakeCloudSyncBackend();
      SupabaseSyncService.instance.setBackendForTest(backend);

      await tester.pumpWidget(
        const KalvioSamataApp(enableAutoUpdateCheck: false),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Nustatymai').first);
      await tester.pumpAndSettle();

      // Signed out state at the very top of SettingsScreen
      expect(find.text('Sinchronizacija (Debesis)'), findsOneWidget);
      expect(find.text('Prisijungti su Google'), findsOneWidget);

      // Tap "Prisijungti su Google" -> displays email, ● Sinchronizuota, Sync Now, Sign Out
      await tester.tap(find.text('Prisijungti su Google'));
      await tester.pumpAndSettle();

      expect(find.text('kalvis@example.com'), findsOneWidget);
      expect(find.text('● Sinchronizuota'), findsOneWidget);
      expect(find.text('Sinchronizuoti dabar'), findsOneWidget);
      expect(find.text('Atsijungti'), findsOneWidget);

      // Tap "Atsijungti" -> returns to signed-out button
      await tester.tap(find.text('Atsijungti'));
      await tester.pumpAndSettle();
      expect(find.text('Prisijungti su Google'), findsOneWidget);
    },
  );

  testWidgets(
    'Desktop layout (>= 900px) renders Sidebar, multi-column grids, side panels in Dizainas/DI Dizaineris, and 900px maxWidth Settings',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await MetalsStore.instance.ensureLoaded();
      final now = DateTime(2026, 12, 21);
      await EstimateStorage().upsertEstimate(
        Estimate(
          id: 'est_desk_1',
          title: 'Vartai A 4.0 x 1.8 m',
          createdAt: now,
          updatedAt: now,
          metals: const [],
          laborCost: 400.0,
        ),
      );
      await EstimateStorage().upsertEstimate(
        Estimate(
          id: 'est_desk_2',
          title: 'Vartai B 3.5 x 1.6 m',
          createdAt: now,
          updatedAt: now,
          metals: const [],
          laborCost: 350.0,
        ),
      );

      await tester.pumpWidget(
        const KalvioSamataApp(enableAutoUpdateCheck: false),
      );
      await tester.pumpAndSettle();

      // 1. Desktop sidebar replaces bottom NavigationBar
      final sidebar = find.byKey(const Key('desktop_sidebar'));
      expect(sidebar, findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      expect(
        find.descendant(of: sidebar, matching: find.text('Įrankiai')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sidebar, matching: find.text('Nustatymai')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sidebar, matching: find.text('○ Debesis neįjungtas')),
        findsOneWidget,
      );

      // Sąmata 2-column grid displays both cards side-by-side at same Y
      final posA = tester.getTopLeft(find.text('Vartai A 4.0 x 1.8 m'));
      final posB = tester.getTopLeft(find.text('Vartai B 3.5 x 1.6 m'));
      expect((posA.dy - posB.dy).abs(), lessThan(4.0));
      expect((posA.dx - posB.dx).abs(), greaterThan(200.0));

      // 2. Switch to Metalai via Sidebar
      await tester.tap(
        find.descendant(of: sidebar, matching: find.text('Metalai')),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Bazinė juodojo metalo kaina (€/kg)'),
        findsOneWidget,
      );

      // 3. Switch to DI Dizaineris -> side-by-side preview + right panel
      await tester.tap(
        find.descendant(of: sidebar, matching: find.text('DI Dizaineris')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('di_dizaineris_desktop_panel')),
        findsOneWidget,
      );
      expect(find.text('DI kalvystės dizaino studija'), findsOneWidget);

      // 4. Switch to Dizainas -> full-height canvas + right side panel
      await tester.tap(
        find.descendant(of: sidebar, matching: find.text('Dizainas')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dizainas_desktop_panel')), findsOneWidget);
      expect(find.text('PARAMETRAI IR ELEMENTAI'), findsOneWidget);

      // 5. Open Settings from Sidebar -> full scrollable body visible,
      //    cards constrained to <= 900px, Save button pinned at bottom, Back button works
      await tester.tap(
        find.descendant(of: sidebar, matching: find.text('Nustatymai')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Sinchronizacija (Debesis)'), findsOneWidget);
      expect(find.byType(BackButton), findsOneWidget);

      final scrollSize = tester.getSize(find.byType(SingleChildScrollView).first);
      expect(scrollSize.height, greaterThan(400.0));

      final syncPos = tester.getTopLeft(find.text('Sinchronizacija (Debesis)'));
      expect(syncPos.dy, greaterThan(50.0));
      expect(syncPos.dy, lessThan(400.0));

      final saveBtnPos = tester.getTopLeft(find.text('Išsaugoti'));
      expect(saveBtnPos.dy, greaterThan(600.0));

      final firstCardSize = tester.getSize(find.byType(Card).first);
      expect(firstCardSize.width, lessThanOrEqualTo(900.0));

      // Back button returns cleanly from Settings to the main shell
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('desktop_sidebar')), findsOneWidget);
    },
  );

  testWidgets('UpdateDialog shows Lithuanian update prompt and actions', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: UpdateDialog(
            updateInfo: UpdateInfo(
              currentVersion: 'v1.0.5',
              latestVersion: 'v1.0.6',
              apkDownloadUrl: 'https://example.com/app.apk',
              apkFileName: 'KalvioSamata-v1.0.6.apk',
            ),
          ),
        ),
      ),
    );

    expect(find.text('Yra nauja versija!'), findsOneWidget);
    expect(find.text('Dabartinė: v1.0.5 → Nauja: v1.0.6'), findsOneWidget);
    expect(find.text('Vėliau'), findsOneWidget);
    expect(find.text('Atnaujinti dabar'), findsOneWidget);
  });

  test(
    'SupabaseConfig resolves kalviosamata://login-callback for Android and origin+path for Web',
    () {
      expect(
        SupabaseConfig.mobileRedirectUrl,
        'kalviosamata://login-callback',
      );
      expect(
        SupabaseConfig.resolveOAuthRedirectUrl(isWeb: false),
        'kalviosamata://login-callback',
      );
      expect(
        SupabaseConfig.resolveOAuthRedirectUrl(
          isWeb: false,
          isWindows: true,
        ),
        'http://localhost:8923/callback',
      );
      expect(
        SupabaseConfig.windowsRedirectUrl,
        'http://localhost:8923/callback',
      );
      expect(
        SupabaseConfig.resolveOAuthRedirectUrl(
          isWeb: true,
          webBaseUri: Uri.parse(
            'https://pukispukiauskis-pixel.github.io/KalvioSamata/',
          ),
        ),
        'https://pukispukiauskis-pixel.github.io/KalvioSamata/',
      );
      expect(
        SupabaseConfig.resolveOAuthRedirectUrl(
          isWeb: true,
          webBaseUri: Uri.parse('http://localhost:8080'),
        ),
        'http://localhost:8080/',
      );
    },
  );

  testWidgets(
    'Android deep-link OAuth return refreshes SettingsScreen and runs first sync preserving local estimates',
    (WidgetTester tester) async {
      final backend = _FakeCloudSyncBackend()..deferSignInUntilCallback = true;
      SupabaseSyncService.instance.setBackendForTest(backend);

      // Local phone estimate created before signing in
      final now = DateTime.now().toUtc();
      await EstimateStorage().upsertEstimate(
        Estimate(
          id: 'est_local_phone_oauth',
          title: 'Telefono varteliai 1.1 x 1.8 m',
          createdAt: now,
          updatedAt: now,
          metals: const [],
          laborCost: 220.0,
        ),
      );

      // Remote cloud settings already exist from PC
      backend.workspaceDocs[SupabaseSyncService.docKeySettings] =
          CloudWorkspaceDoc(
        docKey: SupabaseSyncService.docKeySettings,
        payload: {
          ...SettingsService.exportForSync(),
          'businessName': 'Kalvystės Studija UAB',
        },
        updatedAt: now.add(const Duration(minutes: 2)),
      );

      await tester.pumpWidget(
        const KalvioSamataApp(enableAutoUpdateCheck: false),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Nustatymai').first);
      await tester.pumpAndSettle();

      // Tap "Prisijungti su Google" -> launches external browser, not signed in yet
      await tester.tap(find.text('Prisijungti su Google'));
      await tester.pumpAndSettle();
      expect(find.text('Prisijungti su Google'), findsOneWidget);

      // Simulate returning via kalviosamata://login-callback -> session captured + resume
      backend.completeDeferredCallback('user_android_7', 'kalvis@example.com');
      await SupabaseSyncService.instance.onAppResumed();
      await tester.pumpAndSettle();

      // SettingsScreen automatically updates without reopening
      expect(find.text('kalvis@example.com'), findsOneWidget);
      expect(find.text('● Sinchronizuota'), findsOneWidget);

      // Local phone estimate preserved AND uploaded to cloud
      final localAfter = await EstimateStorage().loadEstimates();
      expect(
        localAfter.any((e) => e.id == 'est_local_phone_oauth'),
        isTrue,
      );
      expect(backend.estimates['est_local_phone_oauth']?.deleted, isFalse);

      // Remote business name pulled and reloaded into SettingsScreen
      final reloaded = await SettingsService.loadAllSettings();
      expect(reloaded.businessName, 'Kalvystės Studija UAB');
    },
  );

  test(
    'WindowsOAuthCallbackServer captures localhost OAuth code and serves Lithuanian confirmation HTML',
    () async {
      await HttpOverrides.runWithHttpOverrides(() async {
        final server = await WindowsOAuthCallbackServer.bind(port: 0);
        addTearDown(server.close);

        expect(server.redirectUrl, 'http://localhost:${server.port}/callback');

        final callbackFuture = server.waitForCallback(
          timeout: const Duration(seconds: 10),
        );

        final client = HttpClient();
        addTearDown(() => client.close(force: true));
        final req = await client.getUrl(
          Uri.parse('${server.redirectUrl}?code=pkce_win_abc123'),
        );
        final resp = await req.close();
        final body = await resp.transform(utf8.decoder).join();

        expect(resp.statusCode, HttpStatus.ok);
        expect(body, contains('Prisijungta!'));
        expect(body, contains('Galite uždaryti šį langą'));

        final capturedUri = await callbackFuture;
        expect(capturedUri.path, '/callback');
        expect(capturedUri.queryParameters['code'], 'pkce_win_abc123');
      }, _PassThroughHttpOverrides());
    },
  );

  testWidgets(
    'Supabase sync backfills imageBase64 from existing local photo and renders in SamataEditor & PDF on another device',
    (WidgetTester tester) async {
      final backend = _FakeCloudSyncBackend();
      SupabaseSyncService.instance.setBackendForTest(backend);

      // 1. Create a real temporary JPEG photo simulating an existing Android local photo
      final sampleImg = img.Image(width: 160, height: 100);
      img.fill(sampleImg, color: img.ColorRgb8(45, 55, 72));
      img.drawRect(
        sampleImg,
        x1: 12,
        y1: 12,
        x2: 148,
        y2: 88,
        color: img.ColorRgb8(245, 158, 11),
      );
      final jpegBytes = Uint8List.fromList(img.encodeJpg(sampleImg, quality: 85));

      final tmpDir = Directory.systemTemp.createTempSync('kalvio_img_sync_');
      addTearDown(() {
        if (tmpDir.existsSync()) {
          tmpDir.deleteSync(recursive: true);
        }
      });
      final phonePhotoFile = File('${tmpDir.path}/gate_phone.jpg');
      phonePhotoFile.writeAsBytesSync(jpegBytes, flush: true);

      // Existing estimate on phone has ONLY local path (no imageBase64 yet)
      final t1 = DateTime.now().toUtc().subtract(const Duration(minutes: 10));
      final oldPhoneEst = Estimate(
        id: 'est_photo_sync_1',
        title: 'Dvivėriai vartai 4.0 x 1.8 m',
        createdAt: t1,
        updatedAt: t1,
        metals: const [],
        laborCost: 650.0,
        aiVisualizationPath: phonePhotoFile.path,
      );

      // 2. Phone signs in and syncs -> auto-backfills imageBase64 and uploads to cloud
      //    (wrapped in runAsync because File.readAsBytes uses real dart:io I/O)
      CloudEstimateRow? uploadedRow;
      Uint8List? resolvedBytes;
      late Estimate windowsEstimate;
      late Uint8List pdfWithoutImg;
      late Uint8List pdfWithImg;

      await tester.runAsync(() async {
        await EstimateStorage().upsertEstimate(oldPhoneEst);

        // Cloud already had the old version without imageBase64
        backend.estimates['est_photo_sync_1'] = CloudEstimateRow(
          id: 'est_photo_sync_1',
          payload: oldPhoneEst.toJson(),
          updatedAt: t1,
        );

        await SupabaseSyncService.instance.signInWithGoogle();
        uploadedRow = backend.estimates['est_photo_sync_1'];

        // 3. Simulate Windows PC opening the synced estimate (Android path does NOT exist on PC!)
        windowsEstimate = Estimate.fromJson(uploadedRow!.payload).copyWith(
          aiVisualizationPath:
              '/data/user/0/lt.kalviosamata.app/missing_on_pc.jpg',
        );

        resolvedBytes = await ProjectMediaService.resolveEstimateImageBytes(
          localPath: windowsEstimate.aiVisualizationPath,
          base64Data: windowsEstimate.imageBase64,
        );

        // 5. Generate PDF with resolved imageBase64 bytes -> larger PDF with embedded MemoryImage
        pdfWithoutImg = await PdfProposalService.generateProposalPdf(
          estimate: windowsEstimate,
          settings: const AiSettings(businessName: 'Kalvio Dirbtuvės'),
          options: PdfProposalOptions(
            includeAiPhoto: false,
            includeBlueprint: false,
            includePricing: true,
            issueDate: DateTime(2026, 12, 21),
          ),
        );
        pdfWithImg = await PdfProposalService.generateProposalPdf(
          estimate: windowsEstimate,
          settings: const AiSettings(businessName: 'Kalvio Dirbtuvės'),
          options: PdfProposalOptions(
            includeAiPhoto: true,
            includeBlueprint: false,
            includePricing: true,
            aiPhotoBytes: resolvedBytes,
            issueDate: DateTime(2026, 12, 21),
          ),
        );
      });

      expect(uploadedRow, isNotNull);
      final syncedBase64 = uploadedRow!.payload['imageBase64'] as String?;
      expect(syncedBase64, isNotNull);
      expect(syncedBase64!.isNotEmpty, isTrue);
      expect(resolvedBytes, isNotNull);
      expect(resolvedBytes!.length, greaterThan(200));
      expect(pdfWithImg.length, greaterThan(pdfWithoutImg.length));

      // 4. Open SamataEditorScreen on Windows -> renders synced photo preview from imageBase64
      await tester.pumpWidget(
        MaterialApp(
          home: SamataEditorScreen(initialEstimate: windowsEstimate),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('estimate_photo_preview')), findsOneWidget);
    },
  );

  testWidgets(
    'Pjovimo schema displays letter/color coded bars, angles, sticky Desktop Gate Parts Map, interactive selection, and Mobile collapsible map',
    (WidgetTester tester) async {
      await MetalsStore.instance.ensureLoaded();
      final now = DateTime(2026, 12, 21);
      final estimate = Estimate(
        id: 'est_cut_map_1',
        title: 'Dvivėriai vartai 4.0 x 1.8 m',
        createdAt: now,
        updatedAt: now,
        metals: const [
          EstimateMetalLine(
            id: 'line_1',
            metalId: 'tube_60x40x2',
            metalName: 'Vamzdis 60x40x2',
            weightPerUnit: 2.93,
            pricePerUnit: 3.81,
            unit: QuantityUnit.meters,
            quantity: 20.0,
          ),
          EstimateMetalLine(
            id: 'line_2',
            metalId: 'solid_bar_12x12',
            metalName: 'Kvadratas 12x12',
            weightPerUnit: 1.13,
            pricePerUnit: 1.47,
            unit: QuantityUnit.meters,
            quantity: 12.0,
          ),
        ],
        cutParts: const [
          CutPartSpec(
            id: 'c1',
            metalId: 'tube_60x40x2',
            metalName: 'Vamzdis 60x40x2',
            lengthMeters: 2.050,
            label: 'Viršutinė arka',
            quantity: 2,
            category: CutPartCategory.frame,
            role: CutPartRole.arch,
          ),
          CutPartSpec(
            id: 'c2',
            metalId: 'tube_60x40x2',
            metalName: 'Vamzdis 60x40x2',
            lengthMeters: 1.885,
            label: 'Rėmo apačia',
            quantity: 2,
            category: CutPartCategory.frame,
            role: CutPartRole.frameHorizontal,
          ),
          CutPartSpec(
            id: 'c3',
            metalId: 'tube_60x40x2',
            metalName: 'Vamzdis 60x40x2',
            lengthMeters: 1.800,
            label: 'Rėmo šonas',
            quantity: 4,
            category: CutPartCategory.frame,
            role: CutPartRole.frameVertical,
          ),
          CutPartSpec(
            id: 'c4',
            metalId: 'tube_60x40x2',
            metalName: 'Vamzdis 60x40x2',
            lengthMeters: 1.885,
            label: 'Vidurio skersinis',
            quantity: 2,
            category: CutPartCategory.underArchStrip,
            role: CutPartRole.crossbar,
          ),
          CutPartSpec(
            id: 'c5',
            metalId: 'solid_bar_12x12',
            metalName: 'Kvadratas 12x12',
            lengthMeters: 1.450,
            label: 'Strypas',
            quantity: 8,
            category: CutPartCategory.verticalBar,
            role: CutPartRole.verticalBar,
          ),
        ],
      );

      // Verify deterministic A/B/C/D/E letter & color assignment
      final opt90 = CuttingOptimizer.optimize(
        estimate: estimate,
        store: MetalsStore.instance,
        stockLengthMeters: 6.0,
        kerfMm: 3.0,
        jointType: FrameJointType.butt90,
      );
      final idx90 = CuttingPartMapIndex.fromResult(
        opt90,
        jointType: FrameJointType.butt90,
      );
      expect(idx90.hasArch, isTrue);
      expect(idx90.byCode['A']?.zone, GateMapZone.topArch);
      expect(idx90.byCode['B']?.zone, GateMapZone.frameBottom);
      expect(idx90.byCode['C']?.zone, GateMapZone.frameSide);
      expect(idx90.byCode['D']?.zone, GateMapZone.middleCrossbar);
      expect(idx90.byCode['E']?.zone, GateMapZone.infill);
      expect(idx90.byCode['B']?.cutAngleLabel, '∠ 90°');

      final idx45 = CuttingPartMapIndex.fromResult(
        opt90,
        jointType: FrameJointType.miter45,
      );
      expect(idx45.byCode['B']?.cutAngleLabel, '∠ 45°');
      expect(idx45.byCode['C']?.cutAngleLabel, '∠ 45°');
      expect(idx45.byCode['E']?.cutAngleLabel, '∠ 90°');

      // 1. Desktop (>= 900px) shows sticky right "VARTŲ DETALIŲ ŽEMĖLAPIS"
      tester.view.physicalSize = const Size(1280, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          home: PjovimoZiniarastisScreen(
            estimate: estimate,
            persistChanges: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Pjovimo schema'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('gate_parts_map_desktop_panel')),
        findsOneWidget,
      );
      expect(find.text('VARTŲ DETALIŲ ŽEMĖLAPIS'), findsOneWidget);
      expect(
        find.text(
          'Pažymėkite detales markeriu (A, B, C...) pjaudami – lengvas surinkimas',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('∠ 90°'), findsWidgets);

      // Tap legend row for A -> selection banner lights up with exact summary
      await tester.tap(find.textContaining('Viršutinė arka —').first);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Pasirinkta: A · Viršutinė arka'),
        findsOneWidget,
      );

      // 2. Mobile (< 900px) shows collapsible "Vartų detalių žemėlapis" card above bars
      tester.view.physicalSize = const Size(800, 600);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('gate_parts_map_mobile_card')),
        findsOneWidget,
      );
      await tester.tap(find.text('Vartų detalių žemėlapis'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('gate_parts_schematic')), findsOneWidget);
    },
  );

  test(
    'PdfProposalService loads assets/logo.png and embeds it cleanly in proposal PDF',
    () async {
      final logo = await PdfProposalService.loadProposalLogo();
      expect(logo, isNotNull);

      final now = DateTime(2026, 12, 23);
      final estimate = Estimate(
        id: 'est_pdf_logo_1',
        title: 'Dvivėriai vartai 4.0 x 1.8 m',
        createdAt: now,
        updatedAt: now,
        metals: const [],
        laborCost: 450.0,
      );
      final pdfBytes = await PdfProposalService.generateProposalPdf(
        estimate: estimate,
        settings: const AiSettings(businessName: 'Kalvio Sąmata Dirbtuvės'),
        options: PdfProposalOptions(
          includeAiPhoto: false,
          includeBlueprint: false,
          includePricing: true,
          issueDate: now,
        ),
      );
      expect(pdfBytes.length, greaterThan(10000));
    },
  );
}

class _PassThroughHttpOverrides extends HttpOverrides {}

class _FakeCloudSyncBackend implements CloudSyncBackend {
  String? _uid;
  String? _email;
  bool throwOffline = false;
  bool deferSignInUntilCallback = false;

  final Map<String, CloudEstimateRow> estimates = {};
  final Map<String, CloudTrackingRow> tracking = {};
  final Map<String, CloudWorkspaceDoc> workspaceDocs = {};

  @override
  String? get currentUserId => _uid;

  @override
  String? get currentUserEmail => _email;

  void completeDeferredCallback(String uid, String email) {
    _uid = uid;
    _email = email;
  }

  void _checkOnline() {
    if (throwOffline) {
      throw const SocketException('No internet');
    }
  }

  @override
  Future<void> signInWithGoogle() async {
    _checkOnline();
    if (deferSignInUntilCallback) {
      return;
    }
    _uid = 'user_google_123';
    _email = 'kalvis@example.com';
  }

  @override
  Future<void> signOut() async {
    _uid = null;
    _email = null;
  }

  @override
  Future<List<CloudEstimateRow>> fetchEstimates(String userId) async {
    _checkOnline();
    return estimates.values.toList();
  }

  @override
  Future<void> upsertEstimates(
    String userId,
    List<CloudEstimateRow> rows,
  ) async {
    _checkOnline();
    for (final r in rows) {
      estimates[r.id] = r;
    }
  }

  @override
  Future<List<CloudTrackingRow>> fetchTracking(String userId) async {
    _checkOnline();
    return tracking.values.toList();
  }

  @override
  Future<void> upsertTracking(
    String userId,
    List<CloudTrackingRow> rows,
  ) async {
    _checkOnline();
    for (final r in rows) {
      tracking[r.estimateId] = r;
    }
  }

  @override
  Future<List<CloudWorkspaceDoc>> fetchWorkspaceDocs(String userId) async {
    _checkOnline();
    return workspaceDocs.values.toList();
  }

  @override
  Future<void> upsertWorkspaceDocs(
    String userId,
    List<CloudWorkspaceDoc> docs,
  ) async {
    _checkOnline();
    for (final d in docs) {
      workspaceDocs[d.docKey] = d;
    }
  }

  @override
  void startRealtime(String userId, VoidCallback onRemoteChange) {}

  @override
  void stopRealtime() {}
}
