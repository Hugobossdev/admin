import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:miadounou_admin/features/orders/recipe_selection_editor.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/orders/catalog_editor.dart';
import 'package:miadounou_admin/features/shell/operation_actions.dart';
import 'package:miadounou_admin/features/shell/operation_form.dart';
import 'package:miadounou_admin/features/shell/purchase_dialog.dart';

import 'catalog_editor_test.dart' as f;

void main() {
  testWidgets(
    'supplier uncertain save survives closing with identical key and payload',
    (tester) async {
      final requests = <http.Request>[];
      final api = f.apiFor((r) async {
        requests.add(r);
        if (requests.length == 1) {
          throw http.ClientException('Synthetic lost response');
        }
        return f.ok({'id': f.b, ...jsonDecode(r.body)});
      })..permissions = {'purchases.read', 'purchases.write'};
      Widget dialog() => OperationDialog(
        api: api,
        action: operationsFor('/admin/suppliers', null, 'ADMIN').single,
        record: const {},
      );
      await f.host(tester, dialog);
      await f.enter(tester, 'Nom', 'Fournisseur test');
      await f.enter(tester, 'Téléphone international (+…)', '+2290100000000');
      await f.enter(tester, 'Motif (3 à 500 caractères)', 'Création vérifiée');
      await f.press(tester, 'Confirmer');
      expect(api.pendingCatalogWrite('/admin/suppliers'), isNotNull);
      await f.press(tester, 'Fermer');
      await f.press(tester, 'Ouvrir');
      await f.press(tester, 'Vérifier l’envoi initial');
      expect(requests.length, 2);
      expect(requests[1].body, requests[0].body);
      expect(
        requests[1].headers['idempotency-key'],
        requests[0].headers['idempotency-key'],
      );
      expect(api.pendingCatalogWrite('/admin/suppliers'), isNull);
    },
  );
  testWidgets(
    'variant and image edits retain stable identifiers and existing option groups',
    (tester) async {
      Map<String, dynamic>? sent;
      final api = f.apiFor((r) async {
        sent = jsonDecode(r.body);
        return f.ok({...sent!, 'id': f.p, 'version': 8});
      });
      await f.host(
        tester,
        () => CatalogEditorDialog(
          api: api,
          kind: CatalogEditorKind.product,
          kitchenId: f.a,
          product: f.product,
        ),
      );
      await f.enter(
        tester,
        'Photo · adresse HTTPS',
        'https://example.test/meal.jpg',
      );
      await f.enter(tester, 'Prix de la variante · XOF', '2700');
      await f.enter(tester, 'Motif obligatoire', 'Variante validée');
      await f.press(tester, 'Enregistrer');
      expect(sent!['imageUrl'], 'https://example.test/meal.jpg');
      expect(sent!['variants'][0]['id'], f.b);
      expect(sent!['variants'][0]['priceMinor'], 2700);
      expect(sent!['modifierGroups'], f.product.modifierGroups);
    },
  );
  testWidgets(
    'recipe editor preserves explicit signed selection rules without inventing amounts',
    (tester) async {
      Map<String, dynamic>? sent;
      final api = f.apiFor((r) async {
        sent = jsonDecode(r.body);
        return f.ok({...sent!, 'id': f.r, 'version': 6});
      });
      final recipe = AdminRecipeRecord.fromJson({
        'id': f.r,
        'kitchenId': f.a,
        'productId': f.p,
        'name': 'Recette',
        'instructions': 'Cuisson vérifiée',
        'version': 5,
        'ingredients': [
          {'ingredientId': f.b, 'quantity': 30},
        ],
        'selectionMode': 'BY_SELECTION',
        'selectionRules': [
          {
            'kind': 'VARIANT',
            'selectionId': f.b,
            'ingredients': [
              {'ingredientId': f.b, 'quantity': -5},
            ],
          },
        ],
      });
      await f.host(
        tester,
        () => CatalogEditorDialog(
          api: api,
          kind: CatalogEditorKind.recipe,
          kitchenId: f.a,
          recipe: recipe,
          products: [f.product],
          ingredients: [f.ingredient],
        ),
      );
      await f.enter(tester, 'Motif obligatoire', 'Quantités vérifiées');
      await f.press(tester, 'Enregistrer');
      expect(sent!['selectionMode'], 'BY_SELECTION');
      expect(sent!['selectionRules'][0]['ingredients'][0]['quantity'], -5);
      expect(sent!['ingredients'][0]['quantity'], 30);
    },
  );
  testWidgets(
    'un retrait se déclare en quantité négative et reste facultatif',
    (tester) async {
      final rules = <Map<String, dynamic>>[];
      final form = GlobalKey<FormState>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Form(
                key: form,
                child: StatefulBuilder(
                  builder: (context, refresh) => RecipeSelectionEditor(
                    product: AdminProductRecord.fromJson({
                      'id': f.p,
                      'name': 'Riz',
                      'removableIngredients': [
                        {'id': 'fromage', 'label': 'Fromage'},
                      ],
                    }),
                    ingredients: [f.ingredient],
                    mode: 'BY_SELECTION',
                    rules: rules,
                    locked: false,
                    changeMode: (_) {},
                    changed: () => refresh(() {}),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Retrait : Fromage'), findsOneWidget);
      expect(
        find.text('0 règle(s) à définir avant activation.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Définir la règle'));
      await tester.pump();
      await tester.tap(find.text('Ajouter un écart'));
      await tester.pump();
      await tester.enterText(find.byType(TextFormField).last, '30');
      form.currentState!.validate();
      await tester.pump();
      expect(
        find.text('Un retrait économise : quantité négative.'),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextFormField).last, '-30');
      form.currentState!.validate();
      await tester.pump();
      expect(
        find.text('Un retrait économise : quantité négative.'),
        findsNothing,
      );
      expect(rules.single['kind'], 'REMOVAL');
      expect(rules.single['selectionId'], 'fromage');
      expect((rules.single['ingredients'] as List).single['quantity'], -30);
    },
  );
  testWidgets(
    'purchase creation uses paged supplier and ingredient choices and creates a draft',
    (tester) async {
      Map<String, dynamic>? sent;
      final api = f.apiFor((r) async {
        if (r.method == 'GET') {
          expect(r.url.queryParameters['limit'], '25');
          return f.ok({
            'items': r.url.path.endsWith('suppliers')
                ? [
                    {'id': f.b, 'name': 'Fournisseur test'},
                  ]
                : [
                    {'id': f.c, 'name': 'Riz', 'unit': 'g'},
                  ],
            'hasMore': false,
          });
        }
        sent = jsonDecode(r.body);
        return f.ok({...sent!, 'id': f.r, 'version': 1, 'status': 'DRAFT'});
      })..permissions = {'purchases.read', 'purchases.write', 'inventory.read'};
      await f.host(tester, () => PurchaseForm(api: api));
      await f.press(tester, 'Choisir un fournisseur');
      await f.press(tester, 'Fournisseur test');
      await f.press(tester, 'Ajouter un ingrédient');
      await f.press(tester, 'Riz');
      await f.enter(tester, 'Quantité commandée', '25');
      await f.enter(tester, 'Coût en XOF / g', '4');
      await f.press(tester, 'Créer le brouillon');
      expect(sent!['draft'], true);
      expect(sent!['supplierId'], f.b);
      expect(sent!['items'], [
        {'ingredientId': f.c, 'quantity': 25, 'unitCostMinor': 4},
      ]);
      expect(sent!['kitchenId'], f.a);
    },
  );
  testWidgets(
    'partial receipt sends only received lines through durable intent and disables on scope change',
    (tester) async {
      Map<String, dynamic>? intent;
      var writes = 0;
      final api = f.apiFor((r) async {
        if (r.method == 'GET') return f.ok(intent);
        if (r.url.path.endsWith('/acknowledge')) return f.ok({});
        writes++;
        if (r.url.path.endsWith('/mutation-intents')) {
          intent = {...jsonDecode(r.body), 'state': 'PREPARED'};
          return f.ok(intent);
        }
        return f.ok({
          ...intent!,
          'state': 'CONFIRMED',
          'result': {'id': f.r, 'status': 'PARTIALLY_RECEIVED'},
        });
      })..permissions = {'purchases.read', 'purchases.write'};
      final purchase = {
        'id': f.r,
        'version': 2,
        'lines': [
          {
            'ingredientId': f.b,
            'name': 'Riz',
            'unit': 'g',
            'remainingQuantity': 10,
          },
          {
            'ingredientId': f.c,
            'name': 'Sauce',
            'unit': 'ml',
            'remainingQuantity': 20,
          },
        ],
      };
      await f.host(tester, () => PurchaseForm(api: api, purchase: purchase));
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Quantité reçue').first,
        '4',
      );
      await f.enter(
        tester,
        'Motif de réception',
        'Réception partielle vérifiée',
      );
      await f.press(tester, 'Enregistrer la réception');
      expect(intent!['operation'], 'purchase.receive');
      expect(intent!['payload']['expectedVersion'], 2);
      expect(intent!['payload']['items'], [
        {'ingredientId': f.b, 'quantity': 4},
      ]);
      expect(writes, 2);
      await f.press(tester, 'Ouvrir');
      api.kitchenScope.select(f.b);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Enregistrer la réception'),
            )
            .onPressed,
        isNull,
      );
      expect(writes, 2);
    },
  );
  testWidgets(
    'a new recipe requires a real quantity instead of a prefilled grammage',
    (tester) async {
      var writes = 0;
      final api = f.apiFor((request) async {
        writes++;
        return f.ok({'id': f.r});
      });
      await f.host(
        tester,
        () => CatalogEditorDialog(
          api: api,
          kind: CatalogEditorKind.recipe,
          kitchenId: f.a,
          products: [f.product],
          ingredients: [f.ingredient],
        ),
      );
      await f.enter(tester, 'Nom de la recette', 'Recette vérifiée');
      await f.enter(tester, 'Instructions de production', 'Cuisson contrôlée');
      final ingredient = find.widgetWithText(
        DropdownButtonFormField<String>,
        'Ingrédient',
      );
      await tester.ensureVisible(ingredient);
      await tester.tap(ingredient);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Riz · g').last);
      await tester.pumpAndSettle();
      await f.enter(tester, 'Motif obligatoire', 'Recette réelle à compléter');
      await f.press(tester, 'Enregistrer');
      expect(find.text('Entier positif requis.'), findsOneWidget);
      expect(writes, 0);
    },
  );
}
