import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/orders/brands_dialog.dart';
import 'package:miadounou_admin/features/orders/catalog_editor.dart';

const kitchen = '11111111-1111-4111-8111-111111111111';
const express = '22222222-2222-4222-8222-222222222222';
const douceurs = '33333333-3333-4333-8333-333333333333';
const dish = '44444444-4444-4444-8444-444444444444';

http.Response reply(dynamic data, {int status = 200}) => http.Response(
  jsonEncode(
    status < 400
        ? {'data': data}
        : {
            'error': {'code': 'TEST', 'message': 'Cette marque existe déjà.'},
          },
  ),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Map<String, dynamic> brand(String id, String name, int count) => {
  'id': id,
  'name': name,
  'slug': name.toLowerCase(),
  'productCount': count,
};

/// Faux serveur des marques : la liste suit les écritures, chaque appel est noté.
class Server {
  final brands = [
    brand(douceurs, 'Douceurs de Mia', 4),
    brand(express, 'Miadounou Express', 1),
  ];
  final calls = <String>[];
  final bodies = <Map<String, dynamic>>[];
  int failWrites = 0;

  Future<http.Response> handle(http.Request request) async {
    final path = request.url.path.replaceFirst('/api/v1', '');
    calls.add('${request.method} $path');
    if (request.method == 'GET') return reply({'items': brands});
    if (failWrites > 0) return reply(null, status: failWrites);
    final id = path.split('/').last;
    if (request.method == 'DELETE') {
      brands.removeWhere((b) => b['id'] == id);
      return reply({'id': id, 'deleted': true, 'productCount': 4});
    }
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    bodies.add(body);
    if (request.method == 'POST') {
      brands.add(
        brand('55555555-5555-4555-8555-555555555555', '${body['name']}', 0),
      );
    } else {
      brands.firstWhere((b) => b['id'] == id)['name'] = body['name'];
    }
    return reply(brands.last);
  }
}

AdminApiClient apiFor(Future<http.Response> Function(http.Request) handler) =>
    AdminApiClient(
        baseUrl: 'https://api.example.test/api/v1',
        client: MockClient(handler),
      )
      ..accessToken = 'token'
      ..permissions = {'catalog.read', 'catalog.write'}
      ..kitchenScope.configure(const [
        AdminDashboardKitchen(id: kitchen, name: 'Cotonou'),
      ], role: 'ADMIN');

Future<List<BrandChoice?>> open(
  WidgetTester tester,
  AdminApiClient api, {
  String? selectedId,
}) async {
  tester.view.physicalSize = const Size(1200, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final results = <BrandChoice?>[];
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => results.add(
              await showDialog<BrandChoice>(
                context: context,
                builder: (_) => BrandsDialog(api: api, selectedId: selectedId),
              ),
            ),
            child: const Text('ouvrir'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('ouvrir'));
  await tester.pumpAndSettle();
  return results;
}

Future<void> press(WidgetTester tester, String label) async {
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('la fenêtre liste les marques et rend celle qu’on choisit', (
    tester,
  ) async {
    final server = Server();
    final results = await open(
      tester,
      apiFor(server.handle),
      selectedId: express,
    );
    expect(server.calls, ['GET /admin/catalog/brands']);
    expect(find.text('Douceurs de Mia'), findsOneWidget);
    expect(find.text('4 articles'), findsOneWidget);
    expect(find.text('1 article'), findsOneWidget);
    expect(find.text('Aucune'), findsOneWidget);
    await press(tester, 'Douceurs de Mia');
    await press(tester, 'Valider');
    expect(results, [(id: douceurs, name: 'Douceurs de Mia')]);
  });

  testWidgets('« Aucune » retire la marque, « Annuler » ne change rien', (
    tester,
  ) async {
    final server = Server();
    final api = apiFor(server.handle);
    var results = await open(tester, api, selectedId: express);
    await press(tester, 'Aucune');
    await press(tester, 'Valider');
    expect(results, [(id: null, name: null)]);
    results = await open(tester, api, selectedId: express);
    await press(tester, 'Douceurs de Mia');
    await press(tester, 'Annuler');
    expect(results, [null]);
  });

  testWidgets('ajouter une marque l’envoie au serveur et recharge la liste', (
    tester,
  ) async {
    final server = Server();
    await open(tester, apiFor(server.handle));
    FilledButton add() =>
        tester.widget(find.widgetWithText(FilledButton, 'Ajouter'));
    expect(add().onPressed, isNull, reason: 'nom vide');
    await tester.enterText(find.byType(TextField), '  Pains du matin ');
    await tester.pump();
    await press(tester, 'Ajouter');
    expect(server.bodies, [
      {'name': 'Pains du matin'},
    ]);
    expect(server.calls, [
      'GET /admin/catalog/brands',
      'POST /admin/catalog/brands',
      'GET /admin/catalog/brands',
    ]);
    expect(find.text('Pains du matin'), findsOneWidget);
    expect(find.text('Aucun article'), findsOneWidget);
    // Le champ est vidé pour la marque suivante.
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '',
    );
  });

  testWidgets('renommer une marque', (tester) async {
    final server = Server();
    await open(tester, apiFor(server.handle));
    await tester.tap(find.byTooltip('Renommer Douceurs de Mia'));
    await tester.pumpAndSettle();
    final field = find.widgetWithText(TextField, 'Nouveau nom');
    expect(tester.widget<TextField>(field).controller!.text, 'Douceurs de Mia');
    await tester.enterText(field, 'Douceurs');
    await press(tester, 'Renommer');
    expect(server.calls[1], 'PUT /admin/catalog/brands/$douceurs');
    expect(server.bodies, [
      {'name': 'Douceurs'},
    ]);
    expect(find.text('Douceurs'), findsOneWidget);
  });

  testWidgets(
    'supprimer demande confirmation et dit ce que deviennent les articles',
    (tester) async {
      final server = Server();
      final results = await open(
        tester,
        apiFor(server.handle),
        selectedId: douceurs,
      );
      await tester.tap(find.byTooltip('Supprimer Douceurs de Mia'));
      await tester.pumpAndSettle();
      expect(
        find.text('Ses 4 articles resteront au catalogue, sans marque.'),
        findsOneWidget,
      );
      await press(tester, 'Garder');
      expect(server.calls, ['GET /admin/catalog/brands']);

      await tester.tap(find.byTooltip('Supprimer Douceurs de Mia'));
      await tester.pumpAndSettle();
      await press(tester, 'Supprimer');
      expect(server.calls[1], 'DELETE /admin/catalog/brands/$douceurs');
      expect(find.text('Douceurs de Mia'), findsNothing);
      // La marque de l'article n'existe plus : même en annulant, la fiche doit le savoir.
      await press(tester, 'Annuler');
      expect(results, [(id: null, name: null)]);
    },
  );

  testWidgets('le refus du serveur s’affiche et le nom saisi reste', (
    tester,
  ) async {
    final server = Server()..failWrites = 409;
    await open(tester, apiFor(server.handle));
    await tester.enterText(find.byType(TextField), 'Miadounou Express');
    await tester.pump();
    await press(tester, 'Ajouter');
    expect(find.text('Cette marque existe déjà.'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Miadounou Express',
    );
  });

  testWidgets('un serveur plus ancien l’explique', (tester) async {
    await open(tester, apiFor((_) async => reply(null, status: 404)));
    expect(
      find.text('Le serveur ne propose pas encore les marques.'),
      findsOneWidget,
    );
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Valider'), findsNothing);
  });

  testWidgets('sans droit d’écriture, on choisit sans gérer', (tester) async {
    final server = Server();
    await open(tester, apiFor(server.handle)..permissions = {'catalog.read'});
    expect(find.text('Douceurs de Mia'), findsOneWidget);
    expect(find.byTooltip('Renommer Douceurs de Mia'), findsNothing);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('le personnel non administrateur choisit sans gérer', (
    tester,
  ) async {
    // Le serveur réserve l'écriture des marques au rôle ADMIN, même avec le droit catalogue.
    final server = Server();
    final api = apiFor(server.handle)
      ..kitchenScope.configure(const [
        AdminDashboardKitchen(id: kitchen, name: 'Cotonou'),
      ], role: 'STAFF');
    await open(tester, api);
    expect(find.text('Douceurs de Mia'), findsOneWidget);
    expect(find.byTooltip('Supprimer Douceurs de Mia'), findsNothing);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets(
    'renommer la marque de l’article puis annuler rend le nouveau nom',
    (tester) async {
      final server = Server();
      final results = await open(
        tester,
        apiFor(server.handle),
        selectedId: douceurs,
      );
      await tester.tap(find.byTooltip('Renommer Douceurs de Mia'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Nouveau nom'),
        'Douceurs',
      );
      await press(tester, 'Renommer');
      await press(tester, 'Annuler');
      expect(results, [(id: douceurs, name: 'Douceurs')]);
    },
  );

  test('un article lit sa marque', () {
    final product = AdminProductRecord.fromJson({
      'id': dish,
      'kitchenId': kitchen,
      'name': 'Tarte',
      'brandId': douceurs,
      'brand': {'id': douceurs, 'name': 'Douceurs de Mia'},
    });
    expect((product.brandId, product.brandName), (douceurs, 'Douceurs de Mia'));
    final bare = AdminProductRecord.fromJson({
      'id': dish,
      'kitchenId': kitchen,
    });
    expect((bare.brandId, bare.brandName), (null, null));
  });

  group('fiche article', () {
    final product = AdminProductRecord.fromJson({
      'id': dish,
      'kitchenId': kitchen,
      'name': 'Tarte',
      'slug': 'tarte',
      'description': 'Aux pommes',
      'status': 'ACTIVE',
      'basePriceMinor': 2000,
      'version': 3,
      'brandId': express,
      'brand': {'id': express, 'name': 'Miadounou Express'},
      'variants': [],
      'modifierGroups': [],
    });

    Future<List<Map<String, dynamic>>> edit(
      WidgetTester tester,
      Server server,
    ) async {
      tester.view.physicalSize = const Size(1400, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final saved = <Map<String, dynamic>>[];
      final api = apiFor((request) async {
        if (request.url.path.contains('/catalog/brands')) {
          return server.handle(request);
        }
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        saved.add(body);
        return reply({...body, 'id': dish, 'version': 4});
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<bool>(
                  context: context,
                  builder: (_) => CatalogEditorDialog(
                    api: api,
                    kind: CatalogEditorKind.product,
                    kitchenId: kitchen,
                    product: product,
                  ),
                ),
                child: const Text('ouvrir'),
              ),
            ),
          ),
        ),
      );
      await press(tester, 'ouvrir');
      return saved;
    }

    Future<void> save(WidgetTester tester) async {
      final reason = find.widgetWithText(TextFormField, 'Motif obligatoire');
      await tester.ensureVisible(reason);
      await tester.enterText(reason, 'Mise à jour contrôlée');
      await tester.ensureVisible(find.text('Enregistrer'));
      await press(tester, 'Enregistrer');
    }

    testWidgets('la marque actuelle est affichée, sans appel au serveur', (
      tester,
    ) async {
      final server = Server();
      final saved = await edit(tester, server);
      expect(find.text('Marque : Miadounou Express'), findsOneWidget);
      expect(server.calls, isEmpty);
      // Marque non touchée : rien n'est envoyé, un serveur ancien n'y voit aucune différence.
      await save(tester);
      expect(saved.single.containsKey('brandId'), false);
    });

    testWidgets('la marque choisie part avec l’enregistrement', (tester) async {
      final server = Server();
      final saved = await edit(tester, server);
      await tester.ensureVisible(find.text('Choisir une marque'));
      await press(tester, 'Choisir une marque');
      await press(tester, 'Douceurs de Mia');
      await press(tester, 'Valider');
      expect(find.text('Marque : Douceurs de Mia'), findsOneWidget);
      await save(tester);
      expect(saved.single['brandId'], douceurs);
    });

    testWidgets('retirer la marque envoie une valeur vide explicite', (
      tester,
    ) async {
      final server = Server();
      final saved = await edit(tester, server);
      await tester.ensureVisible(find.text('Choisir une marque'));
      await press(tester, 'Choisir une marque');
      await press(tester, 'Aucune');
      await press(tester, 'Valider');
      expect(find.text('Marque : Aucune'), findsOneWidget);
      await save(tester);
      expect(saved.single.containsKey('brandId'), true);
      expect(saved.single['brandId'], isNull);
    });

    testWidgets('revenir à la marque d’origine n’envoie rien', (tester) async {
      final server = Server();
      final saved = await edit(tester, server);
      await tester.ensureVisible(find.text('Choisir une marque'));
      await press(tester, 'Choisir une marque');
      await press(tester, 'Douceurs de Mia');
      await press(tester, 'Valider');
      await press(tester, 'Choisir une marque');
      // Un clic à côté ne ferme pas la fenêtre : une suppression ne passe pas inaperçue.
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(find.text('Valider'), findsOneWidget);
      await press(tester, 'Miadounou Express');
      await press(tester, 'Valider');
      await save(tester);
      expect(saved.single.containsKey('brandId'), false);
    });
  });
}
