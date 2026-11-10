import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../shell/operation_records.dart';
import 'allergen_reference.dart';
import 'configuration_validation.dart';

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
        Row(
          children: [
            Expanded(
              child: Text(
                'Food Builder',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            ),
            TextButton.icon(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => AllergenReferenceDialog(api: widget.api),
              ),
              icon: const Icon(Icons.health_and_safety_outlined),
              label: const Text('Référentiel allergènes'),
            ),
          ],
        ),
        const Text(
          'Options, contraintes et allergènes du catalogue. La prévisualisation calcule le prix sans valider le stock ni ouvrir les commandes.',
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
  late final int revision, session;
  bool conflict = false;
  final groupErrors = <String, String>{};
  String get path =>
      '/admin/catalog/products/${widget.product.id}/configuration';
  AdminCatalogWrite? get pending => widget.api.pendingCatalogWrite(path);
  bool get current =>
      revision == widget.api.kitchenScope.revision &&
      session == widget.api.sessionVersion.value;
  final selected = <String>{};
  String? variant;
  bool busy = false, dirty = false, uncertain = false;
  String? error;
  dynamic preview;

  /// Référentiel des allergènes ; null tant qu'il n'est pas chargé ou s'il est
  /// indisponible (la saisie libre reste alors possible).
  List<AllergenRef>? allergenReference;
  List<dynamic> get groups => draft['modifierGroups'] as List;
  bool get editing => writable && !busy && !uncertain && !conflict;
  bool get writable =>
      current &&
      widget.product.status != 'ARCHIVED' &&
      widget.api.allows('catalog.write') &&
      widget.api.kitchenScope.selectedId != null;
  @override
  void initState() {
    super.initState();
    final p = widget.product;
    revision = widget.api.kitchenScope.revision;
    session = widget.api.sessionVersion.value;
    widget.api.kitchenScope.addListener(contextChanged);
    widget.api.sessionVersion.addListener(contextChanged);
    draft =
        pending?.body ??
        {
          'expectedVersion': p.version,
          'name': p.name,
          'basePriceMinor': p.basePriceMinor,
          'available': p.available,
          'prepMinutes': p.prepMinutes,
          'configurable': p.configurable,
          'allergens': [...p.allergens],
          'modifierGroups': jsonDecode(jsonEncode(p.modifierGroups)),
        };
    reason.text = pending?.body['reason'] as String? ?? '';
    uncertain = pending != null;
    variant =
        p.variants
                .where((v) => v['available'] == true && v['isDefault'] == true)
                .firstOrNull?['id']
            as String?;
    variant ??=
        p.variants.where((v) => v['available'] == true).firstOrNull?['id']
            as String?;
    for (final g in groups) {
      g['step'] ??= 1;
      for (final o in g['options'] as List) {
        o['allergens'] ??= <String>[];
        o['incompatibleWith'] ??= <String>[];
        if (o['isDefault'] == true) selected.add(o['id'] as String);
      }
    }
    loadAllergenReference(widget.api).then((items) {
      if (mounted) setState(() => allergenReference = items);
    }, onError: (_) {});
  }

  Widget allergens(String label, Map row, String fallbackLabel) {
    final reference = allergenReference;
    // Référentiel absent ou vide : la saisie libre reste possible.
    if (reference == null || !reference.any((a) => a.active)) {
      return text(
        fallbackLabel,
        (row['allergens'] as List).join(', '),
        (v) => row['allergens'] = split(v),
        allowEmpty: true,
      );
    }
    return AllergenPicker(
      label: label,
      reference: reference,
      selected: [...(row['allergens'] as List).cast<String>()],
      enabled: editing,
      onChanged: (next) => change(() => row['allergens'] = next),
    );
  }

  void contextChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.api.kitchenScope.removeListener(contextChanged);
    widget.api.sessionVersion.removeListener(contextChanged);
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
    int minimum = 0,
    int? maximum,
    int? maxLength,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextFormField(
      initialValue: '$initial',
      enabled: editing,
      decoration: InputDecoration(
        label: Text(label, maxLines: 2),
        errorMaxLines: 3,
      ),
      keyboardType: integer ? TextInputType.number : TextInputType.text,
      validator: (v) => maxLength != null && (v?.trim().length ?? 0) > maxLength
          ? '$maxLength caractères maximum.'
          : allowEmpty && (v?.trim().isEmpty ?? true)
          ? null
          : (v?.trim().isEmpty ?? true) ||
                integer &&
                    (int.tryParse(v!) == null ||
                        int.parse(v) < minimum ||
                        (maximum != null && int.parse(v) > maximum))
          ? 'Valeur invalide.'
          : null,
      onChanged: (v) => change(() => update(v)),
    ),
  );
  Widget reorderControls(List rows, dynamic row, String noun) => Wrap(
    children: [
      IconButton(
        tooltip: 'Monter $noun',
        icon: const Icon(Icons.arrow_upward),
        onPressed:
            !writable || busy || uncertain || conflict || rows.indexOf(row) == 0
            ? null
            : () => change(() {
                final index = rows.indexOf(row);
                rows.removeAt(index);
                rows.insert(index - 1, row);
              }),
      ),
      IconButton(
        tooltip: 'Descendre $noun',
        icon: const Icon(Icons.arrow_downward),
        onPressed:
            !writable ||
                busy ||
                uncertain ||
                rows.indexOf(row) == rows.length - 1
            ? null
            : () => change(() {
                final index = rows.indexOf(row);
                rows.removeAt(index);
                rows.insert(index + 1, row);
              }),
      ),
    ],
  );
  List<String> split(String value) => value
      .split(',')
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toSet()
      .toList();
  Future<void> run(bool save) async {
    if (busy || !current) return;
    if (save && pending == null) {
      final valid = form.currentState!.validate();
      groupErrors
        ..clear()
        ..addAll(configurationIssues(groups));
      if (!writable || !valid || groupErrors.isNotEmpty) {
        setState(
          () => error = 'Corrigez les champs et les contraintes signalés près des groupes.',
        );
        return;
      }
    }
    setState(() {
      busy = true;
      error = null;
      preview = null;
    });
    try {
      if (save) {
        await widget.api.saveRecoverable(
          'PATCH',
          path,
          pending?.body ?? {...draft, 'reason': reason.text.trim()},
          resume: pending != null,
        );
        if (mounted && current) {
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
        if (mounted && current) {
          setState(() => preview = result);
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          uncertain = pending != null;
          conflict =
              save &&
              !uncertain &&
              e is AdminApiException &&
              e.statusCode == 409;
          error = uncertain
              ? 'Résultat incertain. Vérifiez uniquement l’envoi initial ; les valeurs et la clé sont conservées.'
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
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text('${widget.product.name} · version ${widget.product.version}'),
      content: SizedBox(
        width: 720,
        child: SingleChildScrollView(
          child: Form(
            key: form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!current)
                  const Text(
                    'La session ou la cuisine a changé. Fermez puis relisez les données.',
                  ),
                if (error != null)
                  Semantics(liveRegion: true, child: Text(error!)),
                if (conflict)
                  const Text(
                    'Fermez et rechargez la version serveur avant une nouvelle édition.',
                  ),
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
                  maximum: 100000000,
                ),
                text(
                  'Préparation (minutes)',
                  draft['prepMinutes'],
                  (v) => draft['prepMinutes'] = int.tryParse(v) ?? -1,
                  integer: true,
                  minimum: 1,
                  maximum: 1440,
                ),
                SwitchListTile(
                  title: const Text('Disponible'),
                  value: draft['available'] == true,
                  onChanged: editing
                      ? (v) => change(() => draft['available'] = v)
                      : null,
                ),
                // Groups are only reachable through the configurator, so the
                // API keeps the product configurable while groups exist.
                SwitchListTile(
                  title: const Text('Personnalisable'),
                  subtitle: groups.isEmpty
                      ? null
                      : const Text(
                          'Toujours actif tant que des groupes d’options existent.',
                        ),
                  value: draft['configurable'] == true || groups.isNotEmpty,
                  onChanged: editing && groups.isEmpty
                      ? (v) => change(() => draft['configurable'] = v)
                      : null,
                ),
                allergens(
                  'Allergènes déclarés',
                  draft,
                  'Allergènes déclarés (séparés par une virgule)',
                ),
                for (final g in groups)
                  Container(
                    key: ValueKey(g['id']),
                    decoration: BoxDecoration(
                      border: Border.all(color: const Color(0xFFEAECF0)),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        children: [
                          text(
                            'Nom du groupe',
                            g['title'],
                            (v) => g['title'] = v,
                          ),
                          text(
                            'Aide affichée au client (facultatif)',
                            g['subtitle'] ?? '',
                            (v) => setOptionalText(g as Map, 'subtitle', v),
                            allowEmpty: true,
                            maxLength: 160,
                          ),
                          if (groupErrors[g['id']] != null)
                            Text(
                              groupErrors[g['id']]!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          Text(
                            (g['min'] as int) > 0
                                ? 'Choix obligatoire'
                                : 'Choix facultatif',
                          ),
                          reorderControls(groups, g, 'le groupe'),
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
                            onChanged: editing
                                ? (v) => change(() {
                                    g['selection'] = v;
                                    // A single choice can never exceed 1.
                                    if (v == 'single') {
                                      g['max'] = 1;
                                      if ((g['min'] as int? ?? 0) > 1) {
                                        g['min'] = 1;
                                      }
                                    }
                                  })
                                : null,
                          ),
                          text(
                            'Étape du configurateur (1 à 20)',
                            g['step'] ?? 1,
                            (v) => g['step'] = int.tryParse(v) ?? 0,
                            integer: true,
                            minimum: 1,
                            maximum: 20,
                          ),
                          KeyedSubtree(
                            key: ValueKey('${g['id']}:${g['selection']}'),
                            child: Column(
                              children: [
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
                              ],
                            ),
                          ),
                          for (final o in g['options'] as List)
                            Container(
                              key: ValueKey(o['id']),
                              decoration: const BoxDecoration(
                                border: Border(
                                  top: BorderSide(color: Color(0xFFEAECF0)),
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(10),
                                child: Column(
                                  children: [
                                    reorderControls(
                                      g['options'] as List,
                                      o,
                                      'l’option',
                                    ),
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
                                    allergens(
                                      'Allergènes de l’option',
                                      o as Map,
                                      'Allergènes de l’option (virgules)',
                                    ),
                                    text(
                                      'Note client si indisponible (facultatif)',
                                      o['note'] ?? '',
                                      (v) => setOptionalText(o, 'note', v),
                                      allowEmpty: true,
                                      maxLength: 120,
                                    ),
                                    SwitchListTile(
                                      title: const Text('Option disponible'),
                                      value: o['available'] == true,
                                      onChanged: editing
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
                                    SwitchListTile(
                                      title: const Text('Choix par défaut'),
                                      value: o['isDefault'] == true,
                                      onChanged: editing
                                          ? (v) =>
                                                change(() => o['isDefault'] = v)
                                          : null,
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
                                                          busy ||
                                                              uncertain ||
                                                              conflict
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
                                    if (writable)
                                      TextButton(
                                        onPressed: busy || uncertain || conflict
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
                                                  }
                                                }
                                              }),
                                        child: const Text(
                                          'Retirer l’option et ses incompatibilités',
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
                                  onPressed: busy || uncertain || conflict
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
                                          }),
                                        ),
                                  child: const Text('Ajouter une option'),
                                ),
                                TextButton(
                                  onPressed: busy || uncertain || conflict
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
                                            }
                                          }
                                        }),
                                  child: const Text('Retirer le groupe'),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                if (writable)
                  TextButton(
                    onPressed:
                        busy || uncertain || conflict || groups.length >= 20
                        ? null
                        : () => change(
                            () => groups.add({
                              'id': 'g-${widget.api.newMutationKey()}',
                              'title': 'Nouveau groupe',
                              'selection': 'single',
                              'step': 1,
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
                  TextFormField(
                    controller: reason,
                    enabled: !busy && !uncertain,
                    maxLength: 500,
                    decoration: const InputDecoration(
                      labelText: 'Motif de modification obligatoire',
                      errorMaxLines: 3,
                    ),
                    validator: (v) =>
                        (v ?? '').trim().length < 3 ||
                            (v ?? '').trim().length > 500
                        ? 'Motif de 3 à 500 caractères requis.'
                        : null,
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
          onPressed: busy || dirty || !current || uncertain
              ? null
              : () => run(false),
          child: const Text('Vérifier le prix serveur'),
        ),
        if (writable)
          FilledButton(
            onPressed: busy || conflict ? null : () => run(true),
            child: Text(
              pending != null ? 'Vérifier l’envoi initial' : 'Enregistrer',
            ),
          ),
      ],
    ),
  );
}

/// Optional customer-facing text: blank removes the key (the API refuses
/// empty strings).
void setOptionalText(Map row, String key, String value) {
  final trimmed = value.trim();
  trimmed.isEmpty ? row.remove(key) : row[key] = trimmed;
}
