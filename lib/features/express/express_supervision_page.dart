import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../orders/management/order_vocabulary.dart' show formatDateTime;
import '../shell/text_prompt_dialog.dart';
import 'template_editor.dart';

import 'package:miadounou_admin/features/shell/operation_records.dart';

import '../../ui/admin_tokens.dart';

const expressStatusLabels = {
  'pending_payment': 'En attente de paiement',
  'confirmed': 'Confirmées',
  'preparing': 'En préparation',
  'ready': 'Prêtes',
  'assigned_to_delivery': 'Livreur affecté',
  'picked_up': 'Récupérées',
  'on_the_way': 'En route',
  'delivered': 'Livrées',
  'cancelled': 'Annulées',
  'delivery_failed': 'Échec de livraison',
};

/// Étapes en cours : comptées sur toutes les dates (une commande bloquée depuis hier reste visible).
const expressCurrentStatuses = {
  'confirmed',
  'preparing',
  'ready',
  'assigned_to_delivery',
  'picked_up',
  'on_the_way',
};

const deliveryLogLabels = {
  'PENDING': 'En attente',
  'PROCESSING': 'En cours',
  'SENT': 'Envoyée',
  'FAILED': 'Échec',
  'INVALID_TARGET': 'Destinataire invalide',
  'UNKNOWN': 'Résultat incertain',
  'CANCELED': 'Annulée',
};

/// EXPRESS supervision inside the existing administration: indicators per
/// customer status (same status manager as the client app), notification
/// delivery logs with relaunch, and the read-only template catalogue.
class ExpressSupervisionPage extends StatefulWidget {
  const ExpressSupervisionPage({required this.api, this.kitchenId, super.key});
  final AdminApiClient api;
  final String? kitchenId;

  @override
  State<ExpressSupervisionPage> createState() => _ExpressSupervisionPageState();
}

class _ExpressSupervisionPageState extends State<ExpressSupervisionPage> {
  String _range = 'today';
  String _channel = 'PUSH';
  String? _status;
  Map<String, dynamic>? _overview;
  Map<String, dynamic>? _logs;
  List<dynamic> _templates = const [];
  String? _error;
  bool _loading = false;

  bool get _canSeeNotifications => widget.api.allows('system.read');
  bool get _canRetry => widget.api.allows('system.write');
  bool get _canSeeCash => widget.api.allows('finance.read');
  bool get _canRemit => widget.api.allows('finance.payout');
  bool get _canSeeSuspensions => widget.api.allows('customers.read');
  bool get _canReactivate => widget.api.allows('customers.restrict');
  List<dynamic> _cash = const [];
  List<dynamic> _suspensions = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final kitchen = widget.kitchenId == null
          ? ''
          : '&kitchenId=${widget.kitchenId}';
      final overview = await widget.api.get(
        '/admin/express/overview?range=$_range$kitchen',
        authenticated: true,
      );
      Map<String, dynamic>? logs;
      var templates = const <dynamic>[];
      if (_canSeeNotifications) {
        final status = _status == null ? '' : '&status=$_status';
        logs = _map(
          await widget.api.get(
            '/admin/express/notifications?channel=$_channel$status&limit=50',
            authenticated: true,
          ),
        );
        templates =
            (_map(
                  await widget.api.get(
                    '/admin/express/notification-templates',
                    authenticated: true,
                  ),
                )['items']
                as List?) ??
            const [];
      }
      final cash = _canSeeCash
          ? (_map(
                      await widget.api.get(
                        '/admin/express/cash-positions',
                        authenticated: true,
                      ),
                    )['items']
                    as List?) ??
                const []
          : const <dynamic>[];
      final suspensions = _canSeeSuspensions
          ? (_map(
                      await widget.api.get(
                        '/admin/express/cash-suspensions',
                        authenticated: true,
                      ),
                    )['items']
                    as List?) ??
                const []
          : const <dynamic>[];
      if (!mounted) return;
      setState(() {
        _overview = _map(overview);
        _logs = logs;
        _templates = templates;
        _cash = cash;
        _suspensions = suspensions;
      });
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is AdminApiException
              ? error.message
              : 'Supervision indisponible.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Map<String, dynamic> _map(dynamic value) =>
      value is Map<String, dynamic> ? value : const {};

  Future<String?> _prompt(
    String title,
    String label, {
    String? detail,
    bool multiline = false,
  }) => showDialog<String>(
    context: context,
    builder: (_) => TextPromptDialog(
      title: title,
      label: label,
      detail: detail,
      action: 'Continuer',
      multiline: multiline,
      minLength: 1,
    ),
  );

  Future<void> _post(
    String path,
    Map<String, dynamic> body,
    String done,
  ) async {
    try {
      await widget.api.post(path, body: body, authenticated: true);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is AdminApiException ? error.message : 'Action impossible.',
          ),
        ),
      );
    }
  }

  /// Cash handed back by a driver: amount, cash receipt number, control note.
  Future<void> _remit(Map<String, dynamic> row) async {
    final owed = row['cashOwed'];
    final amountText = await _prompt(
      'Remise d’espèces · ${row['fullName'] ?? ''}',
      'Montant remis (XOF)',
      detail:
          'Espèces dues : $owed XOF. Le montant ne peut pas dépasser ce solde.',
    );
    final amount = int.tryParse(amountText ?? '');
    if (amount == null || amount <= 0 || !mounted) return;
    final receipt = await _prompt(
      'Reçu de caisse',
      'Numéro du reçu remis au livreur',
    );
    if (receipt == null || !mounted) return;
    final note = await _prompt(
      'Note de contrôle',
      'Ce qui a été vérifié (journalisé)',
      multiline: true,
    );
    if (note == null || note.length < 3 || !mounted) return;
    await _post('/admin/express/drivers/${row['driverId']}/cash-remittances', {
      'amount': amount,
      'receipt': receipt,
      'note': note,
    }, 'Remise enregistrée.');
  }

  Future<void> _reactivate(Map<String, dynamic> row) async {
    final reason = await _prompt(
      'Réactiver le paiement à la livraison',
      'Motif (journalisé)',
      multiline: true,
    );
    if (reason == null || reason.length < 3 || !mounted) return;
    await _post(
      '/admin/express/customers/${row['customerId']}/cash-on-delivery/reactivate',
      {'reason': reason},
      'Paiement à la livraison réactivé.',
    );
  }

  Future<void> _retry(Map<String, dynamic> item) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => const TextPromptDialog(
        title: 'Relancer l’envoi',
        label: 'Motif (journalisé)',
        action: 'Relancer',
        multiline: false,
      ),
    );
    if (reason == null || reason.length < 3) return;
    try {
      await widget.api.post(
        '/admin/express/notifications/${_channel == 'EMAIL' ? 'email' : 'push'}/${item['id']}/retry',
        body: {'reason': reason},
        authenticated: true,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Relance programmée.')));
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is AdminApiException ? error.message : 'Relance impossible.',
          ),
        ),
      );
    }
  }

  Future<void> _editTemplate(Map<String, dynamic> template) async {
    final saved = await showDialog<bool>(
      context: context,
      // Pas de fermeture au clic extérieur : un envoi en cours laisserait la liste périmée.
      barrierDismissible: false,
      builder: (_) => TemplateEditorDialog(api: widget.api, template: template),
    );
    if (saved == true && mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final overview = _overview;
    final counts = _map(overview?['counts']);
    // Ancienne API sans `current` : repli sur les compteurs de la période.
    final current = overview?['current'] is Map
        ? _map(overview!['current'])
        : counts;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Supervision EXPRESS',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            ),
            DropdownButton<String>(
              value: _range,
              onChanged: _loading
                  ? null
                  : (v) {
                      if (v != null) {
                        setState(() => _range = v);
                        _load();
                      }
                    },
              items: const [
                DropdownMenuItem(value: 'today', child: Text('Jour métier')),
                DropdownMenuItem(value: '7d', child: Text('7 jours')),
                DropdownMenuItem(value: '30d', child: Text('30 jours')),
              ],
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: _loading ? null : _load,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Actualiser'),
            ),
          ],
        ),
        if (overview?['period'] is Map)
          Text(
            '${(overview!['period'] as Map)['label'] ?? ''} · étapes en cours et « En livraison » : toutes dates',
            style: const TextStyle(color: AdminColors.muted, fontSize: 12),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              _error!,
              style: const TextStyle(color: AdminColors.error),
            ),
          ),
        if (_loading && overview == null)
          const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator()),
          ),
        if (overview != null) ...[
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _Metric(
                'Commandes du jour',
                '${overview['today'] ?? 0}',
                Icons.today_outlined,
              ),
              _Metric(
                'Sur la période',
                '${overview['total'] ?? 0}',
                Icons.receipt_long_outlined,
              ),
              _Metric(
                'En livraison',
                '${overview['inDelivery'] ?? 0}',
                Icons.delivery_dining_outlined,
              ),
              _Metric(
                'En incident',
                '${overview['incidents'] ?? 0}',
                Icons.report_problem_outlined,
                alert: (overview['incidents'] ?? 0) != 0,
              ),
              for (final entry in expressStatusLabels.entries)
                _Metric(
                  entry.value,
                  '${(expressCurrentStatuses.contains(entry.key) ? current : counts)[entry.key] ?? 0}',
                  expressCurrentStatuses.contains(entry.key)
                      ? Icons.pending_actions_outlined
                      : Icons.circle_outlined,
                  key: ValueKey('express-count-${entry.key}'),
                ),
            ],
          ),
        ],
        if (_canSeeNotifications && _logs != null) ...[
          const SizedBox(height: 28),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Journaux d’envoi des notifications',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
              ),
              Text(
                'Échecs : push ${_map(_logs!['failures'])['push'] ?? 0} · email ${_map(_logs!['failures'])['email'] ?? 0}',
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            children: [
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'PUSH', label: Text('Push')),
                  ButtonSegment(value: 'EMAIL', label: Text('Email')),
                ],
                selected: {_channel},
                onSelectionChanged: (v) {
                  setState(() => _channel = v.first);
                  _load();
                },
              ),
              DropdownButton<String?>(
                value: _status,
                hint: const Text('Tous les statuts'),
                onChanged: (v) {
                  setState(() => _status = v);
                  _load();
                },
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('Tous les statuts'),
                  ),
                  for (final entry in deliveryLogLabels.entries)
                    DropdownMenuItem<String?>(
                      value: entry.key,
                      child: Text(entry.value),
                    ),
                ],
              ),
            ],
          ),
          if (((_logs!['items'] as List?) ?? const []).isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Aucun envoi pour ce filtre.'),
            ),
          for (final raw in (_logs!['items'] as List?) ?? const [])
            if (raw is Map<String, dynamic>)
              Card(
                child: ListTile(
                  title: Text('${_map(raw['notification'])['title'] ?? '—'}'),
                  subtitle: Text(
                    '${deliveryLogLabels[raw['status']] ?? raw['status']} · ${raw['attemptCount'] ?? 0} tentative(s)'
                    '${(raw['lastError'] ?? '').toString().isEmpty ? '' : ' · ${raw['lastError']}'}'
                    '${_map(raw['notification'])['orderId'] == null ? '' : ' · commande ${shortenIds('${_map(raw['notification'])['orderId']}')}'}',
                  ),
                  trailing:
                      _canRetry && ['FAILED', 'UNKNOWN'].contains(raw['status'])
                      ? TextButton(
                          onPressed: () => _retry(raw),
                          child: const Text('Relancer'),
                        )
                      : null,
                ),
              ),
          const SizedBox(height: 28),
          const Text(
            'Modèles de notification',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const Text(
            'Messages principaux. Les textes fixes sont modifiables ; les textes calculés (nom du livreur, montant) passent par une livraison.',
            style: TextStyle(color: AdminColors.muted, fontSize: 12),
          ),
          for (final raw in _templates)
            if (raw is Map<String, dynamic>)
              ListTile(
                dense: true,
                title: Row(
                  children: [
                    Flexible(
                      child: Text(
                        '${raw['title']} · ${raw['audience'] == 'driver' ? 'livreur' : 'client'}',
                      ),
                    ),
                    if (raw['modified'] == true) ...[
                      const SizedBox(width: 8),
                      const Text(
                        'Modifié',
                        style: TextStyle(
                          color: AdminColors.action,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ],
                ),
                subtitle: Text(
                  '${raw['body']}${raw['email'] == true ? ' · aussi par email' : ''}',
                ),
                // Sans le champ « editable » (serveur plus ancien) : code de l'événement, comme avant.
                trailing: raw['editable'] == true && _canRetry
                    ? TextButton(
                        onPressed: () => _editTemplate(raw),
                        child: const Text('Modifier'),
                      )
                    : Text(
                        raw['editable'] == false
                            ? 'Texte calculé, non modifiable'
                            : '${raw['event']}',
                        style: const TextStyle(
                          fontSize: 11,
                          color: AdminColors.muted,
                        ),
                      ),
              ),
        ],
        if (_canSeeCash) ...[
          const SizedBox(height: 28),
          const Text(
            'Espèces à rapprocher',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const Text(
            'Espèces encaissées à la livraison et pas encore remises par le livreur ; elles sont déduites de ses versements.',
            style: TextStyle(color: AdminColors.muted, fontSize: 12),
          ),
          if (_cash.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Aucune espèce à rapprocher.'),
            ),
          for (final raw in _cash)
            if (raw is Map<String, dynamic>)
              Card(
                child: ListTile(
                  title: Text(
                    '${(raw['fullName'] ?? '').toString().isEmpty ? raw['driverId'] : raw['fullName']}',
                  ),
                  subtitle: Text('${raw['cashOwed']} XOF dus'),
                  trailing: _canRemit
                      ? TextButton(
                          key: ValueKey('remit-${raw['driverId']}'),
                          onPressed: () => _remit(raw),
                          child: const Text('Enregistrer une remise'),
                        )
                      : null,
                ),
              ),
        ],
        if (_canSeeSuspensions) ...[
          const SizedBox(height: 28),
          const Text(
            'Paiement à la livraison suspendu',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          if (_suspensions.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Aucun client suspendu.'),
            ),
          for (final raw in _suspensions)
            if (raw is Map<String, dynamic>)
              Card(
                child: ListTile(
                  title: Text(
                    '${(raw['fullName'] ?? '').toString().isEmpty ? raw['customerId'] : raw['fullName']}',
                  ),
                  subtitle: Text(
                    'Suspendu depuis ${formatDateTime(DateTime.tryParse('${raw['suspendedAt']}'))}',
                  ),
                  trailing: _canReactivate
                      ? TextButton(
                          key: ValueKey('reactivate-${raw['customerId']}'),
                          onPressed: () => _reactivate(raw),
                          child: const Text('Réactiver'),
                        )
                      : null,
                ),
              ),
        ],
      ],
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric(
    this.label,
    this.value,
    this.icon, {
    this.alert = false,
    super.key,
  });
  final String label, value;
  final IconData icon;
  final bool alert;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 190,
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              icon,
              size: 18,
              color: alert ? AdminColors.error : AdminColors.info,
            ),
            const SizedBox(height: 8),
            Text(
              value,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: alert ? AdminColors.error : null,
              ),
            ),
            Text(
              label,
              style: const TextStyle(fontSize: 12, color: AdminColors.muted),
            ),
          ],
        ),
      ),
    ),
  );
}
