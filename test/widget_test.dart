import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kalvio_samata/main.dart';
import 'package:kalvio_samata/models/estimate.dart';
import 'package:kalvio_samata/screens/metalai_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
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

    // Base metal: 10m * 2.96 = 29.60 kg, 12m * 1.13 = 13.56 kg => 43.16 kg
    expect(estimate.baseMetalWeightKg, closeTo(43.16, 0.001));
    // Base cost: 10m * 4.80 = 48.00 €, 12m * 2.20 = 26.40 € => 74.40 €
    expect(estimate.baseMetalCostEur, closeTo(74.40, 0.001));

    // +10% waste
    expect(estimate.totalWeightKg, closeTo(47.476, 0.001));
    expect(estimate.totalMetalCostEur, closeTo(81.84, 0.001));

    // Galvanizing: 47.476 * 1.50 = 71.214 €
    expect(estimate.galvanizingCostEur, closeTo(71.214, 0.001));

    // Final total: 81.84 + 71.214 + 45 + 25 + 300 = 523.054 €
    expect(estimate.finalTotalEur, closeTo(523.054, 0.001));

    // JSON round-trip
    final restored = Estimate.fromJson(estimate.toJson());
    expect(restored.title, estimate.title);
    expect(restored.metals.length, 2);
    expect(restored.finalTotalEur, closeTo(estimate.finalTotalEur, 0.001));
  });

  testWidgets('Renders all 4 navigation tabs and main UI elements', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const KalvioSamataApp());
    await tester.pumpAndSettle();

    Finder navTab(String label) => find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(label),
        );

    // 1. Sąmata
    expect(find.text('Sąmatos skaičiuoklė'), findsOneWidget);
    expect(find.text('+ Nauja sąmata'), findsOneWidget);

    // 2. Metalai
    await tester.tap(navTab('Metalai'));
    await tester.pumpAndSettle();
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

    // 3. DI Foto
    await tester.tap(navTab('DI Foto'));
    await tester.pumpAndSettle();
    expect(find.text('Įkelti nuotrauką'), findsOneWidget);
    expect(find.text('Plotis (m)'), findsOneWidget);
    expect(find.text('Aukštis (m)'), findsOneWidget);

    // 4. Dizainas
    await tester.tap(navTab('Dizainas'));
    await tester.pumpAndSettle();
    expect(find.text('2D drobė · Paruošta ornamentams'), findsOneWidget);
  });

  testWidgets('Creates, persists, and displays a new estimate', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const KalvioSamataApp());
    await tester.pumpAndSettle();

    // Open new estimate editor
    await tester.tap(find.text('+ Nauja sąmata'));
    await tester.pumpAndSettle();

    // Enter title
    await tester.enterText(
      find.widgetWithText(TextField, 'Pavadinimas'),
      'Dvivėriai vartai 4x1.8m',
    );

    // Add a metal from catalog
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

    // Save estimate
    await tester.tap(find.text('Išsaugoti sąmatą'));
    await tester.pumpAndSettle();

    // Verify saved estimate appears in Sąmata list with weight (29.60 * 1.1 = 32.56 kg) and total (48 * 1.1 = 52.80 €)
    expect(find.text('Dvivėriai vartai 4x1.8m'), findsOneWidget);
    expect(find.text('32,56 kg'), findsOneWidget);
    expect(find.text('52,80 €'), findsOneWidget);
  });
}
