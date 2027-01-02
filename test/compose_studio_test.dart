// « Studio de composition » : formule, aperçu serveur, coûts, écran cuisine et ticket.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/core/order_snapshot.dart';
import 'package:miadounou_admin/features/orders/configuration/composition_report.dart';
import 'package:miadounou_admin/features/orders/configuration/configuration_editor.dart';
import 'package:miadounou_admin/features/orders/preparation_details.dart';
import 'package:miadounou_admin/features/production/kitchen_ticket.dart';
import 'package:miadounou_admin/main.dart' show adminTheme;

import 'configuration_editor_test.dart' as editor;
import 'configuration_editor_test.dart' show inCard, inPreview, tap, type;
import 'support/allergen_reference_stub.dart';

final Map<String, dynamic> _fixture = jsonDecode(
  File('test/fixtures/compose-plate.json').readAsStringSync(),
) as Map<String, dynamic>;
Map<String, dynamic> _plate() => {
  ...jsonDecode(jsonEncode(_fixture['product'])) as Map<String, dynamic>,
  'id': 'plate',
  'kitchenId': 'a',
  'version': 3,
  'variants': [],
};

Map<String, dynamic> _modifier(
  String groupTitle,
  String role,
  String label, {
  int quantity = 1,
  List<(int, String, String)> servings = const [],
}) => {
  'groupId': role,
  'groupTitle': groupTitle,
  'optionId': label,
  'optionLabel': label,
  'priceDelta': 0,
  'lineDelta': 0,
  'quantity': quantity,
  'role': role,
  'servings': [
    for (final (n, unit, name) in servings)
      {'quantity': n, 'unit': unit, 'label': name},
  ],
};

Map<String, dynamic> _ordered({
  int quantity = 2,
  bool sides = true,
  List<String> removed = const ['Oignon'],
  String note = '',
}) => {
  'id': 'line-$quantity-$sides',
  'productId': 'plate',
  'productName': 'Assiette d’essai',
  'quantity': quantity,
  'note': note,
  'modifiers': [
    _modifier(
      'Ta base',
      'base',
      'Moitié attiéké, moitié alloco',
      servings: [(150, 'g', 'Attiéké'), (150, 'g', 'Alloco')],
    ),
    _modifier(
      'Ta protéine',
      'protein',
      'Poulet braisé',
      servings: [(1, 'morceau', 'Poulet braisé')],
    ),
    if (sides)
      _modifier(
        'Tes crudités',
        'side',
        'Crudités',
        servings: [(60, 'g', 'Crudités')],
      ),
    _modifier('Ta sauce', 'sauce', 'Sauce arachide'),
  ],
  'removals': [
    for (final r in removed) {'id': r, 'label': r},
  ],
  'allergens': [],
};

Map<String, dynamic> _preview({
  List<Map<String, String>> issues = const [],
  Object? material = const {},
}) => {
  ..._ordered(quantity: 1),
  'priceOnly': true,
  'unitPrice': 2200,
  'lineTotal': 2200,
  'servings': [
    {'quantity': 150, 'unit': 'g', 'label': 'Attiéké'},
    {'quantity': 150, 'unit': 'g', 'label': 'Alloco'},
  ],
  'issues': issues,
  'material': material,
};

Map<String, dynamic> _material({bool complete = true}) => {
  'needs': [
    {
      'ingredientId': 'i',
      'name': 'Semoule',
      'unit': 'g',
      'required': 100,
      'available': 40,
      'costKnown': complete,
    },
  ],
  'complete': complete,
  'unitCostMinor': complete ? 900 : null,
  'unitMarginMinor': complete ? 1300 : null,
};

Future<List<http.Request>> _open(
  WidgetTester t, {
  double width = 1280,
  double height = 1000,
  Map<String, dynamic>? preview,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(width, height);
  addTearDown(t.view.reset);
  final requests = <http.Request>[];
  final api =
      AdminApiClient(
          baseUrl: 'http://localhost/api/v1',
          client: MockClient(
            withEmptyAllergenReference((r) async {
              requests.add(r);
              return http.Response.bytes(
                utf8.encode(jsonEncode({'data': preview ?? {}})),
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
          product: AdminProductRecord.fromJson(_plate()),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  return requests;
}

Future<Map?> _save(WidgetTester t, List<http.Request> requests) async {
  await type(
    t,
    find.widgetWithText(TextFormField, 'Motif de modification obligatoire'),
    'Réglage de la formule',
  );
  await tap(t, find.text('Enregistrer'));
  final patch = requests.where((r) => r.method == 'PATCH').lastOrNull;
  return patch == null ? null : jsonDecode(patch.body) as Map;
}

Map _option(Map body, String groupId, String id) =>
    (editor.group(body, groupId)['options'] as List).firstWhere(
      (o) => o['id'] == id,
    ) as Map;

Finder _in(String optionId, Finder matching) => find.descendant(
  of: find.byKey(ValueKey('composition:$optionId')),
  matching: matching,
);

void main() {
  testWidgets('ouvrir puis enregistrer une formule ne perd aucun réglage', (
    t,
  ) async {
    final requests = await _open(t);
    final body = await _save(t, requests);
    expect(body!['modifierGroups'], _fixture['product']['modifierGroups']);
  });

  testWidgets('une portion servie, un mélange et une association se règlent', (
    t,
  ) async {
    final requests = await _open(t);
    await tap(t, find.byKey(const ValueKey('composition-toggle:attieke')));
    await type(
      t,
      _in('attieke', find.widgetWithText(TextFormField, 'Quantité servie')),
      '400',
    );
    await tap(t, find.byKey(const ValueKey('composition-toggle:poisson')));
    await tap(t, _in('poisson', find.text('Ajouter une portion servie')));
    await type(
      t,
      _in('poisson', find.widgetWithText(TextFormField, 'Aliment')),
      'Poisson grillé',
    );
    await type(
      t,
      _in('poisson', find.widgetWithText(TextFormField, 'Quantité servie')),
      '1',
    );
    await type(
      t,
      _in('poisson', find.widgetWithText(TextFormField, 'Unité')),
      'pièce',
    );
    final body = await _save(t, requests);
    expect(_option(body!, 'bases', 'attieke')['servings'], [
      {'label': 'Attiéké', 'quantity': 400, 'unit': 'g'},
    ]);
    expect(_option(body, 'proteines', 'poisson')['servings'], [
      {'label': 'Poisson grillé', 'quantity': 1, 'unit': 'pièce'},
    ]);
    expect(_option(body, 'bases', 'mixte')['mixOf'], ['attieke', 'alloco']);
  });

  testWidgets('retirer une base défait son mélange et bloque l’envoi', (
    t,
  ) async {
    final requests = await _open(t);
    await tap(t, find.byTooltip('Retirer l’option Alloco'));
    expect(await _save(t, requests), isNull);
    expect(find.textContaining('deux bases différentes'), findsOneWidget);
  });

  testWidgets('changer la place d’un groupe retire les réglages devenus faux', (
    t,
  ) async {
    final requests = await _open(t);
    final role = inCard(
      'portions',
      find.byKey(const ValueKey('role:portions')),
    );
    await tap(t, role);
    await tap(t, find.text('Supplément').last);
    final body = await _save(t, requests);
    expect(editor.group(body!, 'portions')['role'], 'extra');
    expect(
      _option(body, 'portions', 'grande').containsKey('portionPercent'),
      isFalse,
    );
  });

  for (final width in [800.0, 1280.0]) {
    testWidgets(
      'aperçu serveur à ${width.toInt()} px : portions, besoins, marge, ticket',
      (t) async {
        final requests = await _open(
          t,
          width: width,
          preview: _preview(
            issues: [
              {'code': 'SHORTAGE', 'label': 'Stock insuffisant : Semoule'},
              {'code': 'RECIPE', 'label': 'Recette en brouillon'},
            ],
            material: _material(),
          ),
        );
        if (width < 900) await tap(t, find.text('Aperçu client'));
        await tap(t, inPreview(find.byTooltip('Ajouter une assiette')));
        await tap(t, find.text('Vérifier le prix serveur'));
        final sent = jsonDecode(
          requests.lastWhere((r) => r.method == 'POST').body,
        ) as Map;
        expect(sent['quantity'], 2);
        final report = find.byType(CompositionReport);
        Finder on(String text) =>
            find.descendant(of: report, matching: find.textContaining(text));
        expect(on('150 g Attiéké'), findsWidgets);
        expect(on('Rupture passagère'), findsOneWidget);
        expect(on('À corriger avant publication'), findsOneWidget);
        expect(on('100 g nécessaires, 40 g disponibles'), findsOneWidget);
        expect(on('900 F'), findsOneWidget);
        expect(on('1 300 F'), findsOneWidget);
        expect(
          find.descendant(
            of: report,
            matching: find.byType(PreparationDetails),
          ),
          findsOneWidget,
        );
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets('coût manquant : « Coût incomplet » et marge inconnue', (
    t,
  ) async {
    await _open(t, preview: _preview(material: _material(complete: false)));
    await tap(t, find.text('Vérifier le prix serveur'));
    expect(find.text('Coût incomplet'), findsOneWidget);
    expect(find.textContaining('Marge'), findsNothing);
  });

  testWidgets('sans droit sur les stocks, aucun coût n’apparaît', (t) async {
    await _open(t, preview: _preview(material: null));
    await tap(t, find.text('Vérifier le prix serveur'));
    expect(find.textContaining('Coût'), findsNothing);
    expect(find.textContaining('nécessaires'), findsNothing);
  });

  group('cuisine', () {
    final two = orderedSnapshot([
      _ordered(),
      _ordered(quantity: 1, sides: false, removed: const []),
    ]);

    testWidgets(
      'par assiette, total à préparer, sauce à part, recettes distinguées',
      (t) async {
        await t.pumpWidget(
          MaterialApp(
            theme: adminTheme(),
            home: Scaffold(
              body: SingleChildScrollView(
                child: PreparationDetails(items: two, instructions: ''),
              ),
            ),
          ),
        );
        expect(
          find.text(
            'Par assiette : 150 g Attiéké · 150 g Alloco · 1 morceau Poulet braisé · 60 g Crudités',
          ),
          findsOneWidget,
        );
        expect(
          find.text(
            'Pour 2 assiettes : 300 g Attiéké · 300 g Alloco · 2 morceau Poulet braisé · 120 g Crudités',
          ),
          findsOneWidget,
        );
        expect(find.text('Sauce à part : Sauce arachide'), findsNWidgets(2));
        expect(
          find.text('RECETTE 1 SUR 2 : compositions différentes'),
          findsOneWidget,
        );
        expect(
          find.text('RECETTE 2 SUR 2 : compositions différentes'),
          findsOneWidget,
        );
        expect(find.text('SANS OIGNON'), findsOneWidget);
      },
    );

    test('le ticket imprimé porte les mêmes informations', () {
      final html = kitchenTicketHtml(orderId: 'abcdef123456', items: two);
      expect(html, contains('Par assiette : 150 g Attiéké · 150 g Alloco'));
      expect(html, contains('Pour 2 assiettes : 300 g Attiéké'));
      expect(html, contains('Sauce à part : Sauce arachide'));
      expect(html, contains('RECETTE 1 SUR 2'));
      expect(html, contains('SANS OIGNON'));
    });

    test('un plat ordinaire ou ancien garde son ticket', () {
      final old = orderedSnapshot([
        for (final label in ['Riz', 'Frites'])
          {
            'productId': 'p',
            'productName': 'Plat',
            'quantity': 2,
            'modifiers': [
              {
                'groupTitle': 'Accompagnement',
                'optionId': label,
                'optionLabel': label,
              },
            ],
          },
      ]);
      final html = kitchenTicketHtml(orderId: 'abcdef123456', items: old);
      expect(html, isNot(contains('RECETTE')));
      expect(html, isNot(contains('assiette')));
      expect(html, contains('Accompagnement : Riz'));
    });
  });
}
