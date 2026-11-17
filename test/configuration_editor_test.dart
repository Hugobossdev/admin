import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/orders/configuration/configuration_editor.dart';
import 'package:miadounou_admin/features/orders/configuration/customer_preview.dart';
import 'package:miadounou_admin/main.dart' show adminTheme;

import 'support/allergen_reference_stub.dart';

Map<String, dynamic> option(String id, String label, {int delta = 0}) => {
  'id': id,
  'label': label,
  'priceDelta': delta,
  'available': true,
  'allergens': [],
  'incompatibleWith': [],
};

Map<String, dynamic> burger() => {
  'id': 'burger',
  'kitchenId': 'a',
  'name': 'Burger',
  'version': 3,
  'basePriceMinor': 3000,
  'prepMinutes': 15,
  'variants': [],
  'allergens': [],
  'removableIngredients': [
    {'id': 'tomato', 'label': 'Tomate'},
  ],
  'modifierGroups': [
    {
      'id': 'meat',
      'title': 'Viande',
      'selection': 'single',
      'step': 1,
      'min': 0,
      'max': 1,
      'options': [
        option('beef', 'Bœuf', delta: 500),
        option('chicken', 'Poulet'),
      ],
    },
    {
      'id': 'cooking',
      'title': 'Cuisson',
      'selection': 'single',
      'step': 1,
      'min': 0,
      'max': 1,
      'visibleWhen': ['beef'],
      'options': [option('rare', 'Saignant'), option('medium', 'À point')],
    },
    {
      'id': 'extras',
      'title': 'Extras',
      'selection': 'multiple',
      'step': 2,
      'min': 0,
      'max': 3,
      'options': [
        {...option('more', 'Viande en plus', delta: 1000), 'maxQuantity': 3},
        option('cheese', 'Fromage', delta: 300),
      ],
    },
  ],
};

/// Monte l'éditeur et renvoie les requêtes reçues (référentiel exclu).
Future<List<http.Request>> open(
  WidgetTester t, {
  double width = 1280,
  Future<http.Response> Function(http.Request)? reply,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(width, 1000);
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final requests = <http.Request>[];
  final api =
      AdminApiClient(
          baseUrl: 'http://localhost/api/v1',
          client: MockClient(
            withEmptyAllergenReference((r) async {
              requests.add(r);
              if (reply != null) return reply(r);
              return http.Response(
                jsonEncode({
                  'data': {'unitPrice': 5500},
                }),
                200,
                headers: {'content-type': 'application/json'},
              );
            }),
          ),
        )
        ..accessToken = 'fixture'
        ..permissions = {'catalog.read', 'catalog.write'};
  api.kitchenScope.configure([
    const AdminDashboardKitchen(id: 'a', name: 'A'),
  ], role: 'ADMIN');
  await t.pumpWidget(
    MaterialApp(
      theme: adminTheme(),
      home: Scaffold(
        body: ConfigurationEditor(
          api: api,
          product: AdminProductRecord.fromJson(burger()),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  return requests;
}

Finder inCard(String groupId, Finder matching) =>
    find.descendant(of: find.byKey(ValueKey(groupId)), matching: matching);
Finder inPreview(Finder matching) =>
    find.descendant(of: find.byType(CustomerPreview), matching: matching);

Future<void> tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Future<void> type(WidgetTester t, Finder f, String value) async {
  await t.ensureVisible(f);
  await t.enterText(f, value);
  await t.pumpAndSettle();
}

Future<Map<String, dynamic>?> save(
  WidgetTester t,
  List<http.Request> requests, {
  String reason = 'Personnalisation du burger',
}) async {
  await type(
    t,
    find.widgetWithText(TextFormField, 'Motif de modification obligatoire'),
    reason,
  );
  await tap(t, find.text('Enregistrer'));
  final patch = requests.where((r) => r.method == 'PATCH').lastOrNull;
  return patch == null ? null : jsonDecode(patch.body) as Map<String, dynamic>;
}

Map group(Map body, String id) =>
    (body['modifierGroups'] as List).firstWhere((g) => g['id'] == id) as Map;

void main() {
  testWidgets('la règle en langage simple modifie min et max du brouillon', (
    t,
  ) async {
    final requests = await open(t);
    expect(inCard('extras', find.text('Le client choisit')), findsOneWidget);
    await type(
      t,
      inCard('extras', find.widgetWithText(TextFormField, 'au moins')),
      '1',
    );
    await type(
      t,
      inCard('extras', find.widgetWithText(TextFormField, 'au plus')),
      '2',
    );
    final body = await save(t, requests);
    final extras = group(body!, 'extras');
    expect(extras['min'], 1);
    expect(extras['max'], 2);
    final options = extras['options'] as List;
    expect(options.first['maxQuantity'], 3);
    // Les valeurs par défaut ne sont jamais écrites.
    expect((options.last as Map).containsKey('maxQuantity'), isFalse);
    expect(group(body, 'meat').containsKey('visibleWhen'), isFalse);
    expect(group(body, 'cooking')['visibleWhen'], ['beef']);
    expect(body['removableIngredients'], [
      {'id': 'tomato', 'label': 'Tomate'},
    ]);
    expect(body['expectedVersion'], 3);
    expect(t.takeException(), isNull);
  });

  testWidgets('« Un seul » force le maximum à 1 et la quantité à 1', (t) async {
    final requests = await open(t);
    await tap(t, inCard('extras', find.text('Plusieurs')));
    await tap(t, find.text('Un seul').last);
    expect(
      t
          .widget<TextFormField>(
            inCard('extras', find.widgetWithText(TextFormField, 'au plus')),
          )
          .initialValue,
      '1',
    );
    final body = await save(t, requests);
    final extras = group(body!, 'extras');
    expect(extras['selection'], 'single');
    expect(extras['max'], 1);
    for (final o in extras['options'] as List) {
      expect((o as Map).containsKey('maxQuantity'), isFalse);
    }
  });

  testWidgets(
    'la condition ne propose que les options des groupes inconditionnels des autres groupes ; retirer le déclencheur la nettoie',
    (t) async {
      final requests = await open(t);
      final cookingWhen = find.byKey(const ValueKey('visibleWhen:cooking'));
      Finder chip(Finder area, String label) => find.descendant(
        of: area,
        matching: find.widgetWithText(FilterChip, label),
      );
      expect(
        inCard(
          'cooking',
          find.text('Afficher seulement si le client a choisi…'),
        ),
        findsOneWidget,
      );
      expect(chip(cookingWhen, 'Viande · Bœuf'), findsOneWidget);
      expect(chip(cookingWhen, 'Extras · Fromage'), findsOneWidget);
      expect(chip(cookingWhen, 'Cuisson · Saignant'), findsNothing);
      final extrasWhen = find.byKey(const ValueKey('visibleWhen:extras'));
      expect(chip(extrasWhen, 'Viande · Poulet'), findsOneWidget);
      // Cuisson est conditionnel : ses options ne déclenchent rien (un niveau).
      expect(chip(extrasWhen, 'Cuisson · Saignant'), findsNothing);
      expect(chip(extrasWhen, 'Extras · Fromage'), findsNothing);
      // Viande déclenche Cuisson : il ne peut pas devenir conditionnel.
      expect(find.byKey(const ValueKey('visibleWhen:meat')), findsNothing);
      await tap(t, chip(extrasWhen, 'Viande · Poulet'));
      await tap(t, find.byTooltip('Retirer l’option Bœuf'));
      final body = await save(t, requests);
      expect(group(body!, 'cooking').containsKey('visibleWhen'), isFalse);
      expect(group(body, 'extras')['visibleWhen'], ['chicken']);
      expect((group(body, 'meat')['options'] as List).map((o) => o['id']), [
        'chicken',
      ]);
    },
  );

  testWidgets(
    'supprimer le dernier déclencheur signale le groupe devenu toujours affiché',
    (t) async {
      await open(t);
      const notice =
          'Le groupe « Cuisson » est maintenant toujours affiché : son option déclencheuse a été supprimée.';
      expect(find.text(notice), findsNothing);
      // Décocher un déclencheur est un choix explicite : pas d’avertissement.
      await tap(
        t,
        find.descendant(
          of: find.byKey(const ValueKey('visibleWhen:extras')),
          matching: find.widgetWithText(FilterChip, 'Viande · Poulet'),
        ),
      );
      await tap(
        t,
        find.descendant(
          of: find.byKey(const ValueKey('visibleWhen:extras')),
          matching: find.widgetWithText(FilterChip, 'Viande · Poulet'),
        ),
      );
      expect(find.textContaining('maintenant toujours affiché'), findsNothing);
      await tap(t, find.byTooltip('Retirer l’option Bœuf'));
      expect(find.text(notice), findsOneWidget);
      await tap(t, find.byTooltip('Masquer l’avertissement'));
      expect(find.text(notice), findsNothing);
    },
  );

  testWidgets(
    'ingrédients à retirer : ajouter, renommer, supprimer, doublon refusé',
    (t) async {
      final requests = await open(t);
      final fields = find.widgetWithText(TextFormField, 'Ingrédient retirable');
      expect(fields, findsOneWidget);
      await tap(t, find.text('Ajouter un ingrédient'));
      await type(t, fields.at(1), 'tomate');
      expect(find.text('Ce libellé existe déjà.'), findsOneWidget);
      expect(await save(t, requests), isNull);
      await type(t, fields.at(1), 'Oignon');
      expect(find.text('Ce libellé existe déjà.'), findsNothing);
      await type(t, fields.at(0), 'Tomate cerise');
      await tap(t, find.text('Ajouter un ingrédient'));
      await type(t, fields.at(2), 'Cornichon');
      await tap(t, find.byTooltip('Supprimer l’ingrédient Cornichon'));
      final body = await save(t, requests);
      final removable = body!['removableIngredients'] as List;
      expect(removable.map((r) => r['label']), ['Tomate cerise', 'Oignon']);
      expect(removable.first['id'], 'tomato');
      expect(
        RegExp(r'^[A-Za-z0-9_-]{1,80}$')
            .hasMatch(removable.last['id'] as String),
        isTrue,
      );
    },
  );

  testWidgets(
    'l’aperçu client suit ses propres choix : groupe conditionnel, compteur, retrait, prix',
    (t) async {
      final requests = await open(t);
      expect(find.byType(CustomerPreview), findsOneWidget);
      expect(inPreview(find.text('Cuisson')), findsNothing);
      await tap(t, inPreview(find.widgetWithText(ChoiceChip, 'Bœuf +500 F')));
      expect(inPreview(find.text('Cuisson')), findsOneWidget);
      await tap(t, inPreview(find.widgetWithText(ChoiceChip, 'Saignant')));
      await tap(t, inPreview(find.byTooltip('Ajouter Viande en plus')));
      await tap(t, inPreview(find.byTooltip('Ajouter Viande en plus')));
      expect(
        inPreview(find.text('2× Viande en plus +2 000 F')),
        findsOneWidget,
      );
      await tap(t, inPreview(find.widgetWithText(FilterChip, 'Tomate')));
      expect(inPreview(find.text('Sans Tomate')), findsOneWidget);
      expect(inPreview(find.text('Prix indicatif : 5 500 F')), findsOneWidget);
      // Désélectionner le déclencheur masque Cuisson et efface son choix.
      await tap(t, inPreview(find.widgetWithText(ChoiceChip, 'Bœuf +500 F')));
      expect(inPreview(find.text('Cuisson')), findsNothing);
      await tap(t, find.text('Vérifier le prix serveur'));
      final preview = requests.singleWhere((r) => r.method == 'POST');
      expect(preview.url.path, '/api/v1/admin/catalog/products/burger/preview');
      expect(jsonDecode(preview.body), {
        'expectedVersion': 3,
        'quantity': 1,
        'modifiers': [
          {'groupId': 'extras', 'optionId': 'more', 'quantity': 2},
        ],
        'removals': ['tomato'],
      });
      expect(find.textContaining('5500'), findsWidgets);
    },
  );

  testWidgets('motif obligatoire puis conflit 409 conservé', (t) async {
    final requests = await open(
      t,
      reply: (r) async => http.Response(
        jsonEncode({
          'error': {'code': 'CONFLICT', 'message': 'Le produit a changé.'},
        }),
        409,
        headers: {'content-type': 'application/json'},
      ),
    );
    expect(await save(t, requests, reason: 'x'), isNull);
    expect(find.text('Motif de 3 à 500 caractères requis.'), findsOneWidget);
    final body = await save(t, requests);
    expect(body?['reason'], 'Personnalisation du burger');
    expect(find.text('Le produit a changé.'), findsOneWidget);
    expect(
      find.text(
        'Fermez et rechargez la version serveur avant une nouvelle édition.',
      ),
      findsOneWidget,
    );
    final save2 = t.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Enregistrer'),
    );
    expect(save2.onPressed, isNull);
  });

  testWidgets('envoi incertain : même contenu et même clé au renvoi', (
    t,
  ) async {
    var calls = 0;
    final requests = await open(
      t,
      reply: (r) async {
        if (++calls == 1) throw http.ClientException('réponse perdue');
        return http.Response(
          jsonEncode({
            'data': {'id': 'burger'},
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      },
    );
    await save(t, requests);
    expect(find.textContaining('Résultat incertain.'), findsOneWidget);
    await tap(t, find.text('Vérifier l’envoi initial'));
    expect(requests, hasLength(2));
    expect(requests.first.body, requests.last.body);
    expect(
      requests.first.headers['idempotency-key'],
      requests.last.headers['idempotency-key'],
    );
  });

  testWidgets('à 800 px : une colonne et aperçu repliable', (t) async {
    await open(t, width: 800);
    expect(find.byType(CustomerPreview), findsNothing);
    await tap(t, find.text('Aperçu client'));
    expect(find.byType(CustomerPreview), findsOneWidget);
    final name = find.widgetWithText(TextFormField, 'Nom');
    expect(
      t.getTopLeft(find.byType(CustomerPreview)).dy,
      greaterThan(t.getTopLeft(name).dy),
    );
    expect(t.takeException(), isNull);
  });

  testWidgets('à 1280 px : aperçu à droite de l’éditeur', (t) async {
    await open(t);
    expect(
      t.getTopLeft(find.byType(CustomerPreview)).dx,
      greaterThan(t.getTopRight(find.widgetWithText(TextFormField, 'Nom')).dx),
    );
    expect(t.takeException(), isNull);
  });
}
