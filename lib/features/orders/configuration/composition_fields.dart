import 'package:flutter/material.dart';

import 'config_fields.dart';

/// Studio de composition : ce qu'un groupe représente dans l'assiette, et ce
/// que chaque choix y met. Les règles sont vérifiées par le serveur
/// (`composition.ts`).
const groupRoles = {
  'base': 'Base',
  'portion': 'Portion',
  'protein': 'Protéine',
  'side': 'Accompagnement',
  'sauce': 'Sauce',
  'extra': 'Supplément',
  'spice': 'Piment',
};

class GroupRoleField extends StatelessWidget {
  const GroupRoleField({
    super.key,
    required this.group,
    required this.editing,
    required this.onChange,
  });
  final Map group;
  final bool editing;
  final DraftChange onChange;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 320,
    child: DropdownButtonFormField<String?>(
      key: ValueKey('role:${group['id']}'),
      isExpanded: true,
      initialValue: group['role'] as String?,
      decoration: const InputDecoration(
        labelText: 'Place dans l’assiette',
        helperText: 'Un groupe « Base » fait du plat une formule à composer.',
        helperMaxLines: 2,
      ),
      items: [
        const DropdownMenuItem(child: Text('Aucune')),
        for (final e in groupRoles.entries)
          DropdownMenuItem(value: e.key, child: Text(e.value)),
      ],
      onChanged: editing
          ? (role) => onChange(() {
              role == null ? group.remove('role') : group['role'] = role;
              // These settings only mean something in their own step.
              for (final o in group['options'] as List) {
                if (role != 'base') (o as Map).remove('mixOf');
                if (role != 'portion') (o as Map).remove('portionPercent');
              }
            })
          : null,
    ),
  );
}

/// What one option puts on the plate: portions, mix, size, delay, pairings
/// and picture.
class CompositionFields extends StatelessWidget {
  const CompositionFields({
    super.key,
    required this.group,
    required this.groups,
    required this.option,
    required this.writable,
    required this.editing,
    required this.onChange,
  });
  final Map group, option;
  final List groups;
  final bool writable, editing;
  final DraftChange onChange;

  @override
  Widget build(BuildContext context) {
    final o = option, role = group['role'];
    final mix = o['mixOf'] as List?;
    final servings = o['servings'] as List? ?? const [];
    final plate = o['plate'] as Map?;
    return ExpansionTile(
      key: ValueKey('composition-toggle:${o['id']}'),
      maintainState: true,
      tilePadding: EdgeInsets.zero,
      shape: const Border(),
      collapsedShape: const Border(),
      title: const Text('Assiette : portion, associations, photo'),
      children: [
        Column(
          key: ValueKey('composition:${o['id']}'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (role == 'portion')
              _number(
                'Taille de la base (%)',
                o['portionPercent'] ?? 100,
                10,
                500,
                // The default (100) is never written.
                (n) => n == 100
                    ? o.remove('portionPercent')
                    : o['portionPercent'] = n,
              ),
            if (role == 'base') ..._mix(mix),
            if (mix == null && role != 'portion' && role != 'spice') ...[
              const Text('Servi dans une assiette (≠ quantité de la recette)'),
              const SizedBox(height: 8),
              for (final s in servings) _serving(s as Map, servings),
              if (writable && servings.length < 5)
                TextButton.icon(
                  onPressed: editing
                      ? () => onChange(
                          () => o['servings'] = [
                            ...servings,
                            {'label': '', 'quantity': 1, 'unit': ''},
                          ],
                        )
                      : null,
                  icon: const Icon(Icons.add),
                  label: const Text('Ajouter une portion servie'),
                ),
            ],
            SizedBox(
              width: 260,
              child: ConfigField(
                'Préparation en plus (minutes, facultatif)',
                o['extraPrepMinutes'] ?? '',
                (v) => onChange(
                  () => v.trim().isEmpty
                      ? o.remove('extraPrepMinutes')
                      : o['extraPrepMinutes'] = int.tryParse(v) ?? 0,
                ),
                enabled: editing,
                integer: true,
                allowEmpty: true,
                minimum: 1,
                maximum: 1440,
              ),
            ),
            ConfigField(
              'Photo détourée (adresse https, facultatif)',
              o['imageUrl'] ?? '',
              (v) => onChange(() => setOptionalText(o, 'imageUrl', v)),
              enabled: editing,
              validator: (v) =>
                  (v ?? '').trim().isEmpty ||
                      RegExp(r'^https?://').hasMatch(v!.trim())
                  ? null
                  : 'Adresse https attendue.',
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Placer ce choix à la main sur l’assiette'),
              value: plate != null,
              onChanged: editing
                  ? (v) => onChange(
                      () => v
                          ? o['plate'] = {
                              'x': 50,
                              'y': 50,
                              'scale': 40,
                              'layer': 2,
                            }
                          : o.remove('plate'),
                    )
                  : null,
            ),
            if (plate != null)
              Wrap(
                spacing: 8,
                children: [
                  _number('Gauche → droite (%)', plate['x'], 0, 100, (n) {
                    plate['x'] = n;
                  }),
                  _number('Haut → bas (%)', plate['y'], 0, 100, (n) {
                    plate['y'] = n;
                  }),
                  _number('Largeur (%)', plate['scale'], 10, 100, (n) {
                    plate['scale'] = n;
                  }),
                  _number('Plan (0 = fond)', plate['layer'], 0, 9, (n) {
                    plate['layer'] = n;
                  }),
                ],
              ),
            if (writable)
              OptionPicker(
                label: 'Conseillé avec : rechercher une option',
                field: 'pairsWith',
                option: o,
                groups: groups,
                editing: editing,
                onChange: onChange,
              ),
          ],
        ),
      ],
    );
  }

  Widget _number(
    String label,
    dynamic initial,
    int min,
    int max,
    ValueChanged<int> update,
  ) => SizedBox(
    width: 180,
    child: ConfigField(
      label,
      initial,
      // Out of range on purpose: the form refuses it before the server does.
      (v) => onChange(() => update(int.tryParse(v) ?? -1)),
      enabled: editing,
      integer: true,
      minimum: min,
      maximum: max,
    ),
  );

  Widget _serving(Map s, List servings) => Wrap(
    key: ObjectKey(s),
    spacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      SizedBox(
        width: 200,
        child: ConfigField(
          'Aliment',
          s['label'],
          (v) => onChange(() => s['label'] = v.trim()),
          enabled: editing,
          maxLength: 60,
        ),
      ),
      _number('Quantité servie', s['quantity'], 1, 100000, (n) {
        s['quantity'] = n;
      }),
      SizedBox(
        width: 120,
        child: ConfigField(
          'Unité',
          s['unit'],
          (v) => onChange(() => s['unit'] = v.trim()),
          enabled: editing,
          maxLength: 20,
        ),
      ),
      if (writable)
        IconButton(
          tooltip: 'Retirer la portion ${s['label']}',
          icon: const Icon(Icons.delete_outline),
          onPressed: editing
              ? () => onChange(() {
                  final next = [...servings]..remove(s);
                  next.isEmpty
                      ? option.remove('servings')
                      : option['servings'] = next;
                })
              : null,
        ),
    ],
  );

  List<Widget> _mix(List? mix) {
    final bases = [
      for (final other in group['options'] as List)
        if (other != option && other['mixOf'] == null) other as Map,
    ];
    return [
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Mélange moitié-moitié'),
        subtitle: const Text(
          'Une demi-portion de chaque base, au prix de cette option.',
        ),
        value: mix != null,
        onChanged: editing && (mix != null || bases.length > 1)
            ? (v) => onChange(() {
                if (v) {
                  option
                    ..['mixOf'] = [bases[0]['id'], bases[1]['id']]
                    ..remove('servings');
                } else {
                  option.remove('mixOf');
                }
              })
            : null,
      ),
      if (mix != null)
        Wrap(
          spacing: 8,
          children: [
            for (var i = 0; i < 2; i++)
              SizedBox(
                width: 220,
                child: DropdownButtonFormField<String>(
                  key: ValueKey('mix:$i:${mix.elementAtOrNull(i)}'),
                  isExpanded: true,
                  initialValue:
                      bases.any((b) => b['id'] == mix.elementAtOrNull(i))
                      ? mix[i] as String
                      : null,
                  decoration: InputDecoration(labelText: 'Moitié ${i + 1}'),
                  items: [
                    for (final b in bases)
                      DropdownMenuItem(
                        value: '${b['id']}',
                        child: Text('${b['label']}'),
                      ),
                  ],
                  onChanged: editing
                      ? (v) => onChange(() {
                          final other = mix.elementAtOrNull(1 - i);
                          option['mixOf'] = [
                            for (final id in i == 0 ? [v, other] : [other, v])
                              ?id,
                          ];
                        })
                      : null,
                ),
              ),
          ],
        ),
    ];
  }
}

/// Other options linked to this one: search instead of listing every option.
class OptionPicker extends StatefulWidget {
  const OptionPicker({
    super.key,
    required this.label,
    required this.field,
    required this.option,
    required this.groups,
    required this.editing,
    required this.onChange,
  });
  final String label, field;
  final Map option;
  final List groups;
  final bool editing;
  final DraftChange onChange;
  @override
  State<OptionPicker> createState() => _OptionPickerState();
}

class _OptionPickerState extends State<OptionPicker> {
  String query = '';

  @override
  Widget build(BuildContext context) {
    final o = widget.option;
    final list = o[widget.field] as List? ?? const [];
    final search = query.trim().toLowerCase();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 6),
        TextField(
          decoration: InputDecoration(
            labelText: widget.label,
            prefixIcon: const Icon(Icons.search),
          ),
          onChanged: (v) => setState(() => query = v),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final group in widget.groups)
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
                    onSelected: widget.editing
                        ? (v) => widget.onChange(() {
                            final next = [...list]..remove(other['id']);
                            if (v) next.add(other['id']);
                            next.isEmpty && widget.field == 'pairsWith'
                                ? o.remove('pairsWith')
                                : o[widget.field] = next;
                          })
                        : null,
                  ),
          ],
        ),
      ],
    );
  }
}
