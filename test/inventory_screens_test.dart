import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/inventory/inventory_labels.dart';
import 'package:miadounou_admin/features/inventory/inventory_page.dart';
import 'package:miadounou_admin/features/inventory/inventory_session_page.dart';

const session = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const line = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
http.Response ok(Object data) => http.Response.bytes(
  utf8.encode(jsonEncode({'data': data})),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, dynamic> detail({
  String status = 'OPEN',
  int? counted,
  int? variance,
  bool blocked = false,
  int moved = 0,
}) => {
  'id': session,
  'status': status,
  'scope': 'CATEGORY',
  'version': 1,
  'kitchenName': 'Cuisine',
  'createdByName': 'Responsable',
  'createdAt': '2026-11-07T08:00:00Z',
  'progress': {
    'total': 2,
    'counted': counted == null ? 0 : 1,
    'uncounted': counted == null ? 2 : 1,
    'withVariance': variance == null || variance == 0 ? 0 : 1,
    'shortage': (variance ?? 0) < 0 ? -variance! : 0,
    'surplus': (variance ?? 0) > 0 ? variance! : 0,
  },
  'lines': [
    {
      'id': line,
      'productId': 'p1',
      'productName': 'Attiéké poisson',
      'version': counted == null ? 1 : 2,
      'stockStatusAtOpen': 'TEST_DATA',
      'countedQuantity': counted,
      'variance': variance,
      'stockAtCount': counted == null ? null : 100,
      'reservedAtCount': counted == null ? null : 0,
      'countedByName': counted == null ? null : 'Compteur',
      'countedAt': counted == null ? null : '2026-11-07T09:00:00Z',
      'currentStock': 100,
      'movedSinceCount': moved,
      'projectedStock': 90,
      'blocked': blocked,
    },
  ],
};

AdminApiClient client(
  http.Response Function(http.Request) handler,
  Set<String> permissions,
) {
  final api = AdminApiClient(
    baseUrl: 'http://api.test/api/v1',
    client: MockClient((r) async => handler(r)),
  );
  api.accessToken = 'test';
  api.permissions = permissions;
  return api;
}

void main() {
  test('libellés : un stock non compté n’est jamais présenté comme réel, écarts signés', () {
    expect(stockStatusLabel('TEST_DATA'), 'Valeur de test');
    expect(stockStatusLabel(null), 'Absent');
    expect(varianceLabel(-3), 'Manque 3');
    expect(varianceLabel(4), 'Surplus 4');
    expect(varianceLabel(0), 'Aucun écart');
    expect(varianceLabel(null), 'Non compté');
    expect(movementKindLabel('NON_ATTRIBUE'), 'Non attribué');
    expect(inventoryStatusLabel('SUBMITTED'), 'À valider');
  });

  testWidgets(
    'comptage à l’aveugle : théorique masqué avant la saisie, envoi avec version et clé',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      http.Request? sent;
      var counted = false;
      final api = client((r) {
        if (r.method == 'PUT') {
          sent = r;
          counted = true;
          return ok({'id': line});
        }
        return ok(counted ? detail(counted: 90, variance: -10) : detail());
      }, {'inventory.read', 'inventory.write'});
      await tester.pumpWidget(
        MaterialApp(
          home: InventorySessionPage(api: api, id: session),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('théorique'), findsNothing);
      expect(find.text('Soumettre à validation'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, '90');
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      final body = jsonDecode(sent!.body) as Map;
      expect(body['countedQuantity'], 90);
      expect(body['expectedVersion'], 1);
      expect(
        sent!.headers.keys.map((k) => k.toLowerCase()),
        contains('idempotency-key'),
      );
      expect(find.text('Manque 10'), findsOneWidget);
      expect(
        find.textContaining('théorique au comptage : 100'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'permissions : sans inventory.validate, ni validation ni renvoi',
    (tester) async {
      final api = client(
        (_) => ok(detail(status: 'SUBMITTED', counted: 90, variance: -10)),
        {'inventory.read', 'inventory.write'},
      );
      await tester.pumpWidget(
        MaterialApp(
          home: InventorySessionPage(api: api, id: session),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Valider'), findsNothing);
      expect(find.text('Renvoyer au comptage'), findsNothing);
      expect(find.textContaining('réservée'), findsOneWidget);
      expect(
        find.byType(TextField),
        findsOneWidget,
        reason: 'plus de saisie après soumission',
      );
    },
  );

  testWidgets(
    'validation : motif obligatoire, puis envoi ; lignes bloquées et mouvements signalés',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      http.Request? sent;
      final api = client((r) {
        if (r.method == 'POST') {
          sent = r;
          return ok({'id': session});
        }
        return ok(
          detail(
            status: 'SUBMITTED',
            counted: 90,
            variance: -10,
            blocked: true,
            moved: -2,
          ),
        );
      }, {'inventory.read', 'inventory.validate'});
      await tester.pumpWidget(
        MaterialApp(
          home: InventorySessionPage(api: api, id: session),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Inférieur au réservé'), findsOneWidget);
      expect(find.textContaining('a bougé de -2'), findsOneWidget);
      await tester.tap(find.text('Valider'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('non compté(s) gardent leur valeur'),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Valider').last);
      await tester.pump();
      expect(sent, isNull, reason: 'sans motif, rien n’est envoyé');
      expect(find.textContaining('caractères minimum'), findsOneWidget);
      await tester.enterText(
        find.byType(TextField).last,
        'Inventaire contrôlé',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Valider').last);
      await tester.pumpAndSettle();
      expect(sent!.url.path, endsWith('/validate'));
      expect((jsonDecode(sent!.body) as Map)['reason'], 'Inventaire contrôlé');
    },
  );

  testWidgets(
    'onglet À compter : valeurs non présentées comme réelles, pas d’ouverture sans droit',
    (tester) async {
      final api = client(
        (r) => ok({
          'items': [
            {
              'id': 'p1',
              'name': 'Attiéké poisson',
              'stockQuantity': 100,
              'stockStatus': 'TEST_DATA',
              'reason': 'UNKNOWN',
              'available': true,
              'category': {'name': 'Plats'},
            },
          ],
          'total': 1,
          'hasMore': false,
          'summary': {'TEST_DATA': 1},
        }),
        {'inventory.read'},
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StockTakePage(api: api, kitchenId: 'k1'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('non comptée : 100'), findsOneWidget);
      expect(find.text('Valeur de test'), findsOneWidget);
      expect(find.text('Nouvel inventaire'), findsNothing);
      expect(find.text('Compter ce produit'), findsNothing);
    },
  );

  for (final size in const [Size(375, 812), Size(768, 1024), Size(1440, 900)]) {
    for (final status in const ['OPEN', 'SUBMITTED', 'VALIDATED']) {
      testWidgets(
        'session $status : aucun débordement en ${size.width.toInt()} px',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final api = client(
            (_) => ok(
              detail(
                status: status,
                counted: 90,
                variance: -10,
                blocked: true,
                moved: -2,
              ),
            ),
            {'inventory.read', 'inventory.write', 'inventory.validate'},
          );
          await tester.pumpWidget(
            MaterialApp(
              home: InventorySessionPage(api: api, id: session),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text('Attiéké poisson'), findsOneWidget);
        },
      );
    }
  }

  testWidgets('erreur serveur affichée, aucune donnée inventée', (
    tester,
  ) async {
    final api = client(
      (_) => http.Response(
        '{"message":"Permission métier insuffisante."}',
        403,
        headers: {'content-type': 'application/json'},
      ),
      {'inventory.read'},
    );
    await tester.pumpWidget(
      MaterialApp(
        home: InventorySessionPage(api: api, id: session),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Réessayer'), findsOneWidget);
    expect(find.text('Attiéké poisson'), findsNothing);
  });
}
