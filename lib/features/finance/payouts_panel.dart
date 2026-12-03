import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../core/csv_download.dart';
import '../shell/operation_actions.dart';
import '../shell/operation_form.dart';
import '../../ui/admin_tokens.dart';

const payoutLabels = {
  'REQUESTED': 'À valider',
  'APPROVED': 'Validé, à transmettre',
  'PROCESSING': 'Versement en cours',
  'RECONCILIATION_REQUIRED': 'À rapprocher',
  'PAID': 'Versé',
  'FAILED': 'Échec confirmé',
  'REJECTED': 'Demande refusée',
};
const _historyLabels = {
  'driver.payout_requested': 'Demande enregistrée',
  'driver.payout_approve': 'Validation Finance',
  'driver.payout_reject': 'Demande refusée',
  'driver.payout_reconcile': 'Vérification demandée',
  'driver.payout_submission_started': 'Transmission engagée',
  'driver.payout_checked': 'Prestataire consulté',
  'driver.payout_paid': 'Versement confirmé',
  'driver.payout_failed': 'Échec confirmé',
};
String _status(dynamic value) => payoutLabels[value] ?? '$value';
String _money(dynamic value) => value is int ? '$value FCFA' : 'Indisponible';
String _date(dynamic value) {
  final date = DateTime.tryParse('$value')?.toLocal();
  return date == null
      ? '—'
      : '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
}

Map<String, dynamic> _object(dynamic value) {
  if (value is! Map<String, dynamic>) throw const FormatException();
  return value;
}

List<Map<String, dynamic>> _rows(dynamic value) {
  if (value is! List) throw const FormatException();
  return value.map(_object).toList();
}

String _error(Object e) => e is AdminApiException
    ? e.message
    : 'Règlements indisponibles. Réessaie après actualisation.';

class PayoutsPanel extends StatefulWidget {
  const PayoutsPanel({super.key, required this.api});
  final AdminApiClient api;
  @override
  State<PayoutsPanel> createState() => _PayoutsPanelState();
}

class _PayoutsPanelState extends State<PayoutsPanel> {
  Map<String, dynamic>? data;
  bool loading = true, exporting = false;
  String filter = '', error = '';
  int page = 0, generation = 0;
  String get query => Uri(
    queryParameters: {
      'limit': '25',
      'offset': '${page * 25}',
      if (filter.isNotEmpty) 'status': filter,
    },
  ).query;
  bool get allowed => widget.api.allows('finance.read');

  @override
  void initState() {
    super.initState();
    widget.api.sessionVersion.addListener(sessionChanged);
    load();
  }

  void sessionChanged() {
    generation++;
    if (mounted) {
      setState(() {
        data = null;
        loading = false;
        error = 'La session a changé. Rouvre les finances.';
      });
    }
  }

  @override
  void dispose() {
    widget.api.sessionVersion.removeListener(sessionChanged);
    generation++;
    super.dispose();
  }

  Future<void> load() async {
    if (!allowed) return;
    final ticket = ++generation;
    setState(() {
      loading = true;
      error = '';
    });
    try {
      final result = _object(
        await widget.api.get('/admin/payouts?$query', authenticated: true),
      );
      _rows(result['items']);
      _object(result['provider']);
      _object(result['summary']);
      if (result['hasMore'] is! bool || result['total'] is! int) {
        throw const FormatException();
      }
      if (!mounted || ticket != generation || !allowed) return;
      if (page > 0 && (result['items'] as List).isEmpty) {
        page--;
        await load();
        return;
      }
      setState(() => data = result);
    } catch (e) {
      if (mounted && ticket == generation) {
        setState(() {
          data = null;
          error = _error(e);
        });
      }
    } finally {
      if (mounted && ticket == generation) setState(() => loading = false);
    }
  }

  Future<void> export() async {
    final ticket = generation;
    setState(() => exporting = true);
    try {
      final result = _object(
        await widget.api.get(
          '/admin/payouts/export?$query',
          authenticated: true,
        ),
      );
      if (!mounted || ticket != generation || !allowed) return;
      if (result['csv'] is! String) throw const FormatException();
      downloadCsv('reglements-page-${page + 1}.csv', result['csv'] as String);
    } catch (e) {
      if (mounted && ticket == generation) setState(() => error = _error(e));
    } finally {
      if (mounted) setState(() => exporting = false);
    }
  }

  Future<void> open(String id) async {
    await showDialog<void>(
      context: context,
      builder: (_) => PayoutDetail(api: widget.api, id: id),
    );
    if (mounted && allowed) await load();
  }

  @override
  Widget build(BuildContext context) {
    if (!allowed) return const SizedBox.shrink();
    final d = data, provider = d == null ? null : _object(d['provider']);
    final rows = d == null ? <Map<String, dynamic>>[] : _rows(d['items']);
    return Card(
      margin: EdgeInsets.zero,
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Règlements livreurs',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            const Text(
              'Toutes les cuisines · les versements sont confirmés par le prestataire.',
              style: TextStyle(color: AdminColors.muted),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 245,
                  child: DropdownButtonFormField<String>(
                    initialValue: filter,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'État du règlement',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('Tous les états'),
                      ),
                      ...payoutLabels.entries.map(
                        (e) => DropdownMenuItem(
                          value: e.key,
                          child: Text(e.value),
                        ),
                      ),
                    ],
                    onChanged: loading || exporting
                        ? null
                        : (value) {
                            setState(() {
                              filter = value!;
                              page = 0;
                            });
                            load();
                          },
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: loading || exporting ? null : load,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Actualiser les règlements'),
                ),
                TextButton.icon(
                  onPressed: loading || exporting || rows.isEmpty
                      ? null
                      : export,
                  icon: const Icon(Icons.download_outlined),
                  label: Text(
                    exporting ? 'Export en cours…' : 'Exporter cette page',
                  ),
                ),
              ],
            ),
            if (provider != null && provider['configured'] != true)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Text(
                  '${provider['unavailableReason'] ?? 'Versements non activés.'}',
                  style: const TextStyle(color: AdminColors.muted),
                ),
              ),
            if (d != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Wrap(
                  spacing: 24,
                  runSpacing: 8,
                  children: [
                    Text('Réservé : ${_money(d['summary']['reserved'])}'),
                    Text('Versé : ${_money(d['summary']['paid'])}'),
                    Text('${d['total']} demande(s) · filtre courant'),
                  ],
                ),
              ),
            if (loading) const LinearProgressIndicator(),
            if (error.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  error,
                  style: const TextStyle(color: AdminColors.error),
                ),
              ),
            if (!loading && error.isEmpty && rows.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Text('Aucun règlement pour ce filtre.'),
              ),
            for (final row in rows) ...[
              const Divider(height: 1),
              InkWell(
                onTap: loading ? null : () => open('${row['id']}'),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 16,
                        runSpacing: 4,
                        children: [
                          Text(
                            '${row['driverName']}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(_money(row['amount'])),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${_status(row['status'])} · ${_date(row['createdAt'])}',
                      ),
                      if ((row['ledgerIssues'] as List?)?.isNotEmpty == true)
                        const Text(
                          'Écart au registre à vérifier',
                          style: TextStyle(color: AdminColors.error),
                        ),
                      const SizedBox(height: 4),
                      const Text(
                        'Consulter le règlement',
                        style: TextStyle(decoration: TextDecoration.underline),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton(
                  onPressed: loading || exporting || page == 0
                      ? null
                      : () {
                          page--;
                          load();
                        },
                  child: const Text('Précédent'),
                ),
                Text('Page ${page + 1}'),
                TextButton(
                  onPressed: loading || exporting || d?['hasMore'] != true
                      ? null
                      : () {
                          page++;
                          load();
                        },
                  child: const Text('Suivant'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class PayoutDetail extends StatefulWidget {
  const PayoutDetail({super.key, required this.api, required this.id});
  final AdminApiClient api;
  final String id;
  @override
  State<PayoutDetail> createState() => _PayoutDetailState();
}

class _PayoutDetailState extends State<PayoutDetail> {
  Map<String, dynamic>? data;
  bool loading = true;
  String error = '';
  int historyPage = 0, generation = 0;
  late final int session;
  bool get current =>
      mounted &&
      widget.api.sessionVersion.value == session &&
      widget.api.allows('finance.read');
  String? get pendingAction {
    for (final action in ['approve', 'reject', 'reconcile']) {
      if (widget.api.pendingCatalogWrite(
            '/admin/payouts/${widget.id}/$action',
          ) !=
          null) {
        return action;
      }
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    session = widget.api.sessionVersion.value;
    widget.api.sessionVersion.addListener(sessionChanged);
    load();
  }

  void sessionChanged() {
    generation++;
    if (mounted) {
      setState(() {
        data = null;
        error = 'La session a changé. Ferme cette fiche.';
        loading = false;
      });
    }
  }

  @override
  void dispose() {
    widget.api.sessionVersion.removeListener(sessionChanged);
    generation++;
    super.dispose();
  }

  Future<void> load() async {
    if (!current) return;
    final ticket = ++generation;
    setState(() {
      loading = true;
      error = '';
    });
    try {
      final result = _object(
        await widget.api.get(
          '/admin/payouts/${widget.id}?limit=10&offset=${historyPage * 10}',
          authenticated: true,
        ),
      );
      _object(result['payout']);
      _object(result['provider']);
      _rows(result['ledger']);
      _object(result['history']);
      if (current && ticket == generation) setState(() => data = result);
    } catch (e) {
      if (current && ticket == generation) {
        setState(() {
          data = null;
          error = _error(e);
        });
      }
    } finally {
      if (current && ticket == generation) setState(() => loading = false);
    }
  }

  Future<void> action(String operation) async {
    if (!current ||
        loading ||
        data == null ||
        !widget.api.allows('finance.payout')) {
      return;
    }
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => OperationDialog(
        api: widget.api,
        record: _object(data!['payout']),
        action: OperationAction(
          {
            'approve': 'Valider le règlement',
            'reject': 'Refuser la demande',
            'reconcile': 'Vérifier auprès du prestataire',
          }[operation]!,
          '/admin/payouts/${widget.id}/$operation',
          'finance.payout',
          const [reasonInput],
          recoverable: true,
          defaults: {'expectedVersion': data!['payout']['version']},
        ),
      ),
    );
    if (current) await load();
  }

  @override
  Widget build(BuildContext context) {
    final d = data, p = d == null ? null : _object(d['payout']);
    final configured = d?['provider']['configured'] == true;
    final writable = current && !loading && widget.api.allows('finance.payout');
    final pending = pendingAction;
    return AlertDialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      title: const Text('Règlement livreur'),
      content: SizedBox(
        width: 680,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (loading) const LinearProgressIndicator(),
              if (error.isNotEmpty)
                Text(error, style: const TextStyle(color: AdminColors.error)),
              if (p != null) ...[
                Text(
                  '${p['driverName']} · ${_money(p['amount'])}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  _status(p['status']),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                SelectableText('Référence : ${p['id']}'),
                Text(
                  'Demandé le ${_date(p['createdAt'])} · version ${p['version']}',
                ),
                if (p['paidAt'] != null)
                  Text('Versement confirmé le ${_date(p['paidAt'])}'),
                if (p['providerReference'] != null)
                  SelectableText(
                    'Référence prestataire : ${p['providerReference']}',
                  ),
                if (p['decisionReason'] != null)
                  Text('Décision : ${p['decisionReason']}'),
                if (!configured)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      '${d!['provider']['unavailableReason'] ?? 'Prestataire indisponible.'}',
                    ),
                  ),
                if (p['status'] == 'RECONCILIATION_REQUIRED')
                  const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Text(
                      'Le résultat du transfert reste incertain. Le montant reste réservé ; aucune nouvelle émission n’est autorisée.',
                    ),
                  ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 16,
                  runSpacing: 6,
                  children: [
                    Text('Disponible : ${_money(d!['balance']['available'])}'),
                    Text('Réservé : ${_money(d['balance']['reserved'])}'),
                    Text('Versé : ${_money(d['balance']['paid'])}'),
                  ],
                ),
                for (final issue in p['ledgerIssues'] as List)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      '$issue',
                      style: const TextStyle(color: AdminColors.error),
                    ),
                  ),
                const Divider(height: 32),
                Text(
                  'Écritures du versement',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if ((d['ledger'] as List).isEmpty)
                  const Text('Aucune écriture de versement confirmé.'),
                for (final row in _rows(d['ledger']))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      '${row['account']} : ${_money(row['amount'])}\n${row['reference']}',
                    ),
                  ),
                const Divider(height: 32),
                Text(
                  'Historique',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                for (final row in _rows(d['history']['items']))
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      '${_date(row['createdAt'])} · ${_historyLabels[row['action']] ?? row['action']}\n${row['reason'] ?? ''}',
                    ),
                  ),
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TextButton(
                      onPressed: !current || loading || historyPage == 0
                          ? null
                          : () {
                              historyPage--;
                              load();
                            },
                      child: const Text('Historique précédent'),
                    ),
                    Text('Page ${historyPage + 1}'),
                    TextButton(
                      onPressed:
                          !current || loading || d['history']['hasMore'] != true
                          ? null
                          : () {
                              historyPage++;
                              load();
                            },
                      child: const Text('Historique suivant'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (pending != null)
                  OutlinedButton(
                    onPressed: writable ? () => action(pending) : null,
                    child: const Text('Vérifier la décision envoyée'),
                  ),
                if (pending == null)
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      if (p['status'] == 'REQUESTED')
                        FilledButton(
                          onPressed: writable && configured
                              ? () => action('approve')
                              : null,
                          child: const Text('Valider le règlement'),
                        ),
                      if (['REQUESTED', 'APPROVED'].contains(p['status']) &&
                          p['submittedAt'] == null)
                        OutlinedButton(
                          onPressed: writable ? () => action('reject') : null,
                          child: const Text('Refuser la demande'),
                        ),
                      if ([
                        'PROCESSING',
                        'RECONCILIATION_REQUIRED',
                      ].contains(p['status']))
                        OutlinedButton(
                          onPressed: writable && configured
                              ? () => action('reconcile')
                              : null,
                          child: const Text('Vérifier le versement'),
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
          onPressed: !current || loading ? null : load,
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
