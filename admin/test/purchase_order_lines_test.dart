import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/features/shell/purchase_order_lines.dart';

void main() {
  testWidgets(
    'purchase snapshots show French business labels without internal keys at 320 px',
    (tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: PurchaseOrderLines(
                  items: [
                    {
                      'name': 'Riz commandé',
                      'unit': 'kg',
                      'quantity': 3,
                      'unitCostMinor': 200,
                      'lineTotal': 600,
                      'supplierName': 'Fournisseur commandé',
                      'ingredientId': 'internal-reference',
                    },
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Riz commandé'), findsOneWidget);
      expect(find.text('Quantité : 3 kg'), findsOneWidget);
      expect(find.text('Coût unitaire : 200 XOF'), findsOneWidget);
      expect(find.text('Total de la ligne : 600 XOF'), findsOneWidget);
      expect(find.text('Fournisseur : Fournisseur commandé'), findsOneWidget);
      expect(find.textContaining('unitCostMinor'), findsNothing);
      expect(find.textContaining('internal-reference'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'unavailable snapshot values are explicit and never invented as zero',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: PurchaseOrderLines(
              items: [
                {'name': 'Historique incomplet'},
              ],
            ),
          ),
        ),
      );
      expect(find.text('Coût unitaire : Non renseigné'), findsOneWidget);
      expect(find.text('Total de la ligne : Non renseigné'), findsOneWidget);
      expect(find.textContaining('0 XOF'), findsNothing);
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: PurchaseOrderLines(items: null)),
        ),
      );
      expect(
        find.text('Lignes indisponibles. Actualise le bon avant sa réception.'),
        findsOneWidget,
      );
    },
  );
}
