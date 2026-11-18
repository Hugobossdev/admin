import '../crm/privacy_preparation.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import 'operation_actions.dart';
import 'operation_form.dart';
import '../crm/crm_write_form.dart';
import '../crm/customer_detail.dart';
import '../dispatch/dispatch_detail.dart';
import '../kitchens/kitchen_widgets.dart';

import 'package:miadounou_admin/features/shell/operation_records.dart';

String supportStatusLabel(dynamic status) =>
    const {
      'OPEN': 'Ouvert',
      'IN_PROGRESS': 'En cours',
      'RESOLVED': 'Résolu',
    }[status] ??
    '$status';
String supportPriorityLabel(dynamic priority) =>
    const {
      'LOW': 'Faible',
      'NORMAL': 'Normale',
      'HIGH': 'Haute',
      'URGENT': 'Urgente',
    }[priority] ??
    'Normale';
String accountStageLabel(dynamic stage) =>
    const {
      'RECEIVED': 'Reçue',
      'VERIFIED': 'Identité vérifiée',
      'PROCESSING': 'En traitement',
    }[stage] ??
    '$stage';

class SupportConversation extends StatefulWidget {
  const SupportConversation({
    super.key,
    required this.api,
    required this.id,
    required this.detail,
    this.isAdmin = false,
  });
  final AdminApiClient api;
  final String id;
  final dynamic detail;
  final bool isAdmin;
  @override
  State<SupportConversation> createState() => _SupportConversationState();
}

class _SupportConversationState extends State<SupportConversation> {
  dynamic currentDetail;
  List<Map<String, dynamic>> messages = [];
  bool loading = true,
      more = false,
      stale = false,
      historyOpen = false,
      historyBusy = false,
      historyMore = false;
  int historyPage = 1, historyGeneration = 0;
  List<Map<String, dynamic>> history = [];
  String? historyError;
  int generation = 0;
  final cursors = <String?>[null];
  String? nextCursor;
  String? error;
  @override
  void initState() {
    super.initState();
    currentDetail = widget.detail;
    widget.api.sessionVersion.addListener(changed);
    widget.api.kitchenScope.addListener(changed);
    unawaited(load());
  }

  void changed() {
    generation++;
    historyGeneration++;
    if (mounted) {
      setState(() {
        stale = true;
        currentDetail = null;
        messages = [];
        history = [];
        loading = false;
        historyBusy = false;
        error = 'Le contexte a changé. Ferme puis rouvre la conversation.';
      });
    }
  }

  @override
  void dispose() {
    widget.api.sessionVersion.removeListener(changed);
    widget.api.kitchenScope.removeListener(changed);
    generation++;
    historyGeneration++;
    super.dispose();
  }

  Future<void> load() async {
    if (stale) return;
    final version = ++generation;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final data = await widget.api.get(
        '/support/tickets/${widget.id}/messages?limit=25${cursors.last == null ? '' : '&cursor=${Uri.encodeQueryComponent(cursors.last!)}'}',
        authenticated: true,
      );
      if (data is! Map ||
          data['items'] is! List ||
          (data['nextCursor'] != null && data['nextCursor'] is! String)) {
        throw const FormatException();
      }
      if (!mounted || version != generation) return;
      messages = (data['items'] as List).cast<Map<String, dynamic>>();
      nextCursor = data['nextCursor'] as String?;
      more = nextCursor != null;
    } catch (e) {
      if (mounted && version == generation) {
        error = e is AdminApiException
            ? e.message
            : 'Conversation indisponible.';
      }
    }
    if (mounted && version == generation) setState(() => loading = false);
  }

  Future<void> act(OperationAction action) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          OperationDialog(api: widget.api, action: action, record: const {}),
    );
    if (result == true && mounted && !stale) await refresh();
  }

  Future<void> refresh() async {
    if (stale) return;
    cursors
      ..clear()
      ..add(null);
    try {
      final refreshed = await widget.api.get(
        '/admin/support/tickets/${widget.id}',
        authenticated: true,
      );
      if (!mounted || stale) return;
      setState(() => currentDetail = refreshed);
      await load();
      if (historyOpen) await loadHistory();
    } catch (e) {
      if (mounted && !stale) setState(() => error = kitchenError(e));
    }
  }

  Future<void> loadHistory() async {
    if (stale) return;
    final g = ++historyGeneration;
    setState(() {
      historyBusy = true;
      historyError = null;
    });
    try {
      final d = kitchenObject(
        await widget.api.get(
          '/admin/support/tickets/${widget.id}/history?page=$historyPage&limit=20',
          authenticated: true,
        ),
      );
      if (mounted && !stale && g == historyGeneration) {
        setState(() {
          history = kitchenRows(d['items']);
          historyMore = d['hasMore'] == true;
        });
      }
    } catch (e) {
      if (mounted && !stale && g == historyGeneration) {
        setState(() => historyError = kitchenError(e));
      }
    } finally {
      if (mounted && !stale && g == historyGeneration) {
        setState(() => historyBusy = false);
      }
    }
  }

  Future<void> manage() async {
    final ticket = currentDetail['ticket'];
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => CrmWriteForm(
        api: widget.api,
        kind: 'support',
        path: '/admin/support/tickets/${widget.id}/management',
        initial: {
          'expectedVersion': ticket['version'],
          'assigneeId': ticket['assigneeId'],
          'priority': ticket['priority'],
          'escalated': ticket['escalated'],
        },
        title: 'Organiser le suivi',
        permission: 'support.write',
      ),
    );
    if (mounted && !stale) await refresh();
  }

  List<Widget> summary() {
    final d = currentDetail;
    if (d is! Map) return [];
    final t = d['ticket'],
        order = d['order'],
        customer = d['customer'],
        account = d['accountRequest'];
    return [
      if (t is Map) ...[
        Text(
          shortenIds('${t['subject']}'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Text(
          '${supportStatusLabel(t['status'])} · Priorité ${supportPriorityLabel(t['priority']).toLowerCase()}${t['escalated'] == true ? ' · Escaladé' : ''}',
        ),
        Text(
          'Affectation : ${d['assignee']?['displayName'] ?? (t['assigneeId'] == null ? 'non affecté' : 'agent indisponible')}',
        ),
      ],
      if (customer is Map)
        Text(
          '${customer['role'] == 'DRIVER' ? 'Livreur' : 'Client'} : ${customer['displayName'] ?? shortenIds('${customer['id']}')}',
        ),
      if (account is Map) ...[
        const SizedBox(height: 12),
        Text('Demande de compte : ${accountStageLabel(account['stage'])}'),
        if (widget.isAdmin && widget.api.allows('privacy.prepare'))
          TextButton.icon(
            onPressed: stale
                ? null
                : () => showDialog<void>(
                    context: context,
                    builder: (_) => PrivacyPreparationDialog(
                      api: widget.api,
                      ticketId: widget.id,
                    ),
                  ),
            icon: const Icon(Icons.privacy_tip_outlined),
            label: const Text('Préparer l’anonymisation'),
          ),

        const Text(
          'La revue est consignée. Aucune suppression effective n’est exécutée par ce parcours.',
        ),
      ],
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          if (t is Map &&
              t['version'] is int &&
              widget.api.allows('support.write'))
            OutlinedButton(
              onPressed: stale || loading ? null : manage,
              child: const Text('Organiser le suivi'),
            ),
          if (order is Map && widget.api.allows('orders.read'))
            TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) =>
                    RelatedOrder(api: widget.api, id: '${order['id']}'),
              ),
              child: const Text('Consulter la commande'),
            ),
          if (order is Map &&
              order['deliveryId'] != null &&
              widget.api.allows('dispatch.read'))
            TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => DispatchDetail(
                  api: widget.api,
                  id: '${order['deliveryId']}',
                ),
              ),
              child: const Text('Consulter la livraison'),
            ),
          if (widget.isAdmin && t is Map && widget.api.allows('customers.read'))
            TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) =>
                    CustomerDetail(api: widget.api, id: '${t['userId']}'),
              ),
              child: const Text('Dossier client'),
            ),
        ],
      ),
      const SizedBox(height: 16),
    ];
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Conversation assistance'),
    content: SizedBox(
      width: 600,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ...summary(),
            kitchenErrorText(error),
            if (loading) const LinearProgressIndicator(),
            for (final m in messages)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${m['fromUser'] == true ? 'Client' : 'Assistance'} · ${crmDate(m['createdAt'])}',
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                      const SizedBox(height: 6),
                      SelectableText('${m['body']}'),
                    ],
                  ),
                ),
              ),
            Wrap(
              children: [
                TextButton(
                  onPressed: !stale && !loading && cursors.length > 1
                      ? () {
                          cursors.removeLast();
                          unawaited(load());
                        }
                      : null,
                  child: const Text('Précédent'),
                ),
                TextButton(
                  onPressed: !stale && !loading && more
                      ? () {
                          cursors.add(nextCursor);
                          unawaited(load());
                        }
                      : null,
                  child: const Text('Suivant'),
                ),
                TextButton(
                  onPressed: loading || stale ? null : refresh,
                  child: const Text('Actualiser'),
                ),
              ],
            ),
            if (!stale && widget.api.allows('support.write'))
              Wrap(
                spacing: 8,
                children: [
                  FilledButton(
                    onPressed: () => act(
                      OperationAction(
                        'Répondre',
                        '/support/tickets/${widget.id}/messages',
                        'support.write',
                        const [
                          OperationInput('body', 'Message', type: 'multiline'),
                        ],
                        recoverable: true,
                      ),
                    ),
                    child: const Text('Répondre'),
                  ),
                  OutlinedButton(
                    onPressed: () => act(
                      OperationAction(
                        'Changer le statut',
                        '/support/tickets/${widget.id}/status',
                        'support.write',
                        const [
                          OperationInput(
                            'status',
                            'Statut',
                            choices: ['OPEN', 'IN_PROGRESS', 'RESOLVED'],
                          ),
                        ],
                        method: 'PATCH',
                        recoverable: true,
                      ),
                    ),
                    child: const Text('Changer le statut'),
                  ),
                  if (widget.isAdmin &&
                      currentDetail is Map &&
                      currentDetail['accountRequest'] is Map &&
                      [
                        'RECEIVED',
                        'VERIFIED',
                      ].contains(currentDetail['accountRequest']['stage']))
                    OutlinedButton(
                      onPressed: () => act(
                        OperationAction(
                          'Revue de la demande de compte',
                          '/admin/support/tickets/${widget.id}/account-review',
                          'support.write',
                          [reasonInput],
                          defaults: {
                            'stage':
                                currentDetail['accountRequest']['stage'] ==
                                    'RECEIVED'
                                ? 'VERIFIED'
                                : 'PROCESSING',
                          },
                        ),
                      ),
                      child: const Text(
                        'Consigner la prochaine étape de revue',
                      ),
                    ),
                ],
              ),
            if (!stale &&
                currentDetail is Map &&
                currentDetail['ticket'] is Map) ...[
              const SizedBox(height: 16),
              TextButton(
                onPressed: () {
                  setState(() => historyOpen = !historyOpen);
                  if (historyOpen) loadHistory();
                },
                child: Text(
                  historyOpen
                      ? 'Masquer l’historique'
                      : 'Afficher l’historique',
                ),
              ),
              if (historyOpen) ...[
                kitchenErrorText(historyError),
                if (historyBusy) const LinearProgressIndicator(),
                if (!historyBusy && history.isEmpty)
                  const Text('Aucune intervention consignée.'),
                for (final h in history)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      '${crmActionLabel(h['action'])} · ${crmDate(h['createdAt'])}\n${h['reason'] ?? ''}',
                    ),
                  ),
                kitchenPagination(historyPage, historyMore, historyBusy, (p) {
                  historyPage = p;
                  loadHistory();
                }),
              ],
            ],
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
