import '../../core/admin_navigation.dart';
import '../marketing/campaign_detail.dart';
import '../crm/customer_detail.dart';
import '../crm/support_panel.dart';
import '../kitchens/kitchens_panel.dart';
import 'purchase_dialog.dart';
import '../identity/staff_access_dialog.dart';

import 'dart:async';

import '../dispatch/dispatch_detail.dart';
import '../dispatch/dispatch_map_panel.dart';
import '../dispatch/dispatch_labels.dart';

import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../core/kitchen_realtime.dart';
import '../../core/operations_api.dart';

import 'package:socket_io_client/socket_io_client.dart' as io;

import 'operation_actions.dart';
import 'operation_form.dart';
import 'operation_records.dart';
import 'support_conversation.dart';

class OperationsPage extends StatefulWidget {
  const OperationsPage({
    super.key,
    required this.api,
    required this.page,
    required this.role,
    this.socketFactory = io.io,
  });
  final io.Socket Function(String, Map<String, dynamic>) socketFactory;
  final AdminApiClient api;
  final int page;
  final String role;
  @override
  State<OperationsPage> createState() => _OperationsPageState();
}

class _OperationsPageState extends State<OperationsPage> {
  void _refilter(VoidCallback change) {
    setState(change);
    page = 1;
    unawaited(load());
  }

  Widget _driverFilters() => Padding(
    padding: const EdgeInsets.symmetric(vertical: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          toReview == 1
              ? '1 dossier à examiner'
              : '$toReview dossiers à examiner',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final f in _driverStatusFilters.entries)
              ChoiceChip(
                label: Text(f.value),
                selected: (driverStatus ?? '') == f.key,
                onSelected: loading
                    ? null
                    : (_) => _refilter(() => driverStatus = f.key),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 280,
              child: TextFormField(
                key: const ValueKey('driver-search'),
                initialValue: search,
                maxLength: 80,
                decoration: const InputDecoration(
                  labelText: 'Nom ou ville (2 lettres minimum)',
                  suffixIcon: Icon(Icons.search),
                  counterText: '',
                ),
                onFieldSubmitted: loading
                    ? null
                    : (value) => _refilter(() => search = value),
              ),
            ),
            DropdownButton<String>(
              key: const ValueKey('driver-availability'),
              value: driverAvailability,
              items: [
                for (final f in _driverAvailabilityFilters.entries)
                  DropdownMenuItem(value: f.key, child: Text(f.value)),
              ],
              onChanged: loading
                  ? null
                  : (v) => _refilter(() => driverAvailability = v ?? ''),
            ),
          ],
        ),
      ],
    ),
  );

  int tab = 0, page = 1, generation = 0;
  bool loading = true, hasMore = false;
  String? error;
  String search = '';
  // Livreurs : filtre de dossier (null = pas encore choisi, '' = Tous) et de disponibilité.
  String? driverStatus;
  String driverAvailability = '';
  int toReview = 0;
  bool get _drivers => widget.page != 13 && resource.path == '/admin/drivers';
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
    // Dispatch : la liste des missions suit les changements de commande en direct
    // (au plus un rechargement par seconde). Le rafraîchissement périodique reste le filet de sécurité.
    if (widget.page == 7) {
      realtime = KitchenRealtime(
        widget.api,
        subscribeEvent: 'subscribe.staff',
        changeEvent: 'orders.changed',
        permission: 'orders.read',
        socketFactory: widget.socketFactory,
        onChanged: _realtimeChanged,
        onConnection: (_) {},
      )..sync();
    }
    unawaited(load());
  }

  KitchenRealtime? realtime;
  Timer? _realtimeTimer;

  void _realtimeChanged() {
    if (_realtimeTimer?.isActive ?? false) return;
    _armRealtimeReload();
  }

  void _armRealtimeReload() {
    _realtimeTimer = Timer(const Duration(seconds: 1), () {
      if (!mounted ||
          resources.isEmpty ||
          resource.path != '/admin/dispatch/jobs') {
        return;
      }
      // Un chargement est en cours : on réessaie plutôt que de perdre l'événement.
      if (loading) return _armRealtimeReload();
      unawaited(load(silent: true));
    });
  }

  @override
  void dispose() {
    _realtimeTimer?.cancel();
    realtime?.dispose();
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

  /// `silent` : rechargement en direct, la liste reste affichée (pas de spinner,
  /// et en cas d'échec les lignes actuelles sont conservées).
  Future<void> load({bool silent = false}) async {
    final version = ++generation;
    final revision = widget.api.kitchenScope.revision;
    if (!silent) {
      setState(() {
        loading = true;
        error = null;
        rows = [];
        analytics = null;
      });
    }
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
      } else if (resources.isNotEmpty &&
          ![
            '/admin/kitchens',
            '/admin/support/tickets',
          ].contains(resource.path)) {
        var extra = const <String, String>{};
        if (_drivers) {
          toReview = await widget.api.driversToReview();
          driverStatus ??= toReview > 0 ? 'SUBMITTED' : '';
          final q = search.trim();
          extra = {
            if (driverStatus!.isNotEmpty) 'status': driverStatus!,
            if (driverAvailability.isNotEmpty)
              'availability': driverAvailability,
            if (q.length >= 2) 'q': q,
          };
        }
        final data = await widget.api.fetchResource(
          resource,
          page: page,
          search: _drivers ? '' : search,
          extra: extra,
        );
        if (!mounted ||
            version != generation ||
            revision != widget.api.kitchenScope.revision) {
          return;
        }
        rows = data.items;
        hasMore = data.hasMore;
      }
      if (silent && mounted && version == generation)
        setState(() => error = null);
    } catch (exception) {
      if (!mounted || version != generation || silent) return;
      error = exception is AdminApiException
          ? exception.message
          : 'Chargement impossible. Réessaie après avoir vérifié le réseau.';
    } finally {
      if (mounted && version == generation && !silent) {
        setState(() => loading = false);
      }
    }
  }

  Future<void> act(
    OperationAction action, [
    Map<String, dynamic>? record,
  ]) async {
    if (action.path == '/admin/purchase-orders' && record == null) {
      await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => PurchaseForm(api: widget.api),
      );
      if (mounted) await load();
      return;
    }
    if (action.path.startsWith('/admin/staff/') &&
        action.path.endsWith('/security') &&
        record != null) {
      await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => StaffAccessDialog(
          api: widget.api,
          memberId: '${record['id']}',
          name: '${record['displayName'] ?? record['email'] ?? 'Membre'}',
        ),
      );
      if (mounted) await load();
      return;
    }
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
      if (action.path == '/admin/staff' && action.method == 'POST') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Membre créé. Utilise « Configurer l’accès » sur sa ligne pour lui remettre son code d’activation.',
            ),
          ),
        );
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
    final routePage = <String, int>{
      '/admin/campaigns': 11,
      '/admin/customers': 10,
      '/admin/dispatch/jobs': 7,
      '/admin/drivers': 8,
    }[target.path];
    if (routePage != null &&
        AdminNavigationScope.open(
          context,
          routePage,
          id: id,
          kitchen: api.kitchenScope.selectedId ?? 'all',
        )) {
      return;
    }

    if (target.path == '/admin/campaigns') {
      await showDialog<void>(
        context: context,
        builder: (_) => CampaignDetail(api: api, id: id),
      );
      if (mounted) await load();
      return;
    }
    if (target.path == '/admin/customers') {
      await showDialog<void>(
        context: context,
        builder: (_) => CustomerDetail(api: api, id: id),
      );
      if (mounted) await load();
      return;
    }
    if (target.path == '/admin/purchase-orders') {
      await showDialog<void>(
        context: context,
        builder: (_) => PurchaseDetail(api: api, id: id),
      );
      if (mounted) await load();
      return;
    }
    if (target.path == '/admin/dispatch/jobs' ||
        target.path == '/admin/drivers') {
      await showDialog<void>(
        context: context,
        builder: (_) => DispatchDetail(
          api: api,
          id: id,
          driver: target.path == '/admin/drivers',
        ),
      );
      if (mounted) await load();
      return;
    }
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
              child: SingleChildScrollView(child: RecordDetails(data: data)),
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
    if (widget.page != 13 && resource.path == '/admin/support/tickets') {
      return SupportPanel(api: widget.api, isAdmin: widget.role == 'ADMIN');
    }
    if (widget.page != 13 && resource.path == '/admin/kitchens') {
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                for (var i = 0; i < resources.length; i++)
                  ChoiceChip(
                    label: Text(resources[i].title),
                    selected: i == tab,
                    onSelected: (_) {
                      setState(() {
                        tab = i;
                        page = 1;
                        search = '';
                      });
                      load();
                    },
                  ),
              ],
            ),
          ),
          Expanded(child: KitchensPanel(api: widget.api)),
        ],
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
          ],
        ),
        const SizedBox(height: 12),
        if (widget.page == 13)
          const Text(
            'Statistiques calculées par le serveur. Période : 30 derniers jours par défaut.',
          ),
        if (widget.page != 13 && resource.note != null) Text(resource.note!),
        if (widget.page != 13 &&
            resource.path == '/admin/dispatch/jobs' &&
            widget.api.allows('dispatch.read'))
          DispatchMapPanel(
            api: widget.api,
            onOpen: (id) => unawaited(detail({'id': id})),
          ),
        if (widget.page != 13 &&
            resource.path == '/admin/customers' &&
            !widget.api.allows('customers.pii'))
          const Text(
            'Coordonnées masquées pour ce profil. Recherche par identifiant client complet.',
          ),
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
        if (_drivers) _driverFilters(),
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
                      // Audit : « Motif / Avant / Après » seulement quand ils disent quelque chose.
                      if (resource.path != '/admin/audit-logs' ||
                          !['reason', 'before', 'after'].contains(entry.key) ||
                          !_empty(row[entry.key]))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 5),
                          child: SelectableText(
                            '${entry.value} : ${resource.path == '/admin/drivers' && entry.key == 'lastSeenAt'
                                ? (row['lastSeenAt'] == null ? 'jamais' : displayValue(row['lastSeenAt']))
                                : widget.page == 7 || widget.page == 8
                                ? dispatchLabel(row[entry.key])
                                : resource.path == '/admin/campaigns' && entry.key == 'status'
                                ? campaignLabels[row[entry.key]] ?? displayValue(row[entry.key])
                                : resource.path == '/admin/purchase-orders' && entry.key == 'status'
                                ? purchaseStatus(row[entry.key])
                                : resource.path == '/admin/customers' && ['displayName', 'email', 'phone'].contains(entry.key) && (row['piiAvailable'] == false || !widget.api.allows('customers.pii'))
                                ? 'Masqué pour ce profil'
                                : displayValue(row[entry.key])}',
                          ),
                        ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        if (resource.detail)
                          TextButton(
                            onPressed: () => detail(row),
                            child: Text(
                              widget.page == 7
                                  ? 'Ouvrir la mission'
                                  : 'Consulter le dossier',
                            ),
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

const _driverStatusFilters = {
  'SUBMITTED': 'À examiner',
  'APPROVED': 'Validés',
  'REJECTED': 'Refusés',
  'SUSPENDED': 'Suspendus',
  '': 'Tous',
};
const _driverAvailabilityFilters = {
  '': 'Toutes les disponibilités',
  'AVAILABLE': 'Disponibles',
  'BUSY': 'En course',
  'OFFLINE': 'Hors ligne',
};

bool _empty(dynamic v) =>
    v == null ||
    (v is String && v.trim().isEmpty) ||
    (v is Map && v.isEmpty) ||
    (v is List && v.isEmpty);
