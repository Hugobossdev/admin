import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/orders/option_availability.dart';
import 'package:miadounou_admin/main.dart';

http.Response _ok(Object data) => http.Response(
  jsonEncode({'data': data}),
  200,
  headers: {'content-type': 'application/json'},
);

Map<String, dynamic> _product({bool oeuf = true, int version = 3}) => {
  'id': 'p1',
  'kitchenId': 'k',
  'name': 'Garba',
  'status': 'ACTIVE',
  'available': true,
  'version': version,
  'basePriceMinor': 1500,
  'prepMinutes': 10,
  'variants': [],
  'allergens': [],
  'modifierGroups': [
    {
      'id': 'extra',
      'title': 'Supplément',
      'selection': 'multiple',
      'min': 0,
      'max': 2,
      'options': [
        {'id': 'oeuf', 'label': 'Œuf', 'priceDelta': 200, 'available': oeuf},
      ],
    },
  ],
};

AdminApiClient _api(
  Future<http.Response> Function(http.Request) handler,
  Set<String> permissions,
) =>
    AdminApiClient(
        baseUrl: 'https://api.example.test/api/v1',
        client: MockClient(handler),
      )
      ..accessToken = 'test'
      ..permissions = permissions
      ..kitchenScope.configure(const [
        AdminDashboardKitchen(id: 'k', name: 'Cuisine'),
      ], role: 'ADMIN');

void main() {
  testWidgets('kitchen toggles one option with the read version', (t) async {
    final bodies = <Map<String, dynamic>>[];
    final paths = <String>[];
    final api = _api((r) async {
      paths.add(r.url.path);
      bodies.add(jsonDecode(r.body) as Map<String, dynamic>);
      if (bodies.length == 2) {
        return http.Response(
          jsonEncode({
            'error': {
              'code': 'CONFLICT',
              'message': 'Le groupe n’aurait plus assez de choix',
            },
          }),
          409,
          headers: {'content-type': 'application/json'},
        );
      }
      return _ok(_product(oeuf: false, version: 4));
    }, {'catalog.read', 'catalog.availability'});
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OptionAvailabilityDialog(
            api: api,
            product: AdminProductRecord.fromJson(_product()),
          ),
        ),
      ),
    );
    await t.tap(find.widgetWithText(SwitchListTile, 'Œuf'));
    await t.pumpAndSettle();
    expect(
      paths.single,
      '/api/v1/admin/catalog/products/p1/options/oeuf/availability',
    );
    expect(bodies.single, {'available': false, 'expectedVersion': 3});
    expect(
      t.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isFalse,
    );
    await t.tap(find.widgetWithText(SwitchListTile, 'Œuf'));
    await t.pumpAndSettle();
    expect(bodies.last, {'available': true, 'expectedVersion': 4});
    expect(find.textContaining('plus assez de choix'), findsOneWidget);
  });

  for (final writer in [false, true]) {
    testWidgets(
      'catalogue menu: availability ${writer ? 'and editing' : 'without editing'}',
      (t) async {
        t.view.physicalSize = const Size(1400, 1000);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final api = _api(
          (r) async => r.url.path.endsWith('/categories')
              ? _ok({'items': [], 'total': 0})
              : _ok({
                  'items': [_product()],
                  'total': 1,
                  'page': 1,
                  'limit': 25,
                  'hasMore': false,
                }),
          {'catalog.read', 'catalog.availability', if (writer) 'catalog.write'},
        );
        api.kitchenScope.select('k');
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: RemoteCatalogPage(api: api, kitchenId: 'k'),
            ),
          ),
        );
        await t.pumpAndSettle();
        await t.tap(find.byTooltip('Actions de l’article'));
        await t.pumpAndSettle();
        expect(find.text('Rendre indisponible'), findsOneWidget);
        expect(find.text('Ruptures d’options'), findsOneWidget);
        expect(
          find.text('Modifier l’article'),
          writer ? findsOneWidget : findsNothing,
        );
        expect(find.text('Archiver'), writer ? findsOneWidget : findsNothing);
      },
    );
  }
}
