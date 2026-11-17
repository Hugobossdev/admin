import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/orders/configuration/configuration_editor.dart';

void main() {
  testWidgets('modifier step defaults to one and only offers steps 1 to 20', (
    tester,
  ) async {
    Map<String, dynamic>? submitted;
    final api =
        AdminApiClient(
            baseUrl: 'http://localhost/api/v1',
            client: MockClient((r) async {
              submitted = jsonDecode(r.body) as Map<String, dynamic>;
              return http.Response(
                jsonEncode({
                  'data': {'id': 'product'},
                }),
                200,
                headers: {'content-type': 'application/json'},
              );
            }),
          )
          ..accessToken = 'fixture'
          ..permissions = {'catalog.read', 'catalog.write'};
    api.kitchenScope.configure([
      const AdminDashboardKitchen(id: 'a', name: 'A'),
    ], role: 'ADMIN');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ConfigurationEditor(
            api: api,
            product: AdminProductRecord.fromJson({
              'id': 'product',
              'kitchenId': 'a',
              'name': 'Plat',
              'version': 1,
              'basePriceMinor': 2500,
              'prepMinutes': 20,
              'modifierGroups': [
                {
                  'id': 'g',
                  'title': 'Sauce',
                  'selection': 'single',
                  'min': 0,
                  'max': 1,
                  'options': [
                    {
                      'id': 'tomato',
                      'label': 'Tomate',
                      'priceDelta': 0,
                      'available': true,
                      'allergens': [],
                      'incompatibleWith': [],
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
    final step = find.widgetWithText(
      DropdownButtonFormField<int>,
      'Afficher à l’étape',
    );
    await tester.ensureVisible(step);
    expect(tester.widget<DropdownButtonFormField<int>>(step).initialValue, 1);
    // Steps are picked from a list: nothing outside 1 to 20 can be chosen.
    expect(
      tester
          .widget<DropdownButton<int>>(
            find.descendant(
              of: step,
              matching: find.byType(DropdownButton<int>),
            ),
          )
          .items!
          .map((i) => i.value),
      [for (var i = 1; i <= 20; i++) i],
    );
    await tester.tap(step);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Étape 3').last);
    await tester.pumpAndSettle();
    final reason = find.widgetWithText(
      TextField,
      'Motif de modification obligatoire',
    );
    await tester.ensureVisible(reason);
    await tester.enterText(reason, 'Organiser les étapes');
    await tester.ensureVisible(find.text('Enregistrer'));
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    expect((submitted!['modifierGroups'] as List).single['step'], 3);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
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
            body: ConfigurationEditor(
              api: api,
              product: AdminProductRecord.fromJson({
                'id': 'product',
                'kitchenId': 'a',
                'name': 'Plat',
                'version': 7,
                'basePriceMinor': 2500,
                'prepMinutes': 15,
                'modifierGroups': [],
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
      expect(submitted?['expectedVersion'], 7);
      expect(submitted?['basePriceMinor'], 2500);
      expect(submitted?['reason'], 'Mise à jour du prix');
      expect(find.text('Le produit a changé.'), findsOneWidget);
      expect(find.text('Enregistrer'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
