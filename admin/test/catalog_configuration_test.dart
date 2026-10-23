import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/orders/catalog_configuration.dart';

void main() {
  testWidgets(
    'configuration keeps the read version and shows a concurrent edit conflict',
    (tester) async {
      Map<String, dynamic>? submitted;
      final api =
          AdminApiClient(
              baseUrl: 'http://localhost/api/v1',
              client: MockClient((r) async {
                expect(r.method, 'PATCH');
                expect(
                  r.url.path,
                  '/api/v1/admin/catalog/products/product/configuration',
                );
                expect(r.headers['idempotency-key'], isNotEmpty);
                submitted = jsonDecode(r.body) as Map<String, dynamic>;
                return http.Response(
                  jsonEncode({
                    'error': {
                      'code': 'CONFLICT',
                      'message': 'Le produit a changé.',
                    },
                  }),
                  409,
                  headers: {'content-type': 'application/json'},
                );
              }),
            )
            ..accessToken = 'token'
            ..permissions = {'catalog.read', 'catalog.write'};
      api.kitchenScope.configure([
        const AdminDashboardKitchen(id: 'a', name: 'A'),
      ], role: 'ADMIN');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ConfigurationDialog(
              api: api,
              product: AdminProductRecord.fromJson({
                'id': 'product',
                'kitchenId': 'a',
                'name': 'Plat',
                'version': 7,
                'basePriceMinor': 2500,
                'prepMinutes': 15,
                'modifierGroups': [
                  {
                    'id': 'g',
                    'title': 'Options',
                    'selection': 'multiple',
                    'min': 0,
                    'max': 2,
                    'options': [
                      {
                        'id': 'a',
                        'label': 'Option A',
                        'priceDelta': 0,
                        'available': true,
                        'requiresOptionIds': ['b'],
                      },
                      {
                        'id': 'b',
                        'label': 'Option B',
                        'priceDelta': 0,
                        'available': true,
                      },
                    ],
                  },
                ],
                'variants': [],
                'allergens': [],
              }),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final reason = find.widgetWithText(
        TextField,
        'Motif de modification obligatoire',
      );
      await tester.ensureVisible(reason);
      await tester.enterText(reason, 'Mise à jour du prix');
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      expect(
        submitted?['modifierGroups'][0]['options'][0]['requiresOptionIds'],
        ['b'],
      );
      expect(submitted?['expectedVersion'], 7);
      expect(submitted?['basePriceMinor'], 2500);
      expect(submitted?['reason'], 'Mise à jour du prix');
      expect(find.text('Le produit a changé.'), findsOneWidget);
      expect(find.text('Enregistrer'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
