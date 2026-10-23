import 'cake_images.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../core/operations_api.dart';
import 'operation_actions.dart';
import 'operation_form.dart';
import 'operation_records.dart';
import 'support_conversation.dart';
import 'driver_documents.dart';
import 'purchase_order_form.dart';
import 'purchase_order_lines.dart';
import 'dispatch_tracking_panel.dart';

class OperationsPage extends StatefulWidget {
  const OperationsPage({
    super.key,
    required this.api,
    required this.page,
    required this.role,
  });
  final AdminApiClient api;
  final int page;
  final String role;
  @override
  State<OperationsPage> createState() => _OperationsPageState();
}

class _OperationsPageState extends State<OperationsPage> {
  int tab = 0, page = 1, generation = 0;
  bool loading = true, hasMore = false;
  String? error;
  String search = '';
  List<Map<String, dynamic>> rows = [];
  Map<String, dynamic>? analytics;
  List<AdminResource> get resources => (operationResources[widget.page] ?? [])
      .where(
        (r) =>
            widget.api.allows(r.permission) &&
            (widget.role == 'ADMIN' ||
                ![
                  '/admin/drivers',
                  '/admin/suppliers',
                  '/admin/customers',
                  '/admin/coupons',
                  '/admin/campaigns',
                  '/admin/staff',
                  '/admin/audit-logs',
                ].contains(r.path)),
      )
      .toList();
  AdminResource get resource => resources[tab];

  @override
  void initState() {
    super.initState();
    widget.api.kitchenScope.addListener(_contextChanged);
    widget.api.sessionVersion.addListener(_contextChanged);
    widget.api.liveVersion.addListener(_liveChanged);
    unawaited(load());
  }

  @override
  void dispose() {
    generation++;
    widget.api.kitchenScope.removeListener(_contextChanged);
    widget.api.sessionVersion.removeListener(_contextChanged);
    widget.api.liveVersion.removeListener(_liveChanged);
    super.dispose();
  }

  void _contextChanged() {
    page = 1;
    unawaited(load());
  }

  void _liveChanged() {
    if (!loading) {
      unawaited(load());
    }
  }

  Future<void> load() async {
    final version = ++generation;
    final revision = widget.api.kitchenScope.revision;
    setState(() {
      loading = true;
      error = null;
      rows = [];
      analytics = null;
    });
    try {
      if (widget.page == 13) {
        final data = await widget.api.get(
          '/admin/analytics',
          authenticated: true,
        );
        if (data is! Map<String, dynamic>) throw const FormatException();
        if (!mounted ||
            version != generation ||
            revision != widget.api.kitchenScope.revision) {
          return;
        }
        analytics = data;
      } else if (resources.isNotEmpty) {
        final data = await widget.api.fetchResource(
          resource,
          page: page,
          search: search,
        );
        if (!mounted ||
            version != generation ||
            revision != widget.api.kitchenScope.revision) {
          return;
        }
        rows = data.items;
        hasMore = data.hasMore;
      }
    } catch (exception) {
      if (!mounted || version != generation) return;
      error = exception is AdminApiException
          ? exception.message
          : 'Chargement impossible. Réessaie après avoir vérifié le réseau.';
    } finally {
      if (mounted && version == generation) setState(() => loading = false);
    }
  }

  Future<void> act(
    OperationAction action, [
    Map<String, dynamic>? record,
  ]) async {
    final changed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => OperationDialog(
        api: widget.api,
        action: action,
        record: record ?? const {},
      ),
    );
    if (changed == true && mounted) {
      if (action.path.startsWith('/admin/kitchen-management')) {
        final epoch = widget.api.sessionVersion.value;
        final selected = widget.api.kitchenScope.selectedId;
        // Block operational actions while reloading the active kitchen selector.
        widget.api.kitchenScope.configure(const [], role: widget.role);
        try {
          final kitchens = await widget.api.fetchAuthorizedKitchens();
          if (!mounted || widget.api.sessionVersion.value != epoch) return;
          widget.api.kitchenScope.configure(kitchens, role: widget.role);
          if (selected != null && kitchens.any((k) => k.id == selected)) {
            widget.api.kitchenScope.select(selected);
          }
        } catch (_) {
          if (mounted && widget.api.sessionVersion.value == epoch) {
            setState(
              () => error = 'Cuisine enregistrée. Sélecteur indisponible : reconnecte-toi pour recharger les cuisines autorisées.',
            );
          }
          return;
        }
      }
      await load();
    }
  }

  List<OperationAction> actions([Map<String, dynamic>? row]) {
    if (widget.page == 13 || resources.isEmpty) return [];
    return operationsFor(resource.path, row, widget.role)
        .where(
          (a) =>
              widget.api.allows(a.permission) &&
              a.fields.every(
                (f) =>
                    f.reference == null ||
                    widget.api.allows(f.reference!.permission) &&
                        (f.reference!.path != '/admin/drivers' ||
                            widget.role == 'ADMIN'),
              ) &&
              (!a.scoped || widget.api.kitchenScope.selectedId != null),
        )
        .toList();
  }

  Future<void> detail(Map<String, dynamic> row) async {
    final api = widget.api;
    final revision = api.kitchenScope.revision;
    final sessionRevision = api.sessionVersion.value;
    final target = resource;
    final requestedTab = tab;
    final id = row['id'] ?? row['userId'];
    if (id is! String) return;
    try {
      final data = await api.get('${target.path}/$id', authenticated: true);
      if (!mounted ||
          revision != api.kitchenScope.revision ||
          sessionRevision != api.sessionVersion.value ||
          tab != requestedTab) {
        return;
      }
      if (target.path == '/admin/support/tickets') {
        await showDialog<void>(
          context: context,
          builder: (_) => SupportConversation(
            api: api,
            id: id,
            detail: data,
            isAdmin: widget.role == 'ADMIN',
          ),
        );
      } else {
        await showDialog<void>(
          context: context,
          builder: (_) => AlertDialog(
            title: Text(target.title),
            content: SizedBox(
              width: 600,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    RecordDetails(data: data),
                    if (target.path == '/admin/dispatch/jobs')
                      DispatchTrackingPanel(api: api, deliveryId: id),
                    if (target.path == '/admin/drivers' &&
                        data is Map &&
                        data['profile'] is Map)
                      DriverDocuments(
                        api: api,
                        driverId: id,
                        documents: data['profile']['documents'] is List
                            ? data['profile']['documents'] as List
                            : const [],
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
          ),
        );
      }
      if (mounted &&
          revision == api.kitchenScope.revision &&
          tab == requestedTab) {
        await load();
      }
    } catch (exception) {
      if (mounted && revision == api.kitchenScope.revision) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              exception is AdminApiException
                  ? exception.message
                  : 'Détail indisponible.',
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.page != 13 && resources.isEmpty ||
        widget.page == 13 && !widget.api.allows('audit.read')) {
      return const Center(
        child: Text('Permission insuffisante pour ce module.'),
      );
    }
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              widget.page == 13 ? 'Rapports' : resource.title,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            if (resources.length > 1)
              ...List.generate(
                resources.length,
                (i) => ChoiceChip(
                  label: Text(resources[i].title),
                  selected: tab == i,
                  onSelected: loading
                      ? null
                      : (_) {
                          setState(() {
                            tab = i;
                            page = 1;
                            search = '';
                          });
                          unawaited(load());
                        },
                ),
              ),
            IconButton(
              tooltip: 'Actualiser',
              onPressed: loading ? null : load,
              icon: const Icon(Icons.refresh),
            ),
            for (final action in actions())
              FilledButton.icon(
                onPressed: loading ? null : () => act(action),
                icon: const Icon(Icons.add),
                label: Text(action.title),
              ),
            if (widget.page != 13 &&
                resource.path == '/admin/purchase-orders' &&
                widget.role == 'ADMIN' &&
                widget.api.allows('purchases.write') &&
                widget.api.allows('inventory.read'))
              FilledButton.icon(
                onPressed: loading || !widget.api.kitchenScope.canMutate
                    ? null
                    : () async {
                        final changed = await showDialog<bool>(
                          context: context,
                          barrierDismissible: false,
                          builder: (_) => PurchaseOrderDialog(api: widget.api),
                        );
                        if (changed == true && mounted) await load();
                      },
                icon: const Icon(Icons.add),
                label: const Text('Nouveau bon d’achat'),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (widget.page == 13)
          const Text(
            'Statistiques calculées par le serveur. Période : 30 derniers jours par défaut.',
          ),
        if (widget.page != 13 && resource.note != null) Text(resource.note!),
        if (widget.page != 13 &&
            resource.scoped &&
            widget.api.kitchenScope.selectedId == null)
          const Text(
            'Vue globale : sélectionne une cuisine pour effectuer une modification.',
          ),
        if (widget.page != 13 && resource.search)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: TextFormField(
              key: ValueKey(resource.path),
              initialValue: search,
              maxLength: 100,
              decoration: const InputDecoration(
                labelText: 'Recherche serveur',
                suffixIcon: Icon(Icons.search),
              ),
              onFieldSubmitted: loading
                  ? null
                  : (value) {
                      search = value;
                      page = 1;
                      unawaited(load());
                    },
            ),
          ),
        if (loading) const Center(child: CircularProgressIndicator()),
        if (error != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Text(error!),
                  TextButton(onPressed: load, child: const Text('Réessayer')),
                ],
              ),
            ),
          ),
        if (!loading && error == null && analytics != null)
          RecordDetails(data: analytics),
        if (!loading && error == null && widget.page != 13 && rows.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text('Aucun résultat dans ce périmètre.'),
          ),
        if (!loading && error == null)
          for (final row in rows)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final entry in resource.columns.entries)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 5),
                        child: SelectableText(
                          '${entry.value} : ${resource.path == '/admin/purchase-orders' && entry.key == 'status' ? purchaseStatusLabel(row[entry.key]) : displayValue(row[entry.key])}',
                        ),
                      ),
                    if (resource.path == '/admin/cake-quotes') CakeReferenceImages(
                      key: ValueKey(row['id']), api: widget.api, quoteId: row['id'] as String, images: row['images'] as List? ?? const []),
                    if (resource.path == '/admin/purchase-orders')
                      ExpansionTile(
                        title: const Text('Lignes du bon d’achat'),
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(12),
                            child: PurchaseOrderLines(items: row['items']),
                          ),
                        ],
                      ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        if (resource.detail)
                          TextButton(
                            onPressed: () => detail(row),
                            child: const Text('Consulter le dossier'),
                          ),
                        for (final action in actions(row))
                          OutlinedButton(
                            onPressed: () => act(action, row),
                            child: Text(action.title),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        if (!loading && error == null && widget.page != 13)
          Wrap(
            spacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton(
                onPressed: page > 1
                    ? () {
                        page--;
                        unawaited(load());
                      }
                    : null,
                child: const Text('Précédent'),
              ),
              Text('Page $page'),
              TextButton(
                onPressed: hasMore
                    ? () {
                        page++;
                        unawaited(load());
                      }
                    : null,
                child: const Text('Suivant'),
              ),
            ],
          ),
      ],
    );
  }
}
