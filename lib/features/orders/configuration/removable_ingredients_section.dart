import 'package:flutter/material.dart';

import '../configuration_validation.dart';
import 'config_fields.dart';

/// Ingredients the customer may remove for free (no effect on price,
/// allergens or stock). The server accepts at most 30.
class RemovableIngredientsSection extends StatelessWidget {
  const RemovableIngredientsSection({
    super.key,
    required this.removable,
    required this.writable,
    required this.editing,
    required this.onChange,
    required this.newId,
  });
  final List removable;
  final bool writable, editing;
  final DraftChange onChange;
  final String Function() newId;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Ingrédients à retirer', style: theme.textTheme.titleMedium),
            Text(
              'Le client peut les retirer gratuitement. Sans effet sur le prix, les allergènes ni le stock.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            if (removable.isEmpty) const Text('Aucun ingrédient retirable.'),
            for (final r in removable)
              Row(
                key: ValueKey(r['id']),
                children: [
                  Expanded(
                    child: ConfigField(
                      'Ingrédient retirable',
                      r['label'],
                      (v) => onChange(() => r['label'] = v.trim()),
                      enabled: editing,
                      validator: (v) =>
                          removableLabelIssue(removable, r as Map, v),
                    ),
                  ),
                  ReorderButtons(
                    rows: removable,
                    row: r,
                    noun: 'l’ingrédient',
                    enabled: editing,
                    onChange: onChange,
                  ),
                  if (writable)
                    IconButton(
                      tooltip: 'Supprimer l’ingrédient ${r['label']}',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: editing
                          ? () => onChange(() => removable.remove(r))
                          : null,
                    ),
                ],
              ),
            if (writable)
              TextButton.icon(
                onPressed: editing && removable.length < 30
                    ? () => onChange(
                        () =>
                            removable.add({'id': 'r-${newId()}', 'label': ''}),
                      )
                    : null,
                icon: const Icon(Icons.add),
                label: const Text('Ajouter un ingrédient'),
              ),
          ],
        ),
      ),
    );
  }
}
