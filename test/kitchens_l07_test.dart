import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:miadounou_admin/features/kitchens/kitchens_panel.dart';
import 'package:miadounou_admin/features/kitchens/kitchen_form.dart';
import 'package:miadounou_admin/features/kitchens/zone_form.dart';

import 'catalog_editor_test.dart' as f;

Map<String, dynamic> kitchenFixture() => {
  'id': f.a,
  'name': 'Cuisine synthétique',
  'address': 'Adresse synthétique',
  'active': false,
  'capacity': 10,
  'latitude': 5.0,
  'longitude': -4.0,
  'version': 3,
  'schedules': [
    {
      'dayOfWeek': 1,
      'opensAt': '08:00',
      'closesAt': '22:00',
      'timezone': 'Africa/Abidjan',
    },
  ],
  'activity': {'activeOrders': 2, 'completedOrders': 15},
  'resources': ['catalog', 'inventory', 'orders'],
};
Map<String, dynamic> zoneFixture() => {
  'id': f.p,
  'kitchenId': f.a,
  'name': 'Zone synthétique',
  'city': 'Ville test',
  'served': true,
  'deliveryFee': 500,
  'etaMinutes': 30,
  'version': 4,
  'coverage': {
    'geometry': {
      'type': 'Polygon',
      'coordinates': [
        [
          [-4, 5],
          [-3, 5],
          [-3, 6],
          [-4, 5],
        ],
      ],
    },
  },
  'effectiveCoverage': [
    {
      'geometry': {'type': 'Polygon'},
      'zoneId': f.p,
    },
  ],
  'coverageSource': 'DATABASE',
};
Future<void> host(
  WidgetTester tester,
  Widget Function(BuildContext) dialog,
) async {
  tester.view.physicalSize = const Size(1000, 1500);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                showDialog<void>(context: context, builder: dialog),
            child: const Text('Ouvrir'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Ouvrir'));
  await tester.pumpAndSettle();
}

Finder field(String label) => find.widgetWithText(TextFormField, label);
void main() {
  testWidgets(
    'L07 empty capacity is not invented and creation stays inactive',
    (tester) async {
      final writes = <Map<String, dynamic>>[];
      final api = f.apiFor((r) async {
        writes.add(jsonDecode(r.body) as Map<String, dynamic>);
        return f.ok({...kitchenFixture(), 'version': 1});
      })..permissions = {'kitchens.read', 'kitchens.write'};
      await host(tester, (_) => KitchenForm(api: api));
      await tester.enterText(field('Nom de la cuisine'), 'Nouvelle cuisine');
      await tester.enterText(field('Motif de la modification'), 'Préparation');
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      expect(writes, isEmpty);
      expect(find.text('Entier entre 1 et 100000'), findsOneWidget);
      await tester.enterText(field('Capacité · commandes simultanées'), '15');
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();
      expect(writes.single['capacity'], 15);
      expect(writes.single.containsKey('active'), false);
      expect(writes.single['latitude'], null);
      expect(writes.single['schedules'], isEmpty);
    },
  );
  testWidgets('LOT1 dishes per slot are sent only when changed', (
    tester,
  ) async {
    final writes = <Map<String, dynamic>>[];
    final api = f.apiFor((r) async {
      writes.add(jsonDecode(r.body) as Map<String, dynamic>);
      return f.ok({...kitchenFixture(), 'version': 4});
    })..permissions = {'kitchens.read', 'kitchens.write'};
    const label = 'Plats par créneau de 30 min (facultatif)';
    Future<void> save(String? portions) async {
      await host(
        tester,
        (_) => KitchenForm(
          api: api,
          kitchen: {...kitchenFixture(), 'slotPortions': 12},
        ),
      );
      expect(find.widgetWithText(TextFormField, '12'), findsOneWidget);
      if (portions != null) await tester.enterText(field(label), portions);
      await tester.enterText(field('Motif de la modification'), 'Réglage');
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();
    }

    await save(null);
    expect(writes.single.containsKey('slotPortions'), false);
    await save('20');
    expect(writes.last['slotPortions'], 20);
    await save('');
    expect(writes.last.containsKey('slotPortions'), true);
    expect(writes.last['slotPortions'], null);
    await save('0');
    expect(writes.length, 3);
    expect(find.text('Entier entre 1 et 10000'), findsOneWidget);
  });
  testWidgets('L07 ambiguous save retains its body and key across reopening', (
    tester,
  ) async {
    final requests = <http.Request>[];
    final api = f.apiFor((r) async {
      requests.add(r);
      return requests.length == 1
          ? http.Response('{"message":"Timeout"}', 503)
          : f.ok({...kitchenFixture(), 'version': 4});
    })..permissions = {'kitchens.read', 'kitchens.write'};
    await host(tester, (_) => KitchenForm(api: api, kitchen: kitchenFixture()));
    await tester.enterText(field('Nom de la cuisine'), 'Nom corrigé');
    await tester.enterText(
      field('Motif de la modification'),
      'Correction vérifiée',
    );
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    expect(find.text('Vérifier l’enregistrement'), findsOneWidget);
    expect(
      tester.widget<TextFormField>(field('Nom de la cuisine')).enabled,
      false,
    );
    await tester.tap(find.text('Fermer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ouvrir'));
    await tester.pumpAndSettle();
    expect(find.text('Nom corrigé'), findsOneWidget);
    await tester.tap(find.text('Vérifier l’enregistrement'));
    await tester.pumpAndSettle();
    expect(requests.length, 2);
    expect(requests[0].body, requests[1].body);
    expect(
      requests[0].headers['Idempotency-Key'],
      requests[1].headers['Idempotency-Key'],
    );
    expect(jsonDecode(requests[0].body)['expectedVersion'], 3);
  });
  testWidgets('L07 context change blocks a stale kitchen form', (tester) async {
    var calls = 0;
    final api = f.apiFor((r) async {
      calls++;
      return f.ok(kitchenFixture());
    })..permissions = {'kitchens.write'};
    await host(tester, (_) => KitchenForm(api: api, kitchen: kitchenFixture()));
    api.kitchenScope.select(f.b);
    await tester.pumpAndSettle();
    expect(
      find.text('La session ou la cuisine a changé. Ferme ce formulaire.'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Enregistrer'),
          )
          .onPressed,
      null,
    );
    expect(calls, 0);
  });
  testWidgets('L07 editing zone tariffs preserves an existing polygon', (
    tester,
  ) async {
    Map<String, dynamic>? body;
    final api = f.apiFor((r) async {
      body = jsonDecode(r.body) as Map<String, dynamic>;
      return f.ok(zoneFixture());
    })..permissions = {'kitchens.write'};
    await host(
      tester,
      (_) => KitchenZoneForm(api: api, kitchenId: f.a, zone: zoneFixture()),
    );
    await tester.enterText(field('Frais de livraison · FCFA'), '750');
    await tester.enterText(field('Motif de la modification'), 'Tarif vérifié');
    await tester.tap(find.text('Enregistrer'));
    await tester.pumpAndSettle();
    expect(body!['deliveryFee'], 750);
    expect(body!['expectedVersion'], 4);
    expect(body!.containsKey('coverage'), false);
  });
  testWidgets('L07 pagination and inactive filter are sent to the server', (
    tester,
  ) async {
    final queries = <Uri>[];
    final api = f.apiFor((r) async {
      queries.add(r.url);
      return f.ok({
        'items': [kitchenFixture()],
        'hasMore': r.url.queryParameters['page'] == '1',
      });
    })..permissions = {'kitchens.read'};
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: KitchensPanel(api: api)),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Fermée aux commandes · capacité'),
      findsOneWidget,
    );
    await tester.tap(find.text('Suivant'));
    await tester.pumpAndSettle();
    expect(queries.last.queryParameters['page'], '2');
    await tester.tap(find.text('Toutes les cuisines'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fermées aux commandes').last);
    await tester.pumpAndSettle();
    expect(queries.last.queryParameters['state'], 'inactive');
    expect(queries.last.queryParameters['page'], '1');
  });
  for (final zone in [false, true]) {
    testWidgets(
      'L07 mobile ${zone ? 'zone' : 'kitchen'} reveals validation and server errors',
      (tester) async {
        var calls = 0;
        final api = f.apiFor((r) async {
          calls++;
          return http.Response(
            '{"error":{"code":"CONFLICT","message":"Conflit : recharge la fiche."}}',
            409,
          );
        })..permissions = {'kitchens.write'};
        await host(
          tester,
          (_) => zone
              ? KitchenZoneForm(api: api, kitchenId: f.a, zone: zoneFixture())
              : KitchenForm(api: api, kitchen: kitchenFixture()),
        );
        tester.view.physicalSize = const Size(360, 900);
        await tester.pumpAndSettle();
        expect(field('Motif de la modification').hitTestable(), findsNothing);
        await tester.tap(find.text('Enregistrer'));
        await tester.pumpAndSettle();
        expect(calls, 0);
        expect(
          find
              .text('Corrige le champ indiqué avant d’enregistrer.')
              .hitTestable(),
          findsOneWidget,
        );
        expect(
          find.text('Indique un motif de 3 caractères minimum').hitTestable(),
          findsOneWidget,
        );
        await tester.enterText(
          field('Motif de la modification'),
          'Motif synthétique',
        );
        await tester.drag(
          find.byType(SingleChildScrollView),
          const Offset(0, 1800),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Enregistrer'));
        await tester.pumpAndSettle();
        expect(calls, 1);
        expect(
          find.text('Conflit : recharge la fiche.').hitTestable(),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'L07 selector sync failure stays visible and retry preserves selection',
    (tester) async {
      var attempts = 0;
      final api = f.apiFor((r) async {
        if (r.url.path.endsWith('/kitchens')) {
          attempts++;
          if (attempts == 1) {
            return http.Response('{"message":"Indisponible"}', 503);
          }
          return f.ok({
            'items': [
              {...kitchenFixture(), 'name': 'Nom actualisé'},
            ],
            'hasMore': false,
          });
        }
        if (r.url.path.endsWith('/management')) {
          return f.ok({
            'items': [kitchenFixture()],
            'hasMore': false,
          });
        }
        if (r.url.path.endsWith('/zones')) {
          return f.ok({'items': [], 'hasMore': false});
        }
        return f.ok(kitchenFixture());
      })..permissions = {'kitchens.read'};
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: KitchensPanel(api: api)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Consulter la cuisine'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fermer'));
      await tester.pumpAndSettle();
      expect(attempts, 1);
      expect(
        find.textContaining('Sélecteur de cuisines non actualisé'),
        findsOneWidget,
      );
      await tester.tap(find.text('Actualiser'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Sélecteur de cuisines non actualisé'),
        findsOneWidget,
      );
      await tester.tap(find.text('Réessayer le sélecteur'));
      await tester.pumpAndSettle();
      expect(attempts, 2);
      expect(
        find.textContaining('Sélecteur de cuisines non actualisé'),
        findsNothing,
      );
      expect(api.kitchenScope.selectedId, f.a);
      expect(api.kitchenScope.kitchens.single.name, 'Nom actualisé');
      expect(api.kitchenScope.kitchens.single.active, false);
    },
  );
  for (final width in [360.0, 768.0, 1280.0]) {
    testWidgets(
      'L07 responsive detail $width exposes only permitted sections',
      (tester) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final api = f.apiFor(
          (r) async => f.ok(
            r.url.path.endsWith('/zones')
                ? {
                    'items': [zoneFixture()],
                    'hasMore': false,
                  }
                : kitchenFixture(),
          ),
        )..permissions = {'kitchens.read'};
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: KitchenDetail(api: api, id: f.a),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Personnel'), findsNothing);
        expect(find.text('Modifier la cuisine'), findsNothing);
        expect(find.text('Périmètre polygonal'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
