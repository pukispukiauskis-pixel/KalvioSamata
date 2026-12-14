import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kalvio_samata/main.dart';

void main() {
  testWidgets('Renders all 4 navigation tabs and main UI elements', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const KalvioSamataApp());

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
        of: find.byType(ListView),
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
}
