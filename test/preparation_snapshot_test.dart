import 'support/mutation_backend.dart';

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/core/order_snapshot.dart';
import 'package:miadounou_admin/features/orders/preparation_details.dart';
import 'package:miadounou_admin/main.dart';

Map<String, dynamic> snapshot() => {
  'id': 'line-1',
  'productId': 'product-1',
  'productName': 'Bowl commandé',
  'quantity': 2,
  'variantId': 'variant-1',
  'variantLabel': 'Grand format',
  'modifiers': [
    {
      'groupId': 'sauces',
      'groupTitle': 'Sauces',
      'optionId': 'sauce',
      'optionLabel': 'Sauce à part',
    },
    {
      'groupId': 'exclusions',
      'groupTitle': 'Exclusions',
      'optionId': 'onion',
      'optionLabel': 'Sans oignon',
    },
  ],
  'note':
      'Cuisson bien dorée. ${List.filled(20, 'Consigne longue à conserver.').join(' ')}',
  'allergens': ['Arachides', 'Lait'],
  'productVersion': 3,
};

http.Response ok(dynamic data) => http.Response(
  jsonEncode({'data': data}),
  200,
  headers: {'content-type': 'application/json'},
);

void main() {
  test(
    'order and KDS retain identical immutable ordered preparation snapshots',
    () {
      final raw = snapshot();
      final order = AdminOrderRecord.fromJson({
        'id': 'order-1',
        'items': [raw],
      });
      final ticket = AdminKdsTicket.fromJson({
        'id': 'ticket-1',
        'order': {
          'items': [raw],
        },
      });
      raw['productName'] = 'Catalogue modifié';
      (raw['modifiers'] as List).clear();
      (raw['allergens'] as List).clear();
      for (final item in [
        order.orderedItems.single,
        ticket.orderedItems.single,
      ]) {
        expect(item.name, 'Bowl commandé');
        expect(item.id, 'line-1');
        expect(item.productId, 'product-1');
        expect(item.productVersion, 3);
        expect(item.quantity, 2);
        expect(item.variantLabel, 'Grand format');
        expect(item.options.map((option) => option.label), [
          'Sauce à part',
          'Sans oignon',
        ]);
        expect(item.allergens, ['Arachides', 'Lait']);
        expect(() => item.allergens.add('Soja'), throwsUnsupportedError);
        expect(item.note, contains('Consigne longue à conserver.'));
      }
    },
  );

  testWidgets(
    'legacy snapshots distinguish missing allergens and retain historical details',
    (tester) async {
      final items = orderedSnapshot([
        {
          'name': 'Ancien plat',
          'quantity': 1,
          'details': 'Accompagnement historique',
        },
        {'productName': 'Plat simple', 'quantity': 1, 'allergens': []},
        {
          'productName': 'Données invalides',
          'allergens': [42],
        },
      ]);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: PreparationDetails(
                items: items,
                instructions: 'Consigne globale uniquement',
              ),
            ),
          ),
        ),
      );
      expect(
        find.text('Composition enregistrée : Accompagnement historique'),
        findsOneWidget,
      );
      expect(
        find.text('Allergènes : informations non renseignées'),
        findsNWidgets(2),
      );
      expect(
        find.text('Allergènes : aucun déclaré dans la commande'),
        findsOneWidget,
      );
      expect(find.text('Consignes générales'), findsOneWidget);
      expect(find.text('Quantité non renseignée'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final width in [360.0, 768.0, 1280.0]) {
    testWidgets(
      'real KDS exposes full snapshot and requires review before ready at width $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        var completeCalls = 0;
        var version = 1;
        var quality = false;
        Map<String, dynamic> ticket() => {
          'id': 'ticket-1',
          'orderId': 'order-1',
          'status': 'PREPARING',
          'version': version,
          'preparation': {
            'lines': [
              for (var i = 0; i < 2; i++)
                {'index': i, 'station': 'Chaud', 'state': 'DONE', 'reason': ''},
            ],
            'quality': quality
                ? {'actorId': 'staff', 'at': '2026-10-31T10:00:00Z'}
                : null,
            'packaging': quality
                ? {'actorId': 'staff', 'at': '2026-10-31T10:00:00Z'}
                : null,
          },
          'order': {
            'items': [
              snapshot(),
              {'name': 'Jus', 'quantity': 1, 'allergens': []},
            ],
            'instructions': 'Vérifier les deux colis',
          },
        };
        final api =
            AdminApiClient(
                baseUrl: 'https://api.example.test/api/v1',
                client: MockClient(
                  MutationBackend((request) async {
                    if (request.method == 'POST') {
                      final body =
                          jsonDecode(request.body) as Map<String, dynamic>;
                      expect(body['expectedVersion'], version);
                      if (request.url.path.endsWith('/update')) {
                        expect(body['quality'], true);
                        expect(body['packaging'], true);
                        quality = true;
                        version++;
                        return ok(ticket());
                      }
                      expect(quality, true);
                      expect(request.url.path.endsWith('/complete'), true);
                      completeCalls++;
                      return ok({});
                    }
                    return request.url.path.endsWith('/ticket-1')
                        ? ok(ticket())
                        : ok({
                            'items': [ticket()],
                            'total': 1,
                          });
                  }).call,
                ),
              )
              ..permissions = {'production.write'}
              ..accessToken = 'test'
              ..kitchenScope.configure(const [
                AdminDashboardKitchen(id: 'kitchen-test', name: 'Test'),
              ], role: 'ADMIN');
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: RemoteKitchenPage(api: api)),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Sauces : Sauce à part'), findsOneWidget);
        expect(find.text('Exclusions : Sans oignon'), findsOneWidget);
        expect(find.text('Variante : Grand format'), findsOneWidget);
        expect(
          find.text('Allergènes déclarés : Arachides, Lait'),
          findsOneWidget,
        );
        final note = tester.widget<Text>(
          find.text('Note article : ${snapshot()['note']}'),
        );
        expect(note.maxLines, isNull);
        await tester.ensureVisible(find.text('Ouvrir le suivi'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ouvrir le suivi'));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Marquer prête'),
              )
              .onPressed,
          isNull,
        );
        await tester.ensureVisible(find.text('Contrôler qualité et emballage'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Contrôler qualité et emballage'));
        await tester.pumpAndSettle();
        expect(completeCalls, 0);
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Enregistrer les contrôles'),
              )
              .onPressed,
          isNull,
        );
        for (final checkbox
            in find.byType(CheckboxListTile).evaluate().toList()) {
          final finder = find.byWidget(checkbox.widget);
          await tester.ensureVisible(finder);
          await tester.tap(finder);
          await tester.pumpAndSettle();
          await tester.pumpAndSettle();
        }
        await tester.tap(
          find.widgetWithText(FilledButton, 'Enregistrer les contrôles'),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Marquer prête'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Marquer prête'));
        await tester.pumpAndSettle();
        expect(completeCalls, 1);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'remote order detail displays snapshot without a catalog lookup',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = AdminApiClient(
        baseUrl: 'https://api.example.test/api/v1',
        client: MockClient((request) async {
          expect(
            request.url.path,
            anyOf(
              '/api/v1/admin/orders',
              '/api/v1/admin/orders/order-1',
              '/api/v1/admin/orders/drivers',
            ),
          );
          final order = {
            'id': 'order-1',
            'items': [snapshot()],
            'status': 'CONFIRMED',
            'paymentStatus': 'SUCCEEDED',
            'productionStatus': 'PREPARING',
            'instructions': 'Consigne globale',
          };
          return ok(
            request.url.path.endsWith('/order-1')
                ? order
                : {
                    'items': [order],
                    'total': 1,
                  },
          );
        }),
      )..accessToken = 'test';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RemoteOrdersPage(api: api, role: 'ADMIN'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // La liste affiche le numéro court de la commande.
      await tester.tap(find.text('#order-1'));
      await tester.pumpAndSettle();
      expect(find.text('Sauces : Sauce à part'), findsOneWidget);
      expect(find.text('Exclusions : Sans oignon'), findsOneWidget);
      expect(find.text('Note article : ${snapshot()['note']}'), findsOneWidget);
      expect(
        find.text('Allergènes déclarés : Arachides, Lait'),
        findsOneWidget,
      );
      expect(find.text('Consigne globale'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
