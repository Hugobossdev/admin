import 'package:flutter/material.dart';

import '../../../core/admin_api.dart';
import 'order_detail_view.dart';
import 'order_vocabulary.dart';
import '../../../ui/admin_tokens.dart';

/// Incidents d'une commande : liste, déclaration, prise en charge, résolution
/// (action corrective obligatoire), clôture. Les droits et le cycle de vie sont
/// revérifiés par le serveur ; l'interface n'affiche que ce que le droit
/// `orders.incidents` permet.
class OrderIncidentsPanel extends StatelessWidget {
  const OrderIncidentsPanel({
    required this.api,
    required this.orderId,
    required this.incidents,
    required this.busy,
    required this.run,
    super.key,
  });
  final AdminApiClient api;
  final String orderId;
  final List<AdminOrderIncident> incidents;
  final bool busy;

  /// Exécute une action serveur puis recharge la fiche (message de succès en premier argument).
  final IncidentRun run;

  bool get _canWrite =>
      api.allows('orders.incidents') && api.kitchenScope.canMutate;

  Future<void> _declare(BuildContext context) async {
    final draft = await showDialog<(String, String)>(
      context: context,
      builder: (_) => const _DeclareIncidentDialog(),
    );
    if (draft == null) return;
    await run(
      'Incident déclaré.',
      () => api.createOrderIncident(
        orderId,
        type: draft.$1,
        description: draft.$2,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final active = incidents.where((i) => i.active).length;
    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.report_problem_outlined,
                  size: 18,
                  color: AdminColors.brand,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    active == 0 ? 'Incidents' : 'Incidents · $active à traiter',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                ),
                if (_canWrite)
                  TextButton.icon(
                    key: const Key('incident-declare'),
                    onPressed: busy ? null : () => _declare(context),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Signaler'),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            if (incidents.isEmpty)
              const Text(
                'Aucun incident sur cette commande.',
                style: TextStyle(color: AdminColors.muted),
              ),
            for (final incident in incidents) ...[
              const Divider(height: 18),
              _IncidentTile(
                incident: incident,
                actions: incidentActions(context, api, incident, busy, run),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

typedef IncidentRun = Future<void> Function(
  String success,
  Future<dynamic> Function() call,
);

/// Actions d'un incident selon son statut ; aucune sans le droit `orders.incidents`.
List<Widget> incidentActions(
  BuildContext context,
  AdminApiClient api,
  AdminOrderIncident incident,
  bool busy,
  IncidentRun run,
) {
  // Vue globale : le serveur refuserait après la saisie.
  if (!api.allows('orders.incidents') || !api.kitchenScope.canMutate) {
    return const [];
  }
  Future<void> resolve() async {
    final action = await showDialog<String>(
      context: context,
      builder: (_) => _ResolveIncidentDialog(incident: incident),
    );
    if (action == null) return;
    await run(
      'Incident résolu.',
      () => api.transitionIncident(
        incident.id,
        'resolve',
        correctiveAction: action,
      ),
    );
  }

  return [
    if (incident.status == 'OPEN')
      TextButton(
        onPressed: busy
            ? null
            : () => run(
                'Incident pris en charge.',
                () => api.transitionIncident(incident.id, 'take'),
              ),
        child: const Text('Prendre en charge'),
      ),
    if (incident.active)
      FilledButton.tonal(
        onPressed: busy ? null : resolve,
        child: const Text('Résoudre'),
      ),
    if (incident.status == 'RESOLVED') ...[
      FilledButton.tonal(
        onPressed: busy
            ? null
            : () => run(
                'Incident clôturé.',
                () => api.transitionIncident(incident.id, 'close'),
              ),
        child: const Text('Clôturer'),
      ),
      TextButton(
        onPressed: busy
            ? null
            : () => run(
                'Incident rouvert.',
                () => api.transitionIncident(incident.id, 'reopen'),
              ),
        child: const Text('Rouvrir'),
      ),
    ],
  ];
}

class _IncidentTile extends StatelessWidget {
  const _IncidentTile({required this.incident, required this.actions});
  final AdminOrderIncident incident;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final color = incidentStatusColor(incident.status);
    final meta = [
      formatDateTime(incident.createdAt),
      incidentSourceLabels[incident.source] ?? incident.source,
      if (incident.reportedByName != null) 'par ${incident.reportedByName}',
      if (incident.ownerName != null) 'responsable : ${incident.ownerName}',
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              incident.typeLabel,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: color.withValues(alpha: .11),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                incidentStatusLabels[incident.status] ?? incident.status,
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.w800,
                  fontSize: 11,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        SelectableText(incident.description),
        const SizedBox(height: 2),
        Text(
          meta,
          style: const TextStyle(color: AdminColors.muted, fontSize: 12),
        ),
        if (incident.correctiveAction != null) ...[
          const SizedBox(height: 4),
          Text(
            'Action corrective : ${incident.correctiveAction}',
            style: const TextStyle(fontSize: 13),
          ),
        ],
        if (actions.isNotEmpty) ...[
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 6, children: actions),
        ],
      ],
    );
  }
}

class _DeclareIncidentDialog extends StatefulWidget {
  const _DeclareIncidentDialog();

  @override
  State<_DeclareIncidentDialog> createState() => _DeclareIncidentDialogState();
}

class _DeclareIncidentDialogState extends State<_DeclareIncidentDialog> {
  String? type;
  final description = TextEditingController();
  String? error;

  @override
  void dispose() {
    description.dispose();
    super.dispose();
  }

  void _submit() {
    if (type == null) {
      setState(() => error = 'Choisissez un type d’incident.');
      return;
    }
    if (description.text.trim().length < 3) {
      setState(() => error = 'Décrivez l’incident (3 caractères minimum).');
      return;
    }
    Navigator.pop(context, (type!, description.text.trim()));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Signaler un incident'),
    content: SizedBox(
      width: 440,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<String>(
            key: const Key('incident-type'),
            initialValue: type,
            decoration: const InputDecoration(labelText: 'Type d’incident'),
            items: [
              for (final entry in staffIncidentTypes.entries)
                DropdownMenuItem(value: entry.key, child: Text(entry.value)),
            ],
            onChanged: (value) => setState(() {
              type = value;
              error = null;
            }),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('incident-description'),
            controller: description,
            maxLength: 2000,
            minLines: 2,
            maxLines: 5,
            decoration: const InputDecoration(labelText: 'Description'),
          ),
          if (error != null)
            Text(error!, style: const TextStyle(color: AdminColors.error)),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annuler'),
      ),
      FilledButton(
        key: const Key('incident-submit'),
        onPressed: _submit,
        child: const Text('Signaler'),
      ),
    ],
  );
}

class _ResolveIncidentDialog extends StatefulWidget {
  const _ResolveIncidentDialog({required this.incident});
  final AdminOrderIncident incident;

  @override
  State<_ResolveIncidentDialog> createState() => _ResolveIncidentDialogState();
}

class _ResolveIncidentDialogState extends State<_ResolveIncidentDialog> {
  final action = TextEditingController();
  String? error;

  @override
  void dispose() {
    action.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Résoudre : ${widget.incident.typeLabel}'),
    content: SizedBox(
      width: 440,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('incident-corrective-action'),
            controller: action,
            maxLength: 2000,
            minLines: 2,
            maxLines: 5,
            decoration: const InputDecoration(
              labelText: 'Action corrective',
              helperText: 'Ce qui a été fait pour régler l’incident.',
            ),
          ),
          if (error != null)
            Text(error!, style: const TextStyle(color: AdminColors.error)),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Annuler'),
      ),
      FilledButton(
        key: const Key('incident-resolve-submit'),
        onPressed: () {
          if (action.text.trim().length < 3) {
            setState(
              () => error =
                  'Décrivez l’action corrective (3 caractères minimum).',
            );
            return;
          }
          Navigator.pop(context, action.text.trim());
        },
        child: const Text('Marquer résolu'),
      ),
    ],
  );
}

/// File des incidents de la cuisine sélectionnée (toutes commandes) : filtre
/// par statut, actions du cycle de vie et ouverture de la fiche commande.
class IncidentsBoard extends StatefulWidget {
  const IncidentsBoard({required this.api, this.onChanged, super.key});
  final AdminApiClient api;
  final VoidCallback? onChanged;

  @override
  State<IncidentsBoard> createState() => _IncidentsBoardState();
}

class _IncidentsBoardState extends State<IncidentsBoard> {
  static const _pageSize = 50;
  static const _filters = {
    'active': 'À traiter',
    'RESOLVED': 'Résolus',
    'CLOSED': 'Clôturés',
    '': 'Tous',
  };
  String status = 'active';
  int offset = 0;
  bool loading = true, busy = false;
  String? error, notice;
  ({List<AdminOrderIncident> items, int total, int open, int inProgress})? page;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final next = await widget.api.fetchIncidents(
        status: status,
        offset: offset,
        limit: _pageSize,
      );
      if (!mounted) return;
      // Le dernier incident de cette page vient d'être traité.
      if (next.items.isEmpty && offset > 0) {
        offset = offset > _pageSize ? offset - _pageSize : 0;
        return await _load();
      }
      setState(() => page = next);
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is AdminApiException ? e.message : 'Incidents indisponibles. Vérifiez la connexion puis réessayez.',
        );
      }
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _run(String success, Future<dynamic> Function() call) async {
    setState(() {
      busy = true;
      notice = null;
    });
    try {
      await call();
      notice = success;
      widget.onChanged?.call();
    } catch (e) {
      notice = e is AdminApiException
          ? e.message
          : 'Action impossible. Vérifiez la connexion puis réessayez.';
    }
    await _load();
    if (mounted) setState(() => busy = false);
  }

  void _filter(String value) {
    status = value;
    offset = 0;
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = page;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          p == null
              ? 'Incidents'
              : 'Incidents · ${p.open} ouvert(s) · ${p.inProgress} en cours',
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final f in _filters.entries)
              ChoiceChip(
                label: Text(f.value),
                selected: status == f.key,
                onSelected: loading ? null : (_) => _filter(f.key),
              ),
            IconButton(
              tooltip: 'Actualiser',
              onPressed: loading ? null : _load,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        if (loading) const LinearProgressIndicator(),
        if (notice != null)
          Padding(padding: const EdgeInsets.only(top: 8), child: Text(notice!)),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              error!,
              style: const TextStyle(color: AdminColors.error),
            ),
          ),
        if (p != null && p.items.isEmpty && !loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'Aucun incident pour ce filtre.',
              style: TextStyle(color: AdminColors.muted),
            ),
          ),
        for (final incident in p?.items ?? const <AdminOrderIncident>[]) ...[
          const Divider(height: 22),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => showOrderDetail(
                context,
                api: widget.api,
                orderId: incident.orderId,
                onChanged: _load,
              ),
              icon: const Icon(Icons.receipt_long_outlined, size: 18),
              label: Text('Commande ${shortOrderId(incident.orderId)}'),
            ),
          ),
          _IncidentTile(
            incident: incident,
            actions: incidentActions(context, widget.api, incident, busy, _run),
          ),
        ],
        if (p != null && p.total > _pageSize)
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Text('${offset + 1}–${offset + p.items.length} sur ${p.total}'),
              IconButton(
                tooltip: 'Page précédente',
                onPressed: loading || offset == 0
                    ? null
                    : () {
                        offset -= _pageSize;
                        _load();
                      },
                icon: const Icon(Icons.chevron_left),
              ),
              IconButton(
                tooltip: 'Page suivante',
                onPressed: loading || offset + _pageSize >= p.total
                    ? null
                    : () {
                        offset += _pageSize;
                        _load();
                      },
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
      ],
    );
  }
}

/// Ouvre la file des incidents en panneau, depuis l'espace Commandes.
Future<void> showIncidentsBoard(
  BuildContext context, {
  required AdminApiClient api,
  VoidCallback? onChanged,
}) => showDialog<void>(
  context: context,
  builder: (context) => Dialog(
    insetPadding: const EdgeInsets.all(16),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 760, maxHeight: 820),
      child: Stack(
        children: [
          SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 22, 56, 22),
            child: IncidentsBoard(api: api, onChanged: onChanged),
          ),
          Positioned(
            top: 8,
            right: 8,
            child: IconButton(
              tooltip: 'Fermer',
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close),
            ),
          ),
        ],
      ),
    ),
  ),
);
