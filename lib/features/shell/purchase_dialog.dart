import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../core/operations_api.dart';
import '../orders/management/order_vocabulary.dart';
import 'operation_actions.dart';
import 'operation_form.dart';
import 'resource_picker.dart';

String purchaseStatus(dynamic status) =>
    const {
      'DRAFT': 'Brouillon',
      'ORDERED': 'Commandé',
      'PARTIALLY_RECEIVED': 'Réception partielle',
      'RECEIVED': 'Réceptionné',
      'CANCELED': 'Reliquat annulé',
    }[status] ??
    '$status';

class PurchaseDetail extends StatefulWidget {
  const PurchaseDetail({super.key, required this.api, required this.id});
  final AdminApiClient api;
  final String id;
  @override
  State<PurchaseDetail> createState() => _PurchaseDetailState();
}

class _PurchaseDetailState extends State<PurchaseDetail> {
  Map<String, dynamic>? data;
  bool busy = true;
  String? error;
  late final int revision, session;
  bool get current =>
      mounted &&
      widget.api.kitchenScope.revision == revision &&
      widget.api.sessionVersion.value == session;
  @override
  void initState() {
    super.initState();
    revision = widget.api.kitchenScope.revision;
    session = widget.api.sessionVersion.value;
    widget.api.kitchenScope.addListener(contextChanged);
    widget.api.sessionVersion.addListener(contextChanged);
    load();
  }

  void contextChanged() {
    if (mounted) {
      setState(() {
        data = null;
        error = 'La session ou la cuisine a changé. Ferme cette fiche.';
      });
    }
  }

  @override
  void dispose() {
    widget.api.kitchenScope.removeListener(contextChanged);
    widget.api.sessionVersion.removeListener(contextChanged);
    super.dispose();
  }

  Future<void> load() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.api.get(
        '/admin/purchase-orders/${widget.id}',
        authenticated: true,
      );
      if (current) {
        setState(() => data = Map<String, dynamic>.from(result as Map));
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          data = null;
          error = e is AdminApiException ? e.message : 'Achat indisponible.';
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> action(String op) async {
    if (!current ||
        busy ||
        data == null ||
        !widget.api.allows('purchases.write')) {
      return;
    }
    final d = data!;
    if (op == 'receive') {
      await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => PurchaseForm(api: widget.api, purchase: d),
      );
    } else {
      await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => OperationDialog(
          api: widget.api,
          action: OperationAction(
            const {
              'approve': 'Valider l’achat',
              'cancel': 'Annuler le reliquat',
              'invoice': 'Référencer une facture',
            }[op]!,
            '/admin/purchase-orders/${widget.id}/$op',
            'purchases.write',
            [
              if (op == 'invoice') ...[
                const OperationInput('reference', 'Référence de la facture'),
                const OperationInput(
                  'issuedAt',
                  'Date de facture (AAAA-MM-JJ)',
                  type: 'date',
                ),
                const OperationInput(
                  'amountMinor',
                  'Montant de facture · XOF',
                  type: 'int',
                  maximum: 2147483647,
                ),
              ],
              reasonInput,
            ],
            operation: 'purchase.$op',
            defaults: {'expectedVersion': d['version']},
          ),
          record: {
            'id': widget.id,
            if (op == 'invoice') ...?d['invoice'] as Map<String, dynamic>?,
          },
        ),
      );
    }
    if (current) await load();
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    final writable =
        current &&
        !busy &&
        widget.api.allows('purchases.write') &&
        widget.api.kitchenScope.canMutate;
    return AlertDialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      title: const Text('Commande fournisseur'),
      content: SizedBox(
        width: 620,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (busy) const LinearProgressIndicator(),
              if (error != null) Text(error!),
              if (d != null) ...[
                Text(
                  '${purchaseStatus(d['status'])} · version ${d['version']}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                SelectableText('Référence : ${d['id']}'),
                Text('Total commandé : ${d['total']} XOF'),
                const SizedBox(height: 12),
                for (final line in d['lines'] as List)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${line['name']}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          'Commandé : ${line['quantity']} ${line['unit']} · reçu : ${line['receivedQuantity']} · reliquat : ${line['remainingQuantity']}',
                        ),
                        Text('${line['unitCostMinor']} XOF / ${line['unit']}'),
                      ],
                    ),
                  ),
                if (d['status'] == 'CANCELED')
                  const Text(
                    'Le reliquat ne sera plus reçu. Les réceptions déjà enregistrées sont conservées.',
                  ),
                const Divider(),
                Text(
                  'Réceptions',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if ((d['receipts'] as List).isEmpty)
                  Text(
                    d['status'] == 'RECEIVED'
                        ? 'Réception historique antérieure au journal détaillé.'
                        : 'Aucune réception.',
                  ),
                for (final r in d['receipts'] as List)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${formatDateTime(DateTime.tryParse('${r['createdAt']}'))} · ${r['reason']}',
                        ),
                        for (final l in r['items'] as List)
                          Text('${l['name']} : +${l['quantity']} ${l['unit']}'),
                      ],
                    ),
                  ),
                const Divider(),
                Text('Facture', style: Theme.of(context).textTheme.titleMedium),
                if (d['invoice'] is Map)
                  Text(
                    '${d['invoice']['reference']} · ${formatDateTime(DateTime.tryParse('${d['invoice']['issuedAt']}'))} · ${d['invoice']['amountMinor']} FCFA',
                  )
                else
                  const Text('Aucune référence enregistrée.'),
                const Text(
                  'La référence de facture ne confirme pas son paiement.',
                ),
                if (writable)
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (d['status'] == 'DRAFT')
                        FilledButton(
                          onPressed: () => action('approve'),
                          child: const Text('Valider l’achat'),
                        ),
                      if ([
                        'ORDERED',
                        'PARTIALLY_RECEIVED',
                      ].contains(d['status']))
                        FilledButton(
                          onPressed: () => action('receive'),
                          child: const Text('Réceptionner'),
                        ),
                      if ([
                        'DRAFT',
                        'ORDERED',
                        'PARTIALLY_RECEIVED',
                      ].contains(d['status']))
                        OutlinedButton(
                          onPressed: () => action('cancel'),
                          child: const Text('Annuler le reliquat'),
                        ),
                      if (d['status'] != 'DRAFT')
                        TextButton(
                          onPressed: () => action('invoice'),
                          child: const Text('Référencer une facture'),
                        ),
                    ],
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : load,
          child: const Text('Actualiser'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Fermer'),
        ),
      ],
    );
  }
}

class PurchaseForm extends StatefulWidget {
  const PurchaseForm({super.key, required this.api, this.purchase});
  final AdminApiClient api;
  final Map<String, dynamic>? purchase;
  @override
  State<PurchaseForm> createState() => _PurchaseFormState();
}

class _PurchaseFormState extends State<PurchaseForm> {
  final form = GlobalKey<FormState>();
  final reason = TextEditingController();
  final lines = <Map<String, dynamic>>[];
  Map<String, dynamic>? supplier;
  String? error;
  bool busy = false, uncertain = false;
  late final int revision, session;
  static const path = '/admin/purchase-orders';
  bool get receiving => widget.purchase != null;
  AdminCatalogWrite? get pending =>
      receiving ? null : widget.api.pendingCatalogWrite(path);
  bool get current =>
      mounted &&
      revision == widget.api.kitchenScope.revision &&
      session == widget.api.sessionVersion.value &&
      widget.api.allows('purchases.write');
  bool get locked => busy || uncertain || pending != null || !current;
  @override
  void initState() {
    super.initState();
    revision = widget.api.kitchenScope.revision;
    session = widget.api.sessionVersion.value;
    widget.api.kitchenScope.addListener(contextChanged);
    widget.api.sessionVersion.addListener(contextChanged);
    if (receiving) {
      for (final l in widget.purchase!['lines'] as List) {
        if (l['remainingQuantity'] > 0) {
          lines.add({...Map<String, dynamic>.from(l), 'quantity': 0});
        }
      }
    } else if (pending != null) {
      supplier = {
        'id': pending!.body['supplierId'],
        'name': 'Fournisseur de l’envoi initial',
      };
      for (final l in pending!.body['items'] as List) {
        lines.add({...Map<String, dynamic>.from(l)});
      }
    }
  }

  @override
  void dispose() {
    widget.api.kitchenScope.removeListener(contextChanged);
    widget.api.sessionVersion.removeListener(contextChanged);
    reason.dispose();
    super.dispose();
  }

  void contextChanged() {
    if (mounted) setState(() {});
  }

  Future<void> select(bool isSupplier) async {
    final r = await pickResource(
      context,
      widget.api,
      isSupplier
          ? const AdminResource(
              'Choisir un fournisseur',
              '/admin/purchase-orders/suppliers',
              'purchases.read',
              {'name': 'Nom'},
              scoped: true,
            )
          : const AdminResource(
              'Choisir un ingrédient',
              '/admin/ingredients',
              'inventory.read',
              {'name': 'Nom'},
              scoped: true,
            ),
    );
    if (!current || r == null) return;
    setState(() {
      if (isSupplier) {
        supplier = r;
      } else if (!lines.any((l) => l['ingredientId'] == r['id'])) {
        lines.add({
          'ingredientId': r['id'],
          'name': r['name'],
          'unit': r['unit'],
          'quantity': '',
          'unitCostMinor': '',
        });
      }
    });
  }

  Future<void> submit({bool resume = false}) async {
    if (busy ||
        !current ||
        !widget.api.kitchenScope.canMutate ||
        (!resume && (locked || !form.currentState!.validate()))) {
      return;
    }
    if (!receiving && (supplier == null || lines.isEmpty)) {
      setState(
        () => error = 'Choisis un fournisseur et au moins un ingrédient.',
      );
      return;
    }
    final items = [
      for (final l in lines)
        if (!receiving || (l['quantity'] as int? ?? 0) > 0)
          {
            'ingredientId': l['ingredientId'],
            'quantity': l['quantity'],
            if (!receiving) 'unitCostMinor': l['unitCostMinor'],
          },
    ];
    if (items.isEmpty) {
      setState(() => error = 'Saisis au moins une quantité reçue.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (receiving) {
        await widget.api.mutations.run(
          'purchase.receive',
          '${widget.purchase!['id']}',
          {
            'expectedVersion': widget.purchase!['version'],
            'reason': reason.text.trim(),
            'items': items,
          },
        );
      } else {
        await widget.api.saveRecoverable(
          'POST',
          path,
          resume
              ? pending!.body
              : {
                  'kitchenId': widget.api.kitchenScope.selectedId,
                  'supplierId': supplier!['id'],
                  'draft': true,
                  'items': items,
                },
          resume: resume,
        );
      }
      if (mounted && current) Navigator.pop(context, true);
    } catch (e) {
      if (current) {
        setState(() {
          uncertain =
              receiving &&
              (e is! AdminApiException ||
                  e.statusCode == 0 ||
                  e.statusCode >= 500);
          error = uncertain
              ? 'Résultat incertain. Consulte le registre de reprise avant une nouvelle réception.'
              : e is AdminApiException
              ? e.message
              : 'Enregistrement non confirmé.';
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget number(
    Map<String, dynamic> line,
    String key,
    String label,
    int maximum, {
    int minimum = 0,
  }) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: TextFormField(
      initialValue: '${line[key] ?? ''}',
      enabled: !locked,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(labelText: label, errorMaxLines: 3),
      validator: (v) {
        final n = int.tryParse(v ?? '');
        return n == null || n < minimum || n > maximum
            ? 'Entier de $minimum à $maximum.'
            : null;
      },
      onChanged: (v) => line[key] = int.tryParse(v),
    ),
  );
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      title: Text(
        receiving
            ? 'Réceptionner les quantités livrées'
            : 'Nouvelle commande fournisseur',
      ),
      content: SizedBox(
        width: 540,
        child: SingleChildScrollView(
          child: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (busy) const LinearProgressIndicator(),
                if (error != null) Text(error!),
                if (pending != null)
                  const Text(
                    'Un enregistrement reste à vérifier. Reprendre uniquement l’envoi initial.',
                  ),
                if (!receiving) ...[
                  const Text(
                    'La commande sera créée en brouillon. Sa validation ne modifie pas le stock.',
                  ),
                  TextButton.icon(
                    onPressed: locked ? null : () => select(true),
                    icon: const Icon(Icons.local_shipping_outlined),
                    label: Text(
                      '${supplier?['name'] ?? 'Choisir un fournisseur'}',
                    ),
                  ),
                ] else
                  const Text(
                    'Saisir les quantités effectivement reçues ; laisser 0 pour les lignes non livrées.',
                  ),
                for (final l in lines)
                  Padding(
                    key: ObjectKey(l),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${l['name'] ?? l['ingredientId']} · ${l['unit'] ?? 'unité de la commande'}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        if (receiving)
                          Text(
                            'Reliquat : ${l['remainingQuantity']} ${l['unit']}',
                          ),
                        number(
                          l,
                          'quantity',
                          receiving ? 'Quantité reçue' : 'Quantité commandée',
                          receiving ? l['remainingQuantity'] as int : 100000000,
                          minimum: receiving ? 0 : 1,
                        ),
                        if (!receiving) ...[
                          number(
                            l,
                            'unitCostMinor',
                            'Coût en XOF / ${l['unit'] ?? 'unité'}',
                            100000000,
                          ),
                          TextButton(
                            onPressed: locked
                                ? null
                                : () => setState(() => lines.remove(l)),
                            child: const Text('Retirer la ligne'),
                          ),
                        ],
                      ],
                    ),
                  ),
                if (!receiving)
                  OutlinedButton.icon(
                    onPressed: locked || lines.length >= 100
                        ? null
                        : () => select(false),
                    icon: const Icon(Icons.add),
                    label: const Text('Ajouter un ingrédient'),
                  ),
                if (receiving)
                  TextFormField(
                    controller: reason,
                    enabled: !locked,
                    decoration: const InputDecoration(
                      labelText: 'Motif de réception',
                    ),
                    validator: (v) =>
                        (v?.trim().length ?? 0) < 3 || (v?.length ?? 0) > 500
                        ? 'Motif de 3 à 500 caractères.'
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
        if (pending != null)
          FilledButton(
            onPressed: busy || !current ? null : () => submit(resume: true),
            child: const Text('Vérifier l’envoi initial'),
          )
        else
          FilledButton(
            onPressed: locked ? null : () => submit(),
            child: Text(
              receiving ? 'Enregistrer la réception' : 'Créer le brouillon',
            ),
          ),
      ],
    ),
  );
}
