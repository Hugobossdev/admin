import 'package:flutter/material.dart';

import '../../core/admin_api.dart';

class RecipeSelectionEditor extends StatelessWidget {
  const RecipeSelectionEditor({
    super.key,
    required this.product,
    required this.ingredients,
    required this.mode,
    required this.rules,
    required this.locked,
    required this.changeMode,
    required this.changed,
  });
  final AdminProductRecord? product;
  final List<AdminIngredientRecord> ingredients;
  final String mode;
  final List<Map<String, dynamic>> rules;
  final bool locked;
  final ValueChanged<String> changeMode;
  final VoidCallback changed;

  List<Map<String, dynamic>> get choices => [
    for (final v in product?.variants ?? <Map<String, dynamic>>[])
      {
        'kind': 'VARIANT',
        'selectionId': v['id'],
        'label': 'Variante : ${v['name']}',
      },
    for (final g in product?.modifierGroups ?? <Map<String, dynamic>>[])
      for (final o in g['options'] as List? ?? [])
        {
          'kind': 'OPTION',
          'selectionId': o['id'],
          'label': '${g['title']} : ${o['label']}',
        },
    for (final r in product?.removableIngredients ?? <Map<String, dynamic>>[])
      {
        'kind': 'REMOVAL',
        'selectionId': r['id'],
        'label': 'Retrait : ${r['label']}',
      },
  ];

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 16),
      DropdownButtonFormField<String>(
        initialValue: mode,
        isExpanded: true,
        decoration: const InputDecoration(
          labelText: 'Consommation des sélections',
        ),
        items: const [
          DropdownMenuItem(value: 'BASE_ONLY', child: Text('Base seule')),
          DropdownMenuItem(
            value: 'BY_SELECTION',
            child: Text('Base et sélections'),
          ),
        ],
        onChanged: locked
            ? null
            : (v) {
                if (v != null) changeMode(v);
              },
      ),
      const Text(
        'Un écart positif ajoute un ingrédient ; un écart négatif en retire. Saisir les quantités validées par la cuisine, dans l’unité affichée.',
      ),
      if (mode == 'BY_SELECTION') ...[
        Text(
          '${choices.where((c) => c['kind'] != 'REMOVAL' && !rules.any((r) => r['kind'] == c['kind'] && r['selectionId'] == c['selectionId'])).length} règle(s) à définir avant activation.',
        ),
        for (final choice in choices) _rule(context, choice),
        for (final rule in rules.where(
          (r) => !choices.any(
            (c) =>
                c['kind'] == r['kind'] && c['selectionId'] == r['selectionId'],
          ),
        ))
          ListTile(
            title: const Text('Sélection supprimée du catalogue'),
            subtitle: Text('${rule['selectionId']}'),
            trailing: IconButton(
              tooltip: 'Retirer la règle obsolète',
              onPressed: locked
                  ? null
                  : () {
                      rules.remove(rule);
                      changed();
                    },
              icon: const Icon(Icons.delete_outline),
            ),
          ),
      ],
    ],
  );

  Widget _rule(BuildContext context, Map<String, dynamic> choice) {
    final rule = rules
        .where(
          (r) =>
              r['kind'] == choice['kind'] &&
              r['selectionId'] == choice['selectionId'],
        )
        .firstOrNull;
    final lines = rule?['ingredients'] as List? ?? [];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${choice['label']}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          if (rule == null && choice['kind'] == 'REMOVAL')
            const Text(
              'Facultatif. Sans règle, l’ingrédient compte comme consommé (préparation commune).',
            ),
          if (rule == null)
            OutlinedButton(
              onPressed: locked
                  ? null
                  : () {
                      rules.add({
                        'kind': choice['kind'],
                        'selectionId': choice['selectionId'],
                        'ingredients': <Map<String, dynamic>>[],
                      });
                      changed();
                    },
              child: const Text('Définir la règle'),
            )
          else ...[
            if (lines.isEmpty)
              const Text(
                'Sans effet sur les ingrédients (déclaration explicite).',
              ),
            for (final line in lines)
              Padding(
                key: ObjectKey(line),
                padding: const EdgeInsets.only(top: 10),
                child: Column(
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: line['ingredientId'] as String?,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Ingrédient et unité',
                      ),
                      items: [
                        if (line['ingredientId'] != null &&
                            !ingredients.any(
                              (i) => i.id == line['ingredientId'],
                            ))
                          DropdownMenuItem(
                            value: line['ingredientId'] as String,
                            child: const Text(
                              'Ingrédient absent ou hors cuisine',
                            ),
                          ),
                        for (final i in ingredients)
                          DropdownMenuItem(
                            value: i.id,
                            child: Text('${i.name} · ${i.unit}'),
                          ),
                      ],
                      validator: (v) => v == null
                          ? 'Choisis un ingrédient.'
                          : !ingredients.any((i) => i.id == v)
                          ? 'Ingrédient absent ou hors cuisine.'
                          : null,
                      onChanged: locked
                          ? null
                          : (v) {
                              line['ingredientId'] = v;
                              changed();
                            },
                    ),
                    TextFormField(
                      initialValue: '${line['quantity'] ?? ''}',
                      enabled: !locked,
                      decoration: const InputDecoration(
                        labelText: 'Écart par article (signé)',
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        signed: true,
                      ),
                      validator: (v) {
                        final n = int.tryParse(v ?? '');
                        if (n == null || n.abs() > 100000000) {
                          return 'Entier entre −100 000 000 et 100 000 000.';
                        }
                        return choice['kind'] == 'REMOVAL' && n >= 0
                            ? 'Un retrait économise : quantité négative.'
                            : null;
                      },
                      onChanged: (v) => line['quantity'] = int.tryParse(v),
                    ),
                    TextButton(
                      onPressed: locked
                          ? null
                          : () {
                              lines.remove(line);
                              changed();
                            },
                      child: const Text('Retirer cet écart'),
                    ),
                  ],
                ),
              ),
            TextButton.icon(
              onPressed: locked || lines.length >= 100
                  ? null
                  : () {
                      lines.add(<String, dynamic>{
                        'ingredientId': null,
                        'quantity': '',
                      });
                      changed();
                    },
              icon: const Icon(Icons.add),
              label: const Text('Ajouter un écart'),
            ),
          ],
        ],
      ),
    );
  }
}
