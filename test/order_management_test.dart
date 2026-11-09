import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/orders/management/order_receipt.dart';
import 'package:miadounou_admin/features/orders/management/order_vocabulary.dart';
import 'package:miadounou_admin/main.dart';

import 'support/mutation_backend.dart';

/// Lot 2 — interface de gestion des commandes : filtres serveur, actions
/// pilotées par le serveur, motifs normalisés, reçu. Données synthétiques de
/// test uniquement (aucune donnée réelle, aucun prestataire appelé).

http.Response ok(dynamic data) => http.Response(
  jsonEncode({'data': data}),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

AdminApiClient apiFor(Future<http.Response> Function(http.Request) handler) =>
    AdminApiClient(
        baseUrl: 'https://api.example.test/api/v1',
        client: MockClient(handler),
      )
      ..accessToken = 'access'
      ..refreshToken = 'refresh'
      ..permissions = {
        'orders.read',
        'orders.accept',
        'orders.cancel',
        'dispatch.read',
      }
      ..kitchenScope.configure(const [
        AdminDashboardKitchen(id: 'kitchen-test', name: 'Test'),
      ], role: 'ADMIN');

const orderId = '0b6f4e7a-1111-4111-8111-111111111111';

Map<String, dynamic> orderJson({
  String operational = 'pending_confirmation',
  List<Map<String, dynamic>>? actions,
}) => {
  'id': orderId,
  'kitchenId': 'kitchen-test',
  'version': 3,
  'items': [
    {
      'productName': 'Riz sauce arachide',
      'quantity': 2,
      'unitPrice': 1500,
      'lineTotal': 3000,
      'modifiers': [],
      'allergens': ['Arachides'],
    },
  ],
  'status': 'CONFIRMED',
  'paymentStatus': 'SUCCEEDED',
  'productionStatus': 'NOT_STARTED',
  'deliveryStatus': 'UNASSIGNED',
  'operationalStatus': operational,
  'paymentMethod': 'paydunya',
  'instructions': 'Sonner deux fois',
  'subtotal': 3000,
  'discount': 0,
  'deliveryFee': 500,
  'serviceFee': 0,
  'total': 3500,
  'createdAt': '2026-11-09T10:00:00.000Z',
  'address': {'line1': 'Rue des Cocotiers', 'district': 'Cadjehoun'},
  'customer': {'displayName': 'Client Test', 'phone': '+22900000001'},
  'driver': null,
  'payments': [
    {
      'status': 'SUCCEEDED',
      'amount': 3500,
      'provider': 'paydunya',
      'providerReference': 'test-ref-1',
    },
  ],
  'refunds': [],
  'events': [
    {'type': 'payment.succeeded', 'createdAt': '2026-11-09T10:01:00.000Z'},
    {
      'type': 'order.confirmed',
      'createdAt': '2026-11-09T10:01:00.000Z',
      'payload': {'awaitingAcceptance': true},
    },
  ],
  'ticket': {'id': 'ticket-1', 'status': 'NOT_STARTED', 'version': 1},
  'refundableAmount': 3500,
  'deliveryId': 'delivery-1',
  'delivery': {'id': 'delivery-1', 'status': 'UNASSIGNED', 'driver': null},
  'customerHistory': {'totalOrders': 1, 'recent': []},
  'actions':
      actions ??
      [
        {'action': 'accept', 'allowed': true, 'reason': null},
        {'action': 'reject', 'allowed': true, 'reason': null},
        {'action': 'cancel', 'allowed': true, 'reason': null},
        {
          'action': 'refund',
          'allowed': false,
          'reason': 'Permission insuffisante.',
        },
        {
          'action': 'assign_driver',
          'allowed': false,
          'reason': 'Commande à confirmer avant affectation.',
        },
      ],
};

void main() {
  test('server filters are sent with the list request and parsed back', () async {
    final requests = <Uri>[];
    final api = apiFor((request) async {
      requests.add(request.url);
      return ok({
        'items': [
          orderJson()..['driver'] = {'id': 'driver-1', 'name': 'Kodjo M.'},
        ],
        'total': 1,
      });
    });
    final page = await api.fetchOrders(
      filters: AdminOrderFilters(
        operationalStatus: 'pending_confirmation',
        paymentMethod: 'cash',
        driverId: 'driver-1',
        sort: 'total_desc',
        from: DateTime.utc(2026, 11, 1),
        to: DateTime.utc(2026, 11, 9),
      ),
    );
    final query = requests.single.queryParameters;
    expect(query['operationalStatus'], 'pending_confirmation');
    expect(query['paymentMethod'], 'cash');
    expect(query['driverId'], 'driver-1');
    expect(query['sort'], 'total_desc');
    expect(query['from'], '2026-11-01T00:00:00.000Z');
    expect(query['to'], '2026-11-09T00:00:00.000Z');
    final order = page.items.single;
    expect(order.operationalStatus, 'pending_confirmation');
    expect(order.driverName, 'Kodjo M.');
    expect(order.version, 3);
    expect(order.orderedItems.single.lineTotal, 3000);
  });

  test('default sort and empty filters add no query parameter', () async {
    final requests = <Uri>[];
    final api = apiFor((request) async {
      requests.add(request.url);
      return ok({'items': [], 'total': 0});
    });
    await api.fetchOrders();
    expect(
      requests.single.queryParameters.keys.toSet().intersection({
        'operationalStatus',
        'paymentMethod',
        'driverId',
        'sort',
        'from',
        'to',
      }),
      isEmpty,
    );
  });

  test('detail exposes server-computed actions without recomputing them', () {
    final detail = AdminOrderDetail.fromJson(orderJson());
    expect(detail.can('accept'), true);
    expect(detail.can('refund'), false);
    expect(detail.action('refund')!.reason, 'Permission insuffisante.');
    expect(detail.can('unknown'), false);
    expect(detail.customerOrders, 1);
  });

  test('accept and reject go through recoverable mutations with their exact payloads', () async {
    final forwarded = <String, dynamic>{};
    final backend = MutationBackend((request) async {
      forwarded[request.url.path] = jsonDecode(request.body);
      return ok({'id': orderId});
    });
    final api = apiFor(backend.call);
    await api.acceptOrder(orderId, expectedVersion: 3, note: '  RAS ');
    await api.rejectOrder(orderId, reasonCode: 'PRODUCT_UNAVAILABLE', reason: 'Plus de riz');
    expect(forwarded['/api/v1/admin/orders/$orderId/accept'], {
      'expectedVersion': 3,
      'note': 'RAS',
    });
    expect(forwarded['/api/v1/admin/orders/$orderId/reject'], {
      'reasonCode': 'PRODUCT_UNAVAILABLE',
      'reason': 'Plus de riz',
    });
  });

  test('cancel sends the normalized reason code and an optional reduced refund', () async {
    final bodies = <dynamic>[];
    final api = apiFor((request) async {
      bodies.add(jsonDecode(request.body));
      return ok({'id': orderId, 'status': 'CANCELED'});
    });
    await api.cancelOrder(
      orderId,
      '',
      reasonCode: 'CUSTOMER_REQUEST',
      idempotencyKey: '11111111-1111-4111-8111-111111111111',
    );
    await api.cancelOrder(
      orderId,
      'Client absent',
      reasonCode: 'OTHER',
      refundAmount: 1000,
      idempotencyKey: '22222222-2222-4222-8222-222222222222',
    );
    expect(bodies[0], {'reasonCode': 'CUSTOMER_REQUEST'});
    expect(bodies[1], {
      'reason': 'Client absent',
      'reasonCode': 'OTHER',
      'refundAmount': 1000,
    });
  });

  test('receipt is built from server data and escapes user-provided text', () {
    final json = orderJson();
    json['customer'] = {'displayName': '<script>x</script>', 'phone': ''};
    final html = orderReceiptHtml(
      AdminOrderDetail.fromJson(json),
      printedAt: DateTime.utc(2026, 11, 9, 12),
    );
    expect(html, contains('&lt;script&gt;x&lt;/script&gt;'));
    expect(html, isNot(contains('<script>')));
    expect(html, contains('2 × Riz sauce arachide'));
    expect(html, contains('3 500 F'));
    expect(html, contains('test-ref-1'));
    expect(html, contains('ne vaut pas facture'));
  });

  test('every operational status has a label, and the order is the lifecycle', () {
    expect(operationalStatusOrder.length, 10);
    for (final status in operationalStatusOrder) {
      expect(operationalStyle(status).label, isNot('Statut inconnu'));
    }
  });

  testWidgets(
    'status chip filters server-side; detail shows only allowed actions; accept confirms through the API',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final listRequests = <Uri>[];
      var accepted = false;
      final backend = MutationBackend((request) async {
        if (request.url.path.endsWith('/accept')) {
          accepted = true;
          expect(jsonDecode(request.body)['expectedVersion'], 3);
          return ok({'id': orderId});
        }
        return ok({});
      });
      final api = apiFor((request) async {
        final path = request.url.path;
        if (path.contains('/mutation-intents') || path.endsWith('/accept')) {
          return backend.call(request);
        }
        if (path.endsWith('/admin/orders/drivers')) {
          return ok({
            'items': [
              {'id': 'driver-1', 'name': 'Kodjo M.'},
            ],
          });
        }
        if (path.endsWith('/admin/orders/$orderId')) {
          return ok(
            accepted
                ? orderJson(
                    operational: 'confirmed',
                    actions: [
                      {'action': 'accept', 'allowed': false},
                      {'action': 'cancel', 'allowed': true},
                    ],
                  )
                : orderJson(),
          );
        }
        listRequests.add(request.url);
        return ok({
          'items': [orderJson()],
          'total': 1,
        });
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: adminTheme(),
          home: Scaffold(
            body: SingleChildScrollView(child: RemoteOrdersPage(api: api)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Client Test'), findsOneWidget);
      // The badge appears in the list row and as a filter chip label.
      expect(find.text('À confirmer'), findsWidgets);

      await tester.tap(find.widgetWithText(ChoiceChip, 'À confirmer'));
      await tester.pumpAndSettle();
      expect(
        listRequests.last.queryParameters['operationalStatus'],
        'pending_confirmation',
      );

      await tester.tap(find.text('Client Test'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilledButton, 'Confirmer'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Refuser'), findsOneWidget);
      // Server said refund and assignment are not allowed: no button.
      expect(find.textContaining('Rembourser'), findsNothing);
      expect(find.text('Affecter un livreur'), findsNothing);
      expect(find.text('Sonner deux fois'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Confirmer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirmer et envoyer en cuisine'));
      await tester.pumpAndSettle();
      expect(accepted, true);
      expect(find.text('Commande confirmée et transmise à la cuisine.'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Confirmer'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('cancel dialog requires a reason and a precision for "Autre"', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final cancelBodies = <dynamic>[];
    final backend = MutationBackend((request) async {
      cancelBodies.add(jsonDecode(request.body));
      return ok({'id': orderId, 'status': 'CANCELED'});
    });
    final api = apiFor((request) async {
      final path = request.url.path;
      if (path.contains('/mutation-intents')) return backend.call(request);
      if (path.endsWith('/admin/orders/drivers')) return ok({'items': []});
      if (path.endsWith('/admin/orders/$orderId')) return ok(orderJson());
      return ok({
        'items': [orderJson()],
        'total': 1,
      });
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: adminTheme(),
        home: Scaffold(
          body: SingleChildScrollView(child: RemoteOrdersPage(api: api)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Client Test'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Annuler la commande'));
    await tester.pumpAndSettle();
    final confirm = find.widgetWithText(FilledButton, 'Annuler la commande');
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(find.text('Choisissez un motif.'), findsOneWidget);
    await tester.tap(find.byType(DropdownButtonFormField<String>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Autre (préciser)').last);
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(find.text('Précisez le motif (3 caractères minimum).'), findsOneWidget);
    expect(cancelBodies, isEmpty);
    await tester.enterText(
      find.widgetWithText(TextField, 'Précision obligatoire'),
      'Adresse introuvable',
    );
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(cancelBodies.single, {
      'reason': 'Adresse introuvable',
      'reasonCode': 'OTHER',
    });
    expect(tester.takeException(), isNull);
  });
}
