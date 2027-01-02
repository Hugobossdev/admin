import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/orders/catalog_editor.dart';

const a = '11111111-1111-4111-8111-111111111111';
const b = '22222222-2222-4222-8222-222222222222';
const p = '33333333-3333-4333-8333-333333333333';
const c = '44444444-4444-4444-8444-444444444444';
const r = '55555555-5555-4555-8555-555555555555';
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
      ..accessToken = 'synthetic'
      ..permissions = {'catalog.read', 'catalog.write', 'inventory.write'}
      ..kitchenScope.configure(const [
        AdminDashboardKitchen(id: a, name: 'A'),
        AdminDashboardKitchen(id: b, name: 'B'),
      ], role: 'ADMIN')
      ..kitchenScope.select(a);
final product = AdminProductRecord.fromJson({
  'id': p,
  'kitchenId': a,
  'name': 'Repas',
  'slug': 'repas',
  'description': 'Description conservée',
  'categoryId': c,
  'category': {'name': 'Plats'},
  'status': 'ACTIVE',
  'basePriceMinor': 2000,
  'version': 7,
  'allergens': ['arachide'],
  'tags': ['plat'],
  'variants': [
    {
      'id': b,
      'productId': p,
      'name': 'Grande',
      'sku': 'LARGE',
      'priceMinor': 2200,
      'isDefault': true,
      'available': true,
    },
  ],
  'modifierGroups': [],
});
final category = AdminCategoryRecord.fromJson({
  'id': c,
  'name': 'Plats',
  'slug': 'plats',
  'sortOrder': 2,
  'updatedAt': '2026-10-31T09:00:00.123Z',
});
final ingredient = AdminIngredientRecord.fromJson({
  'id': b,
  'kitchenId': a,
  'name': 'Riz',
  'unit': 'g',
});
final recipe = AdminRecipeRecord.fromJson({
  'id': r,
  'kitchenId': a,
  'productId': p,
  'version': 5,
  'name': 'Recette',
  'instructions': 'Cuire le riz',
  'ingredients': [
    {'ingredientId': b, 'quantity': 30},
  ],
});
Finder input(String label) => find.widgetWithText(TextFormField, label);
Future<void> enter(WidgetTester tester, String label, String value) async {
  await tester.ensureVisible(input(label));
  await tester.enterText(input(label), value);
}

Future<void> press(WidgetTester tester, String label) async {
  await tester.ensureVisible(find.text(label).last);
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

Future<void> host(
  WidgetTester tester,
  Widget Function() dialog, {
  ThemeData? theme,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showDialog<bool>(
              context: context,
              barrierDismissible: false,
              builder: (_) => dialog(),
            ),
            child: const Text('Ouvrir'),
          ),
        ),
      ),
    ),
  );
  await press(tester, 'Ouvrir');
}

void main() {
  testWidgets(
    'an unversioned product cannot be edited with an invented version',
    (tester) async {
      var calls = 0;
      final api = apiFor((_) async {
        calls++;
        return ok({'id': p});
      });
      final unversioned = AdminProductRecord.fromJson({
        'id': p,
        'kitchenId': a,
        'name': 'Repas',
        'basePriceMinor': 2000,
      });
      await host(
        tester,
        () => CatalogEditorDialog(
          api: api,
          kind: CatalogEditorKind.product,
          kitchenId: a,
          product: unversioned,
        ),
      );
      await enter(tester, 'Motif obligatoire', 'Mise à jour contrôlée');
      await press(tester, 'Enregistrer');
      expect(
        find.textContaining('version de cette fiche est absente'),
        findsOneWidget,
      );
      expect(calls, 0);
    },
  );

  testWidgets(
    'product editor sends loaded version, valid variants, reason and explicit category removal',
    (tester) async {
      late Map<String, dynamic> sent;
      final api = apiFor((req) async {
        sent = jsonDecode(req.body) as Map<String, dynamic>;
        expect(req.method, 'PUT');
        expect(
          req.headers['idempotency-key'],
          matches(RegExp(r'^[0-9a-f-]{36}$')),
        );
        return ok({...sent, 'id': p, 'version': 8});
      });
      await host(
        tester,
        () => CatalogEditorDialog(
          api: api,
          kind: CatalogEditorKind.product,
          kitchenId: a,
          product: product,
          categories: [category],
        ),
      );
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sans catégorie').last);
      await tester.pumpAndSettle();
      await enter(tester, 'Prix XOF', '2500');
      await enter(tester, 'Motif obligatoire', 'Révision de prix vérifiée');
      await press(tester, 'Enregistrer');
      expect(sent['expectedVersion'], 7);
      expect(sent['categoryId'], isNull);
      expect(sent.containsKey('categoryId'), isTrue);
      expect(sent['basePriceMinor'], 2500);
      expect(sent['allergens'], ['arachide']);
      expect((sent['variants'] as List).single['productId'], isNull);
      expect((sent['variants'] as List).single['id'], b);
      expect(sent['description'], 'Description conservée');
      expect(find.text('Modifier l’article'), findsNothing);
    },
  );

  testWidgets('category kitchen place is sent only when changed', (
    tester,
  ) async {
    final sent = <Map<String, dynamic>>[];
    final api = apiFor((req) async {
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      sent.add(body);
      return ok({...body, 'id': c, 'updatedAt': '2026-10-31T10:00:00Z'});
    });
    for (final toggle in [false, true]) {
      await host(
        tester,
        () => CatalogEditorDialog(
          api: api,
          kind: CatalogEditorKind.category,
          kitchenId: a,
          category: category,
        ),
      );
      if (toggle) await press(tester, 'Prend une place en cuisine');
      await enter(tester, 'Motif obligatoire', 'Réglage des boissons');
      await press(tester, 'Enregistrer');
    }
    expect(sent.first.containsKey('usesKitchenSlot'), false);
    expect(sent.last['usesKitchenSlot'], false);
  });

  testWidgets(
    'category editor transmits timestamp and recipe editor transmits version without changing its product',
    (tester) async {
      final sent = <Map<String, dynamic>>[];
      final api = apiFor((req) async {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        sent.add(body);
        return ok({
          ...body,
          'id': req.url.path.endsWith(c) ? c : r,
          'version': 6,
          'updatedAt': '2026-10-31T10:00:00Z',
        });
      });
      await host(
        tester,
        () => CatalogEditorDialog(
          api: api,
          kind: CatalogEditorKind.category,
          kitchenId: a,
          category: category,
        ),
      );
      await enter(tester, 'Motif obligatoire', 'Classement vérifié');
      await press(tester, 'Enregistrer');
      expect(sent.single['expectedUpdatedAt'], '2026-10-31T09:00:00.123Z');
      await host(
        tester,
        () => CatalogEditorDialog(
          api: api,
          kind: CatalogEditorKind.recipe,
          kitchenId: a,
          recipe: recipe,
          products: [product],
          ingredients: [ingredient],
        ),
      );
      expect(
        tester
            .widget<DropdownButtonFormField<String>>(
              find.widgetWithText(
                DropdownButtonFormField<String>,
                'Produit fabriqué',
              ),
            )
            .onChanged,
        isNull,
      );
      await enter(tester, 'Quantité par portion', '40');
      await enter(tester, 'Motif obligatoire', 'Grammage confirmé');
      await press(tester, 'Enregistrer');
      expect(sent.last['expectedVersion'], 5);
      expect(sent.last['status'], 'ACTIVE');
      expect(sent.last['productId'], p);
      expect(sent.last['ingredients'], [
        {'ingredientId': b, 'quantity': 40},
      ]);
      expect(find.text('Modifier la recette'), findsNothing);
    },
  );

  testWidgets(
    'conflict requires reopening an edit; missing category timestamp never writes',
    (tester) async {
      var calls = 0;
      final api = apiFor((_) async {
        calls++;
        return http.Response(
          jsonEncode({
            'error': {'code': 'CONFLICT', 'message': 'La catégorie a changé.'},
          }),
          409,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      await host(
        tester,
        () => CatalogEditorDialog(
          api: api,
          kind: CatalogEditorKind.category,
          kitchenId: a,
          category: category,
        ),
      );
      await enter(tester, 'Motif obligatoire', 'Mise à jour contrôlée');
      await press(tester, 'Enregistrer');
      expect(find.text('La catégorie a changé.'), findsOneWidget);
      expect(find.text('Enregistrer'), findsNothing);
      expect(calls, 1);
      await press(tester, 'Fermer et recharger');
      final noVersion = AdminCategoryRecord.fromJson({
        'id': c,
        'name': 'Plats',
        'slug': 'plats',
        'sortOrder': 0,
      });
      await host(
        tester,
        () => CatalogEditorDialog(
          api: api,
          kind: CatalogEditorKind.category,
          kitchenId: a,
          category: noVersion,
        ),
      );
      await enter(tester, 'Motif obligatoire', 'Nouvelle édition');
      await press(tester, 'Enregistrer');
      expect(
        find.textContaining('version de cette catégorie est absente'),
        findsOneWidget,
      );
      expect(calls, 1);
    },
  );

  testWidgets(
    'lost creation response survives dialog reopening and replays the exact request once',
    (tester) async {
      final requests = <http.Request>[];
      final committed = <String, Map<String, dynamic>>{};
      final api = apiFor((req) async {
        requests.add(req);
        final key = req.headers['idempotency-key']!;
        committed.putIfAbsent(
          key,
          () => {
            ...jsonDecode(req.body) as Map<String, dynamic>,
            'id': p,
            'version': 1,
          },
        );
        if (requests.length == 1) {
          throw http.ClientException('synthetic lost response after commit');
        }
        return ok(committed[key]);
      });
      CatalogEditorDialog dialog() => CatalogEditorDialog(
        api: api,
        kind: CatalogEditorKind.product,
        kitchenId: a,
      );
      await host(tester, dialog);
      await enter(tester, 'Nom de l’article', 'Repas de test');
      await enter(tester, 'Prix XOF', '2000');
      await enter(tester, 'Préparation (minutes)', '25');
      await enter(tester, 'Motif obligatoire', 'Création contrôlée');
      await press(tester, 'Enregistrer');
      expect(find.textContaining('Résultat incertain'), findsOneWidget);
      await press(tester, 'Fermer et relire');
      await press(tester, 'Ouvrir');
      expect(
        tester
            .widget<TextFormField>(input('Nom de l’article'))
            .controller!
            .text,
        'Repas de test',
      );
      expect(
        tester.widget<TextFormField>(input('Nom de l’article')).enabled,
        isFalse,
      );
      await press(tester, 'Vérifier l’enregistrement');
      expect(requests, hasLength(2));
      expect(requests[0].body, requests[1].body);
      expect(
        requests[0].headers['idempotency-key'],
        requests[1].headers['idempotency-key'],
      );
      expect(committed, hasLength(1));
      expect(api.pendingCatalogWrite('/admin/catalog/products'), isNull);
    },
  );

  testWidgets(
    'double click and context change cannot resubmit or confirm a late edit',
    (tester) async {
      final response = Completer<http.Response>();
      var calls = 0;
      final api = apiFor((_) {
        calls++;
        return response.future;
      });
      await host(
        tester,
        () => CatalogEditorDialog(
          api: api,
          kind: CatalogEditorKind.category,
          kitchenId: a,
          category: category,
        ),
      );
      await enter(tester, 'Motif obligatoire', 'Modification contrôlée');
      await tester.ensureVisible(find.text('Enregistrer'));
      await tester.tap(find.text('Enregistrer'));
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Enregistrer'),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(find.text('Enregistrer'));
      await tester.pump();
      expect(calls, 1);
      api.kitchenScope.select(b);
      response.complete(ok({'id': c}));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('La session, la cuisine ou les droits ont changé'),
        findsOneWidget,
      );
      expect(find.text('Modifier la catégorie'), findsOneWidget);
      expect(calls, 1);
    },
  );

  testWidgets(
    'invalid integer and missing reason are visible at a narrow width without network writes',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var calls = 0;
      final api = apiFor((_) async {
        calls++;
        return ok({'id': p});
      });
      await host(
        tester,
        () => CatalogEditorDialog(
          api: api,
          kind: CatalogEditorKind.product,
          kitchenId: a,
        ),
      );
      await enter(tester, 'Nom de l’article', 'Repas');
      await enter(tester, 'Prix XOF', '1.5');
      await press(tester, 'Enregistrer');
      expect(find.text('Saisis un entier de 0 à 100000000.'), findsOneWidget);
      expect(find.text('Saisis de 3 à 500 caractères.'), findsOneWidget);
      expect(calls, 0);
      expect(tester.takeException(), isNull);
    },
  );
}
