import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../core/operations_api.dart';

class PurchaseOrderDialog extends StatefulWidget {
  const PurchaseOrderDialog({super.key, required this.api});
  final AdminApiClient api;
  @override
  State<PurchaseOrderDialog> createState() => _PurchaseOrderDialogState();
}

class _PurchaseLine {
  String? ingredientId;
  final quantity = TextEditingController(text: '1');
  final cost = TextEditingController(text: '0');
  void dispose() {
    quantity.dispose();
    cost.dispose();
  }
}

class _PurchaseOrderDialogState extends State<PurchaseOrderDialog> {
  final form = GlobalKey<FormState>();
  final lines = [_PurchaseLine()];
  List<Map<String, dynamic>> suppliers = [];
  List<AdminIngredientRecord> ingredients = [];
  String? supplierId, error;
  bool loading = true, busy = false, uncertain = false;
  bool choicesReady = false;
  int choiceRevision = 0;
  late final String? kitchenId;
  late final int revision, session;
  bool get current =>
      mounted &&
      widget.api.kitchenScope.revision == revision &&
      widget.api.sessionVersion.value == session;
  bool get allowed =>
      current &&
      kitchenId != null &&
      widget.api.kitchenScope.canMutate &&
      widget.api.allows('purchases.write');

  @override
  void initState() {
    super.initState();
    kitchenId = widget.api.kitchenScope.selectedId;
    revision = widget.api.kitchenScope.revision;
    session = widget.api.sessionVersion.value;
    widget.api.kitchenScope.addListener(contextChanged);
    widget.api.sessionVersion.addListener(contextChanged);
    load();
  }

  void contextChanged() {
    if (mounted) {
      setState(
        () => error = 'Le contexte a changé. Ferme puis rouvre le formulaire.',
      );
    }
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      choicesReady = false;
      error = null;
    });
    try {
      if (!allowed) {
        throw const AdminApiException(
          403,
          'FORBIDDEN',
          'Choisis une cuisine et un profil achats autorisé.',
        );
      }
      final loaded = <Map<String, dynamic>>[];
      const resource = AdminResource(
        'Fournisseurs',
        '/admin/suppliers',
        'purchases.read',
        {'name': 'Nom'},
      );
      for (var page = 1; page <= 10000; page++) {
        final result = await widget.api.fetchResource(resource, page: page);
        if (!current) return;
        loaded.addAll(result.items.where((s) => s['active'] == true));
        if (!result.hasMore) break;
        if (page == 10000) throw const FormatException();
      }
      final result = await widget.api.fetchIngredients(kitchenId: kitchenId);
      if (!current) return;
      suppliers = loaded;
      ingredients = result.items;
      if (!suppliers.any((supplier) => supplier['id'] == supplierId)) {
        supplierId = null;
      }
      for (final line in lines) {
        if (!ingredients.any(
          (ingredient) => ingredient.id == line.ingredientId,
        )) {
          line.ingredientId = null;
        }
      }
      choiceRevision++;
      choicesReady = true;
    } catch (e) {
      if (current) {
        error = e is AdminApiException
            ? e.message
            : 'Fournisseurs ou ingrédients indisponibles.';
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> submit() async {
    if (!allowed ||
        busy ||
        loading ||
        !choicesReady ||
        uncertain ||
        !form.currentState!.validate()) {
      return;
    }
    final ids = lines.map((l) => l.ingredientId).toSet();
    if (ids.length != lines.length) {
      setState(() => error = 'Un ingrédient ne peut figurer qu’une fois.');
      return;
    }
    final body = <String, dynamic>{
      'kitchenId': kitchenId,
      'supplierId': supplierId,
      'items': lines
          .map(
            (l) => {
              'ingredientId': l.ingredientId,
              'quantity': int.parse(l.quantity.text.trim()),
              'unitCostMinor': int.parse(l.cost.text.trim()),
            },
          )
          .toList(),
    };
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.api.mutations.run('purchase.create', kitchenId!, body);
      if (mounted && current) Navigator.pop(context, true);
    } catch (e) {
      if (current) {
        setState(() {
          uncertain =
              e is! AdminApiException ||
              e.statusCode == 0 ||
              e.statusCode >= 500 ||
              e.code == 'PENDING_MUTATION' ||
              e.code == 'MUTATION_UNKNOWN';
          error = uncertain
              ? 'Résultat à vérifier. Consulte le registre de reprise avant de créer un autre bon.'
              : e is AdminApiException
              ? e.message
              : 'Création impossible.';
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    widget.api.kitchenScope.removeListener(contextChanged);
    widget.api.sessionVersion.removeListener(contextChanged);
    for (final line in lines) {
      line.dispose();
    }
    super.dispose();
  }

  String? integer(String? value, int minimum) {
    final n = int.tryParse(value?.trim() ?? '');
    return n == null || n < minimum || n > 100000000
        ? 'Entier de $minimum à 100000000 requis'
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final disabled = busy || loading || !choicesReady || uncertain || !allowed;
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        title: const Text('Nouveau bon d’achat'),
        content: SizedBox(
          width: 620,
          child: SingleChildScrollView(
            child: Form(
              key: form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Quantités dans l’unité de stock indiquée. Coûts unitaires en XOF entiers. Le total et les références sont validés par le serveur ; la création ne réceptionne aucun stock.',
                  ),
                  if (loading) const LinearProgressIndicator(),
                  if (error != null) Text(error!),
                  if (!loading && error != null && !uncertain)
                    TextButton(
                      onPressed: busy || !current ? null : load,
                      child: const Text('Recharger les choix'),
                    ),
                  if (!loading && suppliers.isEmpty)
                    const Text('Aucun fournisseur actif disponible.'),
                  if (!loading && ingredients.isEmpty)
                    const Text(
                      'Aucun ingrédient disponible dans cette cuisine.',
                    ),
                  DropdownButtonFormField<String>(
                    key: ValueKey('purchase-supplier-$choiceRevision'),
                    decoration: const InputDecoration(labelText: 'Fournisseur'),
                    initialValue: supplierId,
                    isExpanded: true,
                    items: suppliers
                        .map(
                          (s) => DropdownMenuItem(
                            value: s['id'] as String,
                            child: Text(
                              '${s['name']}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: disabled
                        ? null
                        : (v) => setState(() => supplierId = v),
                    validator: (v) => v == null ? 'Fournisseur requis' : null,
                  ),
                  for (final line in lines)
                    Padding(
                      key: ObjectKey(line),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Column(
                        children: [
                          DropdownButtonFormField<String>(
                            key: ValueKey(
                              'purchase-ingredient-$choiceRevision',
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Ingrédient',
                            ),
                            initialValue: line.ingredientId,
                            isExpanded: true,
                            items: ingredients
                                .map(
                                  (i) => DropdownMenuItem(
                                    value: i.id,
                                    child: Text(
                                      '${i.name} (${i.unit})',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: disabled
                                ? null
                                : (v) => setState(() => line.ingredientId = v),
                            validator: (v) =>
                                v == null ? 'Ingrédient requis' : null,
                          ),
                          TextFormField(
                            controller: line.quantity,
                            enabled: !disabled,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Quantité',
                            ),
                            validator: (v) => integer(v, 1),
                          ),
                          TextFormField(
                            controller: line.cost,
                            enabled: !disabled,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Coût unitaire (XOF)',
                            ),
                            validator: (v) => integer(v, 0),
                          ),
                          if (lines.length > 1)
                            TextButton(
                              onPressed: disabled
                                  ? null
                                  : () {
                                      setState(() => lines.remove(line));
                                      line.dispose();
                                    },
                              child: const Text('Retirer la ligne'),
                            ),
                        ],
                      ),
                    ),
                  OutlinedButton(
                    onPressed: disabled || lines.length >= 100
                        ? null
                        : () => setState(() => lines.add(_PurchaseLine())),
                    child: const Text('Ajouter un ingrédient'),
                  ),
                  if (uncertain)
                    const Text(
                      'Le contenu est figé. Ferme ce formulaire et utilise la reprise de l’opération existante.',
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
          FilledButton(
            onPressed: disabled || suppliers.isEmpty || ingredients.isEmpty
                ? null
                : submit,
            child: Text(busy ? 'Enregistrement…' : 'Créer le bon'),
          ),
        ],
      ),
    );
  }
}
