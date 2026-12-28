import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/orders/management/order_incidents_panel.dart';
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
  test(
    'server filters are sent with the list request and parsed back',
    () async {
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
    },
  );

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

  test(
    'téléphone masqué ou absent (profil sans customers.pii) : lu sans plantage',
    () {
      final masked = orderJson()
        ..['customer'] = {'displayName': 'Client Test', 'phone': '••••••01'};
      expect(AdminOrderDetail.fromJson(masked).customerPhone, '••••••01');
      final absent = orderJson()
        ..['customer'] = {'displayName': 'Client Test', 'phone': null};
      expect(AdminOrderDetail.fromJson(absent).customerPhone, '');
      expect(AdminOrderRecord.fromJson(absent).customerPhone, '');
    },
  );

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
    await api.rejectOrder(
      orderId,
      reasonCode: 'PRODUCT_UNAVAILABLE',
      reason: 'Plus de riz',
    );
    expect(forwarded['/api/v1/admin/orders/$orderId/accept'], {
      'expectedVersion': 3,
      'note': 'RAS',
    });
    expect(forwarded['/api/v1/admin/orders/$orderId/reject'], {
      'reasonCode': 'PRODUCT_UNAVAILABLE',
      'reason': 'Plus de riz',
    });
  });

  test(
    'cancel sends the normalized reason code and an optional reduced refund',
    () async {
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
    },
  );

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

  test(
    'every operational status has a label, and the order is the lifecycle',
    () {
      expect(operationalStatusOrder.length, 10);
      for (final status in operationalStatusOrder) {
        expect(operationalStyle(status).label, isNot('Statut inconnu'));
      }
    },
  );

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
      expect(
        find.text('Commande confirmée et transmise à la cuisine.'),
        findsOneWidget,
      );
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
    expect(
      find.text('Précisez le motif (3 caractères minimum).'),
      findsOneWidget,
    );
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

  testWidgets(
    'lot 3: incidents are declared, taken, resolved with a corrective action; list shows markers',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final posts = <String, Map<String, dynamic>>{};
      var status = 'NONE';
      Map<String, dynamic> incident() => {
        'id': 'incident-1',
        'orderId': orderId,
        'type': 'ORDER_ERROR',
        'typeLabel': 'Erreur de commande',
        'description': 'Boisson oubliée',
        'status': status,
        'source': 'STAFF',
        'owner': status == 'OPEN' ? null : {'id': 'me', 'name': 'Opératrice'},
        'reportedBy': {'id': 'me', 'name': 'Opératrice'},
        'correctiveAction': status == 'RESOLVED' ? 'Boisson livrée' : null,
        'createdAt': '2026-11-09T10:05:00.000Z',
      };
      final api = apiFor((request) async {
        final path = request.url.path;
        if (request.method == 'POST') {
          expect(request.headers['idempotency-key'], isNotEmpty);
          posts[path] = jsonDecode(request.body) as Map<String, dynamic>;
          if (path.endsWith('/incidents')) status = 'OPEN';
          if (path.endsWith('/transition')) {
            status = switch (posts[path]!['action']) {
              'take' => 'IN_PROGRESS',
              'resolve' => 'RESOLVED',
              _ => status,
            };
          }
          return ok(incident());
        }
        if (path.endsWith('/admin/orders/drivers')) return ok({'items': []});
        if (path.endsWith('/eta')) {
          return ok({
            'planned': {
              'readyAt': null,
              'deliveryAt': null,
              'zoneEtaMinutes': 25,
            },
            'live': {'state': 'NOT_IN_DELIVERY'},
          });
        }
        if (path.endsWith('/admin/orders/$orderId')) {
          return ok({
            ...orderJson(operational: 'confirmed', actions: const []),
            'productionStatus': 'QUEUED',
            'incidents': status == 'NONE' ? [] : [incident()],
            'delays': [
              {
                'type': 'order.preparation_late',
                'at': '2026-11-09T10:50:00.000Z',
                'minutes': 12,
              },
            ],
          });
        }
        return ok({
          'items': [
            {
              ...orderJson(operational: 'confirmed'),
              'openIncidents': 2,
              'delays': ['order.preparation_late'],
            },
          ],
          'total': 1,
        });
      });
      api.permissions = {...api.permissions!, 'orders.incidents'};
      await tester.pumpWidget(
        MaterialApp(
          theme: adminTheme(),
          home: Scaffold(
            body: SingleChildScrollView(child: RemoteOrdersPage(api: api)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('2 incident(s) à traiter'), findsOneWidget);
      expect(find.byTooltip('Préparation en retard'), findsOneWidget);

      await tester.tap(find.text('Client Test'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Préparation en retard'), findsWidgets);
      expect(find.text('Aucun incident sur cette commande.'), findsOneWidget);

      await tester.tap(find.byKey(const Key('incident-declare')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('incident-submit')));
      await tester.pump();
      expect(find.text('Choisissez un type d’incident.'), findsOneWidget);
      await tester.tap(find.byKey(const Key('incident-type')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Erreur de commande').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('incident-description')),
        'Boisson oubliée',
      );
      await tester.tap(find.byKey(const Key('incident-submit')));
      await tester.pumpAndSettle();
      expect(posts['/api/v1/admin/orders/$orderId/incidents'], {
        'type': 'ORDER_ERROR',
        'description': 'Boisson oubliée',
      });
      expect(find.text('Incident déclaré.'), findsOneWidget);
      expect(find.text('Ouvert'), findsOneWidget);

      await tester.tap(find.text('Prendre en charge'));
      await tester.pumpAndSettle();
      expect(find.text('En cours'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Résoudre'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('incident-resolve-submit')));
      await tester.pump();
      expect(
        find.textContaining('action corrective (3 caractères'),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const Key('incident-corrective-action')),
        'Boisson livrée',
      );
      await tester.tap(find.byKey(const Key('incident-resolve-submit')));
      await tester.pumpAndSettle();
      expect(posts['/api/v1/admin/incidents/incident-1/transition'], {
        'action': 'resolve',
        'correctiveAction': 'Boisson livrée',
      });
      expect(find.text('Résolu'), findsOneWidget);
      expect(find.text('Action corrective : Boisson livrée'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Clôturer'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'incidents board lists the kitchen queue, filters by status, acts and opens the order',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final queries = <Map<String, String>>[];
      final posts = <String, Map<String, dynamic>>{};
      var status = 'OPEN';
      final api = apiFor((request) async {
        final path = request.url.path;
        if (request.method == 'POST') {
          posts[path] = jsonDecode(request.body) as Map<String, dynamic>;
          status = 'IN_PROGRESS';
          return ok({});
        }
        if (path.endsWith('/admin/incidents')) {
          queries.add(request.url.queryParameters);
          final active = request.url.queryParameters['status'] == 'active';
          return ok({
            'items': active || request.url.queryParameters['status'] == null
                ? [
                    {
                      'id': 'incident-1',
                      'orderId': orderId,
                      'type': 'ORDER_ERROR',
                      'typeLabel': 'Erreur de commande',
                      'description': 'Boisson oubliée',
                      'status': status,
                      'source': 'STAFF',
                      'createdAt': '2026-11-09T10:05:00.000Z',
                    },
                  ]
                : [],
            'total': 1,
            'limit': 50,
            'offset': 0,
            'counts': {
              'open': status == 'OPEN' ? 1 : 0,
              'inProgress': status == 'IN_PROGRESS' ? 1 : 0,
            },
          });
        }
        if (path.endsWith('/eta')) {
          return ok({
            'planned': {},
            'live': {'state': 'NOT_IN_DELIVERY'},
          });
        }
        if (path.endsWith('/admin/orders/$orderId')) {
          return ok({
            ...orderJson(operational: 'confirmed', actions: const []),
            'incidents': [],
          });
        }
        return ok({'items': [], 'total': 0});
      });
      api.permissions = {...api.permissions!, 'orders.incidents'};
      await tester.pumpWidget(
        MaterialApp(
          theme: adminTheme(),
          home: Scaffold(
            body: SingleChildScrollView(child: RemoteOrdersPage(api: api)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('open-incidents')));
      await tester.pumpAndSettle();
      expect(queries.last, {
        'status': 'active',
        'limit': '50',
        'offset': '0',
        'kitchenId': 'kitchen-test',
      });
      expect(find.text('Incidents · 1 ouvert(s) · 0 en cours'), findsOneWidget);
      expect(find.text('Boisson oubliée'), findsOneWidget);

      await tester.tap(find.text('Prendre en charge'));
      await tester.pumpAndSettle();
      expect(posts['/api/v1/admin/incidents/incident-1/transition'], {
        'action': 'take',
      });
      expect(find.text('Incident pris en charge.'), findsOneWidget);
      expect(find.text('Incidents · 0 ouvert(s) · 1 en cours'), findsOneWidget);

      await tester.tap(find.text('Résolus'));
      await tester.pumpAndSettle();
      expect(queries.last['status'], 'RESOLVED');
      expect(find.text('Aucun incident pour ce filtre.'), findsOneWidget);

      await tester.tap(find.text('Tous'));
      await tester.pumpAndSettle();
      expect(queries.last.containsKey('status'), isFalse);
      await tester.tap(find.text('Commande ${shortOrderId(orderId)}'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Riz sauce arachide'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'incidents board hides lifecycle actions without orders.incidents',
    (tester) async {
      final api = apiFor(
        (request) async => ok({
          'items': [
            {
              'id': 'i',
              'orderId': orderId,
              'type': 'OTHER',
              'description': 'x',
              'status': 'OPEN',
              'source': 'STAFF',
            },
          ],
          'total': 1,
          'counts': {'open': 1, 'inProgress': 0},
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: IncidentsBoard(api: api)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Incidents · 1 ouvert(s) · 0 en cours'), findsOneWidget);
      expect(find.text('Prendre en charge'), findsNothing);
      expect(find.text('Résoudre'), findsNothing);
    },
  );

  testWidgets(
    'lot 3: a failed delivery offers "colis revenu en cuisine" only when the server allows it',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var returned = false;
      final api = apiFor((request) async {
        final path = request.url.path;
        if (request.method == 'POST' && path.endsWith('/return-received')) {
          returned = true;
          return ok({'orderId': orderId, 'redeliver': true});
        }
        if (path.endsWith('/admin/orders/drivers')) return ok({'items': []});
        if (path.endsWith('/admin/orders/$orderId')) {
          return ok({
            ...orderJson(
              operational: returned ? 'ready' : 'delivery_failed',
              actions: [
                {'action': 'return_received', 'allowed': !returned},
              ],
            ),
            'status': 'FULFILLING',
            'deliveryStatus': returned ? 'UNASSIGNED' : 'RETURN_REQUIRED',
          });
        }
        if (path.endsWith('/eta')) {
          return ok({
            'planned': {},
            'live': {'state': 'NOT_IN_DELIVERY'},
          });
        }
        return ok({
          'items': [orderJson(operational: 'delivery_failed')],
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
      await tester.tap(find.byKey(const Key('order-return-received')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('return-received-confirm')));
      await tester.pumpAndSettle();
      expect(returned, true);
      expect(
        find.text('Retour enregistré : la commande peut être réaffectée.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('order-return-received')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'ORD-04 : « Réinitialiser le code de remise » n\'apparaît que si le serveur l\'autorise et appelle la route dédiée',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var reset = false;
      final api = apiFor((request) async {
        final path = request.url.path;
        if (request.method == 'POST' &&
            path.endsWith('/reset-delivery-proof')) {
          reset = true;
          return ok({'orderId': orderId, 'attemptsRemaining': 5});
        }
        if (path.endsWith('/admin/orders/drivers')) return ok({'items': []});
        if (path.endsWith('/admin/orders/$orderId')) {
          return ok({
            ...orderJson(
              operational: 'delivery',
              actions: [
                {'action': 'reset_proof', 'allowed': true},
              ],
            ),
            'status': 'FULFILLING',
            'deliveryStatus': 'ARRIVED',
          });
        }
        if (path.endsWith('/eta')) {
          return ok({
            'planned': {},
            'live': {'state': 'NOT_IN_DELIVERY'},
          });
        }
        return ok({
          'items': [orderJson(operational: 'delivery')],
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
      await tester.tap(find.byKey(const Key('order-reset-proof')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('reset-proof-confirm')));
      await tester.pumpAndSettle();
      expect(reset, true);
      expect(
        find.text('Essais du code de remise remis à zéro.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('téléphone : les filtres passent dans une feuille « Filtres »', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = apiFor((request) async {
      if (request.url.path.endsWith('/admin/orders/drivers')) {
        return ok({'items': []});
      }
      return ok({
        'items': [orderJson(operational: 'pending_confirmation')],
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
    expect(find.text('Période'), findsNothing);
    expect(find.text('Client Test'), findsOneWidget);
    await tester.tap(find.byKey(const Key('orders-filters')));
    await tester.pumpAndSettle();
    expect(find.text('Période'), findsOneWidget);
    expect(find.text('Voir 1 commande'), findsOneWidget);
    await tester.tap(find.text('Voir 1 commande'));
    await tester.pumpAndSettle();
    expect(find.text('Période'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'ouverte depuis « Commandes bloquées » : filtre Bloquées actif, on en sort',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final asked = <Map<String, String>>[];
      final api = apiFor((request) async {
        if (request.url.path.endsWith('/admin/orders/drivers')) {
          return ok({'items': []});
        }
        asked.add(request.url.queryParameters);
        return ok({
          'items': [
            {
              ...orderJson(operational: 'ready'),
              'delays': ['order.unassigned_late'],
            },
          ],
          'total': 1,
        });
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: adminTheme(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: RemoteOrdersPage(api: api, initialBlocked: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(asked, isNotEmpty);
      expect(asked.every((q) => q['view'] == 'blocked'), isTrue);
      expect(find.byTooltip('Sans livreur'), findsOneWidget);
      ChoiceChip chip(String label) =>
          tester.widget(find.widgetWithText(ChoiceChip, label));
      expect(chip('Bloquées').selected, isTrue);
      expect(chip('Problèmes').selected, isFalse);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Toutes'));
      await tester.pumpAndSettle();
      expect(asked.last.containsKey('view'), isFalse);
      expect(chip('Bloquées').selected, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'retards : libellés français, cause du « sans livreur » quand connue',
    () {
      expect(delayLabels['order.pickup_late'], 'Retrait en retard');
      expect(delayLabels['order.return_late'], 'Retour non confirmé');
      expect(delayText({'type': 'order.unassigned_late'}), 'Sans livreur');
      expect(
        delayText({'type': 'order.unassigned_late', 'cause': 'CASH_LIMIT'}),
        'Sans livreur : tous au plafond d’espèces',
      );
      expect(
        delayText({'type': 'order.unassigned_late', 'cause': 'NO_ANSWER'}),
        'Sans livreur : aucun livreur n’a répondu',
      );
      expect(
        delayText({'type': 'order.unassigned_late', 'cause': 'ALL_BUSY'}),
        'Sans livreur : tous en mission',
      );
      expect(
        delayText({
          'type': 'order.unassigned_late',
          'cause': 'NO_DRIVER_AVAILABLE',
        }),
        'Sans livreur : aucun livreur disponible',
      );
      // Cause inconnue d'un serveur plus récent, ou type inconnu : rien d'inventé.
      expect(
        delayText({'type': 'order.unassigned_late', 'cause': 'NEW'}),
        'Sans livreur',
      );
      expect(delayText({'type': 'order.x'}), 'order.x');
    },
  );

  test('ETA parsing keeps planned times apart from the live estimate', () {
    final eta = AdminOrderEta.fromJson({
      'planned': {
        'readyAt': '2026-11-09T11:00:00.000Z',
        'deliveryAt': '2026-11-09T11:25:00.000Z',
        'zoneEtaMinutes': 25,
      },
      'live': {'state': 'POSITION_UNAVAILABLE', 'reason': 'STALE'},
    });
    expect(eta.zoneEtaMinutes, 25);
    expect(eta.deliveryAt, DateTime.parse('2026-11-09T11:25:00.000Z'));
    expect(eta.liveState, 'POSITION_UNAVAILABLE');
    expect(eta.arrivalAt, isNull);
  });

  test('payment label names the operator chosen in Express', () {
    expect(
      paymentMethodLabel('paydunya', channel: 'orange-money-ci'),
      'Orange Money · PayDunya',
    );
    expect(
      paymentMethodLabel('paydunya', channel: 'wave-ci'),
      'Wave · PayDunya',
    );
    expect(paymentMethodLabel('paydunya'), 'Mobile Money · PayDunya');
    expect(
      paymentMethodLabel('paydunya', channel: 'djamo'),
      'Mobile Money · PayDunya',
    );
    expect(
      paymentMethodLabel('cash', channel: 'mtn-ci'),
      'Paiement à la livraison',
    );
    final order = AdminOrderRecord.fromJson({
      'id': 'o',
      'paymentMethod': 'paydunya',
      'paymentChannel': 'mtn-ci',
    });
    expect(order.paymentChannel, 'mtn-ci');
  });

  Future<void> pumpOrders(WidgetTester tester, AdminApiClient api) async {
    tester.view.physicalSize = const Size(1440, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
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

  testWidgets(
    'période glissante : borne basse seule, les rechargements voient les nouvelles commandes',
    (tester) async {
      final queries = <Map<String, String>>[];
      final api = apiFor((request) async {
        if (request.url.path.endsWith('/admin/orders/drivers')) {
          return ok({'items': []});
        }
        queries.add(request.url.queryParameters);
        return ok({
          'items': [orderJson()],
          'total': 1,
        });
      });
      await pumpOrders(tester, api);
      await tester.tap(find.text('Toutes les dates'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Aujourd’hui').last);
      await tester.pumpAndSettle();
      expect(queries.last.containsKey('from'), isTrue);
      expect(queries.last.containsKey('to'), isFalse);
      // Rafraîchissement périodique : toujours sans borne haute figée.
      api.liveVersion.value++;
      await tester.pumpAndSettle();
      expect(queries.last.containsKey('to'), isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'export : cuisine sélectionnée envoyée, dialogue exact sur le périmètre exporté',
    (tester) async {
      Map<String, dynamic>? body;
      final api = apiFor((request) async {
        if (request.url.path.endsWith('/admin/reports/export')) {
          body = jsonDecode(request.body) as Map<String, dynamic>;
          return ok({
            'filename': 'commandes.csv',
            'mimeType': 'text/csv',
            'contentBase64': '',
            'rowCount': 0,
          });
        }
        if (request.url.path.endsWith('/admin/orders/drivers')) {
          return ok({'items': []});
        }
        return ok({
          'items': [orderJson()],
          'total': 1,
        });
      });
      api.permissions = {...?api.permissions, 'reports.export'};
      api.kitchenScope.select('kitchen-test');
      await pumpOrders(tester, api);
      await tester.tap(find.text('Exporter'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('30 derniers jours (aucune période choisie)'),
        findsOneWidget,
      );
      expect(find.textContaining('cuisine Test'), findsOneWidget);
      expect(find.textContaining('ne s’appliquent pas'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, 'Contrôle interne');
      await tester.tap(find.widgetWithText(FilledButton, 'Exporter'));
      await tester.pumpAndSettle();
      expect(body, {
        'dataset': 'orders',
        'format': 'csv',
        'reason': 'Contrôle interne',
        'kitchenId': 'kitchen-test',
      });
    },
  );
}
