import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/allergen_reference_stub.dart';

import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/orders/configuration/configuration_editor.dart';
import 'package:miadounou_admin/features/orders/catalog_preparation.dart';
import 'package:miadounou_admin/features/orders/catalog_editor.dart';
import 'package:miadounou_admin/features/orders/catalog_advanced.dart';
import 'package:miadounou_admin/features/orders/cake_quotes_panel.dart';
import 'package:miadounou_admin/features/shell/inventory_forms.dart';
import 'package:miadounou_admin/main.dart' show adminTheme;

import 'support/flutter_fonts.dart';

const evidence =
    '/home/hugo/Bureau/miadounou/docs/testing/evidence/admin-catalog-final-20261103';
http.Response ok(dynamic data) => http.Response(
  jsonEncode({'data': data}),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
Map<String, dynamic> product() => {
  'id': 'dish',
  'kitchenId': 'k',
  'name': 'Plat de recette isolée',
  'status': 'DRAFT',
  'basePriceMinor': 2500,
  'description': 'Description saisie par la cuisine',
  'prepMinutes': 25,
  'version': 4,
  'stockQuantity': 9,
  'reservedQuantity': 3,
  'available': false,
  'updatedAt': '2026-11-03T10:00:00.000Z',
  'variants': [],
  'modifierGroups': [],
  'allergens': [],
  'metadata': {
    'priceStatus': 'CONFIRMED',
    'allergensStatus': 'UNVERIFIED',
    'compositionStatus': 'PROPOSED',
  },
};
Map<String, dynamic> report(Map<String, dynamic> p) => {
  'id': p['id'],
  'kitchenId': p['kitchenId'],
  'name': p['name'],
  'version': p['version'],
  'current': {...p, ...p['metadata'] as Map},
  'blockers': [
    {
      'code': 'STOCK',
      'label': 'Comptage à réaliser',
      'kind': 'TECHNICAL',
      'target': 'stock',
    },
    {
      'code': 'COMPOSITION_REVIEW',
      'label': 'Composition de production à valider',
      'kind': 'BUSINESS',
      'target': 'advanced',
    },
  ],
  'proposal': {},
  'kitchen': {
    'name': 'Cuisine de recette',
    'active': true,
    'address': 'Adresse fournie',
    'capacity': 12,
    'schedules': [
      {
        'dayOfWeek': 1,
        'opensAt': '09:00',
        'closesAt': '21:00',
        'timezone': 'Africa/Abidjan',
      },
    ],
  },
  'zones': [
    {
      'name': 'Zone de recette',
      'served': true,
      'deliveryFee': 700,
      'etaMinutes': 30,
    },
  ],
  'preview': {'unitPrice': 2500},
  'reviewComplete': false,
};
AdminApiClient api(
  Future<http.Response> Function(http.Request) handler, {
  bool writable = true,
}) =>
    AdminApiClient(
        baseUrl: 'http://localhost/api/v1',
        client: MockClient(withEmptyAllergenReference(handler)),
      )
      ..accessToken = 'isolated'
      ..permissions = {
        'catalog.read',
        'inventory.read',
        if (writable) ...{'catalog.write', 'inventory.write'},
        'cake.read',
        'orders.read',
      }
      ..kitchenScope.configure(const [
        AdminDashboardKitchen(id: 'k', name: 'Cuisine de recette'),
        AdminDashboardKitchen(id: 'other', name: 'Autre'),
      ], role: 'ADMIN');
Future<void> press(WidgetTester t, String text) async {
  final f = find.text(text).last;
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Future<void> enter(WidgetTester t, String label, String value) async {
  final f = find.widgetWithText(TextFormField, label);
  await t.ensureVisible(f);
  await t.enterText(f, value);
  await t.pumpAndSettle();
}

Future<void> host(WidgetTester t, Widget child, {GlobalKey? capture}) async {
  await t.pumpWidget(
    RepaintBoundary(
      key: capture,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: adminTheme(),
        home: Scaffold(body: child),
      ),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> shot(WidgetTester t, GlobalKey key, String name) async {
  if (!const bool.fromEnvironment('CAPTURE_ADMIN_FINAL')) return;
  await t.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('$evidence/$name.png').writeAsBytes(data!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  setUpAll(() async {
    final icons = FontLoader('MaterialIcons')
      ..addFont(
        File(materialIconsPath()).readAsBytes().then(ByteData.sublistView),
      );
    await icons.load();
    {
      for (final weight in [400, 500, 600, 700, 800]) {
        final loader = FontLoader('Manrope')
          ..addFont(
            File('assets/fonts/Manrope-$weight.ttf')
                .readAsBytes()
                .then((b) => ByteData.sublistView(b)),
          );
        await loader.load();
      }
    }
  });
  testWidgets(
    'preparation opens current version in existing editor and refreshes after correction',
    (t) async {
      final p = product(), calls = <String>[];
      final client = api((r) async {
        calls.add('${r.method} ${r.url.path}');
        if (r.method == 'PATCH') {
          final body = jsonDecode(r.body) as Map<String, dynamic>;
          expect(body['expectedVersion'], 4);
          p['metadata'] = {...p['metadata'] as Map, ...body};
          p['version'] = 5;
          return ok(p);
        }
        if (r.url.path.endsWith('/preparation')) return ok(report(p));
        return ok(p);
      });
      await host(t, CatalogPreparationDetail(api: client, row: report(p)));
      await press(t, 'Validations et publication');
      await enter(
        t,
        'Portion réellement servie',
        'Portion contrôlée en cuisine',
      );
      await enter(
        t,
        'Motif de la modification',
        'Contrôle des données isolées',
      );
      await press(t, 'Enregistrer');
      await t.drag(find.byType(Scrollable).first, const Offset(0, 2000));
      await t.pumpAndSettle();
      expect(
        find.text('Portion : Portion contrôlée en cuisine'),
        findsOneWidget,
      );
      expect(find.text('2500 FCFA · prix confirmé'), findsOneWidget);
      expect(calls.where((c) => c.endsWith('/preparation')), hasLength(1));
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'uncertain physical count reuses identical body and key, then refreshes the report',
    (t) async {
      final p = product(), writes = <http.Request>[];
      final client = api((r) async {
        if (r.method == 'POST') {
          writes.add(r);
          final body = jsonDecode(r.body) as Map;
          expect(body['countedQuantity'], 12);
          expect(body['expectedQuantity'], 9);
          expect(body['expectedReserved'], 3);
          if (writes.length == 1) {
            throw http.ClientException('lost reply after commit');
          }
          p['stockQuantity'] = 12;
          return ok(p);
        }
        return ok(r.url.path.endsWith('/preparation') ? report(p) : p);
      });
      await host(t, CatalogPreparationDetail(api: client, row: report(p)));
      await press(t, 'Comptage ou variation de stock');
      await press(t, 'Enregistrer un comptage physique');
      await enter(t, 'Total physique compté (réservations comprises)', '12');
      await enter(
        t,
        'Motif (3 à 500 caractères)',
        'Comptage de recette isolée',
      );
      await press(t, 'Confirmer');
      expect(find.textContaining('Résultat incertain.'), findsOneWidget);
      await press(t, 'Vérifier l’envoi initial');
      expect(writes, hasLength(2));
      expect(writes.first.body, writes.last.body);
      expect(
        writes.first.headers['idempotency-key'],
        writes.last.headers['idempotency-key'],
      );
      await t.drag(find.byType(Scrollable).first, const Offset(0, 2000));
      await t.pumpAndSettle();
      expect(
        find.text('Stock physique : 12 · réservé : 3 · libre : 9'),
        findsOneWidget,
      );
    },
  );
  testWidgets('read-only preparation has no enabled mutation actions', (
    t,
  ) async {
    var calls = 0;
    final client = api((r) async {
      calls++;
      return ok({});
    }, writable: false);
    await host(
      t,
      CatalogPreparationDetail(api: client, row: report(product())),
    );
    for (final label in [
      'Validations et publication',
      'Modifier la fiche et la photo',
      'Comptage ou variation de stock',
      'Recette de production',
    ]) {
      expect(
        t
            .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, label))
            .onPressed,
        isNull,
      );
    }
    expect(calls, 0);
  });
  testWidgets(
    'configuration refuses impossible limits locally and preserves the entered name',
    (t) async {
      var calls = 0;
      final client = api((r) async {
        calls++;
        return ok(product());
      });
      final p = product()
        ..['modifierGroups'] = [
          {
            'id': 'g',
            'title': 'Accompagnement',
            'selection': 'single',
            'step': 1,
            'min': 1,
            'max': 2,
            'options': [
              {
                'id': 'rice',
                'label': 'Riz',
                'priceDelta': 0,
                'available': true,
                'allergens': [],
                'incompatibleWith': [],
              },
            ],
          },
        ];
      await host(
        t,
        ConfigurationEditor(
          api: client,
          product: AdminProductRecord.fromJson(p),
        ),
      );
      await enter(t, 'Nom', 'Nom conservé');
      await enter(
        t,
        'Motif de modification obligatoire',
        'Vérification isolée',
      );
      await press(t, 'Enregistrer');
      expect(calls, 0);
      expect(find.textContaining('Vérifiez minimum'), findsOneWidget);
      expect(
        find.widgetWithText(TextFormField, 'Nom conservé'),
        findsOneWidget,
      );
      client.kitchenScope.select('other');
      await t.pump();
      expect(
        find.textContaining('La session ou la cuisine a changé.'),
        findsOneWidget,
      );
    },
  );
  testWidgets(
    'ingredient allergen input sends a validated list and keeps entered values on failure',
    (t) async {
      Map? body;
      final client = api((r) async {
        body = jsonDecode(r.body) as Map;
        return http.Response(
          jsonEncode({
            'error': {'code': 'INVALID', 'message': 'Coût à corriger'},
          }),
          400,
          headers: {'content-type': 'application/json'},
        );
      });
      await host(
        t,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => editIngredient(
              context,
              client,
              'k',
              AdminIngredientRecord.fromJson({
                'id': 'i',
                'kitchenId': 'k',
                'name': 'Farine',
                'unit': 'g',
                'costMinor': 3,
                'threshold': 2,
                'allergens': ['Blé'],
              }),
            ),
            child: const Text('Ouvrir'),
          ),
        ),
      );
      await press(t, 'Ouvrir');
      await enter(t, 'Allergènes déclarés (virgules)', 'Blé, Lait');
      await enter(
        t,
        'Motif (3 à 500 caractères)',
        'Fiche fournisseur vérifiée',
      );
      await press(t, 'Confirmer');
      expect(body?['allergens'], ['Blé', 'Lait']);
      expect(find.text('Coût à corriger'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, 'Blé, Lait'), findsOneWidget);
    },
  );
  testWidgets(
    'a customer reference photo opens through a short-lived link',
    (t) async {
      final paths = <String>[];
      final client = api((r) async {
        paths.add(r.url.path);
        return ok(
          r.url.path.endsWith('/reference-image')
              ? {'url': 'https://storage.example.test/photo', 'expiresIn': 120}
              : {
                  'id': 'quote',
                  'kitchenId': 'k',
                  'status': 'REQUESTED',
                  'version': 1,
                  'request': {
                    'item': {
                      'cake': {
                        'referenceImageFileId':
                            '44444444-4444-4444-8444-444444444444',
                      },
                    },
                  },
                },
        );
      });
      await host(t, CakeQuoteDetail(api: client, id: 'quote'));
      await t.ensureVisible(find.text('Voir la photo de référence'));
      await press(t, 'Voir la photo de référence');
      expect(paths, contains('/api/v1/admin/cake-quotes/quote/reference-image'));
      expect(find.text('Photo de référence'), findsOneWidget);
      await press(t, 'Fermer');
    },
  );
  testWidgets(
    'cake offer expiration and linked payment are displayed independently',
    (t) async {
      final client = api(
        (r) async => ok(
          r.url.path.contains('/admin/orders/')
              ? {
                  'id': 'order',
                  'status': 'CONFIRMED',
                  'paymentStatus': 'PENDING',
                }
              : {
                  'id': 'quote',
                  'kitchenId': 'k',
                  'status': 'ACCEPTED',
                  'version': 3,
                  'orderId': 'order',
                  'request': {},
                },
        ),
      );
      await host(t, const SizedBox());
      await host(t, CakeQuoteDetail(api: client, id: 'quote'));
      expect(find.text('Proposition : acceptée par le client'), findsOneWidget);
      expect(find.text('Commande : Confirmée'), findsOneWidget);
      expect(find.text('Paiement : En attente'), findsOneWidget);
    },
  );
  testWidgets(
    'uncertain configuration survives reopening and uses the original key and content',
    (t) async {
      final requests = <http.Request>[];
      final client = api((r) async {
        requests.add(r);
        if (requests.length == 1) throw http.ClientException('lost response');
        return ok(product());
      });
      await host(
        t,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => ConfigurationEditor(
                api: client,
                product: AdminProductRecord.fromJson(product()),
              ),
            ),
            child: const Text('Ouvrir la configuration'),
          ),
        ),
      );
      await press(t, 'Ouvrir la configuration');
      await enter(t, 'Nom', 'Nom de configuration conservé');
      await enter(
        t,
        'Motif de modification obligatoire',
        'Configuration de recette isolée',
      );
      await press(t, 'Enregistrer');
      expect(find.textContaining('Résultat incertain.'), findsOneWidget);
      await press(t, 'Fermer');
      await press(t, 'Ouvrir la configuration');
      expect(
        find.widgetWithText(TextFormField, 'Nom de configuration conservé'),
        findsOneWidget,
      );
      await press(t, 'Vérifier l’envoi initial');
      expect(requests, hasLength(2));
      expect(requests.first.body, requests.last.body);
      expect(
        requests.first.headers['idempotency-key'],
        requests.last.headers['idempotency-key'],
      );
    },
  );
  for (final width in [390.0, 768.0, 1280.0]) {
    testWidgets('final preparation visual and form states at $width', (
      t,
    ) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 900);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final p = product(), client = api((r) async => ok(p)), key = GlobalKey();
      await host(
        t,
        CatalogPreparationDetail(api: client, row: report(p)),
        capture: key,
      );
      await shot(t, key, 'preparation-${width.toInt()}');
      expect(t.takeException(), isNull);
      await press(t, 'Comptage ou variation de stock');
      await press(t, 'Enregistrer un comptage physique');
      await shot(t, key, 'count-${width.toInt()}');
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      final editKey = GlobalKey();
      await host(
        t,
        CatalogEditorDialog(
          api: client,
          kind: CatalogEditorKind.product,
          kitchenId: 'k',
          product: AdminProductRecord.fromJson(p),
        ),
        capture: editKey,
      );
      await shot(t, editKey, 'product-${width.toInt()}');
      expect(t.takeException(), isNull);
      final advancedKey = GlobalKey();
      await host(
        t,
        CatalogAdvancedDialog(api: client, product: p),
        capture: advancedKey,
      );
      await shot(t, advancedKey, 'review-${width.toInt()}');
      expect(t.takeException(), isNull);
      final configurationKey = GlobalKey();
      final configurable = {
        ...p,
        'modifierGroups': [
          {
            'id': 'side',
            'title': 'Accompagnement',
            'selection': 'single',
            'min': 1,
            'max': 1,
            'step': 1,
            'options': [
              {
                'id': 'rice',
                'label': 'Riz',
                'priceDelta': 0,
                'available': true,
                'isDefault': true,
                'allergens': [],
                'incompatibleWith': [],
              },
            ],
          },
        ],
      };
      await host(
        t,
        ConfigurationEditor(
          api: client,
          product: AdminProductRecord.fromJson(configurable),
        ),
        capture: configurationKey,
      );
      await t.ensureVisible(find.text('Choix obligatoire'));
      await t.pumpAndSettle();
      await shot(t, configurationKey, 'configuration-${width.toInt()}');
      expect(t.takeException(), isNull);
      final recipeKey = GlobalKey();
      await host(
        t,
        CatalogEditorDialog(
          api: client,
          kind: CatalogEditorKind.recipe,
          kitchenId: 'k',
          products: [AdminProductRecord.fromJson(configurable)],
          ingredients: [
            AdminIngredientRecord.fromJson({
              'id': 'rice',
              'kitchenId': 'k',
              'name': 'Riz (fixture)',
              'unit': 'g',
            }),
          ],
        ),
        capture: recipeKey,
      );
      await shot(t, recipeKey, 'recipe-${width.toInt()}');
      expect(t.takeException(), isNull);
      final cakeKey = GlobalKey(),
          cakeApi = api(
            (r) async => ok({
              'id': 'quote',
              'kitchenId': 'k',
              'status': 'OFFERED',
              'expiresAt': '2026-11-01T00:00:00Z',
              'version': 2,
              'request': {
                'summary': {'productName': 'Gâteau de recette isolée'},
                'requestedTime': '2026-11-20T14:00:00Z',
              },
              'requestedAt': '2026-11-20T14:00:00Z',
            }),
          );
      await host(
        t,
        CakeQuoteDetail(api: cakeApi, id: 'quote'),
        capture: cakeKey,
      );
      await shot(t, cakeKey, 'cake-${width.toInt()}');
      expect(t.takeException(), isNull);
      final ingredientKey = GlobalKey();
      await host(
        t,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => editIngredient(
              context,
              client,
              'k',
              AdminIngredientRecord.fromJson({
                'id': 'i',
                'kitchenId': 'k',
                'name': 'Riz (fixture)',
                'unit': 'g',
                'costMinor': 2,
                'threshold': 3,
                'allergens': [],
              }),
            ),
            child: const Text('Ouvrir un ingrédient'),
          ),
        ),
        capture: ingredientKey,
      );
      await press(t, 'Ouvrir un ingrédient');
      await shot(t, ingredientKey, 'ingredient-${width.toInt()}');
      expect(t.takeException(), isNull);
    });
  }
}
