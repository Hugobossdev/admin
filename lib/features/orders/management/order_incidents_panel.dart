import 'package:flutter/material.dart';

import '../../../core/admin_api.dart';
import 'order_vocabulary.dart';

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
  final Future<void> Function(String success, Future<dynamic> Function() call)
  run;

  bool get _canWrite => api.allows('orders.incidents');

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

  Future<void> _resolve(BuildContext context, AdminOrderIncident incident) async {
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
                  color: Color(0xFFF45D3B),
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
                style: TextStyle(color: Color(0xFF667085)),
              ),
            for (final incident in incidents) ...[
              const Divider(height: 18),
              _IncidentTile(
                incident: incident,
                actions: !_canWrite
                    ? const []
                    : [
                        if (incident.status == 'OPEN')
                          TextButton(
                            onPressed: busy
                                ? null
                                : () => run(
                                    'Incident pris en charge.',
                                    () => api.transitionIncident(
                                      incident.id,
                                      'take',
                                    ),
                                  ),
                            child: const Text('Prendre en charge'),
                          ),
                        if (incident.active)
                          FilledButton.tonal(
                            onPressed: busy
                                ? null
                                : () => _resolve(context, incident),
                            child: const Text('Résoudre'),
                          ),
                        if (incident.status == 'RESOLVED') ...[
                          FilledButton.tonal(
                            onPressed: busy
                                ? null
                                : () => run(
                                    'Incident clôturé.',
                                    () => api.transitionIncident(
                                      incident.id,
                                      'close',
                                    ),
                                  ),
                            child: const Text('Clôturer'),
                          ),
                          TextButton(
                            onPressed: busy
                                ? null
                                : () => run(
                                    'Incident rouvert.',
                                    () => api.transitionIncident(
                                      incident.id,
                                      'reopen',
                                    ),
                                  ),
                            child: const Text('Rouvrir'),
                          ),
                        ],
                      ],
              ),
            ],
          ],
        ),
      ),
    );
  }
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
          style: const TextStyle(color: Color(0xFF667085), fontSize: 12),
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
            Text(error!, style: const TextStyle(color: Color(0xFFD94A55))),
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
            Text(error!, style: const TextStyle(color: Color(0xFFD94A55))),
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
              () => error = 'Décrivez l’action corrective (3 caractères minimum).',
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
