import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../shell/operation_records.dart';

/// Configuration uses the shared versioned catalogue endpoint and pricing engine.
class CatalogConfigurationPage extends StatefulWidget {
  const CatalogConfigurationPage({super.key, required this.api});
  final AdminApiClient api;
  @override
  State<CatalogConfigurationPage> createState() =>
      _CatalogConfigurationPageState();
}

class _CatalogConfigurationPageState extends State<CatalogConfigurationPage> {
  late final AdminCatalogController controller;
  @override
  void initState() {
    super.initState();
    controller = AdminCatalogController(
      widget.api,
      kitchenId: widget.api.kitchenScope.selectedId,
    )..load();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<void> edit(AdminProductRecord product) async {
    final revision = widget.api.kitchenScope.revision;
    try {
      final data = await widget.api.get(
        '/admin/catalog/products/${product.id}',
        authenticated: true,
      );
      if (!mounted || revision != widget.api.kitchenScope.revision) return;
      if (data is! Map<String, dynamic>) throw const FormatException();
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => ConfigurationDialog(
          api: widget.api,
          product: AdminProductRecord.fromJson(data),
        ),
      );
      if (mounted) await controller.load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e is AdminApiException
                  ? e.message
                  : 'Configuration indisponible.',
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) => ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text('Food Builder', style: Theme.of(context).textTheme.headlineSmall),
        const Text(
          'Options, contraintes et allergènes du catalogue serveur. Les prix sont recalculés par NestJS.',
        ),
        const SizedBox(height: 14),
        TextField(
          onChanged: controller.searchChanged,
          decoration: const InputDecoration(labelText: 'Rechercher un article'),
        ),
        if (controller.loading) const LinearProgressIndicator(),
        if (controller.error != null) Text(controller.error!),
        if (!controller.loading && controller.items.isEmpty)
          const Text('Aucun article dans cette cuisine.'),
        for (final p in controller.items)
          Card(
            child: ListTile(
              title: Text(p.name),
              subtitle: Text(
                '${p.modifierGroups.length} groupes · version ${p.version}',
              ),
              trailing: TextButton(
                onPressed: controller.busy ? null : () => edit(p),
                child: const Text('Configurer / vérifier le prix'),
              ),
            ),
          ),
        Wrap(
          children: [
            TextButton(
              onPressed: controller.query.page > 1 && !controller.busy
                  ? () => controller.goToPage(controller.query.page - 1)
                  : null,
              child: const Text('Précédent'),
            ),
            TextButton(
              onPressed: controller.query.hasNext && !controller.busy
                  ? () => controller.goToPage(controller.query.page + 1)
                  : null,
              child: const Text('Suivant'),
            ),
            TextButton(
              onPressed: controller.busy ? null : controller.load,
              child: const Text('Actualiser'),
            ),
          ],
        ),
      ],
    ),
  );
}

class ConfigurationDialog extends StatefulWidget {
  const ConfigurationDialog({
    super.key,
    required this.api,
    required this.product,
  });
  final AdminApiClient api;
  final AdminProductRecord product;
  @override
  State<ConfigurationDialog> createState() => _ConfigurationDialogState();
}

class _ConfigurationDialogState extends State<ConfigurationDialog> {
  final form = GlobalKey<FormState>();
  final reason = TextEditingController();
  late final Map<String, dynamic> draft;
  late final int revision;
  late final String mutationKey;
  final selected = <String>{};
  String? variant;
  bool busy = false, dirty = false, uncertain = false;
  String? error;
  dynamic preview;
  List<dynamic> get groups => draft['modifierGroups'] as List;
  bool get writable =>
      widget.api.allows('catalog.write') &&
      widget.api.kitchenScope.selectedId != null;
  @override
  void initState() {
    super.initState();
    final p = widget.product;
    revision = widget.api.kitchenScope.revision;
    mutationKey = widget.api.newMutationKey();
    draft = {
      'expectedVersion': p.version,
      'name': p.name,
      'basePriceMinor': p.basePriceMinor,
      'available': p.available,
      'prepMinutes': p.prepMinutes,
      'configurable': p.configurable,
      'allergens': [...p.allergens],
      'modifierGroups': jsonDecode(jsonEncode(p.modifierGroups)),
    };
    for (final g in groups) {
      for (final o in g['options'] as List) {
        o['allergens'] ??= <String>[];
        o['incompatibleWith'] ??= <String>[];
        o['requiresOptionIds'] ??= <String>[];
      }
    }
  }

  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  void change(VoidCallback update) => setState(() {
    update();
    dirty = true;
    preview = null;
  });
  Widget text(
    String label,
    dynamic initial,
    void Function(String) update, {
    bool integer = false,
    bool allowEmpty = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextFormField(
      initialValue: '$initial',
      enabled: writable && !busy && !uncertain,
      decoration: InputDecoration(labelText: label),
      keyboardType: integer ? TextInputType.number : TextInputType.text,
      validator: (v) => allowEmpty && (v?.trim().isEmpty ?? true)
          ? null
          : (v?.trim().isEmpty ?? true) ||
                integer && (int.tryParse(v!) == null || int.parse(v) < 0)
          ? 'Valeur invalide.'
          : null,
      onChanged: (v) => change(() => update(v)),
    ),
  );
  List<String> split(String value) => value
      .split(',')
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toSet()
      .toList();
  Future<void> run(bool save) async {
    if (busy || revision != widget.api.kitchenScope.revision) return;
    if (save &&
        (!writable ||
            uncertain ||
            !form.currentState!.validate() ||
            reason.text.trim().length < 3)) {
      setState(
        () => error =
            'Vérifie les champs et indique un motif de 3 caractères minimum.',
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
      preview = null;
    });
    try {
      if (save) {
        await widget.api.request(
          'PATCH',
          '/admin/catalog/products/${widget.product.id}/configuration',
          authenticated: true,
          idempotencyKey: mutationKey,
          body: {...draft, 'reason': reason.text.trim()},
        );
        if (mounted && revision == widget.api.kitchenScope.revision) {
          Navigator.pop(context);
        }
      } else {
        final result = await widget.api.post(
          '/admin/catalog/products/${widget.product.id}/preview',
          authenticated: true,
          body: {
            'expectedVersion': widget.product.version,
            'quantity': 1,
            if (variant != null) 'variantId': variant,
            'modifiers': [
              for (final g in groups)
                for (final o in g['options'] as List)
                  if (selected.contains(o['id']))
                    {'groupId': g['id'], 'optionId': o['id']},
            ],
          },
        );
        if (mounted && revision == widget.api.kitchenScope.revision) {
          setState(() => preview = result);
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          uncertain =
              save &&
              e is AdminApiException &&
              (e.statusCode == 0 || e.statusCode >= 500);
          error = uncertain
              ? 'Résultat incertain. Ferme et relis la version serveur avant toute nouvelle modification.'
              : e is AdminApiException
              ? e.message
              : 'Configuration indisponible.';
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      title: Text('${widget.product.name} · version ${widget.product.version}'),
      content: SizedBox(
        width: 720,
        child: SingleChildScrollView(
          child: Form(
            key: form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (error != null) Text(error!),
                if (!writable)
                  const Text(
                    'Consultation et prévisualisation uniquement dans ce périmètre.',
                  ),
                text('Nom', draft['name'], (v) => draft['name'] = v),
                text(
                  'Prix de base (XOF)',
                  draft['basePriceMinor'],
                  (v) => draft['basePriceMinor'] = int.tryParse(v) ?? -1,
                  integer: true,
                ),
                text(
                  'Préparation (minutes)',
                  draft['prepMinutes'],
                  (v) => draft['prepMinutes'] = int.tryParse(v) ?? -1,
                  integer: true,
                ),
                for (final key in ['available', 'configurable'])
                  SwitchListTile(
                    title: Text(
                      key == 'available' ? 'Disponible' : 'Personnalisable',
                    ),
                    value: draft[key] == true,
                    onChanged: writable && !busy && !uncertain
                        ? (v) => change(() => draft[key] = v)
                        : null,
                  ),
                text(
                  'Allergènes vérifiés (séparés par une virgule)',
                  (draft['allergens'] as List).join(', '),
                  (v) => draft['allergens'] = split(v),
                  allowEmpty: true,
                ),
                for (final g in groups)
                  Card(
                    key: ValueKey(g['id']),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        children: [
                          text(
                            'Nom du groupe',
                            g['title'],
                            (v) => g['title'] = v,
                          ),
                          DropdownButtonFormField<String>(
                            initialValue: g['selection'] as String,
                            decoration: const InputDecoration(
                              labelText: 'Sélection',
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'single',
                                child: Text('Un seul choix'),
                              ),
                              DropdownMenuItem(
                                value: 'multiple',
                                child: Text('Plusieurs choix'),
                              ),
                            ],
                            onChanged: writable && !busy && !uncertain
                                ? (v) => change(() => g['selection'] = v)
                                : null,
                          ),
                          text(
                            'Minimum de choix',
                            g['min'],
                            (v) => g['min'] = int.tryParse(v) ?? -1,
                            integer: true,
                          ),
                          text(
                            'Maximum de choix',
                            g['max'],
                            (v) => g['max'] = int.tryParse(v) ?? -1,
                            integer: true,
                          ),
                          for (final o in g['options'] as List)
                            Card(
                              key: ValueKey(o['id']),
                              child: Padding(
                                padding: const EdgeInsets.all(10),
                                child: Column(
                                  children: [
                                    text(
                                      'Nom de l’option',
                                      o['label'],
                                      (v) => o['label'] = v,
                                    ),
                                    text(
                                      'Supplément (XOF)',
                                      o['priceDelta'],
                                      (v) => o['priceDelta'] =
                                          int.tryParse(v) ?? -1,
                                      integer: true,
                                    ),
                                    text(
                                      'Allergènes de l’option (virgules)',
                                      (o['allergens'] as List).join(', '),
                                      (v) => o['allergens'] = split(v),
                                      allowEmpty: true,
                                    ),
                                    SwitchListTile(
                                      title: const Text('Option disponible'),
                                      value: o['available'] == true,
                                      onChanged: writable && !busy && !uncertain
                                          ? (v) =>
                                                change(() => o['available'] = v)
                                          : null,
                                    ),
                                    CheckboxListTile(
                                      title: const Text(
                                        'Choisir pour vérifier le prix serveur',
                                      ),
                                      value: selected.contains(o['id']),
                                      onChanged: busy || dirty
                                          ? null
                                          : (v) => setState(() {
                                              v == true
                                                  ? selected.add(
                                                      o['id'] as String,
                                                    )
                                                  : selected.remove(o['id']);
                                              preview = null;
                                            }),
                                    ),
                                    if ((o['incompatibleWith'] as List)
                                        .isNotEmpty)
                                      Text(
                                        'Incompatibilités conservées : ${displayValue(o['incompatibleWith'])}',
                                      ),
                                    if (writable)
                                      ExpansionTile(
                                        title: const Text(
                                          'Choix incompatibles',
                                        ),
                                        children: [
                                          Wrap(
                                            spacing: 8,
                                            children: [
                                              for (final otherGroup in groups)
                                                for (final other
                                                    in otherGroup['options']
                                                        as List)
                                                  if (other['id'] != o['id'])
                                                    FilterChip(
                                                      label: Text(
                                                        '${otherGroup['title']} · ${other['label']}',
                                                      ),
                                                      selected:
                                                          (o['incompatibleWith']
                                                                  as List)
                                                              .contains(
                                                                other['id'],
                                                              ),
                                                      onSelected:
                                                          busy || uncertain
                                                          ? null
                                                          : (v) => change(() {
                                                              final list =
                                                                  o['incompatibleWith']
                                                                      as List;
                                                              v
                                                                  ? list.add(
                                                                      other['id'],
                                                                    )
                                                                  : list.remove(
                                                                      other['id'],
                                                                    );
                                                            }),
                                                    ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    if ((o['requiresOptionIds'] as List)
                                        .isNotEmpty)
                                      Text(
                                        'Choix requis : ${displayValue(o['requiresOptionIds'])}',
                                      ),
                                    if (writable)
                                      ExpansionTile(
                                        title: const Text(
                                          'Choix requis (tous)',
                                        ),
                                        children: [
                                          Wrap(
                                            spacing: 8,
                                            children: [
                                              for (final otherGroup in groups)
                                                for (final other
                                                    in otherGroup['options']
                                                        as List)
                                                  if (other['id'] != o['id'])
                                                    FilterChip(
                                                      label: Text(
                                                        '${otherGroup['title']} · ${other['label']}',
                                                      ),
                                                      selected:
                                                          (o['requiresOptionIds']
                                                                  as List)
                                                              .contains(
                                                                other['id'],
                                                              ),
                                                      onSelected:
                                                          busy || uncertain
                                                          ? null
                                                          : (v) => change(() {
                                                              final list =
                                                                  o['requiresOptionIds']
                                                                      as List;
                                                              v
                                                                  ? list.add(
                                                                      other['id'],
                                                                    )
                                                                  : list.remove(
                                                                      other['id'],
                                                                    );
                                                            }),
                                                    ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    if (writable)
                                      TextButton(
                                        onPressed: busy || uncertain
                                            ? null
                                            : () => change(() {
                                                (g['options'] as List).remove(
                                                  o,
                                                );
                                                selected.remove(o['id']);
                                                for (final group in groups) {
                                                  for (final option
                                                      in group['options']
                                                          as List) {
                                                    (option['incompatibleWith']
                                                            as List)
                                                        .remove(o['id']);
                                                    (option['requiresOptionIds']
                                                            as List)
                                                        .remove(o['id']);
                                                  }
                                                }
                                              }),
                                        child: const Text(
                                          'Retirer l’option et ses liens',
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          if (writable)
                            Wrap(
                              children: [
                                TextButton(
                                  onPressed: busy || uncertain
                                      ? null
                                      : () => change(
                                          () => (g['options'] as List).add({
                                            'id':
                                                'o-${widget.api.newMutationKey()}',
                                            'label': 'Nouvelle option',
                                            'priceDelta': 0,
                                            'available': true,
                                            'allergens': <String>[],
                                            'incompatibleWith': <String>[],
                                            'requiresOptionIds': <String>[],
                                          }),
                                        ),
                                  child: const Text('Ajouter une option'),
                                ),
                                TextButton(
                                  onPressed: busy || uncertain
                                      ? null
                                      : () => change(() {
                                          final ids = (g['options'] as List)
                                              .map((o) => o['id'])
                                              .toSet();
                                          groups.remove(g);
                                          selected.removeAll(ids);
                                          for (final group in groups) {
                                            for (final option
                                                in group['options'] as List) {
                                              (option['incompatibleWith']
                                                      as List)
                                                  .removeWhere(ids.contains);
                                              (option['requiresOptionIds']
                                                      as List)
                                                  .removeWhere(ids.contains);
                                            }
                                          }
                                        }),
                                  child: const Text(
                                    'Retirer le groupe et ses liens',
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                if (writable)
                  TextButton(
                    onPressed: busy || uncertain || groups.length >= 20
                        ? null
                        : () => change(
                            () => groups.add({
                              'id': 'g-${widget.api.newMutationKey()}',
                              'title': 'Nouveau groupe',
                              'selection': 'single',
                              'min': 0,
                              'max': 1,
                              'options': <dynamic>[],
                            }),
                          ),
                    child: const Text('Ajouter un groupe'),
                  ),
                if (widget.product.variants.isNotEmpty)
                  DropdownButtonFormField<String>(
                    initialValue: variant,
                    decoration: const InputDecoration(
                      labelText: 'Variante à vérifier',
                    ),
                    items: [
                      for (final v in widget.product.variants)
                        DropdownMenuItem(
                          value: '${v['id']}',
                          child: Text('${v['name']}'),
                        ),
                    ],
                    onChanged: busy
                        ? null
                        : (v) => setState(() {
                            variant = v;
                            preview = null;
                          }),
                  ),
                if (dirty)
                  const Text(
                    'Enregistre les modifications puis rouvre l’article pour vérifier son nouveau prix serveur.',
                  ),
                if (preview != null) RecordDetails(data: preview),
                if (writable)
                  TextField(
                    controller: reason,
                    enabled: !busy && !uncertain,
                    maxLength: 500,
                    decoration: const InputDecoration(
                      labelText: 'Motif de modification obligatoire',
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('Fermer'),
        ),
        OutlinedButton(
          onPressed: busy || dirty ? null : () => run(false),
          child: const Text('Vérifier le prix serveur'),
        ),
        if (writable)
          FilledButton(
            onPressed: busy || uncertain ? null : () => run(true),
            child: const Text('Enregistrer'),
          ),
      ],
    ),
  );
}
