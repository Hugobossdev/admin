import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../core/payout_api.dart';
import '../../core/payout_actions.dart';
import 'payout_action_panel.dart';

String _money(int value) =>
    '${value.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ' ')} FCFA';
String _date(DateTime value) =>
    '${value.toLocal().toString().substring(0, 16)} (heure locale)';
String _error(Object error) => error is AdminApiException
    ? error.message
    : 'Connexion indisponible. Réessaie le chargement.';

class PayoutsPage extends StatefulWidget {
  const PayoutsPage({required this.api, super.key});
  final AdminApiClient api;
  @override
  State<PayoutsPage> createState() => _PayoutsPageState();
}

class _PayoutsPageState extends State<PayoutsPage> {
  PayoutPage? result;
  String? status, error;
  bool loading = true;
  int revision = 0;

  @override
  void initState() {
    super.initState();
    widget.api.sessionVersion.addListener(_sessionChanged);
    _load();
  }

  void _sessionChanged() {
    revision++;
    if (mounted) {
      setState(() {
        result = null;
        loading = false;
        error = 'La session a changé. Rouvre ce module après connexion.';
      });
    }
  }

  @override
  void dispose() {
    revision++;
    widget.api.sessionVersion.removeListener(_sessionChanged);
    super.dispose();
  }

  Future<void> _load({int page = 1}) async {
    final current = ++revision;
    setState(() {
      loading = true;
      error = null;
      result = null;
    });
    try {
      final response = await widget.api.payouts(page: page, status: status);
      if (mounted && current == revision) setState(() => result = response);
    } catch (e) {
      if (mounted && current == revision) setState(() => error = _error(e));
    } finally {
      if (mounted && current == revision) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Règlements livreurs',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        const Text(
          'Tous les livreurs · indépendant de la cuisine sélectionnée. Le mode manuel enregistre un paiement effectué hors de l’application.',
        ),
        const SizedBox(height: 16),
        if (widget.api.allows('finance.payout'))
          for (final id in widget.api.payoutActions.pendingIds)
            OutlinedButton.icon(
              icon: const Icon(Icons.history),
              label: const Text('Reprendre une validation en attente'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => _PayoutDetailPage(api: widget.api, id: id),
                ),
              ),
            ),
        Wrap(
          spacing: 16,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 250,
              child: DropdownButton<String>(
                isExpanded: true,
                value: status ?? '',
                onChanged: loading
                    ? null
                    : (value) {
                        setState(() => status = value == '' ? null : value);
                        _load();
                      },
                items: [
                  const DropdownMenuItem(
                    value: '',
                    child: Text('Tous les statuts'),
                  ),
                  for (final entry in payoutLabels.entries)
                    DropdownMenuItem(
                      value: entry.key,
                      child: Text(entry.value),
                    ),
                ],
              ),
            ),
            OutlinedButton.icon(
              onPressed: loading ? null : () => _load(page: result?.page ?? 1),
              icon: const Icon(Icons.refresh),
              label: const Text('Actualiser'),
            ),
          ],
        ),
        if (loading)
          const Padding(
            padding: EdgeInsets.all(24),
            child: CircularProgressIndicator(),
          ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(error!),
          ),
        if (result != null) ...[
          Text('${result!.total} règlement(s) · page ${result!.page}'),
          if (result!.items.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('Aucun règlement pour ces filtres.'),
            ),
          for (final payout in result!.items)
            Card(
              child: ListTile(
                title: Text('${_money(payout.amount)} · ${payout.label}'),
                subtitle: Text(
                  'Référence : ${payout.reference}\nCréé le ${_date(payout.createdAt)}',
                ),
                isThreeLine: true,
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        _PayoutDetailPage(api: widget.api, id: payout.id),
                  ),
                ),
              ),
            ),
          Wrap(
            spacing: 12,
            children: [
              OutlinedButton(
                onPressed: result!.page > 1
                    ? () => _load(page: result!.page - 1)
                    : null,
                child: const Text('Précédent'),
              ),
              OutlinedButton(
                onPressed: result!.hasMore
                    ? () => _load(page: result!.page + 1)
                    : null,
                child: const Text('Suivant'),
              ),
            ],
          ),
        ],
      ],
    ),
  );
}

class _PayoutDetailPage extends StatefulWidget {
  const _PayoutDetailPage({required this.api, required this.id});
  final AdminApiClient api;
  final String id;
  @override
  State<_PayoutDetailPage> createState() => _PayoutDetailPageState();
}

class _PayoutDetailPageState extends State<_PayoutDetailPage> {
  PayoutDetail? detail;
  String? error;
  int revision = 0;
  bool loading = true;
  @override
  void initState() {
    super.initState();
    widget.api.sessionVersion.addListener(_sessionChanged);
    _load();
  }

  void _sessionChanged() {
    revision++;
    if (mounted) {
      setState(() {
        detail = null;
        loading = false;
        error = 'Session terminée. Ferme ce détail.';
      });
    }
  }

  @override
  void dispose() {
    revision++;
    widget.api.sessionVersion.removeListener(_sessionChanged);
    super.dispose();
  }

  Future<void> _load() async {
    final current = ++revision;
    setState(() {
      detail = null;
      error = null;
      loading = true;
    });
    try {
      final value = await widget.api.payout(widget.id);
      if (mounted && current == revision) setState(() => detail = value);
    } catch (e) {
      if (mounted && current == revision) setState(() => error = _error(e));
    } finally {
      if (mounted && current == revision) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Détail du règlement')),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          OutlinedButton(
            onPressed: loading ? null : _load,
            child: const Text('Actualiser'),
          ),
          if (loading) const CircularProgressIndicator(),
          if (error != null) Text(error!),
          if (detail case final value?) ...[
            SelectableText('Référence : ${value.payout.reference}'),
            SelectableText('Identifiant livreur : ${value.payout.driverId}'),
            Text('${value.payout.label} · ${_money(value.payout.amount)}'),
            Text('Créé le ${_date(value.payout.createdAt)}'),
            if (value.payout.paymentReference != null)
              SelectableText(
                'Référence du paiement : ${value.payout.paymentReference}',
              ),
            if (value.payout.paymentMethod != null)
              Text(
                'Moyen : ${{'bank_transfer': 'Virement bancaire', 'mobile_money': 'Mobile money', 'cash': 'Espèces'}[value.payout.paymentMethod] ?? 'Non reconnu'}',
              ),
            if (value.payout.paidAt != null)
              Text('Payé le ${_date(value.payout.paidAt!)}'),
            const SizedBox(height: 20),
            Text(
              'Solde global du livreur',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            for (final entry in const {
              'earned': 'Gains comptabilisés',
              'requested': 'Demandés',
              'approved': 'Approuvés',
              'processing': 'En traitement',
              'reserved': 'Réservés (demandés + approuvés + en traitement)',
              'paid': 'Déjà payés',
              'available': 'Disponibles',
            }.entries)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Text(
                  '${entry.value} : ${_money(value.balance.values[entry.key]!)}',
                ),
              ),
            const SizedBox(height: 16),
            PayoutActionPanel(
              api: widget.api,
              payout: value.payout,
              onChanged: _load,
            ),
          ],
        ],
      ),
    ),
  );
}
