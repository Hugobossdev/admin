import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/production/kitchen_mode.dart';
import 'package:miadounou_admin/features/production/ticket_detail.dart';

import 'support/mutation_backend.dart';

http.Response ok(dynamic data) => http.Response(
  jsonEncode({'data': data}),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

const kitchens = [
  AdminDashboardKitchen(id: 'a', name: 'Nord'),
  AdminDashboardKitchen(id: 'b', name: 'Sud'),
];

AdminApiClient client(Future<http.Response> Function(http.Request) handler) =>
    AdminApiClient(
        baseUrl: 'https://api.example.test/api/v1',
        client: MockClient(handler),
      )
      ..accessToken = 'synthetic'
      ..permissions = {'production.write', 'production.read'}
      ..kitchenScope.configure(kitchens, role: 'ADMIN')
      ..kitchenScope.select('a');

Map<String, dynamic> ticket(
  String id, {
  String status = 'QUEUED',
  int version = 1,
  String state = 'ACTIVE',
}) => {
  'id': id,
  'orderId': 'order-$id',
  'status': status,
  'version': version,
  'createdAt': DateTime.now().toUtc().toIso8601String(),
  'preparation': {
    'lines': [
      {'index': 0, 'station': 'Chaud', 'state': state, 'reason': ''},
    ],
  },
  'order': {
    'items': [
      {'productName': 'Attiéké', 'quantity': 1, 'allergens': []},
    ],
    'instructions': '',
  },
};

Future<void> frames(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets(
    'une action saisie pendant une relecture automatique est bien envoyée',
    (tester) async {
      final reread = Completer<http.Response>();
      final sent = <Map<String, dynamic>>[];
      var reads = 0;
      final api = client(
        MutationBackend((r) async {
          if (r.method == 'POST') {
            sent.add(jsonDecode(r.body) as Map<String, dynamic>);
            return ok(
              ticket('t', status: 'PREPARING', version: 2, state: 'DONE'),
            );
          }
          reads++;
          if (reads == 1) return ok(ticket('t', status: 'PREPARING'));
          if (reads == 2) return reread.future;
          return ok(
            ticket('t', status: 'PREPARING', version: 2, state: 'DONE'),
          );
        }).call,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: KdsTicketDetail(api: api, ticketId: 't'),
          ),
        ),
      );
      await frames(tester);
      await tester.ensureVisible(find.text('Modifier l’article'));
      await tester.tap(find.text('Modifier l’article'));
      await frames(tester);
      api.liveVersion.value++;
      await tester.pump();
      expect(reads, 2);
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await frames(tester);
      await tester.tap(find.text('Terminé').last);
      await frames(tester);
      await tester.tap(find.text('Enregistrer'));
      await frames(tester);
      expect(sent.single['state'], 'DONE');
      // La relecture partie avant l'action ne ramène pas l'ancien état.
      reread.complete(ok(ticket('t', status: 'PREPARING')));
      await frames(tester);
      expect(find.text('Terminé'), findsOneWidget);
      expect(find.text('En cours'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  Future<AdminKdsController> openMode(
    WidgetTester tester,
    AdminApiClient api, {
    VoidCallback? alert,
    void Function(AdminKdsController)? before,
  }) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = AdminKdsController(api);
    addTearDown(controller.dispose);
    before?.call(controller);
    final connected = ValueNotifier(true);
    addTearDown(connected.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: KitchenModeScreen(
          api: api,
          controller: controller,
          connected: connected,
          alert: alert ?? () {},
        ),
      ),
    );
    await frames(tester);
    return controller;
  }

  testWidgets('le mode cuisine ignore le filtre et la recherche de la page', (
    tester,
  ) async {
    final urls = <Uri>[];
    final api = client((r) async {
      urls.add(r.url);
      return ok({
        'items': [ticket('t')],
        'total': 1,
      });
    });
    final controller = await openMode(
      tester,
      api,
      before: (c) => c.query.reset(filter: 'READY', search: 'abc'),
    );
    expect(urls.last.queryParameters.containsKey('status'), isFalse);
    expect(urls.last.queryParameters.containsKey('search'), isFalse);
    expect(find.byKey(const ValueKey('kitchen-ticket-t')), findsOneWidget);
    // À la sortie, la page retrouve ses critères.
    await tester.pumpWidget(const SizedBox());
    await frames(tester);
    expect(controller.query.filter, 'READY');
    expect(urls.last.queryParameters['status'], 'READY');
    expect(urls.last.queryParameters['search'], 'abc');
  });

  testWidgets('un nouveau ticket sonne une fois, sauf son coupé', (
    tester,
  ) async {
    final ids = ['1'];
    var alerts = 0;
    final api = client(
      (r) async => ok({
        'items': [for (final id in ids) ticket(id)],
        'total': ids.length,
      }),
    );
    final controller = await openMode(tester, api, alert: () => alerts++);
    expect(alerts, 0);
    ids.add('2');
    await controller.load();
    await frames(tester);
    await controller.load();
    await frames(tester);
    expect(alerts, 1);
    await tester.tap(find.byKey(const Key('kitchen-mode-sound')));
    await frames(tester);
    ids.add('3');
    await controller.load();
    await frames(tester);
    expect(alerts, 1);
    // Remis en marche : un essai sonore, pas de rattrapage.
    await tester.tap(find.byKey(const Key('kitchen-mode-sound')));
    await frames(tester);
    expect(alerts, 2);
    await tester.pumpWidget(const SizedBox());
    await frames(tester);
  });

  test('aucune cuisine choisie d’office ; la dernière choisie est reprise', () {
    final scope = AdminKitchenScope()..configure(kitchens, role: 'ADMIN');
    expect(scope.selectedId, isNull);
    expect(scope.canMutate, isFalse);
    scope.select('b');
    scope.reset();
    scope.configure(kitchens, role: 'ADMIN');
    expect(scope.selectedId, 'b');
    // Cuisine retirée : vue globale, jamais une autre cuisine à sa place.
    scope.reconcile(const [
      AdminDashboardKitchen(id: 'a', name: 'Nord'),
      AdminDashboardKitchen(id: 'c', name: 'Est'),
    ]);
    expect(scope.selectedId, isNull);
    // Un membre d'une seule cuisine ne reprend pas celle d'un autre compte.
    scope.configure(kitchens, role: 'STAFF', staffKitchenId: 'a');
    expect(scope.selectedId, 'a');
    // Une seule cuisine : il n'y a rien à choisir.
    scope.configure([kitchens.last], role: 'ADMIN');
    expect(scope.selectedId, 'b');
    scope.dispose();
  });

  test('un incident renvoyé après une coupure garde la même clé', () async {
    final keys = <String?>[];
    final api = client((r) async {
      keys.add(r.headers['Idempotency-Key'] ?? r.headers['idempotency-key']);
      return keys.length == 1 ? http.Response('{}', 503) : ok({});
    });
    Future<dynamic> send() => api.createOrderIncident(
      'order',
      type: 'OTHER',
      description: 'Sac déchiré',
    );
    await expectLater(send(), throwsA(isA<AdminApiException>()));
    await send();
    await send();
    expect(keys[0], isNotNull);
    expect(keys[1], keys[0]);
    expect(keys[2], isNot(keys[1]));
  });
}
