import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/main.dart';

import 'order_management_test.dart' show apiFor, ok, orderId, orderJson;

const _tiama = AdminDashboardKitchen(id: 'kitchen-test', name: 'Hôtel Tiama');

/// [detail] is what `GET /admin/orders/:id` returns; the list returns it too.
AdminApiClient _api({Map<String, dynamic>? detail, bool global = false}) {
  final order = detail ?? orderJson();
  final api = apiFor((http.Request request) async {
    final path = request.url.path;
    if (path.endsWith('/admin/orders/drivers')) return ok({'items': []});
    if (path.endsWith('/admin/orders/$orderId')) return ok(order);
    return ok({
      'items': [order],
      'total': 1,
    });
  });
  api.kitchenScope.configure(const [_tiama], role: 'ADMIN');
  if (global) api.kitchenScope.select(null);
  return api;
}

Future<void> _pumpList(
  WidgetTester tester,
  AdminApiClient api, {
  Size size = const Size(1440, 1000),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: adminTheme(),
      home: Scaffold(
        body: SingleChildScrollView(child: RemoteOrdersPage(api: api)),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Cuisine visible sur les commandes — données synthétiques de test.
void main() {
  test('fromJson lit kitchenId, null si absent ou vide', () {
    expect(
      AdminOrderRecord.fromJson({'id': 'o1', 'kitchenId': 'k1'}).kitchenId,
      'k1',
    );
    expect(AdminOrderRecord.fromJson({'id': 'o1'}).kitchenId, isNull);
    expect(
      AdminOrderRecord.fromJson({'id': 'o1', 'kitchenId': ''}).kitchenId,
      isNull,
    );
  });

  test('nameOf donne le nom, « Cuisine inconnue » ou null', () {
    final scope = AdminKitchenScope()
      ..configure(const [
        AdminDashboardKitchen(id: 'k1', name: 'Hôtel Tiama — Plateau'),
      ], role: 'ADMIN');
    expect(scope.nameOf('k1'), 'Hôtel Tiama — Plateau');
    expect(scope.nameOf('k9'), 'Cuisine inconnue');
    expect(scope.nameOf(null), isNull);
    expect(scope.nameOf(''), isNull);
  });

  testWidgets('vue globale : la ligne affiche la cuisine', (tester) async {
    await _pumpList(tester, _api(global: true));
    expect(find.textContaining('Hôtel Tiama'), findsOneWidget);
  });

  testWidgets('cuisine choisie : la ligne n’affiche pas la cuisine', (
    tester,
  ) async {
    await _pumpList(tester, _api());
    expect(find.textContaining('Hôtel Tiama'), findsNothing);
  });

  testWidgets('écran étroit en vue globale : pas de débordement', (
    tester,
  ) async {
    await _pumpList(tester, _api(global: true), size: const Size(600, 1000));
    expect(find.textContaining('Hôtel Tiama'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
