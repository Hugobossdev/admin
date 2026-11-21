import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/orders/management/order_detail_view.dart';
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

Future<void> _pumpDetail(WidgetTester tester, AdminApiClient api) async {
  tester.view.physicalSize = const Size(1440, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: adminTheme(),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                showOrderDetail(context, api: api, orderId: orderId),
            child: const Text('ouvrir'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('ouvrir'));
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

  testWidgets('fiche : nom de cuisine toujours affiché', (tester) async {
    await _pumpDetail(tester, _api());
    expect(find.text('Hôtel Tiama'), findsOneWidget);
    expect(find.textContaining('Gérer dans'), findsNothing);
  });

  testWidgets('fiche en vue globale : « Gérer dans » choisit la cuisine', (
    tester,
  ) async {
    final api = _api(global: true);
    await _pumpDetail(tester, api);
    await tester.tap(find.text('Gérer dans Hôtel Tiama'));
    await tester.pumpAndSettle();
    expect(api.kitchenScope.selectedId, 'kitchen-test');
    expect(find.byType(OrderDetailView), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fiche : cuisine inconnue sans bouton', (tester) async {
    await _pumpDetail(
      tester,
      _api(
        detail: {...orderJson(), 'kitchenId': 'kitchen-absente'},
        global: true,
      ),
    );
    expect(find.text('Cuisine inconnue'), findsOneWidget);
    expect(find.textContaining('Gérer dans'), findsNothing);
  });

  testWidgets('fiche : sans kitchenId, ni nom ni bouton', (tester) async {
    await _pumpDetail(
      tester,
      _api(detail: {...orderJson()}..remove('kitchenId'), global: true),
    );
    expect(find.text('Cuisine inconnue'), findsNothing);
    expect(find.textContaining('Gérer dans'), findsNothing);
    expect(find.text('Hôtel Tiama'), findsNothing);
  });

  testWidgets('vue globale : la ligne retire le préfixe de marque', (
    tester,
  ) async {
    final api = _api(global: true);
    api.kitchenScope.configure(const [
      AdminDashboardKitchen(
        id: 'kitchen-test',
        name: 'Miadounou Express — Hôtel Tiama — Plateau',
      ),
    ], role: 'ADMIN');
    api.kitchenScope.select(null);
    await _pumpList(tester, api);
    expect(find.textContaining('Hôtel Tiama — Plateau'), findsOneWidget);
    expect(find.textContaining('Miadounou Express'), findsNothing);
  });
}
