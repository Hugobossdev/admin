import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../core/print_html.dart';
import '../orders/preparation_details.dart';
import 'kitchen_ticket.dart';

import 'package:miadounou_admin/features/shell/operation_records.dart';

const kdsStateLabels = {
  'PENDING': 'À faire',
  'ACTIVE': 'En cours',
  'BLOCKED': 'Bloqué',
  'DONE': 'Terminé',
};
String kdsTime(DateTime? time) => time == null
    ? 'Non estimée'
    : '${time.toLocal().hour.toString().padLeft(2, '0')}:${time.toLocal().minute.toString().padLeft(2, '0')}';

String kdsDuration(Duration d) {
  final m = d.inMinutes.abs();
  return m < 60
      ? '$m min'
      : '${m ~/ 60} h ${(m % 60).toString().padLeft(2, '0')}';
}

/// Heure seule aujourd'hui, précédée du jour sinon.
String _kdsAt(DateTime time, DateTime now) {
  final t = time.toLocal(), today = now.toLocal();
  if (t.year == today.year && t.month == today.month && t.day == today.day) {
    return 'à ${kdsTime(t)}';
  }
  String two(int n) => n.toString().padLeft(2, '0');
  return 'le ${two(t.day)}/${two(t.month)} à ${kdsTime(t)}';
}

/// Durée écoulée et retard d'un ticket encore en cuisine ; null une fois prêt.
/// Une commande programmée compte depuis son début prévu, pas depuis sa création.
({String text, String headline, String due, bool late})? kdsTiming(
  AdminKdsTicket t,
  DateTime now,
) {
  if (!['QUEUED', 'PREPARING'].contains(t.status) || t.createdAt == null) {
    return null;
  }
  final due = t.expectedReadyAt ?? t.estimatedReadyAt;
  final source = t.readyAtEstimated ? ' (estimation)' : '';
  final start = t.requestedAt == null
      ? t.createdAt!
      : t.startsAt ?? t.createdAt!;
  if (now.isBefore(start)) {
    final ready = due == null
        ? 'sans heure prévue'
        : 'prête vers ${_kdsAt(due, now).replaceFirst('à ', '')}';
    return (
      text: 'Programmée · à commencer ${_kdsAt(start, now)} · $ready$source',
      headline: _kdsAt(start, now),
      due: ready,
      late: false,
    );
  }
  final since = kdsDuration(now.difference(start));
  if (due == null) {
    return (
      text: 'Depuis $since',
      headline: since,
      due: 'sans heure prévue',
      late: false,
    );
  }
  final late = now.isAfter(due);
  return (
    text: late
        ? 'Depuis $since · en retard de ${kdsDuration(now.difference(due))} sur ${kdsTime(due)}$source'
        : 'Depuis $since · prête vers ${kdsTime(due)}$source',
    headline: since,
    due: late
        ? 'retard · prévue ${kdsTime(due)}'
        : 'prête vers ${kdsTime(due)}',
    late: late,
  );
}

class KdsTicketDetail extends StatefulWidget {
  const KdsTicketDetail({required this.api, required this.ticketId, super.key});
  final AdminApiClient api;
  final String ticketId;
  @override
  State<KdsTicketDetail> createState() => _KdsTicketDetailState();
}

class _KdsTicketDetailState extends State<KdsTicketDetail> {
  AdminKdsTicket? ticket;

  /// Une écriture est en cours ; une relecture ne bloque aucune action.
  bool busy = false;
  bool reading = false;
  int _read = 0;
  String? error;
  late final int revision, session;
  bool get current =>
      mounted &&
      revision == widget.api.kitchenScope.revision &&
      session == widget.api.sessionVersion.value;
  bool get editable =>
      current &&
      !busy &&
      widget.api.allows('production.write') &&
      widget.api.kitchenScope.canMutate &&
      ['QUEUED', 'PREPARING'].contains(ticket?.status) &&
      ticket?.preparationIssue == null;
  @override
  void initState() {
    super.initState();
    revision = widget.api.kitchenScope.revision;
    session = widget.api.sessionVersion.value;
    widget.api.liveVersion.addListener(_live);
    widget.api.kitchenScope.addListener(_context);
    widget.api.sessionVersion.addListener(_context);
    _load();
  }

  void _context() {
    if (!current && mounted) {
      setState(() {
        ticket = null;
        error =
            'Le contexte a changé. Fermez ce ticket et ouvrez-le à nouveau.';
      });
    }
  }

  void _live() {
    if (current && !busy) _load();
  }

  Future<void> _load() async {
    if (!current) return;
    // Seule la dernière lecture compte : une action la rend périmée.
    final read = ++_read;
    setState(() {
      reading = true;
    });
    try {
      final value = await widget.api.fetchKdsTicket(widget.ticketId);
      if (current && read == _read) {
        setState(() {
          ticket = value;
          error = null;
        });
      }
    } catch (e) {
      if (current && read == _read) {
        setState(() {
          if (e is AdminApiException && [401, 403].contains(e.statusCode)) {
            ticket = null;
          }
          error = e is AdminApiException
              ? e.message
              : 'Lecture impossible. Réessayez.';
        });
      }
    } finally {
      if (mounted && read == _read) {
        setState(() {
          reading = false;
        });
      }
    }
  }

  Future<void> _change(Map<String, dynamic> body) async {
    if (!editable || ticket == null) return;
    final version = ticket!.version;
    await _perform(
      () => widget.api.updateKdsTicket(widget.ticketId, {
        'expectedVersion': version,
        ...body,
      }),
    );
  }

  Future<void> _perform(Future<dynamic> Function() action) async {
    if (!current || busy) return;
    _read++;
    setState(() {
      busy = true;
      reading = false;
      error = null;
    });
    String? failure;
    dynamic result;
    try {
      result = await action();
    } catch (e) {
      failure = e is AdminApiException
          ? e.message
          : 'Résultat à vérifier dans les opérations en attente.';
    }
    if (!mounted) return;
    if (current &&
        result is Map<String, dynamic> &&
        result['id'] == widget.ticketId &&
        result['preparation'] is Map) {
      // Le serveur a renvoyé le ticket à jour : pas d'attente de relecture.
      final updated = AdminKdsTicket.fromJson(result);
      setState(() {
        ticket = updated;
        busy = false;
      });
      unawaited(_load());
      return;
    }
    await _load();
    if (!mounted) return;
    setState(() {
      busy = false;
      if (failure != null && current) error = failure;
    });
  }

  @override
  void dispose() {
    widget.api.liveVersion.removeListener(_live);
    widget.api.kitchenScope.removeListener(_context);
    widget.api.sessionVersion.removeListener(_context);
    super.dispose();
  }

  void _print(AdminKdsTicket t) {
    final printed = printHtml(kdsKitchenTicketHtml(t));
    if (!printed) {
      setState(
        () => error = 'Impression disponible uniquement dans le navigateur.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ticket;
    return AlertDialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.all(12),
      title: const Text('Suivi de production'),
      content: SizedBox(
        width: 760,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (busy || reading) const LinearProgressIndicator(),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              if (t != null) ...[
                SelectableText(
                  'Commande ${shortenIds(t.orderId)}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    Text(
                      'Priorité : ${['Normale', 'Haute', 'Urgente'][t.priority.clamp(0, 2)]}',
                    ),
                    Text(
                      'Prête estimée : ${kdsTime(t.expectedReadyAt ?? t.estimatedReadyAt)}',
                    ),
                    if (t.requestedAt != null)
                      Text(
                        'Livraison demandée ${_kdsAt(t.requestedAt!, DateTime.now())}',
                      ),
                    TextButton(
                      onPressed: editable ? () => _plan(t) : null,
                      child: const Text('Priorité et estimation'),
                    ),
                    TextButton.icon(
                      onPressed: () => _print(t),
                      icon: const Icon(Icons.print_outlined),
                      label: const Text('Imprimer le ticket'),
                    ),
                  ],
                ),
                if (t.instructions.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      'Consignes : ${t.instructions}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                if (t.preparationIssue != null)
                  Text(
                    t.preparationIssue!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                if (t.lines.isEmpty)
                  PreparationDetails(
                    items: t.orderedItems,
                    instructions: t.instructions,
                  ),
                for (final line in t.lines) ...[
                  const Divider(height: 28),
                  if ((line['index'] as int) < t.orderedItems.length)
                    PreparationDetails(
                      items: t.orderedItems,
                      only: line['index'] as int,
                      instructions: '',
                    ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        kdsStateLabels[line['state']] ?? 'État inconnu',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: line['state'] == 'BLOCKED'
                              ? Theme.of(context).colorScheme.error
                              : null,
                        ),
                      ),
                      Text(
                        'Poste : ${(line['station'] as String? ?? '').isEmpty ? 'À affecter' : line['station']}',
                      ),
                      OutlinedButton(
                        onPressed: editable ? () => _line(t, line) : null,
                        child: const Text('Modifier l’article'),
                      ),
                    ],
                  ),
                  if ((line['reason'] as String? ?? '').isNotEmpty)
                    Text('Motif : ${line['reason']}'),
                  if (line['at'] != null)
                    Text(
                      'Mis à jour à ${kdsTime(DateTime.tryParse(line['at'] as String))}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
                const Divider(height: 32),
                Text(
                  'Contrôle avant remise',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  t.checked
                      ? 'Qualité et emballage enregistrés.'
                      : 'Qualité et emballage restent à vérifier.',
                ),
                if (t.status == 'READY' && !t.checked)
                  const Text(
                    'Ticket historique : aucun contrôle enregistré. Aucune validation rétroactive n’est ajoutée.',
                  ),
                if (t.status == 'PREPARING') ...[
                  const SizedBox(height: 8),
                  Text(
                    t.linesComplete
                        ? 'Vérifiez quantités, options, exclusions, allergènes, consignes et fermeture des colis.'
                        : 'Terminez chaque article et résolvez les blocages avant le contrôle.',
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed: editable && t.linesComplete
                            ? () => _checks(t)
                            : null,
                        child: const Text('Contrôler qualité et emballage'),
                      ),
                      FilledButton(
                        onPressed: editable && t.linesComplete && t.checked
                            ? () => _perform(
                                () => widget.api.completeKdsTicket(
                                  t.id,
                                  expectedVersion: t.version,
                                ),
                              )
                            : null,
                        child: const Text('Marquer prête'),
                      ),
                    ],
                  ),
                ],
                if (t.status == 'QUEUED')
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: FilledButton(
                      onPressed: editable
                          ? () => _perform(
                              () => widget.api.startKdsTicket(
                                t.id,
                                expectedVersion: t.version,
                              ),
                            )
                          : null,
                      child: const Text('Démarrer la préparation'),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy || reading || !current ? null : _load,
          child: const Text('Actualiser'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Fermer'),
        ),
      ],
    );
  }

  Future<void> _line(AdminKdsTicket t, Map<String, dynamic> line) async {
    final station = TextEditingController(
      text: line['station'] as String? ?? '',
    );
    final reason = TextEditingController();
    var state = line['state'] as String;
    final form = GlobalKey<FormState>();
    final route = DialogRoute<Map<String, dynamic>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          backgroundColor: Colors.white,
          title: const Text('Avancement de l’article'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Form(
                key: form,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Le statut concerne toute la quantité de cette ligne.',
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: station,
                      maxLength: 60,
                      decoration: const InputDecoration(
                        labelText: 'Poste de production',
                        hintText: 'Nom du poste utilisé en cuisine',
                      ),
                      validator: (v) => v == null || v.trim().isEmpty
                          ? 'Indiquez le poste.'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: state,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Avancement',
                      ),
                      items: [
                        for (final e in kdsStateLabels.entries)
                          if (t.status == 'PREPARING' || e.key == 'PENDING')
                            DropdownMenuItem(
                              value: e.key,
                              child: Text(e.value),
                            ),
                      ],
                      onChanged: (v) => update(() {
                        state = v!;
                      }),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: reason,
                      maxLength: 500,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Motif / résolution',
                      ),
                      validator: (v) =>
                          (state == 'BLOCKED' ||
                                  line['state'] == 'BLOCKED' ||
                                  line['state'] == 'DONE') &&
                              (v == null || v.trim().isEmpty)
                          ? 'Précisez le motif ou la résolution.'
                          : null,
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Retour'),
            ),
            FilledButton(
              onPressed: () {
                if (form.currentState!.validate()) {
                  Navigator.pop(context, <String, dynamic>{
                    'action': 'LINE',
                    'lineIndex': line['index'],
                    'station': station.text.trim(),
                    'state': state,
                    'reason': reason.text.trim(),
                  });
                }
              },
              child: const Text('Enregistrer'),
            ),
          ],
        ),
      ),
    );
    final body = await Navigator.of(context).push(route);
    await route.completed;
    station.dispose();
    reason.dispose();
    if (body != null && current) await _changeAtVersion(t.version, body);
  }

  Future<void> _changeAtVersion(int version, Map<String, dynamic> body) async {
    if (ticket?.version != version) {
      setState(() {
        error =
            'Le ticket a changé pendant la saisie. Vérifiez puis recommencez.';
      });
      return;
    }
    await _change(body);
  }

  Future<void> _checks(AdminKdsTicket t) async {
    var quality = false, packaging = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          backgroundColor: Colors.white,
          title: const Text('Enregistrer les contrôles'),
          content: SizedBox(
            width: 500,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CheckboxListTile(
                    value: quality,
                    onChanged: (v) => update(() => quality = v ?? false),
                    title: const Text(
                      'Quantités, options, exclusions, allergènes et consignes vérifiés',
                    ),
                  ),
                  CheckboxListTile(
                    value: packaging,
                    onChanged: (v) => update(() => packaging = v ?? false),
                    title: const Text(
                      'Tous les colis sont emballés et identifiés',
                    ),
                  ),
                  const Text(
                    'Ces contrôles seront enregistrés avec votre identité et l’heure.',
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Retour'),
            ),
            FilledButton(
              onPressed: quality && packaging
                  ? () => Navigator.pop(context, true)
                  : null,
              child: const Text('Enregistrer les contrôles'),
            ),
          ],
        ),
      ),
    );
    if (ok == true && current) {
      await _changeAtVersion(t.version, {
        'action': 'CHECK',
        'quality': true,
        'packaging': true,
      });
    }
  }

  Future<void> _plan(AdminKdsTicket t) async {
    var priority = t.priority;
    final minutes = TextEditingController(), reason = TextEditingController();
    final form = GlobalKey<FormState>();
    final route = DialogRoute<Map<String, dynamic>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          backgroundColor: Colors.white,
          title: const Text('Priorité et estimation'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Form(
                key: form,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<int>(
                      initialValue: priority,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Priorité'),
                      items: [
                        for (var i = 0; i < 3; i++)
                          DropdownMenuItem(
                            value: i,
                            child: Text(['Normale', 'Haute', 'Urgente'][i]),
                          ),
                      ],
                      onChanged: (v) => update(() => priority = v!),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: minutes,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Prête dans combien de minutes ?',
                        helperText:
                            'Vide : conserver. 0 : effacer. Maximum : 1 440.',
                      ),
                      validator: (v) =>
                          v == null ||
                              v.trim().isEmpty ||
                              (int.tryParse(v.trim()) != null &&
                                  int.parse(v.trim()) >= 0 &&
                                  int.parse(v.trim()) <= 1440)
                          ? null
                          : 'Indiquez un entier de 0 à 1 440.',
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: reason,
                      maxLength: 500,
                      decoration: const InputDecoration(labelText: 'Motif'),
                      validator: (v) => v == null || v.trim().isEmpty
                          ? 'Précisez le motif.'
                          : null,
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Retour'),
            ),
            FilledButton(
              onPressed: () {
                if (form.currentState!.validate()) {
                  Navigator.pop(context, <String, dynamic>{
                    'action': 'PLAN',
                    'priority': priority,
                    'reason': reason.text.trim(),
                    if (minutes.text.trim().isNotEmpty)
                      'etaMinutes': int.parse(minutes.text.trim()),
                  });
                }
              },
              child: const Text('Enregistrer'),
            ),
          ],
        ),
      ),
    );
    final body = await Navigator.of(context).push(route);
    await route.completed;
    minutes.dispose();
    reason.dispose();
    if (body != null && current) await _changeAtVersion(t.version, body);
  }
}
