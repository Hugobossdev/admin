import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import 'inventory_labels.dart';
import 'inventory_session_page.dart';

export 'inventory_session_page.dart' show showProductStockHistory;

/// Module Inventaire. Toutes les données viennent de /admin/inventory/* ; aucune quantité n'est proposée d'office.
class StockTakePage extends StatelessWidget {
  const StockTakePage({super.key, required this.api, this.kitchenId});
  final AdminApiClient api;
  final String? kitchenId;

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 3,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 16, 20, 0),
          child: Text(
            'Inventaire',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
          ),
        ),
        const TabBar(
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: [
            Tab(text: 'À compter'),
            Tab(text: 'Inventaires'),
            Tab(text: 'Mouvements'),
          ],
        ),
        Expanded(
          child: TabBarView(
            children: [
              _ToCountTab(api: api, kitchenId: kitchenId),
              _SessionsTab(api: api, kitchenId: kitchenId),
              _MovementsTab(api: api, kitchenId: kitchenId),
            ],
          ),
        ),
      ],
    ),
  );
}

Future<void> openInventorySession(
  BuildContext context,
  AdminApiClient api,
  String id,
) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => InventorySessionPage(api: api, id: id),
  ),
);

String _query(Map<String, String?> values) => Uri(
  queryParameters: {
    for (final e in values.entries)
      if (e.value != null && e.value!.isNotEmpty) e.key: e.value!,
  },
).query;

/// Chargement paginé commun aux onglets : états de chargement, d'erreur et page courante.
mixin _PagedList<T extends StatefulWidget> on State<T> {
  Map<String, dynamic>? data;
  String? error;
  bool loading = true;
  int page = 1;
  int _generation = 0;

  AdminApiClient get api;
  String get path;

  List<Map<String, dynamic>> get items => data?['items'] is List
      ? (data!['items'] as List).whereType<Map<String, dynamic>>().toList()
      : const [];

  Future<void> load() async {
    final generation = ++_generation;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = await api.get(path, authenticated: true);
      if (!mounted || generation != _generation) return;
      if (result is! Map<String, dynamic>) throw const FormatException();
      setState(() => data = result);
    } on AdminApiException catch (e) {
      if (mounted && generation == _generation)
        setState(() => error = e.message);
    } catch (_) {
      if (mounted && generation == _generation)
        setState(() => error = 'Données illisibles.');
    } finally {
      if (mounted && generation == _generation) setState(() => loading = false);
    }
  }

  void goToPage(int next) {
    page = next;
    unawaited(load());
  }

  Widget pager() => Wrap(
    alignment: WrapAlignment.end,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 8,
    children: [
      Text(
        '${data?['total'] ?? 0} résultat(s) · page $page',
        style: const TextStyle(fontSize: 12, color: Color(0xFF667085)),
      ),
      TextButton(
        onPressed: page > 1 && !loading ? () => goToPage(page - 1) : null,
        child: const Text('Précédent'),
      ),
      TextButton(
        onPressed: data?['hasMore'] == true && !loading
            ? () => goToPage(page + 1)
            : null,
        child: const Text('Suivant'),
      ),
    ],
  );

  Widget body(
    List<Widget> header,
    Widget Function(Map<String, dynamic>) row,
    String empty,
  ) {
    if (loading && data == null)
      return const Center(child: CircularProgressIndicator());
    if (error != null && data == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFFD94A55)),
              ),
            ),
            TextButton(onPressed: load, child: const Text('Réessayer')),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ...header,
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                error!,
                style: const TextStyle(color: Color(0xFFD94A55)),
              ),
            ),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Center(child: Text(empty, textAlign: TextAlign.center)),
            ),
          for (final item in items) row(item),
          pager(),
        ],
      ),
    );
  }
}

class _ToCountTab extends StatefulWidget {
  const _ToCountTab({required this.api, this.kitchenId});
  final AdminApiClient api;
  final String? kitchenId;
  @override
  State<_ToCountTab> createState() => _ToCountTabState();
}

class _ToCountTabState extends State<_ToCountTab>
    with _PagedList<_ToCountTab>, AutomaticKeepAliveClientMixin {
  String search = '';
  Timer? debounce;
  bool busy = false;
  @override
  bool get wantKeepAlive => true;
  @override
  AdminApiClient get api => widget.api;
  @override
  String get path =>
      '/admin/inventory/unknown-stock?${_query({'page': '$page', 'limit': '25', 'kitchenId': widget.kitchenId, 'search': search})}';

  bool get canOpen =>
      widget.api.allows('inventory.write') && widget.kitchenId != null;

  @override
  void initState() {
    super.initState();
    unawaited(load());
  }

  @override
  void dispose() {
    debounce?.cancel();
    super.dispose();
  }

  Future<void> open({String? productId, String? categoryId}) async {
    setState(() => busy = true);
    try {
      final created = await widget.api.post(
        '/admin/inventory/sessions',
        body: {
          'kitchenId': widget.kitchenId,
          'productId': ?productId,
          'categoryId': ?categoryId,
        },
        authenticated: true,
        idempotencyKey: widget.api.newMutationKey(),
      );
      if (!mounted) return;
      if (created is Map && created['id'] is String) {
        await openInventorySession(
          context,
          widget.api,
          created['id'] as String,
        );
        if (mounted) await load();
      }
    } on AdminApiException catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> chooseScope() async {
    List<AdminCategoryRecord> categories = const [];
    try {
      categories = (await widget.api.fetchCategories()).items;
    } on AdminApiException catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      return;
    }
    if (!mounted) return;
    String? category;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: const Text('Nouvel inventaire'),
          content: DropdownButtonFormField<String?>(
            initialValue: category,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Périmètre'),
            items: [
              const DropdownMenuItem<String?>(
                value: null,
                child: Text('Toute la cuisine sélectionnée'),
              ),
              for (final c in categories)
                DropdownMenuItem<String?>(
                  value: c.id,
                  child: Text('Catégorie : ${c.name}'),
                ),
            ],
            onChanged: (value) => setLocal(() => category = value),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Ouvrir'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true) await open(categoryId: category);
  }

  Widget summary() {
    final values = data?['summary'] is Map ? data!['summary'] as Map : const {};
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final e in values.entries)
          InventoryPill(
            '${e.value} · ${e.key == 'STALE' ? 'Comptage obsolète' : stockStatusLabel(e.key == 'ABSENT' ? null : e.key)}',
            e.key == 'STALE'
                ? const Color(0xFFB7791F)
                : const Color(0xFF667085),
          ),
      ],
    );
  }

  Widget row(Map<String, dynamic> item) {
    final inSession = item['activeSessionId'] is String;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${item['name']}',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${item['category'] is Map ? (item['category'] as Map)['name'] : 'Sans catégorie'} · valeur enregistrée, non comptée : ${item['stockQuantity']}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF667085),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    children: [
                      InventoryPill(
                        item['reason'] == 'STALE'
                            ? 'Comptage obsolète'
                            : stockStatusLabel(item['stockStatus']),
                        item['reason'] == 'STALE'
                            ? const Color(0xFFB7791F)
                            : const Color(0xFF667085),
                      ),
                      if (item['available'] != true)
                        const InventoryPill('Indisponible', Color(0xFF667085)),
                      if (inSession)
                        const InventoryPill(
                          'Inventaire en cours',
                          Color(0xFF2583D8),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            if (inSession)
              OutlinedButton(
                onPressed: () async {
                  await openInventorySession(
                    context,
                    widget.api,
                    item['activeSessionId'] as String,
                  );
                  if (mounted) await load();
                },
                child: const Text('Ouvrir l’inventaire'),
              )
            else if (canOpen)
              OutlinedButton(
                onPressed: busy
                    ? null
                    : () => open(productId: item['id'] as String),
                child: const Text('Compter ce produit'),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return body(
      [
        const Text(
          'Produits sans comptage réel ou au comptage trop ancien. Ces valeurs ne sont pas du stock réel : seul un inventaire validé les rend fiables.',
          style: TextStyle(fontSize: 13, color: Color(0xFF667085)),
        ),
        const SizedBox(height: 12),
        if (widget.kitchenId == null)
          const Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: Text(
              'Choisissez une cuisine pour ouvrir un inventaire.',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (canOpen)
              FilledButton.icon(
                onPressed: busy ? null : chooseScope,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Nouvel inventaire'),
              ),
            OutlinedButton.icon(
              onPressed: loading ? null : load,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Actualiser'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            hintText: 'Rechercher un produit…',
          ),
          onChanged: (value) {
            debounce?.cancel();
            debounce = Timer(const Duration(milliseconds: 350), () {
              search = value.trim();
              page = 1;
              unawaited(load());
            });
          },
        ),
        const SizedBox(height: 12),
        summary(),
        const SizedBox(height: 12),
      ],
      row,
      'Tous les produits de ce périmètre ont un comptage récent.',
    );
  }
}

class _SessionsTab extends StatefulWidget {
  const _SessionsTab({required this.api, this.kitchenId});
  final AdminApiClient api;
  final String? kitchenId;
  @override
  State<_SessionsTab> createState() => _SessionsTabState();
}

class _SessionsTabState extends State<_SessionsTab>
    with _PagedList<_SessionsTab>, AutomaticKeepAliveClientMixin {
  String? status;
  @override
  bool get wantKeepAlive => true;
  @override
  AdminApiClient get api => widget.api;
  @override
  String get path =>
      '/admin/inventory/sessions?${_query({'page': '$page', 'limit': '25', 'kitchenId': widget.kitchenId, 'status': status})}';

  @override
  void initState() {
    super.initState();
    unawaited(load());
  }

  Widget row(Map<String, dynamic> item) {
    final progress = item['progress'] is Map
        ? item['progress'] as Map
        : const {};
    return Card(
      child: ListTile(
        onTap: () async {
          await openInventorySession(context, widget.api, item['id'] as String);
          if (mounted) await load();
        },
        title: Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              inventoryScopeLabel(item['scope']),
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            InventoryPill(
              inventoryStatusLabel(item['status']),
              inventoryStatusColor(item['status']),
            ),
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            '${item['kitchenName']}\n${progress['counted']}/${progress['total']} comptés · ${progress['withVariance']} écart(s) · ouvert par ${item['createdByName'] ?? 'inconnu'} le ${inventoryDate(item['createdAt'])}',
          ),
        ),
        trailing: const Icon(Icons.chevron_right),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return body(
      [
        SizedBox(
          width: 240,
          child: DropdownButtonFormField<String?>(
            key: ValueKey('status-$status'),
            initialValue: status,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Statut'),
            items: [
              const DropdownMenuItem<String?>(value: null, child: Text('Tous')),
              for (final s in const [
                'OPEN',
                'SUBMITTED',
                'VALIDATED',
                'CANCELED',
              ])
                DropdownMenuItem<String?>(
                  value: s,
                  child: Text(inventoryStatusLabel(s)),
                ),
            ],
            onChanged: (value) {
              status = value;
              page = 1;
              unawaited(load());
            },
          ),
        ),
        const SizedBox(height: 12),
      ],
      row,
      'Aucun inventaire pour ces critères.',
    );
  }
}

class _MovementsTab extends StatefulWidget {
  const _MovementsTab({required this.api, this.kitchenId});
  final AdminApiClient api;
  final String? kitchenId;
  @override
  State<_MovementsTab> createState() => _MovementsTabState();
}

class _MovementsTabState extends State<_MovementsTab>
    with _PagedList<_MovementsTab>, AutomaticKeepAliveClientMixin {
  String? kind;
  @override
  bool get wantKeepAlive => true;
  @override
  AdminApiClient get api => widget.api;
  @override
  String get path =>
      '/admin/inventory/movements?${_query({'page': '$page', 'limit': '25', 'kitchenId': widget.kitchenId, 'kind': kind})}';

  @override
  void initState() {
    super.initState();
    unawaited(load());
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return body(
      [
        SizedBox(
          width: 260,
          child: DropdownButtonFormField<String?>(
            key: ValueKey('kind-$kind'),
            initialValue: kind,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Type de mouvement'),
            items: [
              const DropdownMenuItem<String?>(value: null, child: Text('Tous')),
              for (final k in const [
                'INVENTORY',
                'COUNT',
                'ADJUSTMENT',
                'RESERVATION',
                'RELEASE',
                'CONSUMPTION',
                'RESTOCK',
                'CREATION',
                'BASELINE',
                'NON_ATTRIBUE',
              ])
                DropdownMenuItem<String?>(
                  value: k,
                  child: Text(movementKindLabel(k)),
                ),
            ],
            onChanged: (value) {
              kind = value;
              page = 1;
              unawaited(load());
            },
          ),
        ),
        const SizedBox(height: 12),
      ],
      (item) => Card(
        child: StockMovementTile(
          item: item,
          onTap: () => showProductStockHistory(
            context,
            widget.api,
            item['productId'] as String,
          ),
        ),
      ),
      'Aucun mouvement pour ces critères.',
    );
  }
}
