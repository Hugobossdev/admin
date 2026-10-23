import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/shell/purchase_order_form.dart';

import 'support/mutation_backend.dart';

http.Response ok(dynamic data) => http.Response(
  jsonEncode({'data': data}),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
void main() {
  for (final mode in ['normal', 'unavailable', 'lost_response']) {
    final unavailable = mode == 'unavailable';
    testWidgets('purchase form $mode preserves one creation and recovery', (
      tester,
    ) async {
      Map<String, dynamic>? sent;
      var creates = 0;
      final backend =
          MutationBackend((request) async {
              if (request.url.path.endsWith('/suppliers')) {
                return ok({
                  'items': [
                    {
                      'id': 'supplier',
                      'name': 'Fournisseur test',
                      'active': true,
                    },
                    {'id': 'inactive', 'name': 'Inactif', 'active': false},
                  ],
                  'hasMore': false,
                });
              }
              if (request.url.path.endsWith('/ingredients')) {
                expect(request.url.queryParameters['kitchenId'], 'kitchen');
                return ok({
                  'items': [
                    {
                      'id': 'ingredient',
                      'kitchenId': 'kitchen',
                      'name': 'Riz',
                      'unit': 'kg',
                    },
                  ],
                  'total': 1,
                });
              }
              expect(request.url.path, '/api/v1/admin/purchase-orders');
              creates++;
              sent = jsonDecode(request.body) as Map<String, dynamic>;
              return ok({'id': 'purchase', 'status': 'ORDERED', 'total': 600});
            })
            ..unavailable = unavailable
            ..loseResponse = mode == 'lost_response';
      final api =
          AdminApiClient(
              baseUrl: 'https://core.test/api/v1',
              client: MockClient(backend.call),
            )
            ..accessToken = 'test'
            ..permissions = {
              'purchases.read',
              'purchases.write',
              'inventory.read',
            }
            ..kitchenScope.configure(const [
              AdminDashboardKitchen(id: 'kitchen', name: 'Cuisine test'),
            ], role: 'ADMIN');
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showDialog<bool>(
                  context: context,
                  builder: (_) => PurchaseOrderDialog(api: api),
                ),
                child: const Text('Achats'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Achats'));
      await tester.pumpAndSettle();
      expect(find.text('Inactif'), findsNothing);
      final dropdowns = find.byType(DropdownButtonFormField<String>);
      tester
          .widget<DropdownButtonFormField<String>>(dropdowns.at(0))
          .onChanged!('supplier');
      tester
          .widget<DropdownButtonFormField<String>>(dropdowns.at(1))
          .onChanged!('ingredient');
      await tester.pump();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Quantité'),
        '3',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Coût unitaire (XOF)'),
        '200',
      );
      await tester.ensureVisible(find.text('Créer le bon'));
      await tester.tap(find.text('Créer le bon'));
      await tester.pumpAndSettle();
      if (unavailable) {
        expect(creates, 0);
        expect(find.textContaining('Résultat à vérifier'), findsOneWidget);
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Créer le bon'),
              )
              .onPressed,
          isNull,
        );
        expect(
          backend.rows.values.single['payload']['items'][0]['quantity'],
          3,
        );
      } else {
        expect(creates, 1);
        expect(sent, {
          'kitchenId': 'kitchen',
          'supplierId': 'supplier',
          'items': [
            {'ingredientId': 'ingredient', 'quantity': 3, 'unitCostMinor': 200},
          ],
        });
        expect(find.text('Nouveau bon d’achat'), findsNothing);
      }
      await tester.pumpWidget(const SizedBox());
    });
  }
}
