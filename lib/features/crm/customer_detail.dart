import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../kitchens/kitchen_widgets.dart';
import '../kitchens/kitchens_panel.dart' show kitchenStateLabel;
import '../shell/support_conversation.dart';
import '../shell/operation_records.dart';
import 'crm_write_form.dart';
import 'customer_subscriptions.dart';

String crmDate(dynamic raw) {
  final d = DateTime.tryParse('$raw')?.toLocal();
  return d == null
      ? 'Date indisponible'
      : '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
}

const crmSections = {
  'orders': 'Commandes',
  'notes': 'Notes internes',
  'tickets': 'Assistance',
  'loyalty': 'Mouvements de points',
  'rewards': 'Récompenses émises',
  'history': 'Interventions',
};

class CustomerDetail extends StatefulWidget {
  const CustomerDetail({super.key, required this.api, required this.id});
  final AdminApiClient api;
  final String id;
  @override
  State<CustomerDetail> createState() => _CustomerDetailState();
}

class _CustomerDetailState extends State<CustomerDetail> {
  Map<String, dynamic>? data;
  List<Map<String, dynamic>> rows = [];
  String? error;
  String section = 'orders';
  int page = 1, generation = 0;
  bool busy = true, more = false, stale = false;
  @override
  void initState() {
    super.initState();
    widget.api.sessionVersion.addListener(changed);
    widget.api.kitchenScope.addListener(changed);
    load();
  }

  void changed() {
    generation++;
    if (mounted) {
      setState(() {
        stale = true;
        data = null;
        rows = [];
        busy = false;
        error = 'Le contexte a changé. Ferme puis rouvre le dossier.';
      });
    }
  }

  @override
  void dispose() {
    generation++;
    widget.api.sessionVersion.removeListener(changed);
    widget.api.kitchenScope.removeListener(changed);
    super.dispose();
  }

  Future<void> load() async {
    if (stale) return;
    final g = ++generation;
    setState(() {
      busy = true;
      error = null;
      rows = [];
    });
    try {
      final result = kitchenObject(
        await widget.api.get(
          '/admin/customers/${widget.id}',
          authenticated: true,
        ),
      );
      if (!mounted || g != generation) return;
      final sections = (result['resources'] as List).cast<String>();
      if (!sections.contains(section)) {
        section = sections.isEmpty ? '' : sections.first;
      }
      Map<String, dynamic>? related;
      if (section.isNotEmpty) {
        related = kitchenObject(
          await widget.api.get(
            '/admin/customers/${widget.id}/resources?kind=$section&page=$page&limit=20',
            authenticated: true,
          ),
        );
      }
      if (mounted && g == generation) {
        setState(() {
          data = result;
          rows = related == null ? [] : kitchenRows(related['items']);
          more = related?['hasMore'] == true;
        });
      }
    } catch (e) {
      if (mounted && g == generation) setState(() => error = kitchenError(e));
    } finally {
      if (mounted && g == generation) setState(() => busy = false);
    }
  }

  Future<void> edit(
    String kind,
    String title,
    String permission,
    String endpoint,
  ) async {
    final d = data!;
    final initial = <String, dynamic>{
      'expectedVersion': d['customerVersion'],
      'tags': d['customerTags'] ?? [],
      'orderingBlocked': d['orderingBlocked'],
      'expectedBalance': d['loyalty']?['points'],
    };
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => CrmWriteForm(
        api: widget.api,
        kind: kind,
        path: '/admin/customers/${widget.id}/$endpoint',
        initial: initial,
        title: title,
        permission: permission,
      ),
    );
    if (mounted && !stale) await load();
  }

  Future<void> ticket(String id) async {
    try {
      final d = await widget.api.get(
        '/admin/support/tickets/$id',
        authenticated: true,
      );
      if (!mounted || stale) return;
      await showDialog<void>(
        context: context,
        builder: (_) => SupportConversation(
          api: widget.api,
          id: id,
          detail: d,
          isAdmin: true,
        ),
      );
    } catch (e) {
      if (mounted && !stale) setState(() => error = kitchenError(e));
    }
  }

  Widget row(Map<String, dynamic> r) {
    String title, body;
    switch (section) {
      case 'orders':
        title = 'Commande ${shortenIds('${r['id']}')}';
        body =
            '${kitchenStateLabel(r['status'])} · ${r['total']} ${r['currency']}\n${crmDate(r['createdAt'])}';
        break;
      case 'notes':
        title = crmDate(r['createdAt']);
        body = '${r['body']}';
        break;
      case 'tickets':
        title = '${r['subject']}';
        body =
            '${supportStatusLabel(r['status'])} · ${supportPriorityLabel(r['priority'])}${r['escalated'] == true ? ' · Escaladé' : ''}';
        break;
      case 'loyalty':
        title = '${(r['points'] as num) >= 0 ? '+' : ''}${r['points']} points';
        body = '${crmDate(r['createdAt'])}\nRéférence : ${r['reference']}';
        break;
      case 'rewards':
        title = '${r['label']}';
        body =
            '${r['usedCount']} / ${r['maxUses']} utilisation · ${r['active'] == true ? 'Actif' : 'Inactif'}\nExpiration : ${crmDate(r['expiresAt'])}';
        break;
      default:
        title = crmActionLabel(r['action']);
        body = '${crmDate(r['createdAt'])}\n${r['reason']}';
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(body),
          if (section == 'orders')
            TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => RelatedOrder(api: widget.api, id: '${r['id']}'),
              ),
              child: const Text('Consulter la commande'),
            ),
          if (section == 'tickets')
            TextButton(
              onPressed: () => ticket('${r['id']}'),
              child: const Text('Ouvrir la conversation'),
            ),
          const Divider(),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    return AlertDialog(
      title: const Text('Dossier client'),
      content: SizedBox(
        width: 900,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Dossier global, indépendant de la cuisine sélectionnée.',
              ),
              kitchenErrorText(error),
              if (busy) const LinearProgressIndicator(),
              if (d != null) ...[
                const SizedBox(height: 16),
                Text(
                  '${d['displayName'] ?? 'Client ${widget.id}'}',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                if (d['piiAvailable'] == true) ...[
                  Text('${d['email'] ?? 'Email non renseigné'}'),
                  Text('${d['phone'] ?? 'Téléphone non renseigné'}'),
                ] else
                  const Text('Coordonnées masquées pour ce profil.'),
                Text(
                  'Compte ${d['active'] == true ? 'actif' : 'inactif'} · créé le ${crmDate(d['createdAt'])}',
                ),
                Text(
                  d['orderingBlocked'] == true
                      ? 'Nouvelles commandes bloquées'
                      : 'Nouvelles commandes autorisées',
                ),
                const SizedBox(height: 12),
                Text(
                  'Étiquettes : ${(d['customerTags'] as List).isEmpty ? 'aucune' : (d['customerTags'] as List).join(', ')}',
                ),
                if (d['activity'] is Map)
                  Wrap(
                    spacing: 16,
                    runSpacing: 8,
                    children: [
                      if (d['activity']['orders'] != null)
                        Text('${d['activity']['orders']} commandes'),
                      if (d['activity']['activeOrders'] != null)
                        Text('${d['activity']['activeOrders']} en cours'),
                      if (d['activity']['openTickets'] != null)
                        Text(
                          '${d['activity']['openTickets']} ticket(s) ouvert(s)',
                        ),
                    ],
                  ),
                if (d['loyalty'] is Map) ...[
                  const SizedBox(height: 12),
                  Text(
                    'Solde fidélité : ${d['loyalty']['points']} points',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  for (final reward in (d['loyalty']['rewards'] as List? ?? []))
                    Text(
                      '${reward['label']} · ${reward['points']} points · ${reward['available'] == true ? 'disponible au client' : 'indisponible'}',
                    ),
                ],
                if (d['preferences'] is Map) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'Préférences déclarées par le client (lecture seule)',
                  ),
                  if ((d['preferences'] as Map).isEmpty)
                    const Text('Aucune préférence renseignée.'),
                  for (final e in (d['preferences'] as Map).entries)
                    Text(
                      '${const {'promotions': 'Promotions', 'loyalty': 'Fidélité'}[e.key] ?? e.key} : ${e.value == true ? 'activée' : 'désactivée'}',
                    ),
                  const Text(
                    'Ces préférences ne constituent pas une preuve de consentement marketing.',
                  ),
                ],
                CustomerSubscriptions(api: widget.api, userId: widget.id),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: busy || stale ? null : load,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Actualiser le dossier'),
                    ),
                    if (widget.api.allows('customers.write')) ...[
                      FilledButton(
                        onPressed: busy || stale
                            ? null
                            : () => edit(
                                'note',
                                'Ajouter une note',
                                'customers.write',
                                'notes',
                              ),
                        child: const Text('Ajouter une note'),
                      ),
                      OutlinedButton(
                        onPressed: busy || stale
                            ? null
                            : () => edit(
                                'tags',
                                'Modifier les étiquettes',
                                'customers.write',
                                'tags',
                              ),
                        child: const Text('Modifier les étiquettes'),
                      ),
                    ],
                    if (widget.api.allows('customers.restrict'))
                      OutlinedButton(
                        onPressed: busy || stale
                            ? null
                            : () => edit(
                                'restriction',
                                'Restriction commerciale',
                                'customers.restrict',
                                'restriction',
                              ),
                        child: const Text('Gérer la restriction'),
                      ),
                    if (widget.api.allows('loyalty.adjust') &&
                        d['loyalty'] is Map)
                      OutlinedButton(
                        onPressed: busy || stale
                            ? null
                            : () => edit(
                                'points',
                                'Ajuster les points',
                                'loyalty.adjust',
                                'loyalty-adjustments',
                              ),
                        child: const Text('Ajuster les points'),
                      ),
                  ],
                ),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final kind in (d['resources'] as List))
                      ChoiceChip(
                        label: Text(crmSections[kind] ?? '$kind'),
                        selected: section == kind,
                        onSelected: busy
                            ? null
                            : (_) {
                                section = '$kind';
                                page = 1;
                                load();
                              },
                      ),
                  ],
                ),
                if (!busy && rows.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 20),
                    child: Text('Aucun élément dans cette section.'),
                  ),
                for (final r in rows) row(r),
                if (section.isNotEmpty)
                  kitchenPagination(page, more, busy, (p) {
                    page = p;
                    load();
                  }),
              ],
              if (d == null && !busy && !stale)
                TextButton(onPressed: load, child: const Text('Réessayer')),
            ],
          ),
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
}

String crmActionLabel(dynamic action) =>
    const {
      'crm.note.created': 'Note ajoutée',
      'crm.tags.updated': 'Étiquettes modifiées',
      'crm.restriction.updated': 'Restriction commerciale modifiée',
      'crm.loyalty.adjusted': 'Points ajustés',
      'support.management.updated':
          'Affectation / priorité / escalade modifiée',
      'support.message.create': 'Message ajouté',
      'support.status.update': 'Statut modifié',
      'privacy.deletion_requested': 'Demande de compte reçue',
      'privacy.review_verified': 'Vérification du compte consignée',
      'privacy.review_processing': 'Demande de compte en traitement',
    }[action] ??
    '$action';

class RelatedOrder extends StatefulWidget {
  const RelatedOrder({super.key, required this.api, required this.id});
  final AdminApiClient api;
  final String id;
  @override
  State<RelatedOrder> createState() => _RelatedOrderState();
}

class _RelatedOrderState extends State<RelatedOrder> {
  dynamic data;
  String? error;
  bool stale = false;
  @override
  void initState() {
    super.initState();
    widget.api.sessionVersion.addListener(changed);
    widget.api.kitchenScope.addListener(changed);
    load();
  }

  void changed() {
    if (mounted) {
      setState(() {
        stale = true;
        data = null;
        error = 'Le contexte a changé. Rouvre la commande.';
      });
    }
  }

  Future<void> load() async {
    try {
      final result = await widget.api.get(
        '/admin/orders/${widget.id}',
        authenticated: true,
      );
      if (mounted && !stale) setState(() => data = result);
    } catch (e) {
      if (mounted && !stale) setState(() => error = kitchenError(e));
    }
  }

  @override
  void dispose() {
    widget.api.sessionVersion.removeListener(changed);
    widget.api.kitchenScope.removeListener(changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Commande liée'),
    content: SizedBox(
      width: 760,
      child: SingleChildScrollView(
        child: error != null
            ? kitchenErrorText(error)
            : data == null
            ? const LinearProgressIndicator()
            : RecordDetails(data: data),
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
