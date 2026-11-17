import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/allergen_reference_stub.dart';

import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/orders/configuration/configuration_editor.dart';
import 'package:miadounou_admin/features/shell/support_conversation.dart';

const id = '33333333-3333-4333-8333-333333333333';
http.Response ok(dynamic data) => http.Response(
  jsonEncode({'data': data}),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
AdminApiClient globalClient(
  Future<http.Response> Function(http.Request) handler,
  Set<String> permissions,
) {
  final api =
      AdminApiClient(
          baseUrl: 'https://api.example.test/api/v1',
          client: MockClient(withEmptyAllergenReference(handler)),
        )
        ..accessToken = 'synthetic'
        ..permissions = permissions;
  api.kitchenScope.configure(const [
    AdminDashboardKitchen(id: 'a', name: 'A'),
    AdminDashboardKitchen(id: 'b', name: 'B'),
  ], role: 'ADMIN');
  api.kitchenScope.select(null);
  return api;
}

void main() {
  testWidgets(
    'catalogue reader can preview globally without receiving a save action',
    (tester) async {
      final requests = <http.Request>[];
      final api = globalClient((request) async {
        requests.add(request);
        expect(request.method, 'POST');
        expect(request.url.path, '/api/v1/admin/catalog/products/$id/preview');
        expect(jsonDecode(request.body), {
          'expectedVersion': 7,
          'quantity': 1,
          'modifiers': [],
        });
        return ok({'priceOnly': true, 'lineTotal': 2500});
      }, {'catalog.read'});
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ConfigurationEditor(
              api: api,
              product: AdminProductRecord.fromJson({
                'id': id,
                'kitchenId': 'a',
                'name': 'Plat',
                'version': 7,
                'basePriceMinor': 2500,
                'prepMinutes': 15,
                'modifierGroups': [],
                'variants': [],
                'allergens': [],
              }),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Enregistrer'), findsNothing);
      // Under 900 px the customer preview (and its check button) is folded.
      await tester.ensureVisible(find.text('Aperçu client'));
      await tester.tap(find.text('Aperçu client'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Vérifier le prix serveur'));
      await tester.tap(find.text('Vérifier le prix serveur'));
      await tester.pumpAndSettle();
      expect(requests, hasLength(1));
      expect(find.textContaining('SELECT_KITCHEN'), findsNothing);
      expect(find.textContaining('2500'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'global account review submits the server stage and reloads its receipt without deleting the account',
    (tester) async {
      var reviews = 0;
      final api = globalClient((request) async {
        if (request.url.path.endsWith('/messages')) {
          return ok({'items': [], 'nextCursor': null});
        }
        if (request.url.path.endsWith('/account-review')) {
          reviews++;
          expect(request.method, 'POST');
          expect(request.headers['idempotency-key'], isNotEmpty);
          expect(jsonDecode(request.body), {
            'stage': 'VERIFIED',
            'reason': 'Identité contrôlée',
          });
          return ok({'stage': 'VERIFIED', 'effectiveDeletion': false});
        }
        expect(request.method, 'GET');
        expect(request.url.path, '/api/v1/admin/support/tickets/$id');
        return ok({
          'accountRequest': {'stage': 'VERIFIED', 'effectiveDeletion': false},
        });
      }, {'support.read', 'support.write'});
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SupportConversation(
              api: api,
              id: id,
              isAdmin: true,
              detail: const {
                'accountRequest': {'stage': 'RECEIVED'},
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final review = find.text('Consigner la prochaine étape de revue');
      await tester.ensureVisible(review);
      await tester.tap(review);
      await tester.pumpAndSettle();
      final reason = find.widgetWithText(
        TextFormField,
        'Motif (3 à 500 caractères)',
      );
      await tester.enterText(reason, 'Identité contrôlée');
      await tester.ensureVisible(find.text('Confirmer'));
      await tester.tap(find.text('Confirmer'));
      await tester.pumpAndSettle();
      expect(reviews, 1);
      expect(find.text('Confirmer'), findsNothing);
      expect(find.textContaining('Identité vérifiée'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
