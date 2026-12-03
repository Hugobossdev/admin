import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../ui/admin_tokens.dart';

/// Allergène du référentiel Core API (`GET /admin/allergens`).
/// Les produits et options déclarent les allergènes par leur nom.
class AllergenRef {
  const AllergenRef({
    required this.id,
    required this.code,
    required this.name,
    required this.active,
  });
  final String id, code, name;
  final bool active;

  static AllergenRef? tryParse(Object? json) {
    if (json is! Map) return null;
    final id = json['id'], code = json['code'], name = json['name'];
    if (id is! String || code is! String || name is! String) return null;
    return AllergenRef(
      id: id,
      code: code,
      name: name,
      active: json['active'] != false,
    );
  }
}

String _norm(String value) => value.trim().toLowerCase();

/// Charge tout le référentiel (pages de 100, 20 pages au plus).
Future<List<AllergenRef>> loadAllergenReference(AdminApiClient api) async {
  final items = <AllergenRef>[];
  for (var page = 1; page <= 20; page++) {
    final payload = await api.get(
      '/admin/allergens?page=$page&limit=100',
      authenticated: true,
    );
    if (payload is! Map || payload['items'] is! List) {
      throw const FormatException('Référentiel allergènes illisible.');
    }
    items.addAll((payload['items'] as List).map(AllergenRef.tryParse).nonNulls);
    if (payload['hasMore'] != true) break;
  }
  return items;
}

/// Puces des allergènes actifs du référentiel. Une valeur déjà déclarée mais
/// absente du référentiel actif reste affichée (et retirable) pour ne rien
/// perdre silencieusement.
class AllergenPicker extends StatelessWidget {
  const AllergenPicker({
    super.key,
    required this.label,
    required this.reference,
    required this.selected,
    required this.enabled,
    required this.onChanged,
  });
  final String label;
  final List<AllergenRef> reference;
  final List<String> selected;
  final bool enabled;
  final ValueChanged<List<String>> onChanged;

  /// Noms proposés : référentiel actif puis valeurs hors référentiel déjà
  /// déclarées, dans l'ordre d'affichage.
  static List<({String name, bool known})> choices(
    List<AllergenRef> reference,
    List<String> selected,
  ) {
    final active = reference.where((a) => a.active).toList();
    final known = {for (final a in active) _norm(a.name)};
    return [
      for (final a in active) (name: a.name, known: true),
      for (final s in selected)
        if (!known.contains(_norm(s))) (name: s, known: false),
    ];
  }

  /// Bascule [name] dans [selected] sans doublon (comparaison insensible à la casse).
  static List<String> toggle(List<String> selected, String name, bool on) => [
    for (final s in selected)
      if (_norm(s) != _norm(name)) s,
    if (on) name,
  ];

  @override
  Widget build(BuildContext context) {
    final picked = {for (final s in selected) _norm(s)};
    final options = choices(reference, selected);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 6),
          if (options.isEmpty)
            const Text(
              'Aucun allergène actif dans le référentiel.',
              style: TextStyle(color: AdminColors.muted),
            ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final o in options)
                FilterChip(
                  label: Text(
                    o.known ? o.name : '${o.name} (hors référentiel)',
                  ),
                  selected: picked.contains(_norm(o.name)),
                  onSelected: enabled
                      ? (on) => onChanged(toggle(selected, o.name, on))
                      : null,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Gestion du référentiel : ajout, renommage, activation. Chaque écriture
/// exige un motif (journal d'audit côté serveur).
class AllergenReferenceDialog extends StatefulWidget {
  const AllergenReferenceDialog({super.key, required this.api});
  final AdminApiClient api;
  @override
  State<AllergenReferenceDialog> createState() =>
      _AllergenReferenceDialogState();
}

class _AllergenReferenceDialogState extends State<AllergenReferenceDialog> {
  List<AllergenRef>? items;
  String? error;
  bool busy = false;
  bool get canWrite => widget.api.allows('catalog.write');

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final loaded = await loadAllergenReference(widget.api);
      if (mounted) setState(() => items = loaded);
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is AdminApiException
              ? e.message
              : 'Référentiel indisponible.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> edit([AllergenRef? current]) async {
    final body = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _AllergenForm(current: current),
    );
    if (body == null || !mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final key = widget.api.newMutationKey();
      if (current == null) {
        await widget.api.post(
          '/admin/allergens',
          body: body,
          authenticated: true,
          idempotencyKey: key,
        );
      } else {
        await widget.api.put(
          '/admin/allergens/${current.id}',
          body: body,
          authenticated: true,
          idempotencyKey: key,
        );
      }
      await load();
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = e is AdminApiException
              ? e.message
              : 'Enregistrement impossible.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Référentiel des allergènes'),
    content: SizedBox(
      width: 520,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (busy) const LinearProgressIndicator(),
          if (error != null)
            Text(error!, style: const TextStyle(color: AdminColors.errorText)),
          if (items != null && items!.isEmpty)
            const Text('Aucun allergène enregistré.'),
          if (items != null)
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final a in items!)
                    ListTile(
                      dense: true,
                      title: Text(a.name),
                      subtitle: Text(
                        a.active ? a.code : '${a.code} · désactivé',
                      ),
                      trailing: canWrite
                          ? IconButton(
                              tooltip: 'Modifier ${a.name}',
                              icon: const Icon(Icons.edit_outlined),
                              onPressed: busy ? null : () => edit(a),
                            )
                          : null,
                    ),
                ],
              ),
            ),
        ],
      ),
    ),
    actions: [
      if (canWrite)
        TextButton.icon(
          onPressed: busy ? null : () => edit(),
          icon: const Icon(Icons.add),
          label: const Text('Ajouter'),
        ),
      FilledButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Fermer'),
      ),
    ],
  );
}

class _AllergenForm extends StatefulWidget {
  const _AllergenForm({this.current});
  final AllergenRef? current;
  @override
  State<_AllergenForm> createState() => _AllergenFormState();
}

class _AllergenFormState extends State<_AllergenForm> {
  final form = GlobalKey<FormState>();
  late final code = TextEditingController(text: widget.current?.code ?? '');
  late final name = TextEditingController(text: widget.current?.name ?? '');
  final reason = TextEditingController();
  late bool active = widget.current?.active ?? true;

  @override
  void dispose() {
    code.dispose();
    name.dispose();
    reason.dispose();
    super.dispose();
  }

  String? length(String? v, int min, int max) {
    final n = v?.trim().length ?? 0;
    return n < min || n > max ? 'Entre $min et $max caractères.' : null;
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.current == null ? 'Nouvel allergène' : 'Modifier l’allergène',
    ),
    content: Form(
      key: form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.current == null)
            TextFormField(
              controller: code,
              decoration: const InputDecoration(labelText: 'Code (ex. GLUTEN)'),
              validator: (v) => length(v, 2, 40),
            ),
          TextFormField(
            controller: name,
            decoration: const InputDecoration(labelText: 'Nom affiché'),
            validator: (v) => length(v, 2, 80),
          ),
          if (widget.current != null)
            SwitchListTile(
              title: const Text('Actif'),
              value: active,
              onChanged: (v) => setState(() => active = v),
            ),
          TextFormField(
            controller: reason,
            decoration: const InputDecoration(labelText: 'Motif'),
            validator: (v) => length(v, 3, 500),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annuler'),
      ),
      FilledButton(
        onPressed: () {
          if (!form.currentState!.validate()) return;
          Navigator.pop(context, {
            if (widget.current == null) 'code': code.text.trim(),
            'name': name.text.trim(),
            if (widget.current != null) 'active': active,
            'reason': reason.text.trim(),
          });
        },
        child: const Text('Enregistrer'),
      ),
    ],
  );
}
