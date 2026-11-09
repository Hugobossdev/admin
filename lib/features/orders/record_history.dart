import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../dispatch/dispatch_labels.dart';
import '../shell/support_conversation.dart';

String historyLabel(Object? value) =>
    const {
      'order.created': 'Commande créée',
      'order.updated': 'Commande mise à jour',
      'order.confirmed': 'Commande confirmée',
      'order.canceled': 'Commande annulée',
      'order.preparing': 'Préparation démarrée',
      'order.ready': 'Commande prête',
      'payment.succeeded': 'Paiement confirmé',
      'payment.failed': 'Paiement échoué',
      'refund.created': 'Remboursement demandé',
      'refund.succeeded': 'Remboursement confirmé',
      'kds.updated': 'Préparation mise à jour',
    }[value] ??
    dispatchLabel(value);

/// A bounded page is discarded whenever identity or kitchen scope changes.
class RecordHistory extends StatefulWidget {
  const RecordHistory({
    super.key,
    required this.api,
    required this.id,
    this.catalog = false,
  });
  final AdminApiClient api;
  final String id;
  final bool catalog;
  @override
  State<RecordHistory> createState() => _RecordHistoryState();
}

class _RecordHistoryState extends State<RecordHistory> {
  int page = 1, generation = 0;
  String section = 'events';
  bool busy = true;
  Map<String, dynamic>? data;
  String? error;
  late final int scopeRevision, sessionRevision;
  bool get current =>
      scopeRevision == widget.api.kitchenScope.revision &&
      sessionRevision == widget.api.sessionVersion.value;
  @override
  void initState() {
    super.initState();
    scopeRevision = widget.api.kitchenScope.revision;
    sessionRevision = widget.api.sessionVersion.value;
    widget.api.kitchenScope.addListener(changed);
    widget.api.sessionVersion.addListener(changed);
    load();
  }

  void changed() {
    generation++;
    if (mounted) {
      setState(() {
        data = null;
        busy = false;
      });
    }
  }

  @override
  void dispose() {
    generation++;
    widget.api.kitchenScope.removeListener(changed);
    widget.api.sessionVersion.removeListener(changed);
    super.dispose();
  }

  Future<void> load() async {
    if (!current) return;
    final version = ++generation;
    setState(() {
      busy = true;
      data = null;
      error = null;
    });
    try {
      final path = widget.catalog ? 'catalog/products' : 'orders';
      final value = await widget.api.get(
        '/admin/$path/${widget.id}/history?page=$page&limit=20${widget.catalog ? '' : '&section=$section'}',
        authenticated: true,
      );
      if (!mounted || !current || version != generation) return;
      if (value is! Map<String, dynamic> ||
          value['items'] is! List ||
          value['total'] is! int) {
        throw const FormatException();
      }
      setState(() => data = value);
    } catch (e) {
      if (mounted && current && version == generation) {
        setState(
          () => error = e is AdminApiException
              ? e.message
              : 'Historique indisponible. Réessayez.',
        );
      }
    } finally {
      if (mounted && current && version == generation) {
        setState(() => busy = false);
      }
    }
  }

  Future<void> support(String id) async {
    try {
      final detail = await widget.api.get(
        '/admin/support/tickets/$id',
        authenticated: true,
      );
      if (!mounted || !current) return;
      await showDialog<void>(
        context: context,
        builder: (_) => SupportConversation(
          api: widget.api,
          id: id,
          detail: detail,
          isAdmin: true,
        ),
      );
    } catch (e) {
      if (mounted && current) {
        setState(
          () => error = e is AdminApiException
              ? e.message
              : 'Ticket indisponible.',
        );
      }
    }
  }

  Widget revision(Map row) {
    final snapshot = row['snapshot'] is Map ? row['snapshot'] as Map : const {};
    final variants = snapshot['variants'] is List
        ? snapshot['variants'] as List
        : const [];
    final metadata = snapshot['metadata'] is Map
        ? snapshot['metadata'] as Map
        : const {};
    final cake = metadata['cakeBuilder'] is Map
        ? metadata['cakeBuilder'] as Map
        : null;
    return ExpansionTile(
      title: Text(
        'Version ${row['version']} · ${snapshot['name'] ?? 'Article'}',
      ),
      subtitle: Text('${row['createdAt']}\n${row['reason']}'),
      childrenPadding: const EdgeInsets.all(12),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'État : ${dispatchLabel(snapshot['status'])} · ${snapshot['available'] == true ? 'disponible' : 'indisponible'}',
        ),
        Text('Prix : ${snapshot['basePriceMinor']} FCFA'),
        Text('Étiquettes : ${(snapshot['tags'] as List? ?? []).join(', ')}'),
        Text(
          'Allergènes : ${(snapshot['allergens'] as List? ?? []).join(', ')}',
        ),
        Text('Description : ${snapshot['description'] ?? '—'}'),
        for (final v in variants.whereType<Map>())
          Text(
            '${v['name']} : ${v['priceMinor']} FCFA · ${v['available'] == true ? 'disponible' : 'indisponible'}',
          ),
        if (cake != null)
          Text(
            'Cake : délai minimal ${cake['minimumLeadHours']} h ; avance maximale ${cake['maximumAdvanceDays'] ?? 180} jours ; devis manuel non accepté.',
          ),
        Text(
          row['actorId'] == null
              ? 'État initial observé ; auteur antérieur inconnu.'
              : 'Intervention : ${row['actorId']}',
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: Colors.white,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    title: Text(
      widget.catalog ? 'Historique du catalogue' : 'Historique de la commande',
    ),
    content: SizedBox(
      width: 650,
      height: MediaQuery.sizeOf(context).height * .65,
      child: !current
          ? const Text('Le contexte a changé. Fermez puis rouvrez ce dossier.')
          : Column(
              children: [
                if (!widget.catalog)
                  DropdownButtonFormField<String>(
                    initialValue: section,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Dossier'),
                    items: [
                      const DropdownMenuItem(
                        value: 'events',
                        child: Text('Chronologie'),
                      ),
                      if (widget.api.allows('finance.read')) ...[
                        const DropdownMenuItem(
                          value: 'payments',
                          child: Text('Paiements'),
                        ),
                        const DropdownMenuItem(
                          value: 'refunds',
                          child: Text('Remboursements'),
                        ),
                      ],
                      if (widget.api.allows('support.read'))
                        const DropdownMenuItem(
                          value: 'support',
                          child: Text('Service client'),
                        ),
                    ],
                    onChanged: busy
                        ? null
                        : (value) {
                            section = value!;
                            page = 1;
                            load();
                          },
                  ),
                if (busy) const LinearProgressIndicator(),
                if (error != null) Text(error!),
                Expanded(
                  child: ListView(
                    children: [
                      if (data != null && (data!['items'] as List).isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(20),
                          child: Text('Aucun élément dans ce dossier.'),
                        ),
                      for (final row
                          in (data?['items'] as List? ?? []).whereType<Map>())
                        widget.catalog
                            ? revision(row)
                            : ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  '${historyLabel(row['label'])}${row['status'] == null ? '' : ' · ${dispatchLabel(row['status'])}'}',
                                ),
                                subtitle: Text(
                                  '${row['createdAt']}\n${row['detail'] ?? ''}${row['amount'] == null ? '' : '\n${row['amount']} FCFA'}\n${row['id']}',
                                ),
                                trailing: section == 'support'
                                    ? IconButton(
                                        tooltip: 'Ouvrir le ticket',
                                        onPressed: () =>
                                            support('${row['id']}'),
                                        icon: const Icon(Icons.open_in_new),
                                      )
                                    : null,
                              ),
                    ],
                  ),
                ),
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('Page $page · ${data?['total'] ?? '—'} éléments'),
                    TextButton(
                      onPressed: busy || page <= 1
                          ? null
                          : () {
                              page--;
                              load();
                            },
                      child: const Text('Précédent'),
                    ),
                    TextButton(
                      onPressed: busy || data?['hasMore'] != true
                          ? null
                          : () {
                              page++;
                              load();
                            },
                      child: const Text('Suivant'),
                    ),
                    IconButton(
                      tooltip: 'Actualiser',
                      onPressed: busy ? null : load,
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                ),
              ],
            ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Fermer'),
      ),
    ],
  );
}
