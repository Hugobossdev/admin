import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/main.dart';

http.Response _ok(Object data) => http.Response(
  jsonEncode({'data': data}),
  200,
  headers: {'content-type': 'application/json'},
);

Map<String, dynamic> _product(
  String id,
  String name, {
  String status = 'ACTIVE',
}) => {
  'id': id,
  'kitchenId': 'k',
  'name': name,
  'status': status,
  'available': true,
  'version': 1,
  'basePriceMinor': 1000,
  'prepMinutes': 10,
  'variants': [],
  'allergens': [],
  'modifierGroups': [],
};

Future<List<Map<String, dynamic>>> _pump(
  WidgetTester t, {
  required bool admin,
}) async {
  t.view.physicalSize = const Size(1400, 1100);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final moves = <Map<String, dynamic>>[];
  final api =
      AdminApiClient(
          baseUrl: 'https://api.example.test/api/v1',
          client: MockClient((r) async {
            if (r.url.path.endsWith('/move-products')) {
              moves.add(jsonDecode(r.body) as Map<String, dynamic>);
              return _ok({'moved': 2});
            }
            if (r.url.path.endsWith('/categories')) {
              return _ok({
                'items': [
                  {
                    'id': 'cat-plats',
                    'name': 'Plats',
                    'slug': 'plats',
                    'sortOrder': 0,
                  },
                ],
                'total': 1,
              });
            }
            return _ok({
              'items': [
                _product('p1', 'Garba'),
                _product('p2', 'Alloco'),
                _product('p3', 'Ancien', status: 'ARCHIVED'),
              ],
              'total': 3,
              'page': 1,
              'limit': 25,
              'hasMore': false,
            });
          }),
        )
        ..accessToken = 'test'
        ..permissions = {'catalog.read', 'catalog.write'}
        ..kitchenScope.configure(const [
          AdminDashboardKitchen(id: 'k', name: 'Cuisine'),
        ], role: 'ADMIN');
  api.kitchenScope.select('k');
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: RemoteCatalogPage(api: api, kitchenId: 'k', isAdmin: admin),
      ),
    ),
  );
  await t.pumpAndSettle();
  return moves;
}

void main() {
  testWidgets('catalogue staff without ADMIN role sees no bulk selection', (
    t,
  ) async {
    await _pump(t, admin: false);
    expect(find.byType(Checkbox), findsNothing);
  });

  testWidgets('selected products move together with one reason', (t) async {
    final moves = await _pump(t, admin: true);
    expect(find.text('Déplacer la sélection'), findsNothing);
    final archived = t.widget<Checkbox>(find.byType(Checkbox).at(2));
    expect(archived.onChanged, isNull);
    await t.tap(find.byType(Checkbox).at(0));
    await t.tap(find.byType(Checkbox).at(1));
    await t.pump();
    expect(find.text('2 articles sélectionnés'), findsOneWidget);
    await t.tap(find.text('Déplacer la sélection'));
    await t.pumpAndSettle();
    expect(find.text('Déplacer 2 articles'), findsOneWidget);
    await t.tap(find.byType(DropdownButtonFormField<String?>).last);
    await t.pumpAndSettle();
    await t.tap(find.text('Plats').last);
    await t.pumpAndSettle();
    await t.enterText(
      find.widgetWithText(TextField, 'Motif obligatoire'),
      'Réorganisation de la carte',
    );
    await t.tap(find.widgetWithText(FilledButton, 'Déplacer'));
    await t.pumpAndSettle();
    expect(moves.single, {
      'productIds': ['p1', 'p2'],
      'targetCategoryId': 'cat-plats',
      'reason': 'Réorganisation de la carte',
    });
    expect(find.text('Déplacer la sélection'), findsNothing);
  });
}
