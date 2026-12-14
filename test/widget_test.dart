import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kalvio_samata/main.dart';
import 'package:kalvio_samata/models/estimate.dart';
import 'package:kalvio_samata/screens/metalai_screen.dart';
import 'package:kalvio_samata/services/app_update_service.dart';
import 'package:kalvio_samata/widgets/update_dialog.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'Kalvio Sąmata',
      packageName: 'lt.kalviosamata.app',
      version: '1.0.5',
      buildNumber: '5',
      buildSignature: '',
    );
    AppUpdateService.currentVersionNotifier.value = '';
  });

  test('Estimate calculates weight, waste, galvanizing, and total correctly', () {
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
          weightKgPerMeter: 2.96,
          priceEurPerMeter: 4.80,
          unit: QuantityUnit.meters,
          quantity: 10.0,
        ),
        EstimateMetalLine(
          id: 'l2',
          metalId: 'solid_bar_12x12',
          metalName: '12x12 pilnaviduris strypas',
          weightKgPerMeter: 1.13,
          priceEurPerMeter: 2.20,
          unit: QuantityUnit.pieces,
          quantity: 2.0,
          pieceLengthMeters: 6.0,
        ),
      ],
      wastePercent: 10.0,
      galvanizingEnabled: true,
      galvanizingPricePerKg: 1.50,
      paintPrimerCost: 45.0,
      weldingConsumablesCost: 25.0,
      laborCost: 300.0,
    );

    expect(estimate.baseMetalWeightKg, closeTo(43.16, 0.001));
    expect(estimate.baseMetalCostEur, closeTo(74.40, 0.001));
    expect(estimate.totalWeightKg, closeTo(47.476, 0.001));
    expect(estimate.totalMetalCostEur, closeTo(81.84, 0.001));
    expect(estimate.galvanizingCostEur, closeTo(71.214, 0.001));
    expect(estimate.finalTotalEur, closeTo(523.054, 0.001));

    final restored = Estimate.fromJson(estimate.toJson());
    expect(restored.title, estimate.title);
    expect(restored.metals.length, 2);
    expect(restored.finalTotalEur, closeTo(estimate.finalTotalEur, 0.001));
  });

  test('AppUpdateService compares versions and parses GitHub Release JSON', () {
    expect(
      AppUpdateService.isNewerVersion(current: 'v1.0.4', latest: 'v1.0.5'),
      isTrue,
    );
    expect(
      AppUpdateService.isNewerVersion(current: '1.0.9', latest: 'v1.0.10'),
      isTrue,
    );
    expect(
      AppUpdateService.isNewerVersion(current: 'v1.0.5', latest: 'v1.0.5'),
      isFalse,
    );
    expect(
      AppUpdateService.isNewerVersion(current: 'v1.0.6', latest: 'v1.0.5'),
      isFalse,
    );

    final releaseJson = <String, dynamic>{
      'tag_name': 'v1.0.5',
      'body': 'Nauja versija',
      'assets': [
        {
          'name': 'KalvioSamata-v1.0.5.apk',
          'browser_download_url':
              'https://github.com/pukispukiauskis-pixel/KalvioSamata/releases/download/v1.0.5/KalvioSamata-v1.0.5.apk',
        },
      ],
    };

    final info = AppUpdateService.parseLatestReleaseJson(releaseJson, 'v1.0.4');
    expect(info, isNotNull);
    expect(info!.currentVersion, 'v1.0.4');
    expect(info.latestVersion, 'v1.0.5');
    expect(info.apkFileName, 'KalvioSamata-v1.0.5.apk');

    final noUpdate =
        AppUpdateService.parseLatestReleaseJson(releaseJson, 'v1.0.5');
    expect(noUpdate, isNull);
  });

  testWidgets('Renders all 4 navigation tabs and AppBar version badge', (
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
    expect(find.text('v1.0.5'), findsOneWidget);

    // 2. Metalai + AppBar version badge
    await tester.tap(navTab('Metalai'));
    await tester.pumpAndSettle();
    expect(find.text('v1.0.5'), findsOneWidget);
    expect(find.text('60x40x2 vamzdis'), findsOneWidget);
    expect(find.text('40x40x2 vamzdis'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('12x12 pilnaviduris strypas'),
      200,
      scrollable: find.descendant(
        of: find.byType(MetalaiScreen),
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.text('12x12 pilnaviduris strypas'), findsOneWidget);

    // 3. DI Foto + AppBar version badge
    await tester.tap(navTab('DI Foto'));
    await tester.pumpAndSettle();
    expect(find.text('v1.0.5'), findsOneWidget);
    expect(find.text('Įkelti nuotrauką'), findsOneWidget);
    expect(find.text('Plotis (m)'), findsOneWidget);
    expect(find.text('Aukštis (m)'), findsOneWidget);

    // 4. Dizainas + AppBar version badge
    await tester.tap(navTab('Dizainas'));
    await tester.pumpAndSettle();
    expect(find.text('v1.0.5'), findsOneWidget);
    expect(find.text('2D drobė · Paruošta ornamentams'), findsOneWidget);
  });

  testWidgets('Creates, persists, and displays a new estimate', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const KalvioSamataApp(enableAutoUpdateCheck: false),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('+ Nauja sąmata'));
    await tester.pumpAndSettle();

    // Version badge visible in editor AppBar too
    expect(find.text('v1.0.5'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Pavadinimas'),
      'Dvivėriai vartai 4x1.8m',
    );

    await tester.tap(find.text('+ Pridėti metalą'));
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

    expect(find.text('Dvivėriai vartai 4x1.8m'), findsOneWidget);
    expect(find.text('32,56 kg'), findsOneWidget);
    expect(find.text('52,80 €'), findsOneWidget);
  });

  testWidgets('UpdateDialog shows Lithuanian update prompt and actions', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: UpdateDialog(
            updateInfo: UpdateInfo(
              currentVersion: 'v1.0.4',
              latestVersion: 'v1.0.5',
              apkDownloadUrl: 'https://example.com/app.apk',
              apkFileName: 'KalvioSamata-v1.0.5.apk',
            ),
          ),
        ),
      ),
    );

    expect(find.text('Yra nauja versija!'), findsOneWidget);
    expect(find.text('Dabartinė: v1.0.4 → Nauja: v1.0.5'), findsOneWidget);
    expect(find.text('Vėliau'), findsOneWidget);
    expect(find.text('Atnaujinti dabar'), findsOneWidget);
  });
}
