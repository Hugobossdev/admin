import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/production/ticket_detail.dart';

import 'support/mutation_backend.dart';

http.Response ok(dynamic data) => http.Response(
  jsonEncode({'data': data}),
  200,
  headers: {'content-type': 'application/json'},
);
Map<String, dynamic> fixture(int version, String state) => {
  'id': 'ticket',
  'orderId': 'order',
  'status': 'PREPARING',
  'version': version,
  'preparation': {
    'lines': [
      {
        'index': 0,
        'station': 'Chaud',
        'state': state,
        'reason': 'Cuisson',
        'at': '2026-10-31T16:00:00Z',
      },
    ],
    'quality': null,
    'packaging': null,
  },
  'order': {
    'items': [
      {'productName': 'Plat à vérifier', 'quantity': 2, 'allergens': []},
    ],
    'instructions': '',
  },
};
AdminApiClient client(Future<http.Response> Function(http.Request) handler) =>
    AdminApiClient(
        baseUrl: 'https://api.example.test/api/v1',
        client: MockClient(handler),
      )
      ..accessToken = 'synthetic'
      ..permissions = {'production.write'}
      ..kitchenScope.configure(const [
        AdminDashboardKitchen(id: 'a', name: 'A'),
        AdminDashboardKitchen(id: 'b', name: 'B'),
      ], role: 'ADMIN')
      ..kitchenScope.select('a');
Future<void> press(WidgetTester tester, String text) async {
  final f = find.text(text);
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'blocked line requires a resolution, persists the full quantity and rereads the receipt',
    (tester) async {
      var version = 1, effects = 0;
      var state = 'BLOCKED';
      final api = client(
        MutationBackend((r) async {
          if (r.method == 'POST') {
            final d = jsonDecode(r.body);
            expect(d['expectedVersion'], 1);
            expect(d['lineIndex'], 0);
            expect(d['reason'], 'Cuisson corrigée');
            state = d['state'];
            version++;
            effects++;
          }
          return ok(fixture(version, state));
        }).call,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: KdsTicketDetail(api: api, ticketId: 'ticket'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await press(tester, 'Modifier l’article');
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Terminé').last);
      await tester.pumpAndSettle();
      await press(tester, 'Enregistrer');
      expect(effects, 0);
      expect(find.text('Précisez le motif ou la résolution.'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Motif / résolution'),
        'Cuisson corrigée',
      );
      await press(tester, 'Enregistrer');
      expect(effects, 1);
      expect(find.text('Terminé'), findsOneWidget);
      expect(
        find.text('Qualité et emballage restent à vérifier.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets('a ticket changed during editing cannot submit a stale form', (
    tester,
  ) async {
    var version = 1, effects = 0;
    final api = client(
      MutationBackend((r) async {
        if (r.method == 'POST') effects++;
        return ok(fixture(version, 'ACTIVE'));
      }).call,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KdsTicketDetail(api: api, ticketId: 'ticket'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await press(tester, 'Modifier l’article');
    version = 2;
    api.liveVersion.value++;
    await tester.pumpAndSettle();
    await press(tester, 'Enregistrer');
    expect(effects, 0);
    expect(
      find.text(
        'Le ticket a changé pendant la saisie. Vérifiez puis recommencez.',
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
    'permission removed clears the cached detail and its mutation buttons',
    (tester) async {
      var denied = false;
      final api = client(
        (r) async => denied
            ? http.Response(
                jsonEncode({
                  'error': {
                    'message': 'Permission retirée',
                    'code': 'FORBIDDEN',
                  },
                }),
                403,
                headers: {'content-type': 'application/json; charset=utf-8'},
              )
            : ok(fixture(1, 'ACTIVE')),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: KdsTicketDetail(api: api, ticketId: 'ticket'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('2 × Plat à vérifier'), findsOneWidget);
      denied = true;
      api.liveVersion.value++;
      await tester.pumpAndSettle();
      expect(find.text('2 × Plat à vérifier'), findsNothing);
      expect(find.text('Modifier l’article'), findsNothing);
      expect(find.text('Permission retirée'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
