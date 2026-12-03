import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/admin_api.dart';
import '../shell/text_prompt_dialog.dart';
import 'inventory_labels.dart';
import '../../ui/admin_tokens.dart';

/// Détail d'un inventaire : saisie, écarts, soumission et validation.
class InventorySessionPage extends StatefulWidget {
  const InventorySessionPage({super.key, required this.api, required this.id});
  final AdminApiClient api;
  final String id;
  @override
  State<InventorySessionPage> createState() => _InventorySessionPageState();
}

class _InventorySessionPageState extends State<InventorySessionPage> {
  Map<String, dynamic>? data;
  String? error;
  String filter = '';
  bool loading = true, busy = false, onlyUncounted = false;
  final inputs = <String, TextEditingController>{};
  final saving = <String>{};

  AdminApiClient get api => widget.api;
  String get status => '${data?['status']}';
  bool get canCount => status == 'OPEN' && api.allows('inventory.write');
  bool get canValidate =>
      status == 'SUBMITTED' && api.allows('inventory.validate');
  bool get canCancel =>
      (status == 'OPEN' || status == 'SUBMITTED') &&
      api.allows('inventory.write');
  List<Map<String, dynamic>> get lines => data?['lines'] is List
      ? (data!['lines'] as List).whereType<Map<String, dynamic>>().toList()
      : const [];
  Map get progress =>
      data?['progress'] is Map ? data!['progress'] as Map : const {};

  @override
  void initState() {
    super.initState();
    unawaited(load());
  }

  @override
  void dispose() {
    for (final c in inputs.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> load() async {
    setState(() => loading = true);
    try {
      final result = await api.get(
        '/admin/inventory/sessions/${widget.id}',
        authenticated: true,
      );
      if (!mounted) return;
      if (result is! Map<String, dynamic>) throw const FormatException();
      setState(() {
        data = result;
        error = null;
        // La saisie enregistrée fait foi, y compris après le recomptage d'une autre personne.
        for (final line in lines) {
          if (line['countedQuantity'] != null)
            inputs[line['id']]?.text = '${line['countedQuantity']}';
        }
      });
    } on AdminApiException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) setState(() => error = 'Inventaire illisible.');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void snack(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  Future<void> save(Map<String, dynamic> line) async {
    final id = line['id'] as String;
    final value = int.tryParse(inputs[id]?.text.trim() ?? '');
    if (value == null || value < 0) {
      snack('Saisissez une quantité entière, 0 ou plus.');
      return;
    }
    setState(() => saving.add(id));
    try {
      await api.put(
        '/admin/inventory/sessions/${widget.id}/lines/$id',
        body: {'countedQuantity': value, 'expectedVersion': line['version']},
        authenticated: true,
        idempotencyKey: api.newMutationKey(),
      );
      await load();
    } on AdminApiException catch (e) {
      snack(e.message);
      await load();
    } finally {
      if (mounted) setState(() => saving.remove(id));
    }
  }

  Future<String?> askReason(String title, String detail, String action) =>
      showDialog<String>(
        context: context,
        builder: (_) => TextPromptDialog(
          title: title,
          detail: detail,
          label: 'Motif obligatoire',
          action: action,
          cancel: 'Retour',
        ),
      );

  Future<void> transition(
    String action, {
    String? reason,
    String? success,
  }) async {
    setState(() => busy = true);
    try {
      await api.post(
        '/admin/inventory/sessions/${widget.id}/$action',
        body: {'expectedVersion': data?['version'], 'reason': ?reason},
        authenticated: true,
        idempotencyKey: api.newMutationKey(),
      );
      if (success != null && mounted) snack(success);
    } on AdminApiException catch (e) {
      if (mounted) snack(e.message);
    } finally {
      if (mounted) {
        setState(() => busy = false);
        await load();
      }
    }
  }

  Future<void> validate() async {
    final uncounted = progress['uncounted'] ?? 0;
    final reason = await askReason(
      'Valider cet inventaire ?',
      '${progress['counted']} produit(s) passeront en stock compté : manque total ${progress['shortage']}, surplus total ${progress['surplus']}. '
          '$uncounted produit(s) non compté(s) gardent leur valeur et leur statut. L’opération est journalisée et ne s’annule pas.',
      'Valider',
    );
    if (reason != null)
      await transition(
        'validate',
        reason: reason,
        success: 'Inventaire validé : stock mis à jour.',
      );
  }

  Widget header() {
    final d = data!;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  inventoryScopeLabel(d['scope']),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                InventoryPill(
                  inventoryStatusLabel(d['status']),
                  inventoryStatusColor(d['status']),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '${d['kitchenName']}',
              style: const TextStyle(color: AdminColors.muted),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 16,
              runSpacing: 6,
              children: [
                Text('Comptés : ${progress['counted']}/${progress['total']}'),
                Text('Écarts : ${progress['withVariance']}'),
                Text(
                  'Manque : ${progress['shortage']}',
                  style: const TextStyle(color: AdminColors.error),
                ),
                Text(
                  'Surplus : ${progress['surplus']}',
                  style: const TextStyle(color: AdminColors.info),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'Ouvert par ${d['createdByName'] ?? 'inconnu'} le ${inventoryDate(d['createdAt'])}',
              style: const TextStyle(fontSize: 12, color: AdminColors.muted),
            ),
            if (d['submittedAt'] != null)
              Text(
                'Soumis par ${d['submittedByName'] ?? 'inconnu'} le ${inventoryDate(d['submittedAt'])}',
                style: const TextStyle(fontSize: 12, color: AdminColors.muted),
              ),
            if (d['validatedAt'] != null)
              Text(
                'Validé par ${d['validatedByName'] ?? 'inconnu'} le ${inventoryDate(d['validatedAt'])} : ${d['validationReason']}',
                style: const TextStyle(fontSize: 12, color: AdminColors.muted),
              ),
            if (d['canceledAt'] != null)
              Text(
                'Annulé par ${d['canceledByName'] ?? 'inconnu'} le ${inventoryDate(d['canceledAt'])} : ${d['cancelReason']}',
                style: const TextStyle(fontSize: 12, color: AdminColors.muted),
              ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (canCount)
                  FilledButton(
                    onPressed: busy || (progress['counted'] ?? 0) == 0
                        ? null
                        : () => transition(
                            'submit',
                            success: 'Inventaire soumis à validation.',
                          ),
                    child: const Text('Soumettre à validation'),
                  ),
                if (canValidate)
                  FilledButton(
                    onPressed: busy ? null : validate,
                    child: const Text('Valider'),
                  ),
                if (canValidate)
                  OutlinedButton(
                    onPressed: busy
                        ? null
                        : () async {
                            final reason = await askReason(
                              'Renvoyer au comptage ?',
                              'Le stock reste inchangé et les saisies sont conservées.',
                              'Renvoyer',
                            );
                            if (reason != null)
                              await transition('reject', reason: reason);
                          },
                    child: const Text('Renvoyer au comptage'),
                  ),
                if (canCancel)
                  OutlinedButton(
                    onPressed: busy
                        ? null
                        : () async {
                            final reason = await askReason(
                              'Annuler cet inventaire ?',
                              'Le stock reste inchangé. Les saisies restent consultables.',
                              'Annuler l’inventaire',
                            );
                            if (reason != null)
                              await transition('cancel', reason: reason);
                          },
                    child: const Text('Annuler'),
                  ),
              ],
            ),
            if (status == 'SUBMITTED' && !api.allows('inventory.validate'))
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('Validation réservée aux profils autorisés.'),
              ),
          ],
        ),
      ),
    );
  }

  Widget lineRow(Map<String, dynamic> line) {
    final id = line['id'] as String;
    final counted = line['countedQuantity'] is int
        ? line['countedQuantity'] as int
        : null;
    final variance = line['variance'] is int ? line['variance'] as int : null;
    final moved = line['movedSinceCount'] is int
        ? line['movedSinceCount'] as int
        : 0;
    final controller = inputs.putIfAbsent(
      id,
      () => TextEditingController(text: counted == null ? '' : '$counted'),
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${line['productName']}',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                IconButton(
                  tooltip: 'Historique du stock',
                  onPressed: () => showProductStockHistory(
                    context,
                    api,
                    line['productId'] as String,
                  ),
                  icon: const Icon(Icons.history, size: 20),
                ),
              ],
            ),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                InventoryPill(
                  'Avant : ${stockStatusLabel(line['stockStatusAtOpen'])}',
                  AdminColors.muted,
                ),
                InventoryPill(varianceLabel(variance), varianceColor(variance)),
                if (line['blocked'] == true)
                  const InventoryPill(
                    'Inférieur au réservé',
                    AdminColors.error,
                  ),
              ],
            ),
            const SizedBox(height: 6),
            // Comptage à l'aveugle : le théorique n'apparaît qu'après la saisie, pour ne pas influencer la personne qui compte.
            if (counted != null) ...[
              Text(
                'Compté : $counted · théorique au comptage : ${line['stockAtCount']} · réservé : ${line['reservedAtCount']}',
                style: const TextStyle(fontSize: 12),
              ),
              Text(
                'Par ${line['countedByName'] ?? 'inconnu'} le ${inventoryDate(line['countedAt'])}',
                style: const TextStyle(fontSize: 12, color: AdminColors.muted),
              ),
            ],
            if (moved != 0 && line['appliedAt'] == null)
              Text(
                'Le stock a bougé de $moved depuis le comptage (commandes) : ce mouvement sera conservé. Stock après validation : ${line['projectedStock']}.',
                style: const TextStyle(
                  fontSize: 12,
                  color: AdminColors.warning,
                ),
              ),
            if (line['appliedAt'] != null)
              Text(
                'Appliqué : ${line['appliedBefore']} → ${line['appliedAfter']}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AdminColors.success,
                ),
              ),
            if (canCount) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: controller,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'Quantité physique comptée',
                        isDense: true,
                      ),
                      onSubmitted: (_) => save(line),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: saving.contains(id) ? null : () => save(line),
                    child: Text(counted == null ? 'Enregistrer' : 'Recompter'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visible = lines.where((line) {
      if (onlyUncounted && line['countedQuantity'] != null) return false;
      return filter.isEmpty ||
          '${line['productName']}'.toLowerCase().contains(filter);
    }).toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Inventaire'),
        actions: [
          IconButton(
            tooltip: 'Actualiser',
            onPressed: loading ? null : load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: data == null
          ? Center(
              child: loading
                  ? const CircularProgressIndicator()
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          error ?? 'Inventaire indisponible.',
                          style: const TextStyle(color: AdminColors.error),
                        ),
                        TextButton(
                          onPressed: load,
                          child: const Text('Réessayer'),
                        ),
                      ],
                    ),
            )
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 920),
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    header(),
                    const SizedBox(height: 12),
                    TextField(
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Filtrer les produits…',
                      ),
                      onChanged: (value) =>
                          setState(() => filter = value.trim().toLowerCase()),
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: onlyUncounted,
                      onChanged: (value) =>
                          setState(() => onlyUncounted = value ?? false),
                      title: const Text('Seulement les produits non comptés'),
                    ),
                    if (visible.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(
                          child: Text('Aucun produit pour ce filtre.'),
                        ),
                      ),
                    for (final line in visible)
                      KeyedSubtree(
                        key: ValueKey(line['id']),
                        child: lineRow(line),
                      ),
                  ],
                ),
              ),
            ),
    );
  }
}

/// Ligne de mouvement du journal : avant, après, origine et auteur.
class StockMovementTile extends StatelessWidget {
  const StockMovementTile({
    super.key,
    required this.item,
    this.onTap,
    this.showProduct = true,
  });
  final Map<String, dynamic> item;
  final VoidCallback? onTap;
  final bool showProduct;

  @override
  Widget build(BuildContext context) {
    final attributed = item['kind'] != 'NON_ATTRIBUE';
    final reservedChanged = item['reservedBefore'] != item['reservedAfter'];
    return ListTile(
      onTap: onTap,
      title: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          InventoryPill(
            movementKindLabel(item['kind']),
            attributed ? AdminColors.info : AdminColors.error,
          ),
          if (showProduct)
            Text(
              '${item['productName'] ?? item['productId']}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
        ],
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(
          'Stock ${item['stockBefore']} → ${item['stockAfter']}${reservedChanged ? ' · réservé ${item['reservedBefore']} → ${item['reservedAfter']}' : ''}\n'
          '${inventoryDate(item['createdAt'])} · ${item['actorName'] ?? 'Système'} · ${stockStatusLabel(item['stockStatus'])}',
        ),
      ),
    );
  }
}

/// Historique consultable d'un produit : journal et comptages.
Future<void> showProductStockHistory(
  BuildContext context,
  AdminApiClient api,
  String productId,
) async {
  Map<String, dynamic>? data;
  String? failure;
  try {
    final result = await api.get(
      '/admin/inventory/products/$productId/history?limit=50',
      authenticated: true,
    );
    if (result is Map<String, dynamic>) data = result;
  } on AdminApiException catch (e) {
    failure = e.message;
  }
  if (!context.mounted) return;
  final product = data?['product'] is Map ? data!['product'] as Map : const {};
  final movements =
      data?['movements'] is Map && (data!['movements'] as Map)['items'] is List
      ? ((data['movements'] as Map)['items'] as List)
            .whereType<Map<String, dynamic>>()
            .toList()
      : const <Map<String, dynamic>>[];
  final counts = data?['counts'] is List
      ? (data!['counts'] as List).whereType<Map>().toList()
      : const <Map>[];
  await showDialog<void>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text('Historique · ${product['name'] ?? 'Produit'}'),
      content: SizedBox(
        width: 560,
        child: failure != null
            ? Text(failure)
            : ListView(
                shrinkWrap: true,
                children: [
                  Text(
                    'Stock ${product['stockQuantity']} · réservé ${product['reservedQuantity']} · ${stockStatusLabel(product['stockStatus'])}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Comptages',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  if (counts.isEmpty) const Text('Aucun comptage enregistré.'),
                  for (final count in counts)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        '${inventoryDate(count['countedAt'])} : ${count['countedQuantity']} compté(s), théorique ${count['stockAtCount']} (${varianceLabel(count['variance'] is int ? count['variance'] as int : null)}) · ${count['countedByName'] ?? 'inconnu'} · ${inventoryStatusLabel(count['sessionStatus'])}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  const SizedBox(height: 12),
                  const Text(
                    'Mouvements',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  if (movements.isEmpty)
                    const Text('Aucun mouvement enregistré.'),
                  for (final movement in movements)
                    StockMovementTile(item: movement, showProduct: false),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('Fermer'),
        ),
      ],
    ),
  );
}
