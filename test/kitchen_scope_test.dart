import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/orders/dish_sheet.dart';
import 'package:miadounou_admin/main.dart';

const a = '11111111-1111-4111-8111-111111111111';
const b = '22222222-2222-4222-8222-222222222222';
const kitchens = [
  AdminDashboardKitchen(id: a, name: 'Cuisine Nord'),
  AdminDashboardKitchen(id: b, name: 'Cuisine Sud'),
];
http.Response ok(dynamic data) => http.Response(
  jsonEncode({'data': data}),
  200,
  headers: {'content-type': 'application/json'},
);
AdminApiClient client(Future<http.Response> Function(http.Request) handler) =>
    AdminApiClient(
      baseUrl: 'https://api.example.test/api/v1',
      client: MockClient(handler),
    )..accessToken = 'test';

void main() {
  test(
    'ADMIN selects UUID or global; STAFF can only select its assigned kitchen',
    () {
      final scope = AdminKitchenScope()..configure(kitchens, role: 'ADMIN');
      // Jamais la première cuisine d'office : vue globale au départ.
      expect(scope.selectedId, isNull);
      scope.select(a);
      scope.select(b);
      expect(scope.selectedId, b);
      scope.select(null);
      expect(scope.globalAllowed, isTrue);
      expect(scope.canMutate, isFalse);
      scope.configure(kitchens, role: 'STAFF', staffKitchenId: b);
      expect(scope.kitchens.map((value) => value.id), [b]);
      expect(scope.selectedId, b);
      expect(() => scope.select(a), throwsStateError);
      expect(() => scope.select(null), throwsStateError);
      scope.configure(kitchens, role: 'STAFF');
      expect(scope.hasAccess, isFalse);
      scope.dispose();
    },
  );

  test('authorized kitchen loading follows every server page', () async {
    final api = client((request) async {
      expect(request.url.path, '/api/v1/admin/kitchens');
      expect(request.url.queryParameters.containsKey('kitchenId'), isFalse);
      final first = request.url.queryParameters['page'] == '1';
      return ok({
        'items': [
          {'id': first ? a : b, 'name': first ? 'Nord' : 'Sud'},
        ],
        'hasMore': first,
      });
    });
    api.kitchenScope.configure(kitchens, role: 'ADMIN');
    api.kitchenScope.select(kitchens.first.id);
    expect((await api.fetchAuthorizedKitchens()).map((value) => value.id), [
      a,
      b,
    ]);
  });

  test('staff login initializes its server assignment before loading the dashboard', () async {
    final api = client((request) async {
      if (request.url.path.endsWith('/auth/login')) {
        return ok({'accessToken': 'access', 'refreshToken': 'refresh'});
      }
      if (request.url.path.endsWith('/me')) {
        return ok({'role': 'STAFF', 'kitchenId': b, 'displayName': 'Cuisine'});
      }
      if (request.url.path.endsWith('/capabilities')) {
        return ok({
          'permissions': ['dashboard.read'],
        });
      }
      if (request.url.path.endsWith('/kitchens')) {
        return ok({
          'items': [
            {'id': b, 'name': 'Cuisine Sud'},
          ],
          'hasMore': false,
        });
      }
      expect(request.url.path, '/api/v1/admin/dashboard');
      expect(request.url.queryParameters['kitchenId'], b);
      return ok({
        'orders': 2,
        'kitchens': [
          {'id': b, 'name': 'Cuisine Sud'},
        ],
      });
    });
    final session = AdminSessionController(api);
    await session.signIn(
      email: 'staff@example.test',
      password: 'test-password',
      totp: '123456',
    );
    expect(session.state, AdminSessionState.authenticated);
    expect(api.kitchenScope.selectedId, b);
    expect(api.kitchenScope.globalAllowed, isFalse);
    expect(session.dashboard!.orders, 2);
    session.dispose();
  });

  test(
    'a mutation is never replayed after kitchen changes during token refresh',
    () async {
      final refreshStarted = Completer<void>();
      final refreshResult = Completer<http.Response>();
      var mutationCalls = 0;
      final api = client((request) async {
        if (request.url.path.endsWith('/auth/refresh')) {
          refreshStarted.complete();
          return refreshResult.future;
        }
        mutationCalls++;
        return http.Response('{}', 401);
      })..refreshToken = 'refresh';
      api.kitchenScope.configure(kitchens, role: 'ADMIN');
      api.kitchenScope.select(kitchens.first.id);
      final outcome = expectLater(
        api.cancelOrder(
          'order-A',
          'Test reprise',
          idempotencyKey: '11111111-1111-4111-8111-111111111111',
        ),
        throwsA(
          isA<AdminApiException>().having(
            (error) => error.code,
            'code',
            'KITCHEN_CONTEXT_CHANGED',
          ),
        ),
      );
      await refreshStarted.future;
      api.kitchenScope.select(b);
      refreshResult.complete(
        ok({'accessToken': 'new-access', 'refreshToken': 'new-refresh'}),
      );
      await outcome;
      expect(mutationCalls, 1);
    },
  );

  test(
    'all connected operational reads propagate the selected kitchen',
    () async {
      final paths = <String>[];
      final api = client((request) async {
        expect(request.url.queryParameters['kitchenId'], a);
        paths.add(request.url.path);
        return ok({'items': [], 'total': 0});
      });
      api.kitchenScope.configure(kitchens, role: 'ADMIN');
      api.kitchenScope.select(kitchens.first.id);
      await Future.wait([
        api.fetchDashboard(),
        api.fetchOrders(),
        api.fetchKdsTickets(),
        api.fetchProducts(),
        api.fetchIngredients(),
        api.fetchStockMovements(),
        api.fetchRecipes(),
        api.fetchFinance(),
        api.fetchPayments(),
        api.fetchRefunds(),
        api.fetchReconciliation(),
        api.get('/admin/dispatch/jobs', authenticated: true),
        api.fetchIncidents(),
      ]);
      expect(paths, hasLength(13));
    },
  );

  test(
    'global is read-only and an absent or mismatched kitchen causes no request',
    () async {
      var calls = 0;
      final api = client((request) async {
        calls++;
        expect(request.url.queryParameters.containsKey('kitchenId'), isFalse);
        return ok({'items': [], 'total': 0});
      });
      api.kitchenScope.configure(kitchens, role: 'ADMIN');
      api.kitchenScope.select(b);
      await expectLater(
        api.fetchProducts(kitchenId: a),
        throwsA(isA<AdminApiException>()),
      );
      await expectLater(
        api.saveProduct(body: {'kitchenId': a}),
        throwsA(isA<AdminApiException>()),
      );
      expect(calls, 0);
      api.kitchenScope.select(null);
      await api.fetchOrders();
      await expectLater(
        api.cancelOrder('order-1', 'test'),
        throwsA(isA<AdminApiException>()),
      );
      expect(calls, 1);
      api.kitchenScope.configure([], role: 'ADMIN');
      await expectLater(api.fetchOrders(), throwsA(isA<AdminApiException>()));
      expect(calls, 1);
    },
  );

  test('late success from A is ignored after B loads and old controller cannot mutate', () async {
    final delayed = Completer<http.Response>();
    var writes = 0;
    final api = client((request) async {
      if (request.method != 'GET') {
        writes++;
        return ok({});
      }
      if (request.url.queryParameters['kitchenId'] == a) return delayed.future;
      return ok({
        'items': [
          {'id': 'order-B'},
        ],
        'total': 1,
      });
    });
    api.kitchenScope.configure(kitchens, role: 'ADMIN');
    api.kitchenScope.select(kitchens.first.id);
    final old = AdminOrdersController(api);
    final oldLoad = old.load();
    await Future<void>.delayed(Duration.zero);
    api.kitchenScope.select(b);
    old.dispose();
    final current = AdminOrdersController(api);
    await current.load();
    delayed.complete(
      ok({
        'items': [
          {'id': 'order-A'},
        ],
        'total': 1,
      }),
    );
    await oldLoad;
    expect(old.items, isEmpty);
    expect(current.items.single.id, 'order-B');
    expect(await old.cancel('order-A', 'Ancien dialogue'), isFalse);
    expect(writes, 0);
    current.dispose();
  });

  test('late error after disposal is ignored for catalog, inventory, KDS and finance', () async {
    final delayed = Completer<http.Response>();
    final api = client((_) => delayed.future);
    api.kitchenScope.configure(kitchens, role: 'ADMIN');
    api.kitchenScope.select(kitchens.first.id);
    final catalog = AdminCatalogController(api, kitchenId: a);
    final inventory = AdminInventoryController(api, kitchenId: a);
    final kds = AdminKdsController(api);
    final finance = AdminFinanceController(api, kitchenId: a);
    final pending = Future.wait([
      catalog.load(),
      inventory.load(),
      kds.load(),
      finance.load(),
    ]);
    await Future<void>.delayed(Duration.zero);
    api.kitchenScope.select(b);
    for (final controller in [catalog, inventory, kds, finance]) {
      controller.dispose();
    }
    delayed.complete(http.Response('{}', 503));
    await pending;
    expect(catalog.error, isNull);
    expect(inventory.error, isNull);
    expect(kds.error, isNull);
    expect(finance.error, isNull);
  });

  testWidgets(
    'shell switches data, keeps kitchen choices and closes stale mutation dialogs',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var writes = 0;
      final api = client((request) async {
        if (request.method != 'GET') {
          writes++;
          return ok({});
        }
        if (request.url.path.endsWith('/dashboard')) {
          return ok({
            'orders': request.url.queryParameters['kitchenId'] == a ? 10 : 20,
            'kitchens': [],
          });
        }
        if (request.url.path.endsWith('/products')) {
          return ok({
            'items': [
              {
                'id': 'product',
                'name': request.url.queryParameters['kitchenId'] == a
                    ? 'Plat Nord'
                    : 'Plat Sud',
                'kitchenId': request.url.queryParameters['kitchenId'],
                'basePriceMinor': 1000,
              },
            ],
            'total': 1,
          });
        }
        return ok({'items': [], 'total': 0});
      });
      api.kitchenScope.configure(kitchens, role: 'ADMIN');
      api.kitchenScope.select(kitchens.first.id);
      await tester.pumpWidget(
        MaterialApp(
          home: AdminShell(
            store: AdminStore(),
            api: api,
            user: const AdminUser(
              displayName: 'Opérateur',
              email: '',
              role: 'ADMIN',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Catalogue').first);
      await tester.pumpAndSettle();
      expect(find.text('Plat Nord'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('kitchen-selector')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cuisine Sud').last);
      await tester.pumpAndSettle();
      expect(find.text('Plat Sud'), findsOneWidget);
      expect(find.text('Plat Nord'), findsNothing);
      expect(api.kitchenScope.kitchens, hasLength(2));
      await tester.tap(find.text('Nouvel article'));
      await tester.pumpAndSettle();
      expect(find.byType(DishSheet), findsOneWidget);
      api.kitchenScope.select(a);
      await tester.pumpAndSettle();
      expect(find.byType(DishSheet), findsNothing);
      expect(find.text('Plat Nord'), findsOneWidget);
      expect(writes, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'tablet selector offers only the staff kitchen and no kitchen blocks live modules',
    (tester) async {
      tester.view.physicalSize = const Size(768, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = client((_) async => ok({'kitchens': []}));
      api.kitchenScope.configure(kitchens, role: 'STAFF', staffKitchenId: b);
      await tester.pumpWidget(
        MaterialApp(
          home: AdminShell(
            store: AdminStore(),
            api: api,
            user: const AdminUser(
              displayName: 'Cuisine',
              email: '',
              role: 'STAFF',
              kitchenId: b,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('kitchen-selector')));
      await tester.pumpAndSettle();
      expect(find.text('Toutes les cuisines'), findsNothing);
      expect(find.text('Cuisine Nord'), findsNothing);
      expect(find.text('Cuisine Sud'), findsWidgets);
      api.kitchenScope.configure([], role: 'STAFF', staffKitchenId: b);
      await tester.pumpAndSettle();
      expect(find.text('Aucune cuisine autorisée'), findsWidgets);
      expect(
        find.text('Demande une affectation à une cuisine à un administrateur.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
