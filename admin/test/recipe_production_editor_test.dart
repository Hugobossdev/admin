import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/widgets/recipe_production_editor.dart';

void main() {
  testWidgets(
    'recipe steps retain order, validate station codes and emit a fallback when empty',
    (tester) async {
      List<Map<String, dynamic>>? value;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RecipeProductionEditor(
                initialSteps: const [
                  {'station': 'CUISSON', 'label': 'Cuire'},
                  {'station': 'DRESSAGE', 'label': 'Assembler'},
                ],
                onChanged: (next) => value = next,
              ),
            ),
          ),
        ),
      );
      expect(value!.map((step) => step['station']), ['CUISSON', 'DRESSAGE']);
      await tester.tap(find.byTooltip('Monter l’étape').last);
      await tester.pump();
      expect(value!.first['station'], 'DRESSAGE');
      final station = find.widgetWithText(TextField, 'Code du poste').first;
      await tester.enterText(station, 'poste invalide');
      await tester.pump();
      expect(value, isNull);
      expect(find.text('Code de poste invalide'), findsOneWidget);
      await tester.enterText(station, 'FROID');
      await tester.pump();
      expect(value!.first['station'], 'FROID');
      await tester.tap(find.byTooltip('Retirer l’étape').last);
      await tester.pump();
      await tester.tap(find.byTooltip('Retirer l’étape').last);
      await tester.pump();
      expect(value, isEmpty);
      expect(
        find.text('Sans étape personnalisée : Préparation → Préparer.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
