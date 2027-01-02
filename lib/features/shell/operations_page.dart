import '../../core/admin_navigation.dart';
import '../marketing/campaign_detail.dart';
import '../crm/customer_detail.dart';
import '../crm/support_panel.dart';
import '../kitchens/kitchens_panel.dart';
import 'purchase_dialog.dart';
import '../identity/staff_access_dialog.dart';
import '../identity/staff_permissions_dialog.dart';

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
import '../../ui/admin_tokens.dart';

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
    padding: const EdgeInsets.only(top: 16, bottom: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          toReview == 1
              ? '1 dossier à examiner'
              : '$toReview dossiers à examiner',
          style: TextStyle(
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
            color: toReview > 0
                ? Theme.of(context).colorScheme.primary
                : Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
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
        const SizedBox(height: 12),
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
                  labelText: 'Nom ou ville',
                  hintText: '2 lettres minimum',
                  suffixIcon: Icon(Icons.search, size: 18),
                  counterText: '',
                  isDense: true,
                ),
                onFieldSubmitted: loading
                    ? null
                    : (value) => _refilter(() => search = value),
              ),
            ),
            SizedBox(
              width: 240,
              child: DropdownButtonFormField<String>(
                key: const ValueKey('driver-availability'),
                isExpanded: true,
                initialValue: driverAvailability,
                decoration: const InputDecoration(
                  labelText: 'Disponibilité',
                  isDense: true,
                ),
                items: [
                  for (final f in _driverAvailabilityFilters.entries)
                    DropdownMenuItem(value: f.key, child: Text(f.value)),
                ],
                onChanged: loading
                    ? null
                    : (v) => _refilter(() => driverAvailability = v ?? ''),
              ),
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
                  '/admin/subscription-plans',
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

  // Rafraîchissement périodique : silencieux, la liste et le défilement restent en place.
  void _liveChanged() {
    if (!loading) {
      unawaited(load(silent: true));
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
    if (action.path.startsWith('/admin/staff/') &&
        action.path.endsWith('/permissions') &&
        record != null) {
      await showDialog<bool>(
        context: context,
        // Pas de fermeture au clic extérieur : des cases cochées seraient perdues sans prévenir.
        barrierDismissible: false,
        builder: (_) => StaffPermissionsDialog(
          api: widget.api,
          memberId: '${record['id']}',
          name: '${record['displayName'] ?? record['email'] ?? 'Membre'}',
        ),
      );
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
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
            child: Wrap(
              spacing: 8,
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
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final primaryActions = actions();
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Text(
              widget.page == 13 ? 'Rapports' : resource.title,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w500,
              ),
            ),
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Actualiser',
                  onPressed: loading ? null : load,
                  icon: const Icon(Icons.refresh, size: 18),
                ),
                for (final action in primaryActions)
                  FilledButton.icon(
                    style: _controlShape,
                    onPressed: loading ? null : () => act(action),
                    icon: const Icon(Icons.add, size: 18),
                    label: Text(action.title),
                  ),
              ],
            ),
          ],
        ),
        if (resources.length > 1) ...[
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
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
            ],
          ),
        ],
        for (final note in [
          if (widget.page == 13) 'Statistiques calculées par le serveur. Période : 30 derniers jours par défaut.',
          if (widget.page != 13 && resource.note != null) resource.note!,
          if (widget.page != 13 &&
              resource.path == '/admin/customers' &&
              !widget.api.allows('customers.pii'))
            'Coordonnées masquées pour ce profil. Recherche par identifiant client complet.',
          if (widget.page != 13 &&
              resource.scoped &&
              widget.api.kitchenScope.selectedId == null)
            'Vue globale : sélectionne une cuisine pour effectuer une modification.',
        ])
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(note, style: muted),
          ),
        if (widget.page != 13 &&
            resource.path == '/admin/dispatch/jobs' &&
            widget.api.allows('dispatch.read'))
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: DispatchMapPanel(
              api: widget.api,
              onOpen: (id) => unawaited(detail({'id': id})),
            ),
          ),
        if (widget.page != 13 && resource.search)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: TextFormField(
                  key: ValueKey(resource.path),
                  initialValue: search,
                  maxLength: 100,
                  decoration: const InputDecoration(
                    labelText: 'Rechercher',
                    suffixIcon: Icon(Icons.search, size: 18),
                    counterText: '',
                    isDense: true,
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
            ),
          ),
        if (_drivers) _driverFilters(),
        const SizedBox(height: 16),
        if (loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(child: CircularProgressIndicator()),
          ),
        if (error != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Text(error!),
                  const SizedBox(height: 8),
                  TextButton(onPressed: load, child: const Text('Réessayer')),
                ],
              ),
            ),
          ),
        if (!loading && error == null && analytics != null)
          RecordDetails(data: analytics),
        if (!loading && error == null && widget.page != 13 && rows.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text('Aucun résultat dans ce périmètre.', style: muted),
          ),
        if (!loading && error == null && rows.isNotEmpty)
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var i = 0; i < rows.length; i++) ...[
                  if (i > 0) const Divider(),
                  _record(rows[i]),
                ],
              ],
            ),
          ),
        if (!loading && error == null && widget.page != 13)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  style: _controlShape,
                  onPressed: page > 1
                      ? () {
                          page--;
                          unawaited(load());
                        }
                      : null,
                  icon: const Icon(Icons.chevron_left, size: 18),
                  label: const Text('Précédent'),
                ),
                Text(
                  'Page $page',
                  style: muted?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                OutlinedButton.icon(
                  style: _controlShape,
                  onPressed: hasMore
                      ? () {
                          page++;
                          unawaited(load());
                        }
                      : null,
                  icon: const Icon(Icons.chevron_right, size: 18),
                  label: const Text('Suivant'),
                ),
              ],
            ),
          ),
      ],
    );
  }

  String _value(String key, Map<String, dynamic> row) =>
      resource.path == '/admin/dispatch/jobs'
      ? missionValue(key, row, DateTime.now())
      : resource.path == '/admin/drivers' && key == 'lastSeenAt'
      ? (row['lastSeenAt'] == null ? 'jamais' : displayValue(row['lastSeenAt']))
      : widget.page == 7 || widget.page == 8
      ? dispatchLabel(row[key])
      : resource.path == '/admin/campaigns' && key == 'status'
      ? campaignLabels[row[key]] ?? displayValue(row[key])
      : resource.path == '/admin/subscription-plans' && key == 'status'
      ? planLabels[row[key]] ?? displayValue(row[key])
      : resource.path == '/admin/purchase-orders' && key == 'status'
      ? purchaseStatus(row[key])
      : resource.path == '/admin/customers' &&
            ['displayName', 'email', 'phone'].contains(key) &&
            (row['piiAvailable'] == false ||
                !widget.api.allows('customers.pii'))
      ? 'Masqué pour ce profil'
      : displayValue(row[key]);

  /// Une ligne du registre : cellules « label au-dessus, valeur dessous », actions en bout de ligne.
  Widget _record(Map<String, dynamic> row) {
    final theme = Theme.of(context);
    final label = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final value = theme.textTheme.bodyMedium?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final cells = [
      for (final entry in resource.columns.entries)
        // Audit : « Motif / Avant / Après » seulement quand ils disent quelque chose.
        if (resource.path != '/admin/audit-logs' ||
            !['reason', 'before', 'after'].contains(entry.key) ||
            !_empty(row[entry.key]))
          SizedBox(
            width: _wideColumns.contains(entry.key) ? 360 : 176,
            child: MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(entry.value, style: label),
                  const SizedBox(height: 4),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_statusColumns.contains(entry.key))
                        Padding(
                          padding: const EdgeInsets.only(top: 6, right: 8),
                          child: _StatusDot(row[entry.key]),
                        ),
                      Flexible(
                        child: SelectableText(
                          _value(entry.key, row),
                          style: value,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
    ];
    final buttons = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (resource.detail)
          TextButton(
            style: _controlShape,
            onPressed: () => detail(row),
            child: Text(
              widget.page == 7 ? 'Ouvrir la mission' : 'Consulter le dossier',
            ),
          ),
        for (final action in actions(row))
          OutlinedButton(
            style: _controlShape,
            onPressed: () => act(action, row),
            child: Text(action.title),
          ),
      ],
    );
    final fields = Wrap(spacing: 24, runSpacing: 12, children: cells);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: LayoutBuilder(
        builder: (context, box) => box.maxWidth >= 720
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: fields),
                  const SizedBox(width: 16),
                  buttons,
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [fields, const SizedBox(height: 12), buttons],
              ),
      ),
    );
  }
}

final _controlShape = ButtonStyle(
  shape: WidgetStatePropertyAll(
    RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
  ),
);
const _wideColumns = {'body', 'reason', 'before', 'after'};
const _statusColumns = {'status', 'availability', 'active'};

/// Signature du registre : un point devant chaque valeur d'état (jetons AGENTS §6).
class _StatusDot extends StatelessWidget {
  const _StatusDot(this.value);
  final dynamic value;

  static const _success = {
    true,
    'APPROVED',
    'AVAILABLE',
    'ACTIVE',
    'PUBLISHED',
    'SENT',
    'RECEIVED',
    'DELIVERED',
    'COMPLETED',
  };
  static const _warning = {
    'SUBMITTED',
    'PENDING',
    'BUSY',
    'SCHEDULED',
    'DRAFT',
    'OFFERED',
    'ASSIGNED',
    'PICKED_UP',
  };
  static const _error = {
    'REJECTED',
    'SUSPENDED',
    'FAILED',
    'CANCELED',
    'CANCELLED',
  };

  @override
  Widget build(BuildContext context) => Container(
    width: 8,
    height: 8,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: _success.contains(value)
          ? AdminColors.success
          : _warning.contains(value)
          ? AdminColors.warning
          : _error.contains(value)
          ? AdminColors.error
          : AdminColors.subtle,
    ),
  );
}

const _driverStatusFilters = {
  'SUBMITTED': 'À examiner',
  'APPROVED': 'Validés',
  'REJECTED': 'Refusés',
  'SUSPENDED': 'Suspendus',
  '': 'Tous',
};
const _driverAvailabilityFilters = {
  '': 'Toutes',
  'AVAILABLE': 'Disponibles',
  'BUSY': 'En course',
  'OFFLINE': 'Hors ligne',
};

bool _empty(dynamic v) =>
    v == null ||
    (v is String && v.trim().isEmpty) ||
    (v is Map && v.isEmpty) ||
    (v is List && v.isEmpty);
