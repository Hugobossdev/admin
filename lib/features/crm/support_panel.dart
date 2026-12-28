import 'reviews_panel.dart';
import '../../core/admin_navigation.dart';

import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../kitchens/kitchen_widgets.dart';
import '../shell/support_conversation.dart';

import 'package:miadounou_admin/features/shell/operation_records.dart';

class SupportPanel extends StatefulWidget {
  const SupportPanel({super.key, required this.api, required this.isAdmin});
  final AdminApiClient api;
  final bool isAdmin;
  @override
  State<SupportPanel> createState() => _SupportPanelState();
}

class _SupportPanelState extends State<SupportPanel> {
  final search = TextEditingController();
  String kind = 'tickets',
      priority = '',
      assignment = '',
      status = '',
      escalated = '';
  int page = 1, generation = 0;
  bool busy = true, more = false;
  String? error;
  List<Map<String, dynamic>> rows = [];
  @override
  void initState() {
    super.initState();
    widget.api.sessionVersion.addListener(changed);
    widget.api.kitchenScope.addListener(changed);
    load();
  }

  void changed() {
    page = 1;
    load();
  }

  @override
  void dispose() {
    generation++;
    search.dispose();
    widget.api.sessionVersion.removeListener(changed);
    widget.api.kitchenScope.removeListener(changed);
    super.dispose();
  }

  Future<void> load() async {
    final g = ++generation;
    setState(() {
      busy = true;
      error = null;
      rows = [];
    });
    try {
      final q = Uri(
        queryParameters: {
          'kind': kind,
          'page': '$page',
          'limit': '20',
          if (priority.isNotEmpty) 'priority': priority,
          if (assignment.isNotEmpty) 'assignment': assignment,
          if (status.isNotEmpty) 'status': status,
          if (escalated.isNotEmpty) 'escalated': escalated,
          if (search.text.trim().isNotEmpty) 'search': search.text.trim(),
        },
      ).query;
      final d = kitchenObject(
        await widget.api.get('/admin/support/tickets?$q', authenticated: true),
      );
      if (mounted && g == generation) {
        setState(() {
          rows = kitchenRows(d['items']);
          more = d['hasMore'] == true;
        });
      }
    } catch (e) {
      if (mounted && g == generation) setState(() => error = kitchenError(e));
    } finally {
      if (mounted && g == generation) setState(() => busy = false);
    }
  }

  Future<void> open(String id) async {
    if (AdminNavigationScope.open(
      context,
      17,
      id: id,
      kitchen: widget.api.kitchenScope.selectedId ?? 'all',
    )) {
      return;
    }
    final g = generation;
    try {
      final d = await widget.api.get(
        '/admin/support/tickets/$id',
        authenticated: true,
      );
      if (!mounted || g != generation) return;
      await showDialog<void>(
        context: context,
        builder: (_) => SupportConversation(
          api: widget.api,
          id: id,
          detail: d,
          isAdmin: widget.isAdmin,
        ),
      );
      if (mounted) await load();
    } catch (e) {
      if (mounted && g == generation) setState(() => error = kitchenError(e));
    }
  }

  Widget filter(
    String label,
    String value,
    Map<String, String> choices,
    ValueChanged<String> change,
  ) => SizedBox(
    width: 220,
    child: DropdownButtonFormField<String>(
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: choices.entries
          .map(
            (e) => DropdownMenuItem(
              value: e.key,
              child: Text(e.value, overflow: TextOverflow.ellipsis),
            ),
          )
          .toList(),
      onChanged: busy
          ? null
          : (v) {
              change(v!);
              page = 1;
              load();
            },
    ),
  );
  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      Text('Assistance', style: Theme.of(context).textTheme.headlineSmall),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => Scaffold(
                appBar: AppBar(title: const Text('Avis clients')),
                body: ReviewsPanel(api: widget.api),
              ),
            ),
          ),
          icon: const Icon(Icons.reviews_outlined),
          label: const Text('Modérer les avis clients'),
        ),
      ),
      const SizedBox(height: 8),
      Text(
        kind == 'account'
            ? 'Demandes globales de compte et assistance sans commande. Une résolution ne supprime pas le compte.'
            : widget.isAdmin
            ? 'Tickets liés aux commandes. Les demandes sans commande sont dans la file « Compte et assistance générale ».'
            : 'Tickets liés aux commandes du périmètre autorisé.',
      ),
      const SizedBox(height: 16),
      Wrap(
        spacing: 12,
        runSpacing: 16,
        children: [
          if (widget.isAdmin)
            filter('File', kind, {
              'tickets': 'Commandes',
              'account': 'Compte et assistance générale',
            }, (v) => kind = v),
          filter('Statut', status, {
            '': 'Tous les statuts',
            'OPEN': 'Ouvert',
            'IN_PROGRESS': 'En cours',
            'RESOLVED': 'Résolu',
          }, (v) => status = v),
          filter('Priorité', priority, {
            '': 'Toutes les priorités',
            'LOW': 'Faible',
            'NORMAL': 'Normale',
            'HIGH': 'Haute',
            'URGENT': 'Urgente',
          }, (v) => priority = v),
          filter('Affectation', assignment, {
            '': 'Toutes les affectations',
            'mine': 'Mes tickets',
            'unassigned': 'Non affectés',
          }, (v) => assignment = v),
          filter('Escalade', escalated, {
            '': 'Toutes',
            'true': 'Escaladés',
            'false': 'Sans escalade',
          }, (v) => escalated = v),
        ],
      ),
      const SizedBox(height: 16),
      TextField(
        controller: search,
        maxLength: 100,
        decoration: const InputDecoration(
          labelText: 'Rechercher un sujet ou un identifiant',
          suffixIcon: Icon(Icons.search),
        ),
        onSubmitted: (_) {
          page = 1;
          load();
        },
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          onPressed: busy ? null : load,
          icon: const Icon(Icons.refresh),
          label: const Text('Actualiser'),
        ),
      ),
      kitchenErrorText(error),
      if (busy) const LinearProgressIndicator(),
      if (!busy && error == null && rows.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Text('Aucun ticket ne correspond aux filtres.'),
        ),
      for (final r in rows) ...[
        const Divider(),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(shortenIds('${r['subject']}')),
          subtitle: Text(
            '${supportStatusLabel(r['status'])} · ${supportPriorityLabel(r['priority'])}${r['escalated'] == true ? ' · Escaladé' : ''}\n${r['assigneeId'] == null ? 'Non affecté' : 'Affecté'}${r['deletionRequested'] == true ? ' · Demande de compte' : ''}',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => open('${r['id']}'),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => open('${r['id']}'),
            child: const Text('Ouvrir la conversation'),
          ),
        ),
      ],
      const SizedBox(height: 16),
      kitchenPagination(page, more, busy, (p) {
        page = p;
        load();
      }),
    ],
  );
}
