import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../kitchens/kitchen_widgets.dart';

class CrmWriteForm extends StatefulWidget {
  const CrmWriteForm({
    super.key,
    required this.api,
    required this.kind,
    required this.path,
    required this.initial,
    required this.title,
    required this.permission,
  });
  final AdminApiClient api;
  final String kind, path, title, permission;
  final Map<String, dynamic> initial;
  @override
  State<CrmWriteForm> createState() => _CrmWriteFormState();
}

class _CrmWriteFormState extends State<CrmWriteForm> {
  final form = GlobalKey<FormState>();
  final value = TextEditingController(),
      reason = TextEditingController(),
      search = TextEditingController();
  late final int session, revision;
  bool busy = false,
      blocked = false,
      escalated = false,
      agentsBusy = false,
      hasMore = false;
  int page = 1, agentGeneration = 0;
  String priority = 'NORMAL';
  String? assignee, error, agentError;
  List<Map<String, dynamic>> agents = [];
  AdminCatalogWrite? get pending => widget.api.pendingCatalogWrite(widget.path);
  bool get current =>
      mounted &&
      session == widget.api.sessionVersion.value &&
      revision == widget.api.kitchenScope.revision &&
      widget.api.allows(widget.permission);
  bool get locked => busy || pending != null || !current;
  @override
  void initState() {
    super.initState();
    session = widget.api.sessionVersion.value;
    revision = widget.api.kitchenScope.revision;
    final d = pending?.body ?? widget.initial;
    value.text = widget.kind == 'tags'
        ? ((d['tags'] ?? []) as List).join(', ')
        : '${d[widget.kind == 'points' ? 'points' : 'body'] ?? ''}';
    reason.text = '${d['reason'] ?? ''}';
    blocked = d['orderingBlocked'] == true;
    escalated = d['escalated'] == true;
    priority = '${d['priority'] ?? 'NORMAL'}';
    assignee = d['assigneeId'] as String?;
    widget.api.sessionVersion.addListener(changed);
    widget.api.kitchenScope.addListener(changed);
    if (widget.kind == 'support') loadAgents();
  }

  void changed() {
    if (mounted) {
      setState(
        () => error =
            'Le contexte a changé. Ferme ce formulaire et relis le dossier.',
      );
    }
  }

  @override
  void dispose() {
    agentGeneration++;
    widget.api.sessionVersion.removeListener(changed);
    widget.api.kitchenScope.removeListener(changed);
    value.dispose();
    reason.dispose();
    search.dispose();
    super.dispose();
  }

  Future<void> loadAgents() async {
    final generation = ++agentGeneration;
    setState(() {
      agentsBusy = true;
      agentError = null;
    });
    try {
      final path = widget.path.replaceFirst(
        RegExp(r'/management$'),
        '/assignees',
      );
      final query = Uri(
        queryParameters: {
          'page': '$page',
          'limit': '20',
          if (search.text.trim().isNotEmpty) 'search': search.text.trim(),
        },
      ).query;
      final data = kitchenObject(
        await widget.api.get('$path?$query', authenticated: true),
      );
      if (current && generation == agentGeneration) {
        setState(() {
          agents = kitchenRows(data['items']);
          hasMore = data['hasMore'] == true;
        });
      }
    } catch (e) {
      if (current && generation == agentGeneration) {
        setState(() => agentError = kitchenError(e));
      }
    } finally {
      if (mounted && generation == agentGeneration) {
        setState(() => agentsBusy = false);
      }
    }
  }

  Future<void> save({bool resume = false}) async {
    if (!current || busy || (!resume && locked)) return;
    if (!resume && !validateKitchenForm(form.currentState!)) {
      setState(() => error = 'Corrige le champ indiqué avant d’enregistrer.');
      return;
    }
    final tags = value.text
        .split(',')
        .map((v) => v.trim())
        .where((v) => v.isNotEmpty)
        .toList();
    if (!resume &&
        widget.kind == 'tags' &&
        (tags.length > 12 ||
            tags.toSet().length != tags.length ||
            tags.any((v) => v.length > 40))) {
      setState(
        () => error =
            'Indique au plus 12 étiquettes distinctes de 40 caractères.',
      );
      return;
    }
    final body = resume
        ? pending!.body
        : <String, dynamic>{
            'reason': reason.text.trim(),
            if (widget.kind == 'note') 'body': value.text.trim(),
            if (widget.kind == 'points') ...{
              'points': int.parse(value.text.trim()),
              'expectedBalance': widget.initial['expectedBalance'],
            },
            if (widget.kind == 'review') ...{
              'version': widget.initial['version'],
              'status': widget.initial['status'],
            },
            if (['tags', 'restriction', 'support'].contains(widget.kind))
              'expectedVersion': widget.initial['expectedVersion'],
            if (widget.kind == 'tags') 'tags': tags,
            if (widget.kind == 'restriction') 'orderingBlocked': blocked,
            if (widget.kind == 'support') ...{
              'assigneeId': assignee,
              'priority': priority,
              'escalated': escalated,
            },
          };
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.api.saveRecoverable(
        ['note', 'points', 'review'].contains(widget.kind) ? 'POST' : 'PUT',
        widget.path,
        body,
        resume: resume,
      );
      if (mounted && current) Navigator.pop(context, true);
    } catch (e) {
      if (current) setState(() => error = kitchenError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SizedBox(
      width: 600,
      child: !current
          ? const Text(
              'Les données du formulaire sont masquées après le changement de contexte.',
            )
          : SingleChildScrollView(
              child: Form(
                key: form,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.kind == 'review') ...[
                      Text('${widget.initial['comment'] ?? ''}'),
                      const SizedBox(height: 16),
                    ],
                    if (widget.kind == 'note')
                      const Text(
                        'Note interne au dossier. Ne saisis ni secret ni justificatif sensible.',
                      ),
                    if (widget.kind == 'tags')
                      const Text(
                        'Étiquettes manuelles séparées par des virgules. Elles ne déclenchent aucun envoi.',
                      ),
                    if (widget.kind == 'points')
                      Text(
                        'Solde vérifié : ${widget.initial['expectedBalance']} points. Saisis un entier signé ; un débit ne peut pas rendre le solde négatif.',
                      ),
                    if (widget.kind == 'restriction') ...[
                      const Text(
                        'Cette restriction concerne seulement les nouveaux devis et commandes. Le compte, le support et les commandes engagées restent accessibles.',
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Bloquer les nouvelles commandes'),
                        value: blocked,
                        onChanged: locked
                            ? null
                            : (v) => setState(() => blocked = v),
                      ),
                    ],
                    if (['note', 'tags', 'points'].contains(widget.kind))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: TextFormField(
                          controller: value,
                          enabled: !locked,
                          maxLength: widget.kind == 'note'
                              ? 2000
                              : widget.kind == 'tags'
                              ? 500
                              : 8,
                          maxLines: widget.kind == 'note' ? 4 : 1,
                          decoration: InputDecoration(
                            labelText: widget.kind == 'note'
                                ? 'Note interne'
                                : widget.kind == 'tags'
                                ? 'Étiquettes'
                                : 'Ajustement de points',
                            errorMaxLines: 3,
                          ),
                          validator: (v) {
                            if (widget.kind == 'tags') return null;
                            if (widget.kind == 'points') {
                              final n = int.tryParse((v ?? '').trim());
                              return n == null || n == 0 || n.abs() > 1000000
                                  ? 'Entier non nul entre -1000000 et 1000000'
                                  : null;
                            }
                            return (v ?? '').trim().length < 3
                                ? 'Indique au moins 3 caractères'
                                : null;
                          },
                        ),
                      ),
                    if (widget.kind == 'support') ...[
                      DropdownButtonFormField<String>(
                        initialValue: priority,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Priorité',
                        ),
                        items: const [
                          DropdownMenuItem(value: 'LOW', child: Text('Faible')),
                          DropdownMenuItem(
                            value: 'NORMAL',
                            child: Text('Normale'),
                          ),
                          DropdownMenuItem(value: 'HIGH', child: Text('Haute')),
                          DropdownMenuItem(
                            value: 'URGENT',
                            child: Text('Urgente'),
                          ),
                        ],
                        onChanged: locked
                            ? null
                            : (v) => setState(() => priority = v!),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Escalader le ticket'),
                        subtitle: const Text(
                          'Signale qu’une intervention de supervision est nécessaire.',
                        ),
                        value: escalated,
                        onChanged: locked
                            ? null
                            : (v) => setState(() => escalated = v),
                      ),
                      TextField(
                        controller: search,
                        enabled: !locked,
                        decoration: const InputDecoration(
                          labelText: 'Rechercher un agent',
                        ),
                        onSubmitted: (_) {
                          page = 1;
                          loadAgents();
                        },
                      ),
                      if (agentsBusy) const LinearProgressIndicator(),
                      kitchenErrorText(agentError),
                      if (agentError != null)
                        TextButton(
                          onPressed: agentsBusy ? null : loadAgents,
                          child: const Text('Recharger les agents'),
                        ),
                      DropdownButtonFormField<String>(
                        key: ValueKey('agent:$assignee:$page'),
                        initialValue: assignee ?? '',
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Agent affecté',
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: '',
                            child: Text('Non affecté'),
                          ),
                          if (assignee != null &&
                              !agents.any((a) => a['id'] == assignee))
                            DropdownMenuItem(
                              value: assignee,
                              child: const Text(
                                'Agent sélectionné (hors page)',
                              ),
                            ),
                          for (final a in agents)
                            DropdownMenuItem(
                              value: '${a['id']}',
                              child: Text(
                                '${a['displayName'] ?? a['id']}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: locked || agentsBusy
                            ? null
                            : (v) =>
                                  setState(() => assignee = v == '' ? null : v),
                      ),
                      kitchenPagination(page, hasMore, agentsBusy || locked, (
                        p,
                      ) {
                        page = p;
                        loadAgents();
                      }),
                    ],
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: reason,
                      enabled: !locked,
                      maxLength: 500,
                      decoration: const InputDecoration(
                        labelText: 'Motif',
                        errorMaxLines: 3,
                      ),
                      validator: (v) => (v ?? '').trim().length < 3
                          ? 'Indique un motif de 3 caractères minimum'
                          : null,
                    ),
                    if (pending != null)
                      const Text(
                        'Résultat non confirmé. Le contenu et la clé sont conservés pour vérifier la même demande.',
                      ),
                  ],
                ),
              ),
            ),
    ),
    actions: [
      kitchenDialogActions(error, [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('Fermer'),
        ),
        FilledButton(
          onPressed: busy || !current
              ? null
              : () => save(resume: pending != null),
          child: Text(
            pending != null
                ? 'Vérifier l’enregistrement'
                : busy
                ? 'Enregistrement…'
                : 'Enregistrer',
          ),
        ),
      ]),
    ],
  );
}
