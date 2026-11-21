import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/orders/catalog_advanced.dart';
import 'package:miadounou_admin/features/orders/catalog_editor.dart';
import 'package:miadounou_admin/features/orders/catalog_preparation.dart';
import 'package:miadounou_admin/features/orders/configuration/configuration_editor.dart';

import 'catalog_editor_test.dart' show apiFor, ok, enter, press, product, p, a;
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
}
