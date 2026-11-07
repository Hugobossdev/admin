import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import 'operation_actions.dart';
import 'operation_form.dart';

Future<bool?> editIngredient(
  BuildContext context,
  AdminApiClient api,
  String kitchenId,
  AdminIngredientRecord? ingredient,
) => showDialog<bool>(
  context: context,
  barrierDismissible: false,
  builder: (_) => OperationDialog(
    api: api,
    record: ingredient?.toPayload(kitchenId: kitchenId) ?? {},
    action: OperationAction(
      ingredient == null ? 'Nouvel ingrédient' : 'Modifier ${ingredient.name}',
      '/admin/ingredients${ingredient == null ? '' : '/${ingredient.id}'}',
      'inventory.write',
      [
        const OperationInput('name', 'Nom de l’ingrédient'),
        if (ingredient == null)
          const OperationInput(
            'unit',
            'Unité (immuable)',
            choices: ['g', 'ml', 'piece'],
          ),
        const OperationInput(
          'threshold',
          'Seuil d’alerte dans l’unité choisie',
          type: 'int',
        ),
        OperationInput(
          'costMinor',
          'Coût en XOF / ${ingredient?.unit ?? 'unité choisie'}',
          type: 'int',
          helperText: 'Saisie directe sans fournisseur, à partir d’un ticket d’achat ou d’un relevé cuisine. Coût unitaire entier ; 0 signifie coût non renseigné.',
        ),
        const OperationInput(
          'allergens',
          'Allergènes déclarés (virgules)',
          type: 'csv',
          helperText: 'Contrôler la composition, les emballages et les étiquettes en cuisine. Une liste vide ne prouve pas une absence d’allergènes.',
        ),
        reasonInput,
      ],
      method: ingredient == null ? 'POST' : 'PUT',
      recoverable: true,
      defaults: {
        'kitchenId': kitchenId,
        'allergens': ingredient?.allergens ?? [],
        if (ingredient != null) 'unit': ingredient.unit,
        if (ingredient?.updatedAt != null)
          'expectedUpdatedAt': ingredient!.updatedAt,
      },
    ),
  ),
);

Future<bool?> changeIngredientStock(
  BuildContext context,
  AdminApiClient api,
  AdminIngredientRecord ingredient,
) async {
  final choice = await showDialog<String>(
    context: context,
    builder: (context) => SimpleDialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      title: Text('Stock · ${ingredient.name}'),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
          child: Text(
            'Physique : ${ingredient.quantity} ${ingredient.unit}\nRéservé : ${ingredient.reserved} · disponible : ${ingredient.availableQuantity}',
          ),
        ),
        if (ingredient.updatedAt != null)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'count'),
            child: const Text('Enregistrer un comptage physique'),
          ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(context, 'entry'),
          child: const Text('Entrée manuelle sans fournisseur'),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(context, 'loss'),
          child: const Text('Déclarer une perte'),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(context, 'adjust'),
          child: const Text('Autre ajustement motivé'),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(context),
          child: const Text('Fermer'),
        ),
      ],
    ),
  );
  if (choice == null || !context.mounted) return false;
  final count = choice == 'count',
      loss = choice == 'loss',
      entry = choice == 'entry';
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => OperationDialog(
      api: api,
      record: {'id': ingredient.id},
      action: OperationAction(
        count
            ? 'Comptage · ${ingredient.name}'
            : loss
            ? 'Perte · ${ingredient.name}'
            : entry
            ? 'Entrée manuelle · ${ingredient.name}'
            : 'Ajuster ${ingredient.name}',
        '/admin/ingredients/${ingredient.id}/${count
            ? 'counts'
            : loss
            ? 'losses'
            : 'adjustments'}',
        'inventory.write',
        [
          OperationInput(
            count ? 'countedQuantity' : 'quantity',
            count
                ? 'Quantité physique comptée · ${ingredient.unit}'
                : loss
                ? 'Quantité perdue (positive) · ${ingredient.unit}'
                : entry
                ? 'Quantité ajoutée · ${ingredient.unit}'
                : 'Variation signée · ${ingredient.unit}',
            type: 'int',
            minimum: count
                ? ingredient.reserved
                : loss || entry
                ? 1
                : -100000000,
            helperText: entry
                ? 'Ajouter uniquement la quantité reçue. Pour renseigner le total présent, utiliser le comptage physique. Le coût se modifie dans la fiche ingrédient.'
                : null,
          ),
          if (loss)
            const OperationInput(
              'category',
              'Catégorie de perte',
              choices: ['EXPIRED', 'DAMAGED', 'SPOILED', 'OTHER'],
              choiceLabels: {
                'EXPIRED': 'Péremption',
                'DAMAGED': 'Dommage',
                'SPOILED': 'Altération',
                'OTHER': 'Autre',
              },
            ),
          if (entry)
            const OperationInput(
              'reason',
              'Motif (3 à 500 caractères)',
              helperText: 'Préciser la provenance et la référence du ticket ou du relevé cuisine. Aucun fournisseur à créer.',
            )
          else
            reasonInput,
        ],
        operation: 'ingredient.${entry ? 'adjust' : choice}',
        defaults: {
          if (count) ...{
            'expectedQuantity': ingredient.quantity,
            'expectedReserved': ingredient.reserved,
            'expectedUpdatedAt': ingredient.updatedAt,
          },
        },
      ),
    ),
  );
}

String movementKind(String kind) =>
    const {
      'LEGACY': 'Mouvement historique',
      'ADJUSTMENT': 'Ajustement',
      'COUNT': 'Comptage',
      'PURCHASE': 'Réception fournisseur',
      'CONSUMPTION': 'Consommation commande',
      'RESTORE': 'Restitution commande',
      'LOSS_EXPIRED': 'Perte : péremption',
      'LOSS_DAMAGED': 'Perte : dommage',
      'LOSS_SPOILED': 'Perte : altération',
      'LOSS_OTHER': 'Autre perte',
    }[kind] ??
    kind;
