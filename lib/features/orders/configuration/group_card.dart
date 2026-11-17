import 'package:flutter/material.dart';

import '../../shell/operation_records.dart';
import '../configuration_validation.dart';
import 'config_fields.dart';

/// Collapsible card of one modifier group, with its rules in plain words.
class GroupCard extends StatelessWidget {
  const GroupCard({
    super.key,
    required this.group,
    required this.groups,
    required this.writable,
    required this.editing,
    required this.onChange,
    required this.allergens,
    required this.newId,
    this.error,
  });
  final Map group;
  final List groups;
  final bool writable, editing;
  final DraftChange onChange;
  final AllergenField allergens;
  final String Function() newId;
  final String? error;

  List get options => group['options'] as List;
  bool get single => group['selection'] == 'single';

  @override
  Widget build(BuildContext context) {
    final g = group;
    final theme = Theme.of(context);
    final when = g['visibleWhen'] as List? ?? const [];
    final min = g['min'] as int? ?? 0, max = g['max'] as int? ?? 1;
    return Card(
      child: ExpansionTile(
        initiallyExpanded: true,
        // Collapsed fields stay mounted so the form still validates them.
        maintainState: true,
        shape: const Border(),
        collapsedShape: const Border(),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        title: Text('${g['title']}', style: theme.textTheme.titleMedium),
        subtitle: Wrap(
          spacing: 10,
          children: [
            Text(min > 0 ? 'Choix obligatoire' : 'Choix facultatif'),
            if (max > 1) Text('jusqu’à $max'),
            Text('étape ${g['step'] ?? 1}'),
            if (when.isNotEmpty) const Text('conditionnel'),
          ],
        ),
        children: [
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                error!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          ConfigField(
            'Nom du groupe',
            g['title'],
            (v) => onChange(() => g['title'] = v),
            enabled: editing,
          ),
          ConfigField(
            'Aide affichée au client (facultatif)',
            g['subtitle'] ?? '',
            (v) => onChange(() => setOptionalText(g, 'subtitle', v)),
            enabled: editing,
            allowEmpty: true,
            maxLength: 160,
          ),
          ReorderButtons(
            rows: groups,
            row: g,
            noun: 'le groupe',
            enabled: editing,
            onChange: onChange,
          ),
          rule(),
          SizedBox(
            width: 220,
            child: DropdownButtonFormField<int>(
              isExpanded: true,
              initialValue: g['step'] as int? ?? 1,
              decoration: const InputDecoration(
                labelText: 'Afficher à l’étape',
              ),
              items: [
                for (var step = 1; step <= 20; step++)
                  DropdownMenuItem(value: step, child: Text('Étape $step')),
              ],
              onChanged: editing
                  ? (v) => onChange(() => g['step'] = v ?? 1)
                  : null,
            ),
          ),
          const SizedBox(height: 12),
          condition(context),
          const SizedBox(height: 12),
          Text('Options', style: theme.textTheme.titleSmall),
          for (final o in options)
            _OptionRow(key: ValueKey(o['id']), card: this, option: o as Map),
          if (writable)
            Wrap(
              children: [
                TextButton(
                  onPressed: editing
                      ? () => onChange(
                          () => options.add({
                            'id': 'o-${newId()}',
                            'label': 'Nouvelle option',
                            'priceDelta': 0,
                            'available': true,
                            'allergens': <String>[],
                            'incompatibleWith': <String>[],
                          }),
                        )
                      : null,
                  child: const Text('Ajouter une option'),
                ),
                TextButton(
                  onPressed: editing
                      ? () => onChange(() {
                          groups.remove(g);
                          forgetOptions(
                            groups,
                            options.map((o) => o['id']).toSet(),
                          );
                        })
                      : null,
                  child: const Text('Retirer le groupe'),
                ),
              ],
            ),
        ],
      ),
    );
  }

  /// « Le client choisit [un seul / plusieurs] · au moins [n] · au plus [n] ».
  Widget rule() => KeyedSubtree(
    // Forced values (single choice) must refresh the fields.
    key: ValueKey('${group['id']}:${group['selection']}'),
    child: Wrap(
      spacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        const Text('Le client choisit'),
        SizedBox(
          width: 170,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: group['selection'] as String,
              decoration: const InputDecoration(labelText: 'Sélection'),
              items: const [
                DropdownMenuItem(value: 'single', child: Text('Un seul')),
                DropdownMenuItem(value: 'multiple', child: Text('Plusieurs')),
              ],
              onChanged: editing
                  ? (v) => onChange(() {
                      group['selection'] = v;
                      // A single choice can never exceed 1, nor repeat an option.
                      if (v == 'single') {
                        group['max'] = 1;
                        if ((group['min'] as int? ?? 0) > 1) group['min'] = 1;
                        for (final o in options) {
                          (o as Map).remove('maxQuantity');
                        }
                      }
                    })
                  : null,
            ),
          ),
        ),
        SizedBox(
          width: 110,
          child: ConfigField(
            'au moins',
            group['min'],
            (v) => onChange(() => group['min'] = int.tryParse(v) ?? -1),
            enabled: editing,
            integer: true,
            maximum: 50,
          ),
        ),
        SizedBox(
          width: 110,
          child: ConfigField(
            'au plus',
            group['max'],
            (v) => onChange(() => group['max'] = int.tryParse(v) ?? -1),
            enabled: editing && !single,
            integer: true,
            minimum: 1,
            maximum: 50,
          ),
        ),
      ],
    ),
  );

  /// One level only: triggers come from other, unconditional groups, and a
  /// group that triggers others cannot itself become conditional.
  Widget condition(BuildContext context) {
    final ids = options.map((o) => o['id']).toSet();
    final triggersOthers = groups.any(
      (other) =>
          other != group &&
          (other['visibleWhen'] as List? ?? const []).any(ids.contains),
    );
    if (triggersOthers) {
      return const Text(
        'Ce groupe déclenche l’affichage d’autres groupes : il reste toujours visible.',
      );
    }
    final when = group['visibleWhen'] as List? ?? const [];
    return Column(
      key: ValueKey('visibleWhen:${group['id']}'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Afficher seulement si le client a choisi…'),
        Text(
          when.isEmpty
              ? 'Aucun choix sélectionné : groupe toujours affiché.'
              : 'Affiché dès que l’un de ces choix est fait.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final other in groups)
              if (other != group &&
                  (other['visibleWhen'] as List? ?? const []).isEmpty)
                for (final o in other['options'] as List)
                  FilterChip(
                    label: Text('${other['title']} · ${o['label']}'),
                    selected: when.contains(o['id']),
                    onSelected: editing
                        ? (v) => onChange(() {
                            final next = [...when]..remove(o['id']);
                            if (v) next.add(o['id']);
                            next.isEmpty
                                ? group.remove('visibleWhen')
                                : group['visibleWhen'] = next;
                          })
                        : null,
                  ),
          ],
        ),
      ],
    );
  }
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({super.key, required this.card, required this.option});
  final GroupCard card;
  final Map option;

  @override
  Widget build(BuildContext context) {
    final o = option, editing = card.editing, onChange = card.onChange;
    return Container(
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
      ),
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 220,
                child: ConfigField(
                  'Nom de l’option',
                  o['label'],
                  (v) => onChange(() => o['label'] = v),
                  enabled: editing,
                ),
              ),
              SizedBox(
                width: 160,
                child: ConfigField(
                  'Supplément (XOF)',
                  o['priceDelta'],
                  (v) =>
                      onChange(() => o['priceDelta'] = int.tryParse(v) ?? -1),
                  enabled: editing,
                  integer: true,
                ),
              ),
              SizedBox(
                width: 140,
                child: ConfigField(
                  key: ValueKey('${o['id']}:${card.group['selection']}'),
                  'Quantité max',
                  quantityOf(o),
                  (v) => onChange(() {
                    final n = int.tryParse(v) ?? 0;
                    // The default (1) is never written.
                    n == 1 ? o.remove('maxQuantity') : o['maxQuantity'] = n;
                  }),
                  enabled: editing && !card.single,
                  integer: true,
                  minimum: 1,
                  maximum: 20,
                ),
              ),
              check('Disponible', 'available'),
              check('Par défaut', 'isDefault'),
              ReorderButtons(
                rows: card.options,
                row: o,
                noun: 'l’option',
                enabled: editing,
                onChange: onChange,
              ),
              if (card.writable)
                IconButton(
                  tooltip: 'Retirer l’option ${o['label']}',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: editing
                      ? () => onChange(() {
                          card.options.remove(o);
                          forgetOptions(card.groups, {o['id']});
                        })
                      : null,
                ),
            ],
          ),
          ExpansionTile(
            maintainState: true,
            tilePadding: EdgeInsets.zero,
            shape: const Border(),
            collapsedShape: const Border(),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            title: const Text('Allergènes, note et incompatibilités'),
            children: [
              card.allergens(
                'Allergènes de l’option',
                o,
                'Allergènes de l’option (virgules)',
              ),
              ConfigField(
                'Note client si indisponible (facultatif)',
                o['note'] ?? '',
                (v) => onChange(() => setOptionalText(o, 'note', v)),
                enabled: editing,
                allowEmpty: true,
                maxLength: 120,
              ),
              if ((o['incompatibleWith'] as List).isNotEmpty)
                Text(
                  'Incompatibilités conservées : ${displayValue(o['incompatibleWith'])}',
                ),
              if (card.writable) _IncompatibilityPicker(card: card, option: o),
            ],
          ),
        ],
      ),
    );
  }

  Widget check(String label, String key) => SizedBox(
    width: 150,
    child: CheckboxListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      title: Text(label),
      value: option[key] == true,
      onChanged: card.editing
          ? (v) => card.onChange(() => option[key] = v == true)
          : null,
    ),
  );
}

/// Incompatibilities of one option: search instead of listing every option.
class _IncompatibilityPicker extends StatefulWidget {
  const _IncompatibilityPicker({required this.card, required this.option});
  final GroupCard card;
  final Map option;
  @override
  State<_IncompatibilityPicker> createState() => _IncompatibilityPickerState();
}

class _IncompatibilityPickerState extends State<_IncompatibilityPicker> {
  String query = '';

  @override
  Widget build(BuildContext context) {
    final o = widget.option, card = widget.card;
    final list = o['incompatibleWith'] as List;
    final search = query.trim().toLowerCase();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 6),
        TextField(
          decoration: const InputDecoration(
            labelText: 'Choix incompatibles : rechercher une option',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (v) => setState(() => query = v),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final group in card.groups)
              for (final other in group['options'] as List)
                if (other['id'] != o['id'] &&
                    (list.contains(other['id']) ||
                        search.isNotEmpty &&
                            '${group['title']} ${other['label']}'
                                .toLowerCase()
                                .contains(search)))
                  FilterChip(
                    label: Text('${group['title']} · ${other['label']}'),
                    selected: list.contains(other['id']),
                    onSelected: card.editing
                        ? (v) => card.onChange(
                            () => v
                                ? list.add(other['id'])
                                : list.remove(other['id']),
                          )
                        : null,
                  ),
          ],
        ),
      ],
    );
  }
}
