import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../core/admin_api.dart';
import '../../shell/operation_records.dart';
import '../allergen_reference.dart';
import '../configuration_validation.dart';
import 'composition_report.dart';
import 'customer_preview.dart';
import 'config_fields.dart';
import 'group_card.dart';
import 'removable_ingredients_section.dart';

/// Full-page configuration editor: product settings, group cards and
/// removable ingredients on the left, customer preview on the right
/// (below and collapsible under 900 px).
class ConfigurationEditor extends StatefulWidget {
  const ConfigurationEditor({
    super.key,
    required this.api,
    required this.product,
    this.embedded = false,
    this.onSaved,
    this.onDirtyChanged,
  });
  final AdminApiClient api;
  final AdminProductRecord product;

  /// Intégré dans une fiche : sans barre de titre ni bouton Fermer ; le succès
  /// est signalé par [onSaved] au lieu de `Navigator.pop`.
  final bool embedded;
  final ValueChanged<String>? onSaved;
  final ValueChanged<bool>? onDirtyChanged;
  @override
  State<ConfigurationEditor> createState() => _ConfigurationEditorState();
}

class _ConfigurationEditorState extends State<ConfigurationEditor> {
  final form = GlobalKey<FormState>();
  // Keeps the preview's own choices when the layout switches columns.
  final previewKey = GlobalKey();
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
  String? variant;
  bool busy = false, dirty = false, uncertain = false;
  String? error;
  dynamic preview;

  /// Référentiel des allergènes ; null tant qu'il n'est pas chargé ou s'il est
  /// indisponible (la saisie libre reste alors possible).
  List<AllergenRef>? allergenReference;
  List<dynamic> get groups => draft['modifierGroups'] as List;
  List<dynamic> get removable =>
      draft['removableIngredients'] as List? ?? const [];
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
          // Always sent: the draft mirrors the stored list ([] clears it).
          'removableIngredients': jsonDecode(
            jsonEncode(p.removableIngredients),
          ),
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
      }
    }
    loadAllergenReference(widget.api).then((items) {
      if (mounted) setState(() => allergenReference = items);
    }, onError: (_) {});
  }

  final groupKeys = <String, GlobalKey>{};

  void scrollTo(dynamic id) {
    final ctx = groupKeys['$id']?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 250),
      );
    }
  }

  void addGroup() {
    final id = 'g-${widget.api.newMutationKey()}';
    change(
      () => groups.insert(0, {
        'id': id,
        'title': 'Nouveau groupe',
        'selection': 'single',
        'step': 1,
        'min': 0,
        'max': 1,
        'options': <dynamic>[],
      }),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => scrollTo(id));
  }

  String summary(Map g) {
    final min = g['min'] as int? ?? 0, max = g['max'] as int? ?? 1;
    final rule = g['selection'] == 'single'
        ? '1 choix'
        : min == 0
        ? "jusqu'à $max"
        : '$min à $max';
    return [
      g['title'],
      rule,
      if (min > 0) 'obligatoire',
      '${(g['options'] as List).length} option(s)',
    ].join(' · ');
  }

  Widget allergens(String label, Map row, String fallbackLabel) {
    final reference = allergenReference;
    // Référentiel absent ou vide : la saisie libre reste possible.
    if (reference == null || !reference.any((a) => a.active)) {
      return field(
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

  /// Groupes devenus toujours affichés parce que leur déclencheur a été supprimé.
  List<String> conditionsLost = const [];

  void setDirty(bool value) {
    if (dirty == value) return;
    dirty = value;
    // Notifié après le frame : change() peut s'exécuter pendant un build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onDirtyChanged?.call(value);
    });
  }

  void change(VoidCallback update) => setState(() {
    final before = {
      for (final g in groups)
        if (g['visibleWhen'] is List) g: [...g['visibleWhen'] as List],
    };
    update();
    setDirty(true);
    preview = null;
    final ids = {
      for (final g in groups)
        for (final o in g['options'] as List) o['id'],
    };
    // Unchecking a trigger is deliberate; only a deleted trigger is reported.
    final lost = [
      for (final MapEntry(key: g, value: triggers) in before.entries)
        if (groups.contains(g) &&
            g['visibleWhen'] == null &&
            !triggers.any(ids.contains))
          '${g['title']}',
    ];
    if (lost.isNotEmpty) conditionsLost = [...conditionsLost, ...lost];
  });

  Widget field(
    String label,
    dynamic initial,
    void Function(String) update, {
    bool integer = false,
    bool allowEmpty = false,
    int minimum = 0,
    int? maximum,
  }) => ConfigField(
    label,
    initial,
    (v) => change(() => update(v)),
    enabled: editing,
    integer: integer,
    allowEmpty: allowEmpty,
    minimum: minimum,
    maximum: maximum,
  );

  List<String> split(String value) => value
      .split(',')
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toSet()
      .toList();

  /// [selection] comes from the customer preview (`modifiers`, `removals`).
  Future<void> run(
    bool save, [
    Map<String, dynamic> selection = const {},
  ]) async {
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
          if (widget.embedded) {
            setDirty(false);
            widget.onSaved?.call(widget.product.id);
          } else {
            Navigator.pop(context);
          }
        }
      } else {
        final result = await widget.api.post(
          '/admin/catalog/products/${widget.product.id}/preview',
          authenticated: true,
          body: {
            'expectedVersion': widget.product.version,
            'quantity': 1,
            if (variant != null) 'variantId': variant,
            'modifiers': const [],
            ...selection,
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
    child: Form(
      key: form,
      child: Scaffold(
        appBar: widget.embedded
            ? null
            : AppBar(
                automaticallyImplyLeading: false,
                title: Text(
                  '${widget.product.name} · version ${widget.product.version}',
                ),
              ),
        body: LayoutBuilder(
          builder: (context, box) {
            if (box.maxWidth >= 900) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(20),
                      child: editor(context),
                    ),
                  ),
                  SizedBox(
                    width: 400,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(0, 20, 20, 20),
                      child: customerSide(),
                    ),
                  ),
                ],
              );
            }
            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  editor(context),
                  const SizedBox(height: 16),
                  ExpansionTile(
                    maintainState: true,
                    tilePadding: EdgeInsets.zero,
                    title: const Text('Aperçu client'),
                    subtitle: const Text('Rendu indicatif du brouillon'),
                    children: [customerSide()],
                  ),
                ],
              ),
            );
          },
        ),
        bottomNavigationBar: actions(context),
      ),
    ),
  );

  Widget editor(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!writable)
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: Text(
              'Consultation et prévisualisation uniquement dans ce périmètre.',
            ),
          ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Réglages du plat', style: theme.textTheme.titleMedium),
                const SizedBox(height: 12),
                field('Nom', draft['name'], (v) => draft['name'] = v),
                field(
                  'Prix de base (XOF)',
                  draft['basePriceMinor'],
                  (v) => draft['basePriceMinor'] = int.tryParse(v) ?? -1,
                  integer: true,
                  maximum: 100000000,
                ),
                field(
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
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text('Groupes d’options', style: theme.textTheme.titleMedium),
        Text(
          'Studio de composition : donnez à chaque groupe sa place dans l’assiette pour publier une formule.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        if (conditionsLost.isNotEmpty)
          Card(
            color: theme.colorScheme.errorContainer,
            child: ListTile(
              leading: const Icon(Icons.warning_amber_rounded),
              title: Text(
                [
                  for (final title in conditionsLost)
                    'Le groupe « $title » est maintenant toujours affiché : son option déclencheuse a été supprimée.',
                ].join('\n'),
              ),
              trailing: IconButton(
                tooltip: 'Masquer l’avertissement',
                icon: const Icon(Icons.close),
                onPressed: () => setState(() => conditionsLost = const []),
              ),
            ),
          ),
        if (writable)
          TextButton.icon(
            onPressed: editing && groups.length < 20 ? addGroup : null,
            icon: const Icon(Icons.add),
            label: const Text('Ajouter un groupe'),
          ),
        if (groups.length >= 2)
          Card(
            child: Column(
              children: [
                for (final g in groups)
                  ListTile(
                    dense: true,
                    title: Text(summary(g as Map)),
                    onTap: () => scrollTo(g['id']),
                  ),
              ],
            ),
          ),
        for (final g in groups)
          Padding(
            key: groupKeys.putIfAbsent('${g['id']}', GlobalKey.new),
            padding: const EdgeInsets.only(bottom: 12),
            child: GroupCard(
              key: ValueKey('${g['id']}'),
              group: g as Map,
              groups: groups,
              writable: writable,
              editing: editing,
              onChange: change,
              allergens: allergens,
              newId: widget.api.newMutationKey,
              error: groupErrors[g['id']],
            ),
          ),
        const SizedBox(height: 12),
        RemovableIngredientsSection(
          removable: removable,
          writable: writable,
          editing: editing,
          onChange: change,
          newId: widget.api.newMutationKey,
        ),
        if (writable) ...[
          const SizedBox(height: 16),
          TextFormField(
            controller: reason,
            enabled: !busy && !uncertain,
            maxLength: 500,
            decoration: const InputDecoration(
              labelText: 'Motif de modification obligatoire',
              errorMaxLines: 3,
            ),
            validator: (v) =>
                (v ?? '').trim().length < 3 || (v ?? '').trim().length > 500
                ? 'Motif de 3 à 500 caractères requis.'
                : null,
          ),
        ],
      ],
    );
  }

  Widget customerSide() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (widget.product.variants.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: DropdownButtonFormField<String>(
            initialValue: variant,
            decoration: const InputDecoration(labelText: 'Variante à vérifier'),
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
        ),
      CustomerPreview(
        key: previewKey,
        draft: draft,
        removable: removable.cast<Map>(),
        // The server prices the saved version, not this draft.
        onCheckPrice: busy || dirty || !current || uncertain
            ? null
            : (selection) => run(false, selection),
        onSelectionChanged: () => setState(() => preview = null),
      ),
      if (dirty)
        const Padding(
          padding: EdgeInsets.only(top: 10),
          child: Text(
            'Enregistre les modifications puis rouvre l’article pour vérifier son nouveau prix serveur.',
          ),
        ),
      if (preview != null)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: switch (preview) {
            {'issues': List _} => CompositionReport(
              productName: widget.product.name,
              preview: preview as Map<String, dynamic>,
            ),
            // Serveur antérieur à la composition.
            _ => RecordDetails(data: preview),
          },
        ),
    ],
  );

  Widget actions(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      child: SafeArea(
        top: false,
        child: Container(
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: theme.colorScheme.outlineVariant),
            ),
          ),
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!current)
                const Text(
                  'La session ou la cuisine a changé. Fermez puis relisez les données.',
                ),
              if (error != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    error!,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              if (conflict)
                const Text(
                  'Fermez et rechargez la version serveur avant une nouvelle édition.',
                ),
              Align(
                alignment: Alignment.centerRight,
                child: Wrap(
                  spacing: 8,
                  children: [
                    if (!widget.embedded)
                      TextButton(
                        onPressed: busy ? null : () => Navigator.pop(context),
                        child: const Text('Fermer'),
                      ),
                    if (writable)
                      FilledButton(
                        onPressed: busy || conflict ? null : () => run(true),
                        child: Text(
                          pending != null
                              ? 'Vérifier l’envoi initial'
                              : 'Enregistrer',
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
