import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/orders/allergen_reference.dart';
import 'package:miadounou_admin/features/orders/configuration/configuration_editor.dart';

http.Response _json(Object body) => http.Response(
  jsonEncode({'data': body}),
  200,
  headers: {'content-type': 'application/json'},
);

const _reference = [
  {'id': '1', 'code': 'GLUTEN', 'name': 'Gluten', 'active': true},
  {'id': '2', 'code': 'PEANUT', 'name': 'Arachide', 'active': true},
  {'id': '3', 'code': 'OLD', 'name': 'Ancien', 'active': false},
];

void main() {
  test('choices list active reference then undeclared legacy values', () {
    final reference = _reference.map(AllergenRef.tryParse).nonNulls.toList();
    final choices = AllergenPicker.choices(reference, ['gluten', 'Sésame']);
    expect(choices.map((c) => c.name), ['Gluten', 'Arachide', 'Sésame']);
    expect(choices.last.known, isFalse);
  });

  test('toggle is case-insensitive and never duplicates', () {
    expect(AllergenPicker.toggle(['gluten'], 'Gluten', true), ['Gluten']);
    expect(AllergenPicker.toggle(['Gluten', 'Arachide'], 'gluten', false), [
      'Arachide',
    ]);
  });

  testWidgets('configuration saves allergens chosen with chips', (
    tester,
  ) async {
    Map<String, dynamic>? submitted;
    final api =
        AdminApiClient(
            baseUrl: 'http://localhost/api/v1',
            client: MockClient((r) async {
              if (r.url.path.endsWith('/admin/allergens')) {
                return _json({
                  'items': _reference,
                  'total': 3,
                  'page': 1,
                  'limit': 100,
                  'hasMore': false,
                });
              }
              if (r.method == 'PATCH') {
                submitted = jsonDecode(r.body) as Map<String, dynamic>;
              }
              return _json({'id': 'product'});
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
              'modifierGroups': [],
              'variants': [],
              'allergens': ['gluten'],
            }),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilterChip, 'Ancien'), findsNothing);
    expect(
      tester
          .widget<FilterChip>(find.widgetWithText(FilterChip, 'Gluten'))
          .selected,
      isTrue,
    );
    final peanut = find.widgetWithText(FilterChip, 'Arachide');
    await tester.ensureVisible(peanut);
    await tester.tap(peanut);
    await tester.pump();
    final reason = find.widgetWithText(
      TextField,
      'Motif de modification obligatoire',
    );
    await tester.ensureVisible(reason);
    await tester.enterText(reason, 'Mise à jour allergènes');
    final save = find.text('Enregistrer');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(submitted?['allergens'], ['gluten', 'Arachide']);
  });
}
