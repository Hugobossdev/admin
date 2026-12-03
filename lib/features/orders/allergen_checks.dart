import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../ui/admin_tokens.dart';

/// Vérification traçable des allergènes d'un produit : chaque confirmation
/// exige une source, est datée et attribuée à l'administrateur connecté.
/// Aucune validation automatique : l'absence de ligne signifie « non vérifié ».
class AllergenChecksDialog extends StatefulWidget {
  const AllergenChecksDialog({
    super.key,
    required this.api,
    required this.product,
  });
  final AdminApiClient api;
  final Map<String, dynamic> product;
  @override
  State<AllergenChecksDialog> createState() => _AllergenChecksDialogState();
}

class _AllergenChecksDialogState extends State<AllergenChecksDialog> {
  Map<String, dynamic>? data;
  String? error;
  bool busy = false, changed = false;

  String get productPath => '/admin/catalog/products/${widget.product['id']}';
  bool get canVerify => widget.api.allows('allergens.verify');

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
      final payload = await widget.api.get(
        '$productPath/allergen-checks',
        authenticated: true,
      );
      if (payload is! Map<String, dynamic> || payload['items'] is! List) {
        throw const FormatException();
      }
      if (mounted) setState(() => data = payload);
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is AdminApiException
              ? e.message
              : 'Vérifications indisponibles.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> verify(Map item) async {
    final body = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _CheckForm(item: item),
    );
    if (body == null) return;
    await run(
      () => widget.api.post(
        '$productPath/allergen-checks',
        body: {
          'expectedVersion': data!['productVersion'],
          'allergenId': item['allergenId'],
          ...body,
        },
        authenticated: true,
        idempotencyKey: widget.api.newMutationKey(),
      ),
    );
  }

  Future<void> revoke(Map item) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _ReasonForm(name: '${item['name']}'),
    );
    if (reason == null) return;
    await run(
      () => widget.api.delete(
        '$productPath/allergen-checks/${item['allergenId']}',
        body: {'reason': reason},
        authenticated: true,
        idempotencyKey: widget.api.newMutationKey(),
      ),
    );
  }

  Future<void> run(Future<dynamic> Function() action) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
      changed = true;
      await load();
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = e is AdminApiException ? e.message : 'Opération impossible.';
        });
      }
    }
  }

  static const labels = {
    'CONFIRMED_PRESENT': 'Présent (confirmé)',
    'CONFIRMED_ABSENT': 'Absent (confirmé)',
    'STALE': 'Périmé : composition modifiée',
    'UNVERIFIED': 'Non vérifié',
  };
  static const evidence = {
    'INGREDIENT_LABEL': 'Étiquette ingrédient',
    'SUPPLIER_SHEET': 'Fiche fournisseur',
    'KITCHEN_RECIPE': 'Recette cuisine',
    'LAB_ANALYSIS': 'Analyse laboratoire',
  };

  Color tone(String s) => switch (s) {
    'CONFIRMED_PRESENT' => AdminColors.warningText,
    'CONFIRMED_ABSENT' => AdminColors.success,
    'STALE' => AdminColors.error,
    _ => AdminColors.muted,
  };

  @override
  Widget build(BuildContext context) {
    final items = (data?['items'] as List? ?? const []).whereType<Map>();
    final free = (data?['undeclaredFreeText'] as List? ?? const []);
    return PopScope(
      canPop: !busy,
      onPopInvokedWithResult: (didPop, _) {},
      child: AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: Text('${widget.product['name']} · allergènes'),
        content: SizedBox(
          width: 640,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Chaque confirmation exige une source vérifiable. Elle est datée, attribuée à votre compte et devient périmée si la composition change.',
                ),
                const SizedBox(height: 12),
                if (busy) const LinearProgressIndicator(),
                if (error != null)
                  Text(
                    error!,
                    style: const TextStyle(color: AdminColors.error),
                  ),
                if (data != null && items.isEmpty)
                  const Text(
                    'Le référentiel ne contient aucun allergène actif. Ajoutez-en avant toute vérification.',
                  ),
                for (final item in items)
                  Card(
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                '${item['name']}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Chip(
                                label: Text(
                                  labels['${item['state']}'] ?? 'Inconnu',
                                  style: TextStyle(
                                    color: tone('${item['state']}'),
                                  ),
                                ),
                              ),
                              if (item['declared'] == true)
                                const Text('déclaré sur la fiche'),
                            ],
                          ),
                          if (item['result'] != null)
                            Text(
                              '${evidence['${item['evidenceType']}'] ?? item['evidenceType']} : ${item['evidenceRef']}\n'
                              'Vérifié le ${item['verifiedAt']} par ${(item['verifiedBy'] as Map?)?['displayName'] ?? 'inconnu'}',
                            ),
                          if (canVerify)
                            Wrap(
                              spacing: 8,
                              children: [
                                TextButton(
                                  onPressed: busy ? null : () => verify(item),
                                  child: Text(
                                    item['result'] == null
                                        ? 'Vérifier'
                                        : 'Revérifier',
                                  ),
                                ),
                                if (item['result'] != null)
                                  TextButton(
                                    onPressed: busy ? null : () => revoke(item),
                                    child: const Text('Retirer'),
                                  ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                if (free.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Mentions libres hors référentiel (non vérifiables ici) : ${free.join(', ')}',
                    ),
                  ),
                if (!canVerify)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'Consultation seule : la vérification est réservée aux profils habilités.',
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context, changed),
            child: const Text('Fermer'),
          ),
        ],
      ),
    );
  }
}

class _CheckForm extends StatefulWidget {
  const _CheckForm({required this.item});
  final Map item;
  @override
  State<_CheckForm> createState() => _CheckFormState();
}

class _CheckFormState extends State<_CheckForm> {
  final key = GlobalKey<FormState>();
  final ref = TextEditingController(), reason = TextEditingController();
  String result = 'ABSENT', type = 'SUPPLIER_SHEET';
  @override
  void dispose() {
    ref.dispose();
    reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Vérifier : ${widget.item['name']}'),
    content: SizedBox(
      width: 460,
      child: Form(
        key: key,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: result,
                decoration: const InputDecoration(labelText: 'Résultat'),
                items: const [
                  DropdownMenuItem(
                    value: 'PRESENT',
                    child: Text('Présent dans le produit'),
                  ),
                  DropdownMenuItem(
                    value: 'ABSENT',
                    child: Text('Absent après vérification'),
                  ),
                ],
                onChanged: (v) => setState(() => result = v ?? result),
              ),
              DropdownButtonFormField<String>(
                initialValue: type,
                decoration: const InputDecoration(labelText: 'Type de source'),
                items: [
                  for (final e in _AllergenChecksDialogState.evidence.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) => setState(() => type = v ?? type),
              ),
              TextFormField(
                controller: ref,
                decoration: const InputDecoration(
                  labelText: 'Référence de la source',
                  helperText: 'Ex. nom et version de la fiche, lot, recette',
                ),
                validator: (v) =>
                    (v ?? '').trim().length < 5 ? '5 caractères minimum' : null,
              ),
              TextFormField(
                controller: reason,
                decoration: const InputDecoration(labelText: 'Motif'),
                validator: (v) =>
                    (v ?? '').trim().length < 3 ? '3 caractères minimum' : null,
              ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annuler'),
      ),
      FilledButton(
        onPressed: () {
          if (!key.currentState!.validate()) return;
          Navigator.pop(context, {
            'result': result,
            'evidenceType': type,
            'evidenceRef': ref.text.trim(),
            'reason': reason.text.trim(),
          });
        },
        child: const Text('Enregistrer'),
      ),
    ],
  );
}

class _ReasonForm extends StatefulWidget {
  const _ReasonForm({required this.name});
  final String name;
  @override
  State<_ReasonForm> createState() => _ReasonFormState();
}

class _ReasonFormState extends State<_ReasonForm> {
  final c = TextEditingController();
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Retirer la vérification : ${widget.name}'),
    content: TextField(
      controller: c,
      decoration: const InputDecoration(labelText: 'Motif (obligatoire)'),
      onChanged: (_) => setState(() {}),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annuler'),
      ),
      FilledButton(
        onPressed: c.text.trim().length < 3
            ? null
            : () => Navigator.pop(context, c.text.trim()),
        child: const Text('Retirer'),
      ),
    ],
  );
}
