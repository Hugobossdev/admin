import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/orders/catalog_advanced.dart';
import 'package:miadounou_admin/features/orders/catalog_configuration.dart';
import 'package:miadounou_admin/features/orders/catalog_editor.dart';
import 'package:miadounou_admin/features/orders/catalog_preparation.dart';
import 'package:miadounou_admin/features/orders/configuration/configuration_editor.dart';
import 'package:miadounou_admin/features/orders/configuration/group_card.dart';
import 'package:miadounou_admin/features/orders/dish_sheet.dart';
import 'package:miadounou_admin/main.dart' show RemoteCatalogPage;

import 'catalog_editor_test.dart'
    show apiFor, ok, enter, press, input, product, p, a, b;
import 'support/allergen_reference_stub.dart';

/// Pompe [child] dans un Scaffold hôte qui reste à l'écran si l'éditeur
/// appelait Navigator.pop.
Future<void> pumpHosted(WidgetTester t, Widget child) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(1280, 1000);
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            const Text('hôte'),
            Expanded(child: child),
          ],
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

Map<String, dynamic> grp(
  String id,
  String title,
  String sel,
  int min,
  int max,
) => {
  'id': id,
  'title': title,
  'selection': sel,
  'step': 1,
  'min': min,
  'max': max,
  'options': [
    for (final n in [1, 2])
      {'id': '$id-$n', 'name': 'Option $n', 'priceDeltaMinor': 0},
  ],
};

Future<void> pumpGroups(
  WidgetTester t,
  List<Map<String, dynamic>> groups,
) async {
  final api =
      AdminApiClient(
          baseUrl: 'http://localhost/api/v1',
          client: MockClient(
            withEmptyAllergenReference((r) async => ok({'id': 'burger'})),
          ),
        )
        ..accessToken = 'fixture'
        ..permissions = {'catalog.read', 'catalog.write'};
  api.kitchenScope.configure([
    const AdminDashboardKitchen(id: 'k', name: 'K'),
  ], role: 'ADMIN');
  await pumpHosted(
    t,
    ConfigurationEditor(
      api: api,
      product: AdminProductRecord.fromJson({
        'id': 'burger',
        'kitchenId': 'k',
        'name': 'Burger',
        'version': 3,
        'basePriceMinor': 3000,
        'prepMinutes': 15,
        'variants': [],
        'allergens': [],
        'modifierGroups': groups,
      }),
      embedded: true,
    ),
  );
}

void main() {
  testWidgets('éditeur de plat intégré : dirty, enregistrement, pas de pop', (
    t,
  ) async {
    final api = apiFor((req) async {
      final sent = jsonDecode(req.body) as Map<String, dynamic>;
      return ok({...sent, 'id': p, 'version': 8});
    });
    final dirty = <bool>[];
    String? savedId;
    await pumpHosted(
      t,
      CatalogEditorDialog(
        api: api,
        kind: CatalogEditorKind.product,
        kitchenId: a,
        product: product,
        embedded: true,
        onSaved: (id) => savedId = id,
        onDirtyChanged: dirty.add,
      ),
    );
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Annuler'), findsNothing);
    expect(dirty, isEmpty);
    await enter(t, 'Prix XOF', '2500');
    await enter(t, 'Motif obligatoire', 'Révision de prix vérifiée');
    await t.pump();
    expect(dirty, [true]);
    await press(t, 'Enregistrer');
    expect(savedId, p);
    expect(dirty, [true, false]);
    expect(find.text('hôte'), findsOneWidget);
  });

  testWidgets(
    'création intégrée : onSaved reçoit l’id renvoyé par le serveur',
    (t) async {
      final api = apiFor((req) async => ok({'id': 'nouveau', 'version': 1}));
      String? savedId;
      await pumpHosted(
        t,
        CatalogEditorDialog(
          api: api,
          kind: CatalogEditorKind.product,
          kitchenId: a,
          embedded: true,
          onSaved: (id) => savedId = id,
        ),
      );
      await enter(t, 'Nom de l’article', 'Nouveau plat');
      await enter(t, 'Prix XOF', '2500');
      await enter(t, 'Préparation (minutes)', '25');
      await enter(t, 'Motif obligatoire', 'Création intégrée');
      await press(t, 'Enregistrer');
      expect(savedId, 'nouveau');
      expect(find.text('hôte'), findsOneWidget);
    },
  );

  testWidgets('éditeur de configuration intégré', (t) async {
    final api =
        AdminApiClient(
            baseUrl: 'http://localhost/api/v1',
            client: MockClient(
              withEmptyAllergenReference((r) async => ok({'id': 'burger'})),
            ),
          )
          ..accessToken = 'fixture'
          ..permissions = {'catalog.read', 'catalog.write'};
    api.kitchenScope.configure([
      const AdminDashboardKitchen(id: 'k', name: 'K'),
    ], role: 'ADMIN');
    final dirty = <bool>[];
    String? savedId;
    await pumpHosted(
      t,
      ConfigurationEditor(
        api: api,
        product: AdminProductRecord.fromJson({
          'id': 'burger',
          'kitchenId': 'k',
          'name': 'Burger',
          'version': 3,
          'basePriceMinor': 3000,
          'prepMinutes': 15,
          'variants': [],
          'allergens': [],
          'modifierGroups': [],
        }),
        embedded: true,
        onSaved: (id) => savedId = id,
        onDirtyChanged: dirty.add,
      ),
    );
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Fermer'), findsNothing);
    await t.enterText(find.widgetWithText(TextFormField, 'Nom'), 'Burger XL');
    await t.pump();
    await t.pump();
    expect(dirty, [true]);
    await t.enterText(
      find.widgetWithText(TextFormField, 'Motif de modification obligatoire'),
      'Renommage contrôlé',
    );
    await t.ensureVisible(find.text('Enregistrer'));
    await t.tap(find.text('Enregistrer'));
    await t.pumpAndSettle();
    expect(savedId, 'burger');
    expect(dirty, [true, false]);
    expect(find.text('hôte'), findsOneWidget);
  });

  testWidgets('réglages avancés intégrés', (t) async {
    final api = apiFor((req) async => ok({'id': p, 'version': 8}));
    final dirty = <bool>[];
    String? savedId;
    await pumpHosted(
      t,
      CatalogAdvancedDialog(
        api: api,
        product: {
          'id': p,
          'version': 7,
          'name': 'Produit',
          'status': 'DRAFT',
          'tags': [],
          'modifierGroups': [],
          'metadata': {'portion': 'Une portion'},
        },
        embedded: true,
        onSaved: (id) => savedId = id,
        onDirtyChanged: dirty.add,
      ),
    );
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Fermer'), findsNothing);
    await enter(t, 'Portion réellement servie', 'Autre portion');
    await t.pump();
    expect(dirty, [true]);
    await enter(t, 'Motif de la modification', 'Fiche contrôlée');
    await press(t, 'Enregistrer');
    expect(savedId, p);
    expect(dirty, [true, false]);
    expect(find.text('hôte'), findsOneWidget);
  });

  testWidgets('bilan de préparation intégré : Corriger appelle onCorrect', (
    t,
  ) async {
    final api =
        AdminApiClient(
            baseUrl: 'http://localhost/api/v1',
            client: MockClient((r) async => http.Response('{}', 500)),
          )
          ..accessToken = 'test'
          ..permissions = {'catalog.read', 'catalog.write'};
    api.kitchenScope.configure([
      const AdminDashboardKitchen(id: 'k', name: 'K'),
    ], role: 'ADMIN');
    String? corrected;
    await pumpHosted(
      t,
      CatalogPreparationDetail(
        api: api,
        row: {
          'id': 'dish',
          'kitchenId': 'k',
          'name': 'Plat',
          'version': 1,
          'current': {'status': 'DRAFT', 'stockQuantity': 0},
          'proposal': {},
          'blockers': [],
          'kitchen': {},
          'zones': [],
        },
        embedded: true,
        onCorrect: (target) => corrected = target,
      ),
    );
    expect(find.byType(AppBar), findsNothing);
    await t.ensureVisible(find.text('Configurer le menu et les options'));
    await t.tap(find.text('Configurer le menu et les options'));
    await t.pumpAndSettle();
    expect(corrected, 'configuration');
    expect(find.text('hôte'), findsOneWidget);
  });

  final three = [
    grp('g1', 'Boisson', 'single', 1, 1),
    grp('g2', 'Sauces', 'multiple', 1, 3),
    grp('g3', 'Suppléments', 'multiple', 0, 2),
  ];

  testWidgets('Ajouter un groupe est au-dessus du premier groupe', (t) async {
    await pumpGroups(t, three);
    expect(
      t.getTopLeft(find.text('Ajouter un groupe')).dy,
      lessThan(t.getTopLeft(find.byType(GroupCard).first).dy),
    );
  });

  testWidgets('le sommaire liste les groupes et mène au groupe', (t) async {
    await pumpGroups(t, three);
    expect(
      find.text('Boisson · 1 choix · obligatoire · 2 option(s)'),
      findsOneWidget,
    );
    expect(
      find.text('Sauces · 1 à 3 · obligatoire · 2 option(s)'),
      findsOneWidget,
    );
    await t.tap(find.text("Suppléments · jusqu'à 2 · 2 option(s)"));
    await t.pumpAndSettle();
    final card = t.getRect(find.byType(GroupCard).last);
    expect(card.top, greaterThanOrEqualTo(0));
    expect(card.top, lessThan(1000));
  });

  testWidgets('un seul groupe : pas de sommaire', (t) async {
    await pumpGroups(t, [three.first]);
    expect(find.textContaining('1 choix · obligatoire'), findsNothing);
  });

  testWidgets('un nouveau groupe est inséré en tête', (t) async {
    await pumpGroups(t, three);
    await t.tap(find.text('Ajouter un groupe'));
    await t.pumpAndSettle();
    final cards = t.widgetList<GroupCard>(find.byType(GroupCard)).toList();
    expect(cards, hasLength(4));
    expect(cards.first.group['title'], 'Nouveau groupe');
  });

  dishSheetTests();
  entryPointTests();
}

const copyId = '66666666-6666-4666-8666-666666666666';

Map<String, dynamic> dish({
  String id = p,
  String name = 'Repas',
  String status = 'DRAFT',
  int version = 4,
}) => {
  'id': id,
  'kitchenId': a,
  'name': name,
  'slug': 'repas',
  'description': 'Description',
  'status': status,
  'basePriceMinor': 2000,
  'prepMinutes': 15,
  'available': false,
  'version': version,
  'allergens': [],
  'tags': [],
  'variants': [],
  'modifierGroups': [],
  'metadata': {},
};

Map<String, dynamic> prepRow(String id) => {
  'id': id,
  'kitchenId': a,
  'name': 'Repas',
  'version': 4,
  'current': {'status': 'DRAFT', 'stockQuantity': 0},
  'proposal': {},
  'blockers': [],
  'kitchen': {},
  'zones': [],
};

/// Faux serveur : les lectures du plat, du bilan et de l'historique sont
/// servies depuis [dishes] ; les écritures passent par [write].
AdminApiClient dishApi(
  Map<String, Map<String, dynamic>> dishes, {
  Future<http.Response> Function(http.Request)? write,
}) {
  final api = apiFor(
    withEmptyAllergenReference((req) async {
      final path = req.url.path.replaceFirst('/api/v1', '');
      final m = RegExp(r'^/admin/catalog/products/([^/]+)(/\w+)?$')
          .firstMatch(path);
      if (req.method == 'GET' && m != null) {
        final id = m.group(1)!;
        return switch (m.group(2)) {
          null => ok(dishes[id]),
          '/preparation' => ok(prepRow(id)),
          '/history' => ok({'items': [], 'total': 0, 'hasMore': false}),
          _ => http.Response('{}', 404),
        };
      }
      return write == null ? http.Response('{}', 500) : write(req);
    }),
  );
  return api..permissions = {...?api.permissions, 'catalog.availability'};
}

Future<bool?> Function() openSheet(
  WidgetTester t,
  AdminApiClient api, {
  String? productId = p,
  DishTab initialTab = DishTab.infos,
  Size size = const Size(1280, 1000),
}) {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  bool? result;
  return () async {
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => result = await showDishSheet(
                context,
                api: api,
                productId: productId,
                initialTab: initialTab,
                kitchenId: a,
              ),
              child: const Text('Ouvrir'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Ouvrir'));
    await t.pumpAndSettle();
    return result;
  };
}

Future<void> tab(WidgetTester t, String label) async {
  await t.tap(find.text(label).first);
  await t.pumpAndSettle();
}

Future<void> fillCreation(WidgetTester t) async {
  await enter(t, 'Nom de l’article', 'Nouveau plat');
  await enter(t, 'Prix XOF', '2500');
  await enter(t, 'Préparation (minutes)', '25');
  await enter(t, 'Motif obligatoire', 'Création contrôlée');
}

void dishSheetTests() {
  testWidgets('création : onglets grisés puis bascule sur Options', (t) async {
    final api = dishApi(
      {p: dish()},
      write: (req) async => req.method == 'POST'
          ? ok({'id': p, 'version': 1})
          : http.Response('{}', 500),
    );
    await openSheet(t, api, productId: null)();
    expect(find.text('Enregistre d\'abord les infos du plat'), findsOneWidget);
    await tab(t, 'Options');
    expect(find.byType(ConfigurationEditor), findsNothing);
    expect(input('Nom de l’article'), findsOneWidget);
    await fillCreation(t);
    await press(t, 'Enregistrer');
    expect(find.byType(ConfigurationEditor), findsOneWidget);
    expect(find.text('Enregistre d\'abord les infos du plat'), findsNothing);
  });

  testWidgets('création refusée : onglets toujours grisés', (t) async {
    final api = dishApi(
      {},
      write: (req) async => http.Response(
        jsonEncode({
          'error': {'code': 'CONFLICT', 'message': 'Nom déjà utilisé.'},
        }),
        409,
      ),
    );
    await openSheet(t, api, productId: null)();
    await fillCreation(t);
    await press(t, 'Enregistrer');
    expect(find.text('Enregistre d\'abord les infos du plat'), findsOneWidget);
    await tab(t, 'Options');
    expect(find.byType(ConfigurationEditor), findsNothing);
  });

  testWidgets('modifs non enregistrées : Rester garde la saisie', (t) async {
    final api = dishApi({p: dish()});
    await openSheet(t, api)();
    await enter(t, 'Prix XOF', '2600');
    await t.pumpAndSettle();
    await tab(t, 'Options');
    expect(find.text('Modifications non enregistrées'), findsOneWidget);
    await t.tap(find.text('Rester'));
    await t.pumpAndSettle();
    expect(find.byType(ConfigurationEditor), findsNothing);
    expect(find.text('2600'), findsOneWidget);
    await t.tap(find.byTooltip('Fermer'));
    await t.pumpAndSettle();
    expect(find.text('Modifications non enregistrées'), findsOneWidget);
    await t.tap(find.text('Quitter sans enregistrer'));
    await t.pumpAndSettle();
    expect(find.byType(DishSheet), findsNothing);
  });

  testWidgets(
    'Options puis Infos : la seconde écriture porte la nouvelle version',
    (t) async {
      final dishes = {p: dish(version: 4)};
      Map<String, dynamic>? put;
      final api = dishApi(
        dishes,
        write: (req) async {
          if (req.method == 'PATCH') {
            dishes[p] = dish(version: 5);
            return ok({'id': p, 'version': 5});
          }
          put = jsonDecode(req.body) as Map<String, dynamic>;
          return ok({'id': p, 'version': 6});
        },
      );
      final close = openSheet(t, api, initialTab: DishTab.options);
      await close();
      await t.enterText(
        find.widgetWithText(TextFormField, 'Motif de modification obligatoire'),
        'Options revues',
      );
      await press(t, 'Enregistrer');
      await tab(t, 'Infos');
      await enter(t, 'Prix XOF', '2600');
      await enter(t, 'Motif obligatoire', 'Prix revu');
      await press(t, 'Enregistrer');
      expect(put?['expectedVersion'], 5);
    },
  );

  testWidgets('plat archivé : lecture seule, Dupliquer ouvre la copie', (
    t,
  ) async {
    final dishes = {
      p: dish(status: 'ARCHIVED'),
      copyId: dish(id: copyId, name: 'Repas (copie)'),
    };
    String? duplicated;
    final api = dishApi(
      dishes,
      write: (req) async {
        duplicated = req.url.path;
        expect(req.headers['Idempotency-Key'], isNotEmpty);
        return ok(dishes[copyId]);
      },
    );
    await openSheet(t, api)();
    expect(find.text('Archivé'), findsOneWidget);
    expect(find.text('Enregistrer'), findsNothing);
    expect(find.text('Archiver'), findsNothing);
    await tab(t, 'Options');
    expect(find.text('Enregistrer'), findsNothing);
    await tab(t, 'Publication');
    expect(find.text('Enregistrer'), findsNothing);
    await tab(t, 'Historique');
    expect(find.text('Aucun élément dans ce dossier.'), findsOneWidget);
    await t.tap(find.text('Dupliquer'));
    await t.pumpAndSettle();
    expect(duplicated, endsWith('/admin/catalog/products/$p/duplicate'));
    expect(find.text('Repas (copie)'), findsWidgets);
    expect(find.text('Brouillon'), findsOneWidget);
    expect(find.text('Copie créée en brouillon'), findsOneWidget);
    expect(find.byType(DishSheet), findsOneWidget);
  });

  testWidgets('modifs non enregistrées : Dupliquer demande confirmation', (
    t,
  ) async {
    var writes = 0;
    final api = dishApi(
      {p: dish()},
      write: (req) async {
        writes++;
        return http.Response('{}', 500);
      },
    );
    await openSheet(t, api)();
    await enter(t, 'Prix XOF', '2600');
    await t.pumpAndSettle();
    await t.tap(find.text('Dupliquer'));
    await t.pumpAndSettle();
    expect(find.text('Modifications non enregistrées'), findsOneWidget);
    await t.tap(find.text('Rester'));
    await t.pumpAndSettle();
    expect(writes, 0);
    expect(find.text('2600'), findsOneWidget);
    await t.tap(find.text('Disponible'));
    await t.pumpAndSettle();
    expect(find.text('Modifications non enregistrées'), findsOneWidget);
    await t.tap(find.text('Rester'));
    await t.pumpAndSettle();
    expect(writes, 0);
    expect(find.text('2600'), findsOneWidget);
  });

  testWidgets('proposer dans une autre cuisine : brouillon lié annoncé', (
    t,
  ) async {
    http.Request? sent;
    final api = dishApi(
      {p: dish()},
      write: (req) async {
        sent = req;
        return ok({...dish(id: copyId), 'kitchenId': b});
      },
    );
    await openSheet(t, api, size: const Size(600, 900))();
    expect(t.takeException(), isNull);
    await t.tap(find.text('Proposer dans une autre cuisine'));
    await t.pumpAndSettle();
    // Sans cuisine ni motif, rien ne part.
    await t.tap(find.text('Créer le brouillon'));
    await t.pumpAndSettle();
    expect(sent, isNull);
    await t.tap(find.byType(DropdownButtonFormField<String>).last);
    await t.pumpAndSettle();
    await t.tap(find.text('B').last);
    await t.pumpAndSettle();
    await t.enterText(
      find.widgetWithText(TextFormField, 'Motif obligatoire').last,
      'Ouverture à Cocody',
    );
    await t.tap(find.text('Créer le brouillon'));
    await t.pumpAndSettle();
    expect(
      sent!.url.path,
      endsWith('/admin/catalog/products/$p/offer-in-kitchen'),
    );
    expect(sent!.headers['Idempotency-Key'], isNotEmpty);
    expect(jsonDecode(sent!.body), {
      'targetKitchenId': b,
      'reason': 'Ouverture à Cocody',
    });
    // La fiche reste celle de la cuisine affichée.
    expect(find.byType(DishSheet), findsOneWidget);
    expect(find.textContaining('Brouillon créé dans B'), findsOneWidget);
  });

  testWidgets('proposer dans une autre cuisine : refus du serveur affiché', (
    t,
  ) async {
    final api = dishApi(
      {p: dish()},
      write: (req) async => http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'error': {
              'code': 'CONFLICT',
              'message': 'Cette cuisine propose déjà ce plat.',
            },
          }),
        ),
        409,
      ),
    );
    await openSheet(t, api)();
    await t.tap(find.text('Proposer dans une autre cuisine'));
    await t.pumpAndSettle();
    await t.tap(find.byType(DropdownButtonFormField<String>).last);
    await t.pumpAndSettle();
    await t.tap(find.text('B').last);
    await t.pumpAndSettle();
    await t.enterText(
      find.widgetWithText(TextFormField, 'Motif obligatoire').last,
      'Encore',
    );
    await t.tap(find.text('Créer le brouillon'));
    await t.pumpAndSettle();
    expect(find.text('Cette cuisine propose déjà ce plat.'), findsOneWidget);
  });

  testWidgets('plat archivé : pas d’autre cuisine', (t) async {
    await openSheet(t, dishApi({p: dish(status: 'ARCHIVED')}))();
    expect(find.text('Dupliquer'), findsOneWidget);
    expect(find.text('Proposer dans une autre cuisine'), findsNothing);
  });

  testWidgets('une seule cuisine : pas d’autre cuisine', (t) async {
    final api = dishApi({p: dish()});
    api.kitchenScope
      ..configure(const [
        AdminDashboardKitchen(id: a, name: 'A'),
      ], role: 'ADMIN')
      ..select(a);
    await openSheet(t, api)();
    expect(find.text('Dupliquer'), findsOneWidget);
    expect(find.text('Proposer dans une autre cuisine'), findsNothing);
  });

  testWidgets('vue globale : ni Dupliquer ni Archiver', (t) async {
    final api = dishApi({p: dish()});
    api.kitchenScope.select(null);
    await openSheet(t, api)();
    expect(find.text('Repas'), findsWidgets);
    expect(find.text('Dupliquer'), findsNothing);
    expect(find.text('Archiver'), findsNothing);
    expect(find.text('Enregistrer'), findsNothing);
  });

  testWidgets('écran étroit : plein écran sans débordement', (t) async {
    final api = dishApi({p: dish()});
    await openSheet(t, api, size: const Size(600, 900))();
    expect(t.takeException(), isNull);
    expect(t.getSize(find.byType(Dialog)).width, 600);
    for (final label in ['Options', 'Publication', 'Historique']) {
      await tab(t, label);
      expect(t.takeException(), isNull);
    }
    expect(find.text('Aucun élément dans ce dossier.'), findsOneWidget);
  });

  testWidgets('Corriger « configuration » ouvre l’onglet Options', (t) async {
    final api = dishApi({p: dish()});
    await openSheet(t, api, initialTab: DishTab.publication)();
    expect(find.byType(CatalogPreparationDetail), findsOneWidget);
    await t.ensureVisible(find.text('Configurer le menu et les options'));
    await t.tap(find.text('Configurer le menu et les options'));
    await t.pumpAndSettle();
    expect(find.byType(ConfigurationEditor), findsOneWidget);
  });
}

/// Faux serveur du catalogue : liste d'un plat, catégories vides, lecture
/// du plat pour la fiche.
AdminApiClient listApi() {
  late final AdminApiClient api;
  api = dishApi(
    {p: dish()},
    write: (req) async {
      final path = req.url.path;
      if (req.method == 'GET' && path.endsWith('/admin/catalog/products')) {
        return ok({
          'items': [dish()],
          'total': 1,
          'page': 1,
          'limit': 25,
          'hasMore': false,
        });
      }
      if (req.method == 'GET' && path.endsWith('/categories')) {
        return ok({'items': [], 'total': 0});
      }
      return http.Response('{}', 500);
    },
  );
  return api;
}

Future<void> pumpCatalog(WidgetTester t, AdminApiClient api, String? k) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(1400, 1000);
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: RemoteCatalogPage(api: api, kitchenId: k),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void entryPointTests() {
  testWidgets('Catalogue : « Nouvel article » ouvre la fiche en création', (
    t,
  ) async {
    final api = listApi()..kitchenScope.select(a);
    await pumpCatalog(t, api, a);
    await t.tap(find.text('Nouvel article'));
    await t.pumpAndSettle();
    expect(find.byType(DishSheet), findsOneWidget);
    expect(input('Nom de l’article'), findsOneWidget);
  });

  testWidgets('Catalogue : « Nouvel article » grisé en vue toutes cuisines', (
    t,
  ) async {
    final api = listApi()..kitchenScope.select(null);
    await pumpCatalog(t, api, null);
    final button = find.ancestor(
      of: find.text('Nouvel article'),
      matching: find.bySubtype<ButtonStyleButton>(),
    );
    expect(t.widget<ButtonStyleButton>(button).onPressed, isNull);
    // Même avec un identifiant de cuisine périmé, la vue globale bloque.
    await pumpCatalog(t, api, a);
    expect(t.widget<ButtonStyleButton>(button).onPressed, isNull);
  });

  testWidgets('Catalogue : clic sur une ligne ouvre la fiche sur Infos', (
    t,
  ) async {
    final api = listApi()..kitchenScope.select(a);
    await pumpCatalog(t, api, a);
    await t.tap(find.text('Repas'));
    await t.pumpAndSettle();
    expect(find.byType(DishSheet), findsOneWidget);
    expect(input('Nom de l’article'), findsOneWidget);
  });

  Future<void> menu(WidgetTester t, String entry) async {
    await t.tap(find.byTooltip('Actions de l’article'));
    await t.pumpAndSettle();
    await t.tap(find.text(entry));
    await t.pumpAndSettle();
  }

  testWidgets('Catalogue : « Personnaliser les options » ouvre Options', (
    t,
  ) async {
    final api = listApi()..kitchenScope.select(a);
    await pumpCatalog(t, api, a);
    await menu(t, 'Personnaliser les options');
    expect(find.byType(ConfigurationEditor), findsOneWidget);
  });

  testWidgets('Catalogue : Réglages et Ruptures ouvrent Publication', (
    t,
  ) async {
    final api = listApi()..kitchenScope.select(a);
    await pumpCatalog(t, api, a);
    await menu(t, 'Réglages, publication et historique');
    expect(find.byType(CatalogPreparationDetail), findsOneWidget);
  });

  testWidgets('Food Builder : Configurer ouvre la fiche sur Options', (
    t,
  ) async {
    final api = listApi()..kitchenScope.select(a);
    await pumpHosted(t, CatalogConfigurationPage(api: api));
    await t.tap(find.text('Configurer / vérifier le prix'));
    await t.pumpAndSettle();
    expect(find.byType(DishSheet), findsOneWidget);
    expect(find.byType(ConfigurationEditor), findsOneWidget);
  });

  testWidgets('changer de cuisine ferme la fiche, même sous une boîte', (
    t,
  ) async {
    final api = listApi()..kitchenScope.select(a);
    await pumpCatalog(t, api, a);
    await t.tap(find.text('Nouvel article'));
    await t.pumpAndSettle();
    expect(find.byType(DishSheet), findsOneWidget);
    api.kitchenScope.select(b);
    await t.pumpAndSettle();
    expect(find.byType(DishSheet), findsNothing);

    await t.tap(find.text('Repas'));
    await t.pumpAndSettle();
    await enter(t, 'Prix XOF', '2600');
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Fermer'));
    await t.pumpAndSettle();
    expect(find.text('Modifications non enregistrées'), findsOneWidget);
    api.kitchenScope.select(a);
    await t.pumpAndSettle();
    expect(find.text('Modifications non enregistrées'), findsNothing);
    expect(find.byType(DishSheet), findsNothing);
  });

  for (final size in const [Size(1280, 1000), Size(600, 900)]) {
    testWidgets('« Plat enregistré » visible dans la fiche (${size.width})', (
      t,
    ) async {
      // L'onglet Infos n'a pas de Scaffold propre : rien ne masque le défaut.
      final api = dishApi({
        p: dish(),
      }, write: (req) async => ok({'id': p, 'version': 5}));
      await openSheet(t, api, size: size)();
      await enter(t, 'Prix XOF', '2600');
      await enter(t, 'Motif obligatoire', 'Prix revu');
      await press(t, 'Enregistrer');
      expect(inSheet('Plat enregistré').hitTestable(), findsOneWidget);
    });

    testWidgets(
      '« Copie créée en brouillon » visible dans la copie (${size.width})',
      (t) async {
        final dishes = {
          p: dish(),
          copyId: dish(id: copyId, name: 'Repas (copie)'),
        };
        final api = dishApi(dishes, write: (req) async => ok(dishes[copyId]));
        await openSheet(t, api, size: size)();
        await t.tap(find.text('Dupliquer'));
        await t.pumpAndSettle();
        expect(inSheet('Repas (copie)'), findsWidgets);
        expect(find.text('Copie créée en brouillon'), findsOneWidget);
        expect(
          inSheet('Copie créée en brouillon').hitTestable(),
          findsOneWidget,
        );
      },
    );
  }

  testWidgets('plat illisible : Réessayer recharge la fiche', (t) async {
    final dishes = <String, Map<String, dynamic>>{};
    await openSheet(t, dishApi(dishes))();
    expect(find.text('Plat illisible. Réessayez.'), findsOneWidget);
    dishes[p] = dish();
    await press(t, 'Réessayer');
    expect(find.text('Réessayer'), findsNothing);
    expect(input('Nom de l’article'), findsOneWidget);
    expect(find.text('Brouillon'), findsOneWidget);
  });

  testWidgets('création puis relecture échouée : Réessayer ne recrée pas', (
    t,
  ) async {
    final dishes = <String, Map<String, dynamic>>{};
    var posts = 0;
    final api = dishApi(
      dishes,
      write: (req) async {
        posts++;
        return ok({'id': p, 'version': 1});
      },
    );
    await openSheet(t, api, productId: null)();
    await fillCreation(t);
    await press(t, 'Enregistrer');
    expect(posts, 1);
    expect(find.text('Réessayer'), findsOneWidget);
    expect(input('Nom de l’article'), findsNothing);
    dishes[p] = dish();
    await press(t, 'Réessayer');
    expect(posts, 1);
    expect(find.text('Brouillon'), findsOneWidget);
    expect(find.text('Réessayer'), findsNothing);
  });
}

Finder inSheet(String text) =>
    find.descendant(of: find.byType(DishSheet), matching: find.text(text));
