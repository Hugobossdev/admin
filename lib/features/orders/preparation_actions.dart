import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../kitchens/kitchens_panel.dart';
import '../shell/operation_actions.dart';
import '../shell/inventory_forms.dart';
import '../shell/operation_form.dart';
import 'catalog_advanced.dart';
import 'configuration/configuration_editor.dart';
import 'catalog_editor.dart';

/// Reuse the existing editors, reading their current version before every action.
Future<void> correctPreparation(
  BuildContext context,
  AdminApiClient api,
  Map<String, dynamic> row,
  String target,
) async {
  final revision = api.kitchenScope.revision,
      session = api.sessionVersion.value;
  bool current() =>
      context.mounted &&
      revision == api.kitchenScope.revision &&
      session == api.sessionVersion.value;
  if (api.kitchenScope.selectedId != row['kitchenId']) {
    throw const AdminApiException(
      409,
      'KITCHEN_REQUIRED',
      'Sélectionnez la cuisine de cet article avant de le corriger.',
    );
  }
  if (target == 'kitchen') {
    if (!api.allows('kitchens.read')) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Cuisine, horaires et livraison')),
          body: KitchenDetail(api: api, id: '${row['kitchenId']}'),
        ),
      ),
    );
    return;
  }
  final raw = await api.get(
    '/admin/catalog/products/${row['id']}',
    authenticated: true,
  );
  if (!context.mounted || !current()) return;
  if (raw is! Map<String, dynamic>) {
    throw const FormatException('Article illisible.');
  }
  if (raw['status'] == 'ARCHIVED') {
    throw const AdminApiException(409, 'ARCHIVED', 'Cet article est archivé.');
  }
  final product = AdminProductRecord.fromJson(raw);
  Widget editor;
  switch (target) {
    case 'inventory':
      if (!api.allows('inventory.write')) return;
      final ingredients = await api.fetchIngredients(
        kitchenId: product.kitchenId,
      );
      if (!context.mounted || !current()) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Ingrédients de cette cuisine'),
          content: SizedBox(
            width: 560,
            height: 400,
            child: ListView(
              children: [
                if (ingredients.items.isEmpty)
                  const Text(
                    'Aucun ingrédient. Créez les fiches et saisissez les stocks réellement comptés.',
                  ),
                for (final ingredient in ingredients.items)
                  ListTile(
                    title: Text('${ingredient.name} · ${ingredient.unit}'),
                    subtitle: Text(
                      'Physique : ${ingredient.quantity} · réservé : ${ingredient.reserved} · libre : ${ingredient.availableQuantity}',
                    ),
                    onTap: () async {
                      await changeIngredientStock(
                        dialogContext,
                        api,
                        ingredient,
                      );
                      if (dialogContext.mounted) Navigator.pop(dialogContext);
                    },
                    trailing: IconButton(
                      tooltip: 'Modifier la fiche ingrédient',
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () async {
                        await editIngredient(
                          dialogContext,
                          api,
                          product.kitchenId,
                          ingredient,
                        );
                        if (dialogContext.mounted) Navigator.pop(dialogContext);
                      },
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Fermer'),
            ),
            FilledButton(
              onPressed: () async {
                await editIngredient(
                  dialogContext,
                  api,
                  product.kitchenId,
                  null,
                );
                if (dialogContext.mounted) Navigator.pop(dialogContext);
              },
              child: const Text('Créer un ingrédient'),
            ),
          ],
        ),
      );
      return;
    case 'stock':
      if (!api.allows('inventory.write')) return;
      final countPending =
          api.pendingCatalogWrite(
            '/admin/catalog/products/${product.id}/stock-counts',
          ) !=
          null;
      final deltaPending =
          api.pendingCatalogWrite(
            '/admin/catalog/products/${product.id}/stock-adjustments',
          ) !=
          null;
      final count = countPending
          ? true
          : deltaPending
          ? false
          : await showDialog<bool>(
              context: context,
              builder: (context) => SimpleDialog(
                title: Text('Stock · ${product.name}'),
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 12,
                    ),
                    child: Text(
                      '${stockStateLabel(product.stockState)} · Physique : ${product.stockQuantity} · réservé : ${product.reservedQuantity} · libre : ${product.stockQuantity - product.reservedQuantity}',
                    ),
                  ),
                  if (raw['updatedAt'] != null)
                    SimpleDialogOption(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Enregistrer un comptage physique'),
                    ),
                  SimpleDialogOption(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Ajouter ou retirer des portions'),
                  ),
                  SimpleDialogOption(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Annuler'),
                  ),
                ],
              ),
            );
      if (count == null || !current()) return;
      editor = OperationDialog(
        api: api,
        record: raw,
        action: OperationAction(
          count
              ? 'Comptage physique des portions'
              : 'Variation de stock des portions',
          '/admin/catalog/products/${product.id}/${count ? 'stock-counts' : 'stock-adjustments'}',
          'inventory.write',
          [
            OperationInput(
              count ? 'countedQuantity' : 'quantity',
              count
                  ? 'Total physique compté (réservations comprises)'
                  : 'Variation signée (+ ajout, − retrait)',
              type: 'int',
              minimum: count ? product.reservedQuantity : -100000000,
              helperText: count
                  ? 'Ce total remplace le stock physique ; il doit couvrir les ${product.reservedQuantity} portions réservées.'
                  : 'Saisissez uniquement la quantité à ajouter ou retirer. Le stock réservé reste protégé.',
            ),
            reasonInput,
          ],
          scoped: true,
          recoverable: true,
          defaults: {
            if (count) ...{
              'expectedQuantity': product.stockQuantity,
              'expectedReserved': product.reservedQuantity,
              'expectedUpdatedAt': raw['updatedAt'],
            },
          },
        ),
      );
    case 'configuration':
      editor = ConfigurationEditor(api: api, product: product);
    case 'recipe':
      if (!api.allows('inventory.write')) return;
      final ingredients = await api.fetchIngredients(
        kitchenId: product.kitchenId,
      );
      if (!context.mounted || !current()) return;
      final recipeId = (row['recipe'] as Map?)?['id'];
      AdminRecipeRecord? recipe;
      if (recipeId != null) {
        final data = await api.get(
          '/admin/recipes/$recipeId',
          authenticated: true,
        );
        if (!context.mounted || !current()) return;
        recipe = AdminRecipeRecord.fromJson(Map<String, dynamic>.from(data));
      }
      editor = CatalogEditorDialog(
        api: api,
        kind: CatalogEditorKind.recipe,
        kitchenId: product.kitchenId,
        recipe: recipe,
        products: [product],
        ingredients: ingredients.items,
      );
    case 'advanced':
      editor = CatalogAdvancedDialog(api: api, product: raw);
    default:
      final categories = await api.fetchCategories();
      if (!context.mounted || !current()) return;
      editor = CatalogEditorDialog(
        api: api,
        kind: CatalogEditorKind.product,
        kitchenId: product.kitchenId,
        product: product,
        categories: categories.items,
      );
  }
  if (!context.mounted || !current()) return;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => editor,
  );
}
