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

  for (final width in [768.0, 1280.0]) {
    testWidgets(
      'real KDS exposes full snapshot and requires review before ready at width $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        var completeCalls = 0;
        var lineCalls = 0;
        var controlCalls = 0;
        var lineDone = false;
        var reviewed = false;
        var version = 1;
        final api =
            AdminApiClient(
                baseUrl: 'https://api.example.test/api/v1',
                client: MockClient(
                  MutationBackend((request) async {
                    if (request.method == 'POST') {
                      if (request.url.path.endsWith('/checklist')) {
                        final body =
                            jsonDecode(request.body) as Map<String, dynamic>;
                        expect(body['expectedVersion'], version);
                        if (body['action'] == 'complete_line') {
                          expect(body['lineIndex'], 0);
                          lineDone = true;
                          lineCalls++;
                        } else {
                          expect(body['action'], 'verify');
                          expect(lineDone, isTrue);
                          reviewed = true;
                          controlCalls++;
                        }
                        version++;
                        return ok({'checklistVersion': version});
                      }
                      expect(
                        request.url.path,
                        '/api/v1/admin/kds/tickets/ticket-1/complete',
                      );
                      expect(request.headers['Idempotency-Key'], isNotEmpty);
                      expect(reviewed, isTrue);
                      completeCalls++;
                      return ok({});
                    }
                    return ok({
                      'items': [
                        {
                          'id': 'ticket-1',
                          'orderId': 'order-1',
                          'status': 'PREPARING',
                          'checklistVersion': version,
                          'checklist': {
                            'schemaVersion': 1,
                            'checkedAt': reviewed
                                ? '2026-10-18T00:00:00Z'
                                : null,
                            'lines': [
                              {
                                'index': 0,
                                'name': 'Bowl commandé',
                                'quantity': 2,
                                'station': 'PREPARATION',
                                'completedAt': lineDone
                                    ? '2026-10-18T00:00:00Z'
                                    : null,
                              },
                              {
                                'index': 1,
                                'name': 'Jus',
                                'quantity': 1,
                                'station': 'PREPARATION',
                                'completedAt': '2026-10-18T00:00:00Z',
                              },
                            ],
                          },
                          'order': {
                            'items': [
                              snapshot(),
                              {'name': 'Jus', 'quantity': 1, 'allergens': []},
                            ],
                            'instructions': 'Vérifier les deux colis',
                          },
                        },
                      ],
                      'total': 1,
                    });
                  }).call,
                ),
              )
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
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Marquer prête'),
              )
              .onPressed,
          isNull,
        );
        expect(controlCalls, 0);
        await tester.ensureVisible(find.text('Terminer'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Terminer'));
        await tester.pumpAndSettle();
        expect(lineCalls, 1);
        await tester.ensureVisible(find.text('Marquer prête'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Marquer prête'));
        await tester.pumpAndSettle();
        expect(completeCalls, 0);
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Confirmer prête'),
              )
              .onPressed,
          isNull,
        );
        await tester.ensureVisible(find.byType(CheckboxListTile));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(CheckboxListTile));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Confirmer prête'));
        await tester.pumpAndSettle();
        expect(completeCalls, 1);
        expect(controlCalls, 1);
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
            anyOf('/api/v1/admin/orders', '/api/v1/admin/orders/order-1'),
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
      await tester.tap(find.text('order-1'));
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
