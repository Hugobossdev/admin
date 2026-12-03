import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:miadounou_admin/core/admin_api.dart';

http.Response _ok(dynamic data) => http.Response(
  jsonEncode({
    'data': data,
    'meta': {'requestId': 'test'},
  }),
  200,
  headers: const {'content-type': 'application/json'},
);

void main() {
  for (final status in [409, 429]) {
    test('preserves security quota message for HTTP $status', () async {
      const message = 'Payez ou annulez une commande en attente.';
      final api = AdminApiClient(
        baseUrl: 'https://api.example.test/api/v1',
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'error': {
                'code': status == 409 ? 'UNPAID_ORDER_LIMIT' : 'RATE_LIMITED',
                'message': message,
              },
            }),
            status,
            headers: {'content-type': 'application/json; charset=utf-8'},
          ),
        ),
      );
      await expectLater(
        api.get('/admin/staff'),
        throwsA(
          isA<AdminApiException>()
              .having((e) => e.statusCode, 'status', status)
              .having((e) => e.message, 'message', message),
        ),
      );
    });
  }

  test('maps the Core API dashboard envelope', () async {
    final api = AdminApiClient(
      baseUrl: 'https://api.example.test/api/v1',
      client: MockClient((request) async {
        expect(request.url.path, '/api/v1/admin/dashboard');
        expect(request.headers['authorization'], 'Bearer access-1');
        return _ok({
          'orders': 12,
          'grossRevenue': 85000,
          'averageBasket': 7083,
          'pendingProduction': 3,
          'lowStock': 1,
          'recentOrders': [
            {
              'id': 'order-1',
              'createdAt': '2026-10-13T10:30:00.000Z',
              'status': 'FULFILLING',
              'operationalStatus': 'in_delivery',
              'total': 8500,
              'items': [
                {'name': 'Poulet braisé', 'quantity': 1},
              ],
              'customer': {'displayName': 'Afi Kossi'},
            },
          ],
        });
      }),
    )..accessToken = 'access-1';

    final dashboard = await api.fetchDashboard();

    expect(dashboard.orders, 12);
    expect(dashboard.grossRevenue, 85000);
    expect(dashboard.recentOrders.single.customer, 'Afi Kossi');
    expect(dashboard.recentOrders.single.items, 'Poulet braisé × 1');
    expect(dashboard.recentOrders.single.operationalStatus, 'in_delivery');
  });

  test('sends the administrative login contract', () async {
    final api = AdminApiClient(
      baseUrl: 'https://api.example.test/api/v1',
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/v1/admin/auth/login');
        expect(jsonDecode(request.body), {
          'email': 'admin@example.com',
          'password': 'password',
          'totp': '123456',
        });
        return _ok({'accessToken': 'access-1', 'refreshToken': 'refresh-1'});
      }),
    );

    await api.login(
      email: 'admin@example.com',
      password: 'password',
      totp: '123456',
    );

    expect(api.accessToken, 'access-1');
    expect(api.refreshToken, 'refresh-1');
  });

  test('maps paginated administrative orders', () async {
    final api = AdminApiClient(
      baseUrl: 'https://api.example.test/api/v1',
      client: MockClient((request) async {
        expect(request.url.path, '/api/v1/admin/orders');
        expect(request.url.queryParameters['limit'], '100');
        expect(request.headers['authorization'], 'Bearer access-1');
        return _ok({
          'items': [
            {
              'id': 'order-1',
              'createdAt': '2026-10-13T10:30:00.000Z',
              'status': 'CONFIRMED',
              'paymentStatus': 'SUCCEEDED',
              'productionStatus': 'QUEUED',
              'total': 8500,
              'instructions': 'Sans oignon',
              'address': {'district': 'Bè'},
              'items': [
                {'name': 'Poulet braisé', 'quantity': 1},
              ],
              'customer': {'displayName': 'Afi Kossi'},
            },
          ],
          'total': 1,
          'page': 1,
          'limit': 100,
          'hasMore': false,
        });
      }),
    )..accessToken = 'access-1';

    final orders = await api.fetchOrders();

    expect(orders.total, 1);
    expect(orders.items.single.customer, 'Afi Kossi');
    expect(orders.items.single.zone, 'Bè');
    expect(orders.items.single.items, 'Poulet braisé × 1');
  });

  test('sends idempotency key for KDS transitions', () async {
    final api = AdminApiClient(
      baseUrl: 'https://api.example.test/api/v1',
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/v1/admin/kds/tickets/ticket-1/start');
        expect(request.headers['authorization'], 'Bearer access-1');
        expect(
          request.headers['idempotency-key'],
          matches(
            RegExp(
              r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
            ),
          ),
        );
        return _ok({'id': 'ticket-1', 'status': 'PREPARING'});
      }),
    )..accessToken = 'access-1';

    await api.startKdsTicket(
      'ticket-1',
      idempotencyKey: '11111111-1111-4111-8111-111111111111',
    );
  });

  test('maps KDS ticket with its order snapshot', () async {
    final api = AdminApiClient(
      baseUrl: 'https://api.example.test/api/v1',
      client: MockClient((request) async {
        expect(request.url.path, '/api/v1/admin/kds/tickets');
        return _ok({
          'items': [
            {
              'id': 'ticket-1',
              'orderId': 'order-1',
              'status': 'PREPARING',
              'createdAt': '2026-10-13T10:30:00.000Z',
              'order': {
                'items': [
                  {'name': 'Poulet braisé', 'quantity': 2},
                ],
                'instructions': 'Sauce à part',
                'productionStatus': 'PREPARING',
              },
            },
          ],
          'total': 1,
          'page': 1,
          'limit': 100,
          'hasMore': false,
        });
      }),
    )..accessToken = 'access-1';

    final tickets = await api.fetchKdsTickets();

    expect(tickets.items.single.orderId, 'order-1');
    expect(tickets.items.single.items, 'Poulet braisé × 2');
    expect(tickets.items.single.instructions, 'Sauce à part');
  });

  test(
    'sends catalogue availability and ingredient adjustment contracts',
    () async {
      var requestCount = 0;
      final api = AdminApiClient(
        baseUrl: 'https://api.example.test/api/v1',
        client: MockClient((request) async {
          requestCount++;
          expect(request.headers['authorization'], 'Bearer access-1');
          if (requestCount == 1) {
            expect(request.method, 'PATCH');
            expect(
              request.url.path,
              '/api/v1/admin/catalog/products/product-1/availability',
            );
            expect(jsonDecode(request.body), {'available': false});
            return _ok({
              'id': 'product-1',
              'kitchenId': 'kitchen-1',
              'name': 'Poulet',
              'slug': 'poulet',
              'status': 'ACTIVE',
              'basePriceMinor': 5000,
              'available': false,
              'prepMinutes': 20,
              'configurable': false,
              'allergens': [],
              'tags': [],
              'variants': [],
              'modifierGroups': [],
            });
          }
          expect(request.method, 'POST');
          expect(
            request.url.path,
            '/api/v1/admin/ingredients/ingredient-1/adjustments',
          );
          expect(request.headers['idempotency-key'], isNotEmpty);
          expect(jsonDecode(request.body), {
            'quantity': 4,
            'reason': 'Réception',
          });
          return _ok({
            'id': 'ingredient-1',
            'kitchenId': 'kitchen-1',
            'name': 'Riz',
            'unit': 'g',
            'quantity': 14,
            'reserved': 2,
            'threshold': 5,
            'costMinor': 100,
            'allergens': [],
          });
        }),
      )..accessToken = 'access-1';

      final product = await api.setProductAvailability('product-1', false);
      final ingredient = await api.adjustIngredient(
        'ingredient-1',
        quantity: 4,
        reason: 'Réception',
        idempotencyKey: '11111111-1111-4111-8111-111111111111',
      );

      expect(product.available, isFalse);
      expect(ingredient.name, 'Riz');
    },
  );

  test('maps categories and recipes from the Core API', () async {
    var requestCount = 0;
    final api = AdminApiClient(
      baseUrl: 'https://api.example.test/api/v1',
      client: MockClient((request) async {
        requestCount++;
        expect(request.headers['authorization'], 'Bearer access-1');
        if (requestCount == 1) {
          expect(request.url.path, '/api/v1/admin/catalog/categories');
          return _ok({
            'items': [
              {
                'id': 'category-1',
                'name': 'Plats',
                'slug': 'plats',
                'sortOrder': 1,
              },
            ],
            'total': 1,
          });
        }
        expect(request.url.path, '/api/v1/admin/recipes');
        expect(request.url.queryParameters['kitchenId'], 'kitchen-1');
        return _ok({
          'items': [
            {
              'id': 'recipe-1',
              'kitchenId': 'kitchen-1',
              'productId': 'product-1',
              'name': 'Poulet braisé',
              'instructions': 'Cuire puis dresser.',
              'ingredients': [
                {'ingredientId': 'ingredient-1', 'quantity': 250},
              ],
              'version': 2,
            },
          ],
          'total': 1,
        });
      }),
    )..accessToken = 'access-1';

    final categories = await api.fetchCategories();
    final recipes = await api.fetchRecipes(kitchenId: 'kitchen-1');

    expect(categories.items.single.slug, 'plats');
    expect(recipes.items.single.kitchenId, 'kitchen-1');
    expect(recipes.items.single.ingredients.single['quantity'], 250);
    expect(recipes.items.single.version, 2);
  });

  test('sends recipe mutation contract', () async {
    final api = AdminApiClient(
      baseUrl: 'https://api.example.test/api/v1',
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/v1/admin/recipes');
        expect(request.headers['authorization'], 'Bearer access-1');
        expect(jsonDecode(request.body), {
          'kitchenId': 'kitchen-1',
          'productId': 'product-1',
          'name': 'Poulet braisé',
          'instructions': 'Cuire puis dresser.',
          'ingredients': [
            {'ingredientId': 'ingredient-1', 'quantity': 250},
          ],
        });
        return _ok({
          'id': 'recipe-1',
          'kitchenId': 'kitchen-1',
          'productId': 'product-1',
          'name': 'Poulet braisé',
          'instructions': 'Cuire puis dresser.',
          'ingredients': [
            {'ingredientId': 'ingredient-1', 'quantity': 250},
          ],
          'version': 1,
        });
      }),
    )..accessToken = 'access-1';

    final recipe = await api.saveRecipe(
      body: {
        'kitchenId': 'kitchen-1',
        'productId': 'product-1',
        'name': 'Poulet braisé',
        'instructions': 'Cuire puis dresser.',
        'ingredients': [
          {'ingredientId': 'ingredient-1', 'quantity': 250},
        ],
      },
    );

    expect(recipe.id, 'recipe-1');
  });

  test(
    'maps order detail and sends cancel/refund idempotent contracts',
    () async {
      var requestCount = 0;
      final api = AdminApiClient(
        baseUrl: 'https://api.example.test/api/v1',
        client: MockClient((request) async {
          requestCount++;
          expect(request.headers['authorization'], 'Bearer access-1');
          if (requestCount == 1) {
            expect(request.method, 'GET');
            expect(request.url.path, '/api/v1/admin/orders/order-1');
            expect(request.headers['idempotency-key'], isNull);
            return _ok({
              'id': 'order-1',
              'createdAt': '2026-10-13T10:30:00.000Z',
              'status': 'CONFIRMED',
              'paymentStatus': 'SUCCEEDED',
              'productionStatus': 'QUEUED',
              'deliveryStatus': 'UNASSIGNED',
              'paymentMethod': 'paydunya',
              'subtotal': 8000,
              'discount': 0,
              'deliveryFee': 500,
              'serviceFee': 0,
              'total': 8500,
              'items': [
                {'name': 'Poulet braisé', 'quantity': 1},
              ],
              'address': {'district': 'Bè'},
              'customer': {'displayName': 'Afi Kossi', 'phone': '+22890000000'},
              'payments': [
                {
                  'id': 'payment-1',
                  'amount': 8500,
                  'status': 'SUCCEEDED',
                  'provider': 'paydunya',
                },
              ],
              'refunds': [],
              'events': [],
              'ticket': {'id': 'ticket-1', 'status': 'QUEUED'},
            });
          }
          expect(
            request.headers['idempotency-key'],
            matches(
              RegExp(
                r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
              ),
            ),
          );
          if (requestCount == 2) {
            expect(request.method, 'POST');
            expect(request.url.path, '/api/v1/admin/orders/order-1/cancel');
            expect(jsonDecode(request.body), {
              'reason': 'Client demande annulation',
            });
            return _ok({'id': 'order-1', 'status': 'CANCELED'});
          }
          expect(request.method, 'POST');
          expect(request.url.path, '/api/v1/admin/orders/order-1/refunds');
          expect(jsonDecode(request.body), {
            'amount': 1000,
            'reason': 'Article manquant',
          });
          return _ok({'id': 'refund-1', 'amount': 1000, 'status': 'PENDING'});
        }),
      )..accessToken = 'access-1';

      final detail = await api.fetchOrderDetail('order-1');
      await api.cancelOrder(
        'order-1',
        'Client demande annulation',
        idempotencyKey: '11111111-1111-4111-8111-111111111111',
      );
      await api.refundOrder(
        'order-1',
        amount: 1000,
        reason: 'Article manquant',
        idempotencyKey: '22222222-2222-4222-8222-222222222222',
      );

      expect(detail.order.customer, 'Afi Kossi');
      expect(detail.customerPhone, '+22890000000');
      expect(detail.payments.single['provider'], 'paydunya');
      expect(requestCount, 3);
    },
  );

  test('maps finance summary, payments, refunds and reconciliation', () async {
    var requestCount = 0;
    final api = AdminApiClient(
      baseUrl: 'https://api.example.test/api/v1',
      client: MockClient((request) async {
        requestCount++;
        expect(request.url.queryParameters['kitchenId'], 'kitchen-1');
        expect(request.url.queryParameters['limit'], '100');
        if (requestCount == 1) {
          expect(
            request.url.queryParameters['from'],
            '2026-10-01T00:00:00.000Z',
          );
          expect(request.url.queryParameters['to'], '2026-10-13T00:00:00.000Z');
        }
        expect(request.headers['authorization'], 'Bearer access-1');
        if (request.url.path == '/api/v1/admin/finance') {
          return _ok({
            'currency': 'XOF',
            'grossCollected': 10000,
            'refunded': 1000,
            'netCollected': 9000,
            'pendingRefundAmount': 250,
            'ledger': [
              {'account': 'CUSTOMER_BALANCE', 'amount': 10000, 'count': 1},
            ],
          });
        }
        if (request.url.path == '/api/v1/admin/payments') {
          return _ok({
            'items': [
              {
                'id': 'payment-1',
                'orderId': 'order-1',
                'amount': 10000,
                'currency': 'XOF',
                'status': 'SUCCEEDED',
                'provider': 'paydunya',
                'createdAt': '2026-10-13T10:00:00.000Z',
              },
            ],
            'total': 1,
          });
        }
        if (request.url.path == '/api/v1/admin/refunds') {
          return _ok({
            'items': [
              {
                'id': 'refund-1',
                'paymentId': 'payment-1',
                'orderId': 'order-1',
                'amount': 1000,
                'reason': 'Article manquant',
                'status': 'SUCCEEDED',
                'attemptCount': 1,
                'createdAt': '2026-10-13T10:05:00.000Z',
              },
            ],
            'total': 1,
          });
        }
        expect(request.url.path, '/api/v1/admin/finance/reconciliation');
        return _ok({
          'items': [
            {
              'payment': {
                'id': 'payment-1',
                'orderId': 'order-1',
                'amount': 10000,
                'currency': 'XOF',
                'status': 'SUCCEEDED',
                'provider': 'paydunya',
              },
              'refunded': 1000,
              'issues': ['LEDGER_MISSING'],
              'ledger': [],
            },
          ],
          'total': 1,
        });
      }),
    )..accessToken = 'access-1';

    final summary = await api.fetchFinance(
      kitchenId: 'kitchen-1',
      from: '2026-10-01T00:00:00.000Z',
      to: '2026-10-13T00:00:00.000Z',
    );
    final payments = await api.fetchPayments(kitchenId: 'kitchen-1');
    final refunds = await api.fetchRefunds(kitchenId: 'kitchen-1');
    final reconciliation = await api.fetchReconciliation(
      kitchenId: 'kitchen-1',
    );

    expect(summary.netCollected, 9000);
    expect(payments.items.single.provider, 'paydunya');
    expect(refunds.items.single.amount, 1000);
    expect(reconciliation.items.single.issues, ['LEDGER_MISSING']);
    expect(requestCount, 4);
  });
}
