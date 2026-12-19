import 'support/mutation_backend.dart';
import 'support/report_fixture.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/main.dart';

http.Response ok(dynamic data) => http.Response(
  jsonEncode({'data': data}),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
AdminApiClient apiFor(Future<http.Response> Function(http.Request) handler) =>
    AdminApiClient(
        baseUrl: 'https://api.example.test/api/v1',
        client: MockClient(MutationBackend(handler).call),
      )
      ..accessToken = 'test'
      ..kitchenScope.configure(const [
        AdminDashboardKitchen(id: 'kitchen-test', name: 'Test'),
      ], role: 'ADMIN');

Map<String, dynamic> pageFor(Uri uri, {int total = 275}) {
  final page = int.parse(uri.queryParameters['page']!);
  final limit = int.parse(uri.queryParameters['limit']!);
  final start = (page - 1) * limit;
  final count = (total - start).clamp(0, limit);
  return {
    'items': List.generate(
      count,
      (i) => {
        'id': 'row-${start + i}',
        'items': [],
        'status': 'QUEUED',
        'quantity': start + i,
      },
    ),
    'page': page,
    'limit': limit,
    'total': total,
    'hasMore': start + count < total,
  };
}

void main() {
  for (final width in [768.0, 1280.0]) {
    testWidgets(
      'finance exposes all page rows and limits reconciliation claim at width $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final requests = <Uri>[];
        final api = apiFor((request) async {
          requests.add(request.url);
          if (request.url.path.endsWith('/finance')) {
            return ok(reportFixture(request.url));
          }
          if (request.url.path.endsWith('/payment-alerts')) {
            return ok({'items': [], 'total': 0});
          }
          final data = pageFor(request.url);
          data['items'] = (data['items'] as List)
              .map((row) => {...row, 'orderId': 'order-${row['id']}'})
              .toList();
          if (request.url.path.endsWith('/reconciliation')) {
            data['items'] = (data['items'] as List)
                .map((row) => {'payment': row})
                .toList();
          }
          return ok(data);
        });
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: RemoteFinancePage(api: api)),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Aucune anomalie détectée sur cette page'),
          findsOneWidget,
        );
        expect(
          find.text(
            'Ce résultat ne valide pas les autres pages de la période.',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('order-row-24'), findsNWidgets(2));
        final card = find
            .ancestor(of: find.text('Paiements'), matching: find.byType(Card))
            .first;
        final next = find.descendant(
          of: card,
          matching: find.widgetWithText(OutlinedButton, 'Suivant'),
        );
        await tester.ensureVisible(next);
        await tester.tap(next);
        await tester.pumpAndSettle();
        expect(
          requests
              .lastWhere((u) => u.path.endsWith('/payments'))
              .queryParameters['page'],
          '2',
        );
        expect(
          requests
              .lastWhere((u) => u.path.endsWith('/refunds'))
              .queryParameters['page'],
          '1',
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'catalog uncategorized filter is sent to server with pagination',
    (tester) async {
      final requests = <Uri>[];
      final api = apiFor((request) async {
        requests.add(request.url);
        if (request.url.path.endsWith('/categories')) {
          return ok({'items': [], 'total': 0});
        }
        return ok(pageFor(request.url, total: 26));
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: RemoteCatalogPage(api: api)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Sans catégorie'));
      await tester.pumpAndSettle();
      final filtered = requests.lastWhere(
        (uri) => uri.path.endsWith('/products'),
      );
      expect(filtered.queryParameters['uncategorized'], 'true');
      expect(filtered.queryParameters.containsKey('categoryId'), false);
      final next = find.widgetWithText(OutlinedButton, 'Suivant');
      await tester.ensureVisible(next);
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(
        requests
            .lastWhere((u) => u.path.endsWith('/products'))
            .queryParameters['page'],
        '2',
      );
      expect(tester.takeException(), isNull);
    },
  );

  test('every operational collection supports bounded page reads and server search', () async {
    final requests = <Uri>[];
    final api = apiFor((request) async {
      requests.add(request.url);
      final data = pageFor(request.url);
      if (request.url.path.endsWith('/reconciliation')) {
        data['items'] = (data['items'] as List)
            .map((row) => {'payment': row})
            .toList();
      }
      return ok(data);
    });
    await api.fetchOrders(page: 3, search: 'needle', view: 'ready');
    await api.fetchKdsTickets(page: 3, search: 'needle', status: 'READY');
    await api.fetchProducts(page: 3, search: 'needle', categoryId: 'category');
    await api.fetchIngredients(page: 3, search: 'needle');
    await api.fetchStockMovements(page: 3, search: 'needle');
    await api.fetchRecipes(page: 3, search: 'needle');
    await api.fetchPayments(page: 3, search: 'needle');
    await api.fetchRefunds(page: 3, search: 'needle');
    await api.fetchReconciliation(page: 3, search: 'needle');
    expect(requests, hasLength(9));
    expect(
      requests.every(
        (uri) =>
            uri.queryParameters['page'] == '3' &&
            uri.queryParameters['limit'] == '25' &&
            uri.queryParameters['search'] == 'needle',
      ),
      true,
    );
    expect(requests[0].queryParameters['view'], 'ready');
    expect(requests[1].queryParameters['status'], 'READY');
    expect(requests[2].queryParameters['categoryId'], 'category');
  });

  test('single page mode rejects truncated or duplicate records', () async {
    for (final duplicate in [false, true]) {
      final api = apiFor(
        (_) async => ok({
          'items': duplicate
              ? [
                  {'id': 'same'},
                  {'id': 'same'},
                ]
              : [
                  {'id': 'one'},
                ],
          'total': 2,
        }),
      );
      await expectLater(
        api.fetchOrders(page: 1),
        throwsA(isA<AdminApiException>()),
      );
    }
  });

  test('275 orders are navigable without fetching all pages; search finds row 274 and survives mutations', () async {
    final requests = <Uri>[];
    final api = apiFor((request) async {
      if (request.method != 'GET') return ok({});
      requests.add(request.url);
      final data = pageFor(request.url);
      if (request.url.queryParameters['search'] == 'Afi') {
        data['items'] = [
          {
            'id': 'row-274',
            'customer': {'displayName': 'Afi'},
          },
        ];
        data['total'] = 1;
        data['hasMore'] = false;
      }
      return ok(data);
    });
    final controller = AdminOrdersController(api);
    await controller.load();
    expect(requests, hasLength(1));
    expect(controller.items, hasLength(25));
    final ids = controller.items.map((e) => e.id).toList();
    for (var page = 2; page <= 11; page++) {
      await controller.goToPage(page);
      ids.addAll(controller.items.map((e) => e.id));
    }
    expect(ids.length, 275);
    expect(ids.toSet().length, 275);
    expect(controller.query.hasNext, false);
    await controller.load(search: 'Afi');
    expect(controller.items.single.id, 'row-274');
    expect(controller.query.page, 1);
    await controller.filterChanged('ready');
    expect(await controller.cancel('row-274', 'test reason'), true);
    expect(requests.last.queryParameters['search'], 'Afi');
    expect(requests.last.queryParameters['view'], 'ready');
    controller.dispose();
  });

  test(
    'new search invalidates old response immediately, before debounce expires',
    () async {
      final response = Completer<http.Response>();
      final requests = <Uri>[];
      final api = apiFor((request) async {
        requests.add(request.url);
        if (request.url.queryParameters['search'] == 'old') {
          return response.future;
        }
        return ok({
          'items': [
            {'id': 'new'},
          ],
          'total': 1,
        });
      });
      final controller = AdminOrdersController(api);
      final oldLoad = controller.load(search: 'old');
      await Future<void>.delayed(Duration.zero);
      controller.searchChanged('n');
      controller.searchChanged('new');
      response.complete(
        ok({
          'items': [
            {'id': 'old'},
          ],
          'total': 1,
        }),
      );
      await oldLoad;
      expect(controller.items, isEmpty);
      expect(controller.loading, true);
      await Future<void>.delayed(const Duration(milliseconds: 420));
      expect(requests.map((u) => u.queryParameters['search']), ['old', 'new']);
      expect(controller.items.single.id, 'new');
      controller.searchChanged('disposed');
      controller.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 420));
      expect(requests, hasLength(2));
    },
  );

  test(
    'deleting last row returns to existing page with filters retained',
    () async {
      var deleted = false;
      final api = apiFor((request) async {
        if (request.method != 'GET') {
          deleted = true;
          return ok({});
        }
        return ok(pageFor(request.url, total: deleted ? 25 : 26));
      });
      final controller = AdminOrdersController(api);
      await controller.filterChanged('closed');
      await controller.goToPage(2);
      expect(controller.items, hasLength(1));
      expect(await controller.cancel('row-25', 'test reason'), true);
      expect(controller.query.page, 1);
      expect(controller.query.filter, 'closed');
      expect(controller.items, hasLength(25));
      controller.dispose();
    },
  );

  test(
    'finance keeps independent pages, searches and fixed period after refresh',
    () async {
      final requests = <Uri>[];
      final api = apiFor((request) async {
        requests.add(request.url);
        if (request.url.path.endsWith('/finance')) {
          return ok(reportFixture(request.url));
        }
        if (request.url.path.endsWith('/payment-alerts')) {
          return ok({'items': [], 'total': 0});
        }
        final data = pageFor(request.url);
        if (request.url.path.endsWith('/reconciliation')) {
          data['items'] = (data['items'] as List)
              .map((row) => {'payment': row})
              .toList();
        }
        return ok(data);
      });
      final controller = AdminFinanceController(api);
      await controller.load(
        from: '2026-10-01T00:00:00Z',
        to: '2026-10-15T00:00:00Z',
      );
      await controller.goToPage(controller.paymentsQuery, 3);
      await controller.goToPage(controller.refundsQuery, 2);
      controller.reconciliationQuery.search = 'SUCCEEDED';
      await controller.load();
      expect(controller.error, isNull);
      // Synthèse, paiements, remboursements, réconciliation puis alertes paiement.
      final last = requests.sublist(requests.length - 5);
      expect(
        last.every((u) => u.queryParameters['from'] == '2026-10-01T00:00:00Z'),
        true,
      );
      expect(last[1].queryParameters['page'], '3');
      expect(last[2].queryParameters['page'], '2');
      expect(last[3].queryParameters['search'], 'SUCCEEDED');
      expect(controller.paymentsQuery.total, 275);
      expect(controller.payments, hasLength(25));
      controller.dispose();
    },
  );

  test(
    'inventory lookup choices beyond page one are loaded only for recipe form',
    () async {
      final requests = <Uri>[];
      final api = apiFor((request) async {
        if (request.method != 'GET') {
          return ok({'id': 'row-0', 'quantity': 100});
        }
        requests.add(request.url);
        return ok(pageFor(request.url));
      });
      final controller = AdminInventoryController(api);
      await controller.load();
      expect(requests, hasLength(3));
      expect(requests.any((uri) => uri.path.endsWith('/products')), false);
      expect(controller.items, hasLength(25));
      expect(await controller.loadRecipeChoices(), true);
      expect(controller.recipeIngredients, hasLength(275));
      expect(controller.products, hasLength(275));
      expect(controller.items, hasLength(25));
      await controller.goToPage(controller.movementsQuery, 3);
      expect(controller.movements.first.quantity, 50);
      expect(controller.query.page, 1);
      final previousEnd = requests
          .lastWhere((uri) => uri.path.endsWith('/stock-movements'))
          .queryParameters['to'];
      await controller.load();
      expect(
        requests
            .lastWhere((uri) => uri.path.endsWith('/stock-movements'))
            .queryParameters['to'],
        previousEnd,
      );
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(
        await controller.adjust(
          'row-0',
          quantity: 1,
          reason: 'Test adjustment',
        ),
        true,
      );
      expect(
        requests
            .lastWhere((uri) => uri.path.endsWith('/stock-movements'))
            .queryParameters['to'],
        isNot(previousEnd),
      );
      expect(controller.movementsQuery.page, 3);
      controller.dispose();
    },
  );

  testWidgets('orders UI sends search and retains input while paging', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final requests = <Uri>[];
    final api = apiFor((request) async {
      requests.add(request.url);
      return ok(pageFor(request.url, total: 26));
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: RemoteOrdersPage(api: api)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Afi');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(requests.last.queryParameters['search'], 'Afi');
    final next = find.widgetWithText(OutlinedButton, 'Suivant');
    await tester.ensureVisible(next);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(requests.last.queryParameters['page'], '2');
    expect(requests.last.queryParameters['search'], 'Afi');
    expect(find.text('Afi'), findsOneWidget);
    expect(find.textContaining('1 affiché(s) sur 26'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('KDS search remains focused during debounce and loading', (
    tester,
  ) async {
    final pending = Completer<http.Response>();
    final api = apiFor(
      (request) async => request.url.queryParameters.containsKey('search')
          ? pending.future
          : ok({'items': [], 'total': 0}),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: RemoteKitchenPage(api: api)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'instruction');
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('instruction'), findsOneWidget);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
      true,
    );
    pending.complete(ok({'items': [], 'total': 0}));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
