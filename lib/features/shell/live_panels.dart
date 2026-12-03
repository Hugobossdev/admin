import '../identity/security_settings.dart';

import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../core/live_sync.dart';

import 'package:miadounou_admin/features/shell/operation_records.dart';

import '../../ui/admin_tokens.dart';

/// État de synchronisation replié dans la barre du haut : une seule ligne
/// d'état, les réglages s'ouvrent au clic (ils occupaient une bande pleine
/// largeur au-dessus de chaque page).
class LiveSyncIndicator extends StatelessWidget {
  const LiveSyncIndicator({
    required this.sync,
    this.iconOnly = false,
    super.key,
  });
  final AdminLiveSync sync;
  final bool iconOnly;

  static String _time(DateTime value) {
    final local = value.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(local.hour)}:${two(local.minute)}';
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: sync,
    builder: (context, _) {
      final syncedAt = sync.syncedAt;
      final (IconData icon, Color color, String label) = sync.error != null
          ? (
              Icons.cloud_off_outlined,
              AdminColors.warningText,
              'Données anciennes',
            )
          : syncedAt == null
          ? (Icons.sync, AdminColors.muted, 'Connexion…')
          : !sync.enabled
          ? (
              Icons.sync_disabled,
              AdminColors.muted,
              'Manuel · ${_time(syncedAt)}',
            )
          : (
              Icons.cloud_done_outlined,
              AdminColors.success,
              'À jour · ${_time(syncedAt)}',
            );
      final detail = sync.error != null
          ? 'Données anciennes · ${sync.error}'
          : syncedAt == null
          ? 'Connexion en cours de vérification'
          : 'Dernière lecture vérifiée : ${_time(syncedAt)}';
      return MenuAnchor(
        alignmentOffset: const Offset(0, 6),
        menuChildren: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    detail,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Relecture toutes les 60 s · commandes et cuisine en temps réel',
                    style: TextStyle(fontSize: 13, color: AdminColors.muted),
                  ),
                ],
              ),
            ),
          ),
          CheckboxMenuButton(
            value: sync.enabled,
            onChanged: (value) => sync.setEnabled(value ?? false),
            child: const Text('Actualisation automatique'),
          ),
          MenuItemButton(
            leadingIcon: const Icon(Icons.refresh, size: 20),
            onPressed: sync.running ? null : sync.refresh,
            child: const Text('Actualiser maintenant'),
          ),
        ],
        builder: (context, menu, _) {
          void toggle() => menu.isOpen ? menu.close() : menu.open();
          final iconWidget = Icon(icon, size: 20, color: color);
          return Tooltip(
            message: detail,
            child: iconOnly
                ? IconButton(
                    key: const ValueKey('live-sync'),
                    onPressed: toggle,
                    icon: iconWidget,
                  )
                : TextButton.icon(
                    key: const ValueKey('live-sync'),
                    onPressed: toggle,
                    icon: iconWidget,
                    label: Text(
                      label,
                      style: TextStyle(
                        color: sync.error != null
                            ? AdminColors.ink
                            : AdminColors.muted,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
          );
        },
      );
    },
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
