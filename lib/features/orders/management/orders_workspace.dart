import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'dart:async' show Timer;

import '../../../core/admin_api.dart';
import '../../../core/kitchen_realtime.dart';
import '../../shell/kitchen_selector.dart';
import '../../../core/money.dart';
import '../../../core/report_download.dart';
import '../../shell/pagination_bar.dart';
import '../../shell/text_prompt_dialog.dart';
import 'order_detail_view.dart';
import 'order_incidents_panel.dart';
import 'order_vocabulary.dart';
import '../../../ui/admin_tokens.dart';

typedef PageFrameBuilder = Widget Function({
  required String title,
  required String subtitle,
  required List<Widget> actions,
  required Widget child,
});

/// Gestion des commandes EXPRESS : recherche, filtres serveur (statut
/// opérationnel, période, moyen de paiement, livreur), tri, pagination, fiche
/// détaillée et export. Toutes les données viennent de l'API ; la liste se met
/// à jour avec la synchronisation en direct de l'administration.
class OrdersWorkspace extends StatefulWidget {
  const OrdersWorkspace({
    required this.api,
    required this.frame,
    this.initialSearch,
    this.initialBlocked = false,
    this.download = downloadReport,
    super.key,
  });
  final AdminApiClient api;
  final PageFrameBuilder frame;
  final String? initialSearch;

  /// Ouverte depuis « Commandes bloquées » : filtre « Bloquées » déjà actif.
  final bool initialBlocked;
  final void Function(String filename, String mimeType, Uint8List bytes)
  download;

  @override
  State<OrdersWorkspace> createState() => _OrdersWorkspaceState();
}

enum _Period { all, today, week, month, custom }

class _OrdersWorkspaceState extends State<OrdersWorkspace> {
  late final AdminOrdersController controller;
  late final TextEditingController search;
  List<Map<String, dynamic>> drivers = const [];
  _Period period = _Period.all;

  /// Vue du serveur hors statut : '' (aucune), 'problems' ou 'blocked'.
  String view = '';
  bool exporting = false;
  String? exportNotice;
  KitchenRealtime? realtime;
  Timer? realtimeDebounce;

  @override
  void initState() {
    super.initState();
    search = TextEditingController(text: widget.initialSearch ?? '');
    controller = AdminOrdersController(widget.api);
    if (widget.initialBlocked) {
      view = 'blocked';
      controller.query.reset(filter: view);
    }
    controller.load(search: widget.initialSearch);
    _loadDrivers();
    // Salle équipe : chaque changement de commande de la cuisine relance la liste
    // (regroupé sur 1,5 s). Le polling de 60 s de l'administration reste le filet de sécurité.
    realtime = KitchenRealtime(
      widget.api,
      subscribeEvent: 'subscribe.staff',
      changeEvent: 'orders.changed',
      permission: 'orders.read',
      onChanged: () {
        realtimeDebounce?.cancel();
        realtimeDebounce = Timer(const Duration(milliseconds: 1500), () {
          if (mounted && !controller.loading) controller.load();
        });
      },
      onConnection: (_) {},
    )..sync();
  }

  Future<void> _loadDrivers() async {
    try {
      final list = await widget.api.fetchOrderDrivers();
      if (mounted) setState(() => drivers = list);
    } catch (_) {
      // Filtre livreur facultatif : la liste reste utilisable sans lui.
    }
  }

  @override
  void dispose() {
    realtimeDebounce?.cancel();
    realtime?.dispose();
    controller.dispose();
    search.dispose();
    super.dispose();
  }

  AdminOrderFilters get filters => controller.filters;

  void _setFilters(AdminOrderFilters next) => controller.filtersChanged(next);

  void _status(String status) {
    if (view.isNotEmpty) {
      view = '';
      controller.query.reset(filter: '');
    }
    setState(() {});
    _setFilters(filters.copyWith(operationalStatus: status));
  }

  void _view(String next) {
    setState(() => view = next);
    controller.query.reset(filter: next);
    _setFilters(filters.copyWith(operationalStatus: ''));
  }

  AdminOrderFilters _since(DateTime from) =>
      filters.copyWith(clearPeriod: true).copyWith(from: from);

  Future<void> _period(_Period value) async {
    final now = DateTime.now();
    final startOfDay = DateTime(now.year, now.month, now.day);
    switch (value) {
      case _Period.all:
        setState(() => period = value);
        return _setFilters(filters.copyWith(clearPeriod: true));
      // Périodes glissantes : pas de borne haute, sinon les commandes passées
      // après le clic n'apparaissent jamais aux rechargements suivants.
      case _Period.today:
        setState(() => period = value);
        return _setFilters(_since(startOfDay));
      case _Period.week:
        setState(() => period = value);
        return _setFilters(
          _since(startOfDay.subtract(const Duration(days: 6))),
        );
      case _Period.month:
        setState(() => period = value);
        return _setFilters(
          _since(startOfDay.subtract(const Duration(days: 29))),
        );
      case _Period.custom:
        final range = await showDateRangePicker(
          context: context,
          firstDate: DateTime(2025),
          lastDate: now,
          helpText: 'Période des commandes',
          saveText: 'Appliquer',
        );
        if (range == null || !mounted) return;
        setState(() => period = value);
        return _setFilters(
          filters.copyWith(
            from: range.start,
            to: DateTime(
              range.end.year,
              range.end.month,
              range.end.day,
              23,
              59,
              59,
            ),
          ),
        );
    }
  }

  void _reset() {
    search.clear();
    setState(() {
      period = _Period.all;
      view = '';
    });
    controller.query.reset(search: '', filter: '');
    _setFilters(const AdminOrderFilters());
  }

  Future<void> _export() async {
    // Le serveur n'exporte que par période et par cuisine : le dialogue le dit.
    final scope = widget.api.kitchenScope;
    final kitchenId = scope.selectedId;
    final from = filters.from, to = filters.to;
    String day(DateTime d) => formatDateTime(d).split(' ').first;
    final periodLabel = from == null
        ? 'des 30 derniers jours (aucune période choisie)'
        : to == null
        ? 'depuis le ${day(from)}'
        : 'du ${day(from)} au ${day(to)}';
    final kitchenLabel = kitchenId == null
        ? 'toutes les cuisines'
        : 'cuisine ${scope.kitchens.where((k) => k.id == kitchenId).map((k) => k.name).firstOrNull ?? 'sélectionnée'}';
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => TextPromptDialog(
        title: 'Exporter les commandes (CSV)',
        label: 'Motif de l’export (tracé dans le journal)',
        action: 'Exporter',
        detail:
            'Export des commandes $periodLabel, $kitchenLabel. '
            'Les filtres de statut, paiement, livreur et la recherche ne s’appliquent pas à l’export. '
            'Sans téléphone ni adresse des clients.',
      ),
    );
    if (reason == null || !mounted) return;
    setState(() {
      exporting = true;
      exportNotice = null;
    });
    try {
      final result = await widget.api.post(
        '/admin/reports/export',
        authenticated: true,
        body: {
          'dataset': 'orders',
          'format': 'csv',
          'reason': reason,
          'kitchenId': ?kitchenId,
          // Sans borne, le serveur applique ses défauts (30 jours, jusqu'à maintenant).
          if (from != null) 'from': from.toUtc().toIso8601String(),
          if (to != null) 'to': to.toUtc().toIso8601String(),
        },
      );
      widget.download(
        result['filename'] as String,
        result['mimeType'] as String,
        base64Decode(result['contentBase64'] as String),
      );
      exportNotice = 'Export prêt : ${result['rowCount']} lignes.';
    } catch (error) {
      exportNotice = error is AdminApiException
          ? error.message
          : 'Export impossible. Réessayez.';
    }
    if (mounted) setState(() => exporting = false);
  }

  void _open(AdminOrderRecord order) => showOrderDetail(
    context,
    api: widget.api,
    orderId: order.id,
    onChanged: controller.load,
  );

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) => widget.frame(
      title: 'Commandes',
      subtitle: controller.loading && controller.items.isEmpty
          ? 'Chargement des commandes…'
          : '${controller.total} commande${controller.total > 1 ? 's' : ''} · données serveur',
      actions: [
        OutlinedButton.icon(
          onPressed: controller.loading ? null : () => controller.load(),
          icon: const Icon(Icons.refresh, size: 18),
          label: const Text('Actualiser'),
        ),
        OutlinedButton.icon(
          key: const Key('open-incidents'),
          onPressed: () => showIncidentsBoard(
            context,
            api: widget.api,
            onChanged: controller.load,
          ),
          icon: const Icon(Icons.report_problem_outlined, size: 18),
          label: const Text('Incidents'),
        ),
        if (widget.api.allows('reports.export'))
          OutlinedButton.icon(
            onPressed: exporting ? null : _export,
            icon: const Icon(Icons.download_outlined, size: 18),
            label: Text(exporting ? 'Export…' : 'Exporter'),
          ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: search,
            onChanged: controller.searchChanged,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: 'Numéro complet, nom ou téléphone du client, zone…',
              suffixIcon: search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Effacer la recherche',
                      onPressed: () {
                        search.clear();
                        controller.searchChanged('');
                      },
                      icon: const Icon(Icons.close),
                    ),
            ),
          ),
          const SizedBox(height: 12),
          _statusChips(),
          const SizedBox(height: 10),
          // Sur téléphone, les 4 listes déroulantes repoussaient la première
          // commande sous la ligne de flottaison : elles passent dans une feuille.
          if (MediaQuery.sizeOf(context).width < 600)
            _filtersButton(context)
          else
            _filterBar(),
          if (exportNotice != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(exportNotice!),
            ),
          const SizedBox(height: 12),
          _list(context),
          AdminPaginationBar(
            query: controller.query,
            shown: controller.items.length,
            loading: controller.loading,
            error: controller.error,
            onPage: controller.goToPage,
          ),
        ],
      ),
    ),
  );

  Widget _statusChips() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        _chip('Toutes', filters.operationalStatus.isEmpty && view.isEmpty, () {
          _status('');
        }),
        for (final status in operationalStatusOrder)
          _chip(
            operationalStyle(status).label,
            filters.operationalStatus == status,
            () => _status(status),
          ),
        _chip('Problèmes', view == 'problems', () => _view('problems')),
        _chip('Bloquées', view == 'blocked', () => _view('blocked')),
      ],
    ),
  );

  Widget _chip(String label, bool selected, VoidCallback onTap) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: controller.loading && controller.items.isEmpty
          ? null
          : (_) => onTap(),
    ),
  );

  Widget _filterBar() => Wrap(
    spacing: 10,
    runSpacing: 10,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      _dropdown<_Period>(
        label: 'Période',
        value: period,
        items: const {
          _Period.all: 'Toutes les dates',
          _Period.today: 'Aujourd’hui',
          _Period.week: '7 derniers jours',
          _Period.month: '30 derniers jours',
          _Period.custom: 'Période personnalisée…',
        },
        onChanged: _period,
      ),
      _dropdown<String>(
        label: 'Paiement',
        value: filters.paymentMethod,
        items: {'': 'Tous les moyens', ...paymentMethodLabels},
        onChanged: (v) => _setFilters(filters.copyWith(paymentMethod: v)),
      ),
      if (drivers.isNotEmpty)
        _dropdown<String>(
          label: 'Livreur',
          value: filters.driverId,
          items: {
            '': 'Tous les livreurs',
            for (final d in drivers)
              if (d['id'] is String)
                d['id'] as String: '${d['name'] ?? 'Livreur'}',
          },
          onChanged: (v) => _setFilters(filters.copyWith(driverId: v)),
        ),
      _dropdown<String>(
        label: 'Tri',
        value: filters.sort,
        items: sortLabels,
        onChanged: (v) => _setFilters(filters.copyWith(sort: v)),
      ),
      if (filters.active || view.isNotEmpty || search.text.isNotEmpty)
        TextButton.icon(
          onPressed: _reset,
          icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
          label: const Text('Réinitialiser'),
        ),
      if (period == _Period.custom && filters.from != null)
        Text(
          'Du ${formatDateTime(filters.from).split(' ').first} au ${formatDateTime(filters.to).split(' ').first}',
          style: const TextStyle(color: AdminColors.muted),
        ),
    ],
  );

  Widget _filtersButton(BuildContext context) {
    final count = [
      period != _Period.all,
      filters.paymentMethod.isNotEmpty,
      filters.driverId.isNotEmpty,
      filters.sort != sortLabels.keys.first,
    ].where((on) => on).length;
    return Align(
      alignment: Alignment.centerLeft,
      child: OutlinedButton.icon(
        key: const Key('orders-filters'),
        onPressed: () => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          showDragHandle: true,
          builder: (sheet) => AnimatedBuilder(
            animation: controller,
            builder: (sheet, _) => SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Filtres',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _filterBar(),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () => Navigator.pop(sheet),
                      child: Text(
                        'Voir ${controller.total} commande${controller.total > 1 ? 's' : ''}',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        icon: const Icon(Icons.tune, size: 18),
        label: Text(count == 0 ? 'Filtres' : 'Filtres ($count)'),
      ),
    );
  }

  Widget _dropdown<T>({
    required String label,
    required T value,
    required Map<T, String> items,
    required ValueChanged<T> onChanged,
  }) => SizedBox(
    width: 220,
    child: DropdownButtonFormField<T>(
      initialValue: items.containsKey(value) ? value : items.keys.first,
      isExpanded: true,
      decoration: InputDecoration(labelText: label, isDense: true),
      items: [
        for (final entry in items.entries)
          DropdownMenuItem(
            value: entry.key,
            child: Text(entry.value, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    ),
  );

  Widget _list(BuildContext context) {
    if (controller.loading && controller.items.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(40),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (controller.error != null && controller.items.isEmpty) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const Icon(Icons.wifi_off_rounded, color: AdminColors.error),
              const SizedBox(height: 8),
              const Text(
                'Commandes indisponibles',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(controller.error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: controller.load,
                icon: const Icon(Icons.refresh),
                label: const Text('Réessayer'),
              ),
            ],
          ),
        ),
      );
    }
    if (controller.items.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(28),
          child: Column(
            children: [
              Icon(
                Icons.search_off_rounded,
                size: 30,
                color: AdminColors.subtle,
              ),
              SizedBox(height: 8),
              Text(
                'Aucune commande dans ce périmètre ou pour ces filtres',
                textAlign: TextAlign.center,
                style: TextStyle(color: AdminColors.muted),
              ),
            ],
          ),
        ),
      );
    }
    final compact = MediaQuery.sizeOf(context).width < 900;
    return Card(
      child: Column(
        children: [
          if (!compact) const _HeaderRow(),
          for (final order in controller.items)
            _OrderLine(
              order: order,
              compact: compact,
              // Only the all-kitchens view needs it: one kitchen is already chosen otherwise.
              kitchenName: widget.api.kitchenScope.selectedId == null
                  ? widget.api.kitchenScope.nameOf(order.kitchenId)
                  : null,
              onTap: () => _open(order),
            ),
          if (controller.error != null)
            Padding(
              padding: const EdgeInsets.all(10),
              child: Text(
                controller.error!,
                style: const TextStyle(color: AdminColors.error),
              ),
            ),
        ],
      ),
    );
  }
}

const _headerStyle = TextStyle(
  color: AdminColors.muted,
  fontSize: 12,
  fontWeight: FontWeight.w700,
);

class _HeaderRow extends StatelessWidget {
  const _HeaderRow();
  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.fromLTRB(16, 12, 16, 8),
    child: Row(
      children: [
        SizedBox(width: 110, child: Text('Commande', style: _headerStyle)),
        Expanded(flex: 3, child: Text('Client', style: _headerStyle)),
        Expanded(flex: 4, child: Text('Articles', style: _headerStyle)),
        SizedBox(width: 110, child: Text('Total', style: _headerStyle)),
        Expanded(flex: 3, child: Text('Paiement', style: _headerStyle)),
        Expanded(flex: 2, child: Text('Livreur', style: _headerStyle)),
        SizedBox(width: 170, child: Text('Statut', style: _headerStyle)),
      ],
    ),
  );
}

class _OrderLine extends StatelessWidget {
  const _OrderLine({
    required this.order,
    required this.compact,
    required this.onTap,
    this.kitchenName,
  });
  final AdminOrderRecord order;
  final String? kitchenName;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const muted = TextStyle(color: AdminColors.muted, fontSize: 12);
    final payment = Text(
      '${paymentMethodLabel(order.paymentMethod, channel: order.paymentChannel, sandbox: order.isSandbox)}\n'
      '${paymentStatusLabel(order.paymentStatus, method: order.paymentMethod)}',
      style: TextStyle(
        fontSize: 12,
        color: paymentStatusColor(order.paymentStatus),
      ),
    );
    final idBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          shortOrderId(order.id),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        Text(formatDateTime(order.createdAt), style: muted),
        if (order.openIncidents > 0 || order.delays.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Wrap(
              spacing: 6,
              children: [
                if (order.openIncidents > 0)
                  Tooltip(
                    message: '${order.openIncidents} incident(s) à traiter',
                    child: Semantics(
                      label: '${order.openIncidents} incident(s) à traiter',
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.report_problem_outlined,
                            size: 14,
                            color: AdminColors.error,
                          ),
                          Text(
                            ' ${order.openIncidents}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: AdminColors.error,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (order.delays.isNotEmpty)
                  Tooltip(
                    message: order.delays
                        .map((d) => delayLabels[d] ?? d)
                        .join(', '),
                    child: Semantics(
                      label: order.delays
                          .map((d) => delayLabels[d] ?? d)
                          .join(', '),
                      child: const Icon(
                        Icons.schedule,
                        size: 14,
                        color: AdminColors.warning,
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
    final client = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          order.customer,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        Text(
          [
            order.customerPhone,
            order.zone,
            kitchenShortName(kitchenName ?? ''),
          ].where((v) => v.isNotEmpty).join(' · '),
          style: muted,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
    final items = Text(
      order.items +
          (order.instructions.isEmpty ? '' : '\n« ${order.instructions} »'),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontSize: 13),
    );
    final total = Text(
      formatXof(order.total),
      style: const TextStyle(fontWeight: FontWeight.w800),
    );
    final driver = Text(
      order.driverName ?? '—',
      style: order.driverName == null ? muted : const TextStyle(fontSize: 13),
    );
    return InkWell(
      onTap: onTap,
      child: Container(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: Color(0xFFEAECF0))),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: compact
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: idBlock),
                      OperationalStatusBadge(status: order.operationalStatus),
                    ],
                  ),
                  const SizedBox(height: 6),
                  client,
                  const SizedBox(height: 4),
                  items,
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      total,
                      const SizedBox(width: 10),
                      Expanded(child: payment),
                      if (order.driverName != null) driver,
                    ],
                  ),
                ],
              )
            : Row(
                children: [
                  SizedBox(width: 110, child: idBlock),
                  Expanded(flex: 3, child: client),
                  Expanded(flex: 4, child: items),
                  SizedBox(width: 110, child: total),
                  Expanded(flex: 3, child: payment),
                  Expanded(flex: 2, child: driver),
                  SizedBox(
                    width: 170,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: OperationalStatusBadge(
                        status: order.operationalStatus,
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
