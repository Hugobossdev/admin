import '../identity/security_settings.dart';

import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../core/live_sync.dart';

import 'package:miadounou_admin/features/shell/operation_records.dart';

class LiveSyncBar extends StatelessWidget {
  const LiveSyncBar({required this.sync, super.key});
  final AdminLiveSync sync;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: sync,
    builder: (context, _) => Material(
      color: const Color(0xFFF7F8FA),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Wrap(
          spacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              sync.error != null
                  ? 'Données anciennes · ${sync.error}'
                  : sync.syncedAt == null
                  ? 'Connexion non vérifiée'
                  : 'Dernière lecture vérifiée : ${sync.syncedAt!.toLocal().toString().substring(11, 19)}',
            ),
            const Text(
              'Relecture toutes les 60 s · commandes et cuisine en temps réel',
            ),
            Switch(value: sync.enabled, onChanged: sync.setEnabled),
            Text(
              sync.enabled
                  ? 'Actualisation automatique'
                  : 'Actualisation manuelle',
            ),
            TextButton(
              onPressed: sync.running ? null : sync.refresh,
              child: const Text('Actualiser les données'),
            ),
          ],
        ),
      ),
    ),
  );
}

class LiveNotificationsDialog extends StatefulWidget {
  const LiveNotificationsDialog({
    required this.api,
    required this.onOrder,
    required this.onDrivers,
    required this.onChanged,
    super.key,
  });
  final AdminApiClient api;
  final Future<void> Function(String) onOrder;
  final VoidCallback onDrivers;
  final VoidCallback onChanged;
  @override
  State<LiveNotificationsDialog> createState() =>
      _LiveNotificationsDialogState();
}

class _LiveNotificationsDialogState extends State<LiveNotificationsDialog> {
  List<Map<String, dynamic>> items = [];
  final List<String?> history = [null];
  String? next, error;
  bool loading = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    if (loading) return;
    final revision = widget.api.kitchenScope.revision;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final data = await widget.api.get(
        '/notifications?limit=25${history.last == null ? '' : '&cursor=${history.last}'}',
        authenticated: true,
      );
      if (!mounted || revision != widget.api.kitchenScope.revision) return;
      if (data is! Map<String, dynamic> || data['items'] is! List) {
        throw const AdminApiException(
          502,
          'INVALID_NOTIFICATIONS',
          'Notifications invalides.',
        );
      }
      final seen = <String>{};
      items = (data['items'] as List)
          .cast<Map<String, dynamic>>()
          .where((row) => row['id'] is String && seen.add(row['id'] as String))
          .toList();
      next = data['nextCursor'] as String?;
    } catch (e) {
      if (mounted) {
        error = e is AdminApiException
            ? e.message
            : 'Notifications indisponibles.';
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> open(Map<String, dynamic> item) async {
    setState(() => loading = true);
    try {
      await widget.api.request(
        'PATCH',
        '/notifications/${item['id']}/read',
        authenticated: true,
      );
      widget.onChanged();
      if (!mounted) return;
      item['isRead'] = true;
      if (item['entityType'].toString().toLowerCase() == 'order' &&
          item['entityId'] is String) {
        await widget.onOrder(item['entityId'] as String);
      } else if (item['action'] == 'OPEN_DRIVERS') {
        widget.onDrivers();
      }
    } catch (e) {
      if (mounted) {
        error = e is AdminApiException ? e.message : 'Lecture impossible.';
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> readAll() async {
    setState(() => loading = true);
    try {
      await widget.api.request(
        'PATCH',
        '/notifications/read-all',
        authenticated: true,
      );
      widget.onChanged();
      if (!mounted) return;
      for (final item in items) {
        item['isRead'] = true;
      }
    } catch (e) {
      if (mounted) {
        error = e is AdminApiException ? e.message : 'Lecture impossible.';
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Notifications personnelles'),
    content: SizedBox(
      width: 640,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Boîte de votre compte, toutes cuisines. Les incidents opérationnels restent dans le tableau de bord. Seules les commandes du périmètre choisi peuvent être ouvertes.',
            ),
            if (loading) const LinearProgressIndicator(),
            if (error != null) Text(error!),
            if (items.isEmpty && !loading && error == null)
              const Text('Aucune notification disponible.'),
            for (final item in items)
              ListTile(
                leading: Icon(
                  item['isRead'] == true
                      ? Icons.mark_email_read_outlined
                      : Icons.mark_email_unread_outlined,
                ),
                title: Text(
                  item['title'] is String
                      ? item['title'] as String
                      : 'Notification',
                ),
                subtitle: Text(
                  item['body'] is String ? item['body'] as String : '',
                ),
                onTap: loading ? null : () => open(item),
              ),
            Wrap(
              spacing: 8,
              children: [
                TextButton(
                  onPressed: loading ? null : load,
                  child: const Text('Réessayer / actualiser'),
                ),
                TextButton(
                  onPressed:
                      loading || !items.any((item) => item['isRead'] != true)
                      ? null
                      : readAll,
                  child: const Text('Tout marquer comme lu'),
                ),
                TextButton(
                  onPressed: loading || history.length < 2
                      ? null
                      : () {
                          history.removeLast();
                          load();
                        },
                  child: const Text('Précédent'),
                ),
                TextButton(
                  onPressed: loading || next == null
                      ? null
                      : () {
                          history.add(next);
                          load();
                        },
                  child: const Text('Suivant'),
                ),
              ],
            ),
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

class LiveOrderSearchDialog extends StatefulWidget {
  const LiveOrderSearchDialog({
    required this.api,
    required this.query,
    required this.onOrder,
    super.key,
  });
  final AdminApiClient api;
  final String query;
  final Future<void> Function(String) onOrder;
  @override
  State<LiveOrderSearchDialog> createState() => _LiveOrderSearchDialogState();
}

class _LiveOrderSearchDialogState extends State<LiveOrderSearchDialog> {
  late Future<AdminOrdersPage> results;
  @override
  void initState() {
    super.initState();
    results = widget.api.fetchOrders(search: widget.query, page: 1, limit: 25);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Commandes : ${widget.query}'),
    content: SizedBox(
      width: 640,
      child: FutureBuilder<AdminOrdersPage>(
        future: results,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const LinearProgressIndicator();
          }
          if (snapshot.hasError) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Recherche indisponible.'),
                TextButton(
                  onPressed: () => setState(
                    () => results = widget.api.fetchOrders(
                      search: widget.query,
                      page: 1,
                      limit: 25,
                    ),
                  ),
                  child: const Text('Réessayer'),
                ),
              ],
            );
          }
          final page = snapshot.data!;
          return SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Recherche serveur dans la cuisine sélectionnée. Clients et cuisines : recherche globale non raccordée.',
                ),
                Text(
                  '${page.total} résultat(s) · 25 au maximum, affiner la recherche.',
                ),
                for (final row in page.items)
                  ListTile(
                    title: Text(shortenIds(row.id)),
                    subtitle: Text(row.customer),
                    onTap: () => widget.onOrder(row.id),
                  ),
              ],
            ),
          );
        },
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

class LivePreferences extends StatelessWidget {
  const LivePreferences({required this.sync, super.key});
  final AdminLiveSync sync;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: sync,
    builder: (context, _) => SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Paramètres de session',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
            ),
            SwitchListTile(
              value: sync.enabled,
              onChanged: sync.setEnabled,
              title: const Text('Actualisation automatique'),
              subtitle: const Text(
                'Polling toutes les 60 secondes, suspendu en arrière-plan. Reconnexion avec relecture ; backoff jusqu’à 5 minutes après erreur.',
              ),
            ),
            const ListTile(
              title: Text('Notifications personnelles'),
              subtitle: Text(
                'Ouvrir la cloche pour consulter les notifications du Core API. Les préférences push et de compte ne sont pas raccordées ici.',
              ),
            ),
            const Text(
              'Préférence conservée en mémoire pour cette session. Aucune simulation de connexion.',
            ),
            AdminSecuritySettings(api: sync.api),
          ],
        ),
      ),
    ),
  );
}
