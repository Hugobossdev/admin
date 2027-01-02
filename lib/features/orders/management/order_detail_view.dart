import 'package:flutter/material.dart';

import '../../../core/admin_api.dart';
import '../../../core/admin_navigation.dart';
import '../../../core/money.dart';
import '../../../core/print_html.dart';
import '../../dispatch/dispatch_detail.dart';
import '../../production/ticket_detail.dart';
import '../preparation_details.dart';
import '../record_history.dart';
import 'order_dialogs.dart';
import 'order_eta_panel.dart';
import 'order_incidents_panel.dart';
import '../../production/kitchen_ticket.dart';
import 'order_messages_panel.dart';
import 'order_receipt.dart';
import 'order_vocabulary.dart';
import '../../../ui/admin_tokens.dart';

/// Fiche détaillée d'une commande : client, articles, finances, livraison,
/// chronologie. Les boutons d'action viennent de la liste `actions` calculée
/// par le serveur ; chaque endpoint revérifie de toute façon les droits et l'état.
class OrderDetailView extends StatefulWidget {
  const OrderDetailView({
    required this.api,
    required this.orderId,
    this.onChanged,
    super.key,
  });
  final AdminApiClient api;
  final String orderId;
  final VoidCallback? onChanged;

  @override
  State<OrderDetailView> createState() => _OrderDetailViewState();
}

class _OrderDetailViewState extends State<OrderDetailView> {
  AdminOrderDetail? detail;
  String? loadError;
  String? actionError;
  String? notice;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => loadError = null);
    try {
      final next = await widget.api.fetchOrderDetail(widget.orderId);
      if (mounted) setState(() => detail = next);
    } catch (error) {
      if (mounted) {
        setState(
          () => loadError = error is AdminApiException
              ? error.message
              : 'Fiche commande indisponible. Vérifiez la connexion.',
        );
      }
    }
  }

  Future<void> _run(String success, Future<dynamic> Function() call) async {
    setState(() {
      busy = true;
      actionError = null;
      notice = null;
    });
    try {
      await call();
      notice = success;
      widget.onChanged?.call();
    } catch (error) {
      actionError = error is AdminApiException
          ? error.message
          : 'Action impossible. Vérifiez la connexion puis réessayez.';
    }
    await _load();
    if (mounted) setState(() => busy = false);
  }

  String get _label => shortOrderId(widget.orderId);

  Future<void> _accept() async {
    final note = await showAcceptOrderDialog(context, 'La commande $_label');
    if (note == null || !mounted) return;
    await _run(
      'Commande confirmée et transmise à la cuisine.',
      () => widget.api.acceptOrder(
        widget.orderId,
        expectedVersion: detail?.order.version,
        note: note,
      ),
    );
  }

  Future<void> _reject() async {
    final draft = await showOrderReasonDialog(
      context,
      title: 'Refuser la commande',
      confirmLabel: 'Refuser la commande',
      explanation:
          'La commande sera annulée, le client informé et le paiement '
          'éventuel remboursé.',
    );
    if (draft == null || !mounted) return;
    await _run(
      'Commande refusée.',
      () => widget.api.rejectOrder(
        widget.orderId,
        reasonCode: draft.code,
        reason: draft.text,
      ),
    );
  }

  Future<void> _cancel(AdminOrderDetail d) async {
    final paid =
        ['SUCCEEDED', 'PARTIALLY_REFUNDED'].contains(d.order.paymentStatus) &&
        (d.refundableAmount ?? 0) > 0;
    final meals = d.includedMeals;
    final count = meals == null
        ? 0
        : (meals['quantity'] as int) - (meals['returned'] as int);
    final canKeep = count > 0 && meals!['canKeep'] == true;
    final draft = await showOrderReasonDialog(
      context,
      title: 'Annuler la commande',
      confirmLabel: 'Annuler la commande',
      explanation: [
        'Cette action est définitive et sera tracée dans l’historique.',
        if (['PREPARING', 'READY'].contains(d.order.productionStatus)) 'La préparation a commencé : le stock consommé sera enregistré en perte.',
        if (count > 0 && !canKeep) 'Les repas inclus seront rendus au client.',
        if (d.driver != null)
          'Le livreur affecté sera libéré ou devra rapporter la commande.',
      ].join('\n'),
      // Seul un profil finance peut réduire le remboursement.
      refundableAmount: paid && widget.api.allows('finance.refund')
          ? d.refundableAmount
          : null,
      includedMeals: canKeep ? count : 0,
      returnMealsByDefault: meals?['returnByDefault'] != false,
    );
    if (draft == null || !mounted) return;
    await _run(
      'Commande annulée.',
      () => widget.api.cancelOrder(
        widget.orderId,
        draft.text,
        reasonCode: draft.code,
        refundAmount: draft.refundAmount,
        returnMeals: draft.returnMeals,
      ),
    );
  }

  Future<void> _refund(AdminOrderDetail d) async {
    final draft = await showRefundDialog(context, d.refundableAmount ?? 0);
    if (draft == null || !mounted) return;
    await _run(
      'Remboursement demandé.',
      () => widget.api.refundOrder(
        widget.orderId,
        amount: draft.amount,
        reason: draft.reason,
      ),
    );
  }

  Future<void> _production(AdminOrderDetail d, bool start) async {
    final ticket = d.ticket;
    final id = ticket?['id'];
    if (id is! String) return;
    final version = ticket?['version'] is int
        ? ticket!['version'] as int
        : null;
    await _run(
      start ? 'Préparation démarrée.' : 'Commande marquée prête.',
      () => start
          ? widget.api.startKdsTicket(id, expectedVersion: version)
          : widget.api.completeKdsTicket(id, expectedVersion: version),
    );
  }

  Future<void> _openTicket(String ticketId) async {
    await showDialog<void>(
      context: context,
      builder: (_) => KdsTicketDetail(api: widget.api, ticketId: ticketId),
    );
    widget.onChanged?.call();
    if (mounted) await _load();
  }

  void _openDispatch(AdminOrderDetail d) {
    final id = d.deliveryId;
    if (id == null) return;
    showDialog<void>(
      context: context,
      builder: (_) => DispatchDetail(api: widget.api, id: id),
    ).then((_) {
      widget.onChanged?.call();
      _load();
    });
  }

  Future<void> _returnReceived(AdminOrderDetail d) async {
    final redeliver = d.order.status != 'CANCELED';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Colis revenu en cuisine'),
        content: Text(
          redeliver
              ? 'Confirmez que le colis est de retour. La commande redevient « prête » '
                    'et pourra être confiée à un nouveau livreur.'
              : 'Confirmez que le colis de cette commande annulée est de retour en cuisine.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            key: const Key('return-received-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirmer le retour'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(
      redeliver
          ? 'Retour enregistré : la commande peut être réaffectée.'
          : 'Retour enregistré.',
      () => widget.api.returnReceived(widget.orderId),
    );
  }

  Future<void> _resetProof() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Réinitialiser le code de remise'),
        content: const Text(
          'Remet à zéro les essais du livreur. Le code actuel du client '
          'reste valable ; le client peut aussi en demander un nouveau.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            key: const Key('reset-proof-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Réinitialiser'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(
      'Essais du code de remise remis à zéro.',
      () => widget.api.resetDeliveryProof(widget.orderId),
    );
  }

  void _print(String html) {
    final printed = printHtml(html);
    if (!printed) {
      setState(
        () => actionError =
            'Impression disponible uniquement dans le navigateur.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = detail;
    if (d == null) {
      return Padding(
        padding: const EdgeInsets.all(32),
        child: loadError == null
            ? const Center(child: CircularProgressIndicator())
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(loadError!, textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _load,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Réessayer'),
                  ),
                ],
              ),
      );
    }
    final wide = MediaQuery.sizeOf(context).width >= 980;
    final left = [_clientSection(d), _itemsSection(d)];
    final right = [_financeSection(d), _deliverySection(d)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(d),
        const SizedBox(height: 12),
        _progress(d),
        if (notice != null || actionError != null) ...[
          const SizedBox(height: 10),
          _message(actionError ?? notice!, actionError != null),
        ],
        if (loadError != null) ...[
          const SizedBox(height: 10),
          _message(loadError!, true),
        ],
        if (d.delays.isNotEmpty &&
            ![
              'delivered',
              'cancelled',
            ].contains(d.order.operationalStatus)) ...[
          const SizedBox(height: 10),
          _delays(d),
        ],
        const SizedBox(height: 12),
        _actionBar(d),
        const SizedBox(height: 16),
        if (d.incidents.isNotEmpty || widget.api.allows('orders.incidents'))
          OrderIncidentsPanel(
            api: widget.api,
            orderId: widget.orderId,
            incidents: d.incidents,
            busy: busy,
            run: _run,
          ),
        if (widget.api.allows('orders.incidents'))
          _section('Conversation client-livreur', Icons.forum_outlined, [
            OrderMessagesPanel(
              key: ValueKey(widget.orderId),
              api: widget.api,
              orderId: widget.orderId,
            ),
          ]),
        if (wide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Column(children: left)),
              const SizedBox(width: 16),
              Expanded(child: Column(children: right)),
            ],
          )
        else ...[
          ...left,
          ...right,
        ],
        _timelineSection(d),
      ],
    );
  }

  Widget _message(String text, bool error) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: (error ? AdminColors.error : AdminColors.success).withValues(
        alpha: .08,
      ),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      children: [
        Icon(
          error ? Icons.error_outline : Icons.check_circle_outline,
          color: error ? AdminColors.error : AdminColors.success,
          size: 18,
        ),
        const SizedBox(width: 8),
        Expanded(child: Text(text)),
      ],
    ),
  );

  Widget _delays(AdminOrderDetail d) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AdminColors.warning.withValues(alpha: .12),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.schedule, color: AdminColors.warning, size: 18),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            d.delays
                .map(
                  (delay) =>
                      '${delayText(delay)}'
                      ' (signalé à ${formatTime(DateTime.tryParse(_string(delay['at'])))})',
                )
                .join('\n'),
          ),
        ),
      ],
    ),
  );

  Widget _header(AdminOrderDetail d) => Wrap(
    spacing: 12,
    runSpacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      SelectableText(
        'Commande ${shortOrderId(d.order.id)}',
        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
      ),
      OperationalStatusBadge(status: d.order.operationalStatus),
      Text(
        'Passée le ${formatDateTime(d.order.createdAt)}',
        style: const TextStyle(color: AdminColors.muted),
      ),
      ?_kitchenLabel(d),
      ?_manageInKitchen(d),
    ],
  );

  Widget? _kitchenLabel(AdminOrderDetail d) {
    final name = widget.api.kitchenScope.nameOf(d.order.kitchenId);
    if (name == null) return null;
    return Text(name, style: const TextStyle(color: AdminColors.muted));
  }

  /// All-kitchens view is read-only: offer to switch to this order's kitchen.
  Widget? _manageInKitchen(AdminOrderDetail d) {
    final scope = widget.api.kitchenScope;
    final kitchenId = d.order.kitchenId;
    if (scope.selectedId != null ||
        kitchenId == null ||
        !scope.kitchens.any((k) => k.id == kitchenId)) {
      return null;
    }
    return TextButton.icon(
      icon: const Icon(Icons.storefront_outlined, size: 18),
      label: Text('Gérer dans ${scope.nameOf(kitchenId)}'),
      onPressed: () {
        final navigation = AdminNavigationScope.read(context);
        final navigator = Navigator.of(context);
        final shell = navigator.context;
        navigator.pop();
        if (navigation == null) {
          scope.select(kitchenId);
          return;
        }
        // The route selects the kitchen, then reopens this order there.
        Router.navigate(
          shell,
          () => navigation.go(
            AdminLocation(page: 1, id: d.order.id, kitchen: kitchenId),
          ),
        );
      },
    );
  }

  Widget _progress(AdminOrderDetail d) {
    final status = d.order.operationalStatus;
    if (status == 'cancelled' || status == 'delivery_failed') {
      final style = operationalStyle(status);
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: style.color.withValues(alpha: .08),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Icon(style.icon, color: style.color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                status == 'cancelled'
                    ? 'Commande annulée — le motif figure dans la chronologie.'
                    : 'Livraison en échec — voir la mission et les incidents.',
              ),
            ),
          ],
        ),
      );
    }
    final current = progressSteps.indexWhere((step) => step.$1 == status);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < progressSteps.length; i++) ...[
            if (i > 0)
              Container(
                width: 18,
                height: 2,
                color: i <= current
                    ? AdminColors.success
                    : AdminColors.hairline,
              ),
            Semantics(
              label:
                  '${progressSteps[i].$2}${i < current
                      ? ' : franchie'
                      : i == current
                      ? ' : étape actuelle'
                      : ''}',
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: i == current
                      ? AdminColors.brand
                      : i < current
                      ? AdminColors.success.withValues(alpha: .1)
                      : const Color(0xFFF2F4F7),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  progressSteps[i].$2,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: i == current
                        ? Colors.white
                        : i < current
                        ? AdminColors.success
                        : AdminColors.muted,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _actionBar(AdminOrderDetail d) {
    final buttons = <Widget>[];
    final canMutate = widget.api.kitchenScope.canMutate;
    void add(String action, Widget Function(bool enabled) build) {
      final state = d.action(action);
      if (state == null || !state.allowed || !canMutate) return;
      buttons.add(build(!busy));
    }

    add(
      'accept',
      (on) => FilledButton.icon(
        onPressed: on ? _accept : null,
        icon: const Icon(Icons.check),
        label: const Text('Confirmer'),
      ),
    );
    add(
      'reject',
      (on) => OutlinedButton.icon(
        onPressed: on ? _reject : null,
        icon: const Icon(Icons.close),
        label: const Text('Refuser'),
      ),
    );
    add(
      'start_preparation',
      (on) => FilledButton.tonalIcon(
        onPressed: on ? () => _production(d, true) : null,
        icon: const Icon(Icons.soup_kitchen_outlined),
        label: const Text('Démarrer la préparation'),
      ),
    );
    add(
      'mark_ready',
      (on) => FilledButton.tonalIcon(
        onPressed: on ? () => _production(d, false) : null,
        icon: const Icon(Icons.inventory_2_outlined),
        label: const Text('Marquer prête'),
      ),
    );
    // Prête seulement après le suivi cuisine : on mène au ticket au lieu d'un bouton refusé.
    final ready = d.action('mark_ready');
    final ticketId = d.ticket?['id'];
    if (d.order.productionStatus == 'PREPARING' &&
        ready != null &&
        !ready.allowed &&
        ticketId is String) {
      buttons.add(
        Tooltip(
          message: ready.reason ?? '',
          child: FilledButton.tonalIcon(
            key: const Key('order-open-kds-ticket'),
            onPressed: busy ? null : () => _openTicket(ticketId),
            icon: const Icon(Icons.soup_kitchen_outlined),
            label: const Text('Suivi cuisine'),
          ),
        ),
      );
    }
    for (final dispatch in [
      'assign_driver',
      'reassign_driver',
      'fail_delivery',
    ]) {
      add(
        dispatch,
        (on) => OutlinedButton.icon(
          onPressed: on && d.deliveryId != null ? () => _openDispatch(d) : null,
          icon: const Icon(Icons.delivery_dining_outlined),
          label: Text(switch (dispatch) {
            'assign_driver' => 'Affecter un livreur',
            'reassign_driver' => 'Réaffecter',
            _ => 'Déclarer un échec',
          }),
        ),
      );
    }
    add(
      'return_received',
      (on) => FilledButton.tonalIcon(
        key: const Key('order-return-received'),
        onPressed: on ? () => _returnReceived(d) : null,
        icon: const Icon(Icons.assignment_return_outlined),
        label: const Text('Colis revenu en cuisine'),
      ),
    );
    add(
      'reset_proof',
      (on) => OutlinedButton.icon(
        key: const Key('order-reset-proof'),
        onPressed: on ? _resetProof : null,
        icon: const Icon(Icons.lock_reset_outlined),
        label: const Text('Réinitialiser le code de remise'),
      ),
    );
    add(
      'refund',
      (on) => OutlinedButton.icon(
        onPressed: on ? () => _refund(d) : null,
        icon: const Icon(Icons.undo),
        label: Text('Rembourser · ${formatXof(d.refundableAmount ?? 0)}'),
      ),
    );
    add(
      'cancel',
      (on) => TextButton.icon(
        style: TextButton.styleFrom(foregroundColor: AdminColors.error),
        onPressed: on ? () => _cancel(d) : null,
        icon: const Icon(Icons.block),
        label: const Text('Annuler la commande'),
      ),
    );
    buttons.add(
      OutlinedButton.icon(
        onPressed: busy ? null : () => _print(orderReceiptHtml(d)),
        icon: const Icon(Icons.print_outlined),
        label: const Text('Imprimer le reçu'),
      ),
    );
    buttons.add(
      OutlinedButton.icon(
        onPressed: busy ? null : () => _print(orderKitchenTicketHtml(d)),
        icon: const Icon(Icons.receipt_long_outlined),
        label: const Text('Imprimer le ticket'),
      ),
    );
    buttons.add(
      IconButton(
        tooltip: 'Actualiser la fiche',
        onPressed: busy ? null : _load,
        icon: const Icon(Icons.refresh),
      ),
    );
    final blockedCancel = d.action('cancel');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(spacing: 8, runSpacing: 8, children: buttons),
        if (!canMutate)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              'Vue globale : choisis la cuisine de cette commande pour agir.',
              style: TextStyle(color: AdminColors.muted, fontSize: 12),
            ),
          ),
        if (busy)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: LinearProgressIndicator(minHeight: 2),
          ),
        if (blockedCancel != null &&
            !blockedCancel.allowed &&
            blockedCancel.reason != null &&
            !['delivered', 'cancelled'].contains(d.order.operationalStatus))
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Annulation : ${blockedCancel.reason}',
              style: const TextStyle(color: AdminColors.muted, fontSize: 12),
            ),
          ),
      ],
    );
  }

  Widget _section(String title, IconData icon, List<Widget> children) => Card(
    margin: const EdgeInsets.only(bottom: 14),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: AdminColors.brand),
              const SizedBox(width: 8),
              Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    ),
  );

  Widget _field(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 150,
          child: Text(label, style: const TextStyle(color: AdminColors.muted)),
        ),
        Expanded(child: SelectableText(value.isEmpty ? '—' : value)),
      ],
    ),
  );

  Widget _amount(String label, int value, {bool strong = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontWeight: strong ? FontWeight.w800 : FontWeight.w400,
            ),
          ),
        ),
        Text(
          formatXof(value),
          style: TextStyle(
            fontWeight: strong ? FontWeight.w900 : FontWeight.w600,
          ),
        ),
      ],
    ),
  );

  String _addressLine(Map<String, dynamic> a) => [
    a['label'],
    a['line1'],
    a['district'],
    a['city'],
  ].whereType<String>().where((v) => v.trim().isNotEmpty).join(', ');

  Widget _clientSection(AdminOrderDetail d) => _section(
    'Client',
    Icons.person_outline,
    [
      _field('Nom', d.order.customer),
      _field('Téléphone', d.customerPhone),
      _field('Adresse', _addressLine(d.order.address)),
      if (_string(d.order.address['landmark']).isNotEmpty)
        _field('Repère', _string(d.order.address['landmark'])),
      _field(
        'Commandes',
        d.customerOrders <= 1
            ? 'Première commande'
            : '${d.customerOrders} commandes au total',
      ),
      if (d.recentOrders.isNotEmpty) ...[
        const SizedBox(height: 6),
        const Text(
          'Commandes précédentes',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        for (final o in d.recentOrders)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              children: [
                Text(shortOrderId(_string(o['id']))),
                const SizedBox(width: 8),
                Text(
                  formatDateTime(DateTime.tryParse(_string(o['createdAt']))),
                  style: const TextStyle(color: AdminColors.muted),
                ),
                const Spacer(),
                Text(formatXof(o['total'] is int ? o['total'] as int : 0)),
                const SizedBox(width: 8),
                OperationalStatusBadge(status: _string(o['operationalStatus'])),
              ],
            ),
          ),
      ],
    ],
  );

  Widget _itemsSection(AdminOrderDetail d) =>
      _section('Articles commandés', Icons.restaurant_menu, [
        PreparationDetails(
          items: d.order.orderedItems,
          instructions: d.order.instructions,
          showPrices: true,
        ),
        const SizedBox(height: 8),
        for (final item in d.order.orderedItems)
          if (item.lineTotal != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Expanded(child: Text('${item.quantity} × ${item.name}')),
                  if (item.unitPrice != null)
                    Text(
                      '${formatXof(item.unitPrice!)} / u · ',
                      style: const TextStyle(color: AdminColors.muted),
                    ),
                  Text(
                    formatXof(item.lineTotal!),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
      ]);

  Widget _financeSection(AdminOrderDetail d) {
    final paid = d.payments
        .where(
          (p) => [
            'SUCCEEDED',
            'PARTIALLY_REFUNDED',
            'REFUNDED',
          ].contains(p['status']),
        )
        .fold<int>(
          0,
          (s, p) => s + (p['amount'] is int ? p['amount'] as int : 0),
        );
    final refunded = d.refunds
        .where((r) => r['status'] == 'SUCCEEDED')
        .fold<int>(
          0,
          (s, r) => s + (r['amount'] is int ? r['amount'] as int : 0),
        );
    final balance = d.order.total - paid;
    final references = d.payments
        .map((p) => _string(p['providerReference']))
        .where((r) => !isTechnicalPaymentReference(r))
        .toSet();
    return _section('Paiement et montants', Icons.payments_outlined, [
      _amount('Sous-total', d.subtotal),
      if (d.discount > 0) _amount('Remise', -d.discount),
      if (d.coveredAmount > 0)
        _amount('Couvert par l’abonnement', -d.coveredAmount),
      _amount('Frais de livraison', d.deliveryFee),
      if (d.serviceFee > 0) _amount('Frais de service', d.serviceFee),
      _amount('Total à payer', d.order.total, strong: true),
      const Divider(height: 18),
      _amount('Montant payé', paid),
      if (refunded > 0) _amount('Remboursé', refunded),
      _amount('Solde restant', balance < 0 ? 0 : balance),
      const SizedBox(height: 8),
      if (d.automatic) const Text('Commande automatique'),
      _field(
        'Moyen',
        paymentMethodLabel(
          d.paymentMethod,
          channel: d.order.paymentChannel,
          sandbox: d.order.isSandbox,
        ),
      ),
      Row(
        children: [
          const SizedBox(
            width: 150,
            child: Text('Statut', style: TextStyle(color: AdminColors.muted)),
          ),
          Text(
            paymentStatusLabel(d.order.paymentStatus, method: d.paymentMethod),
            style: TextStyle(
              color: paymentStatusColor(d.order.paymentStatus),
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
      if (references.isNotEmpty) _field('Référence', references.join(', ')),
      if (d.refunds.isNotEmpty) ...[
        const SizedBox(height: 8),
        const Text(
          'Remboursements',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        for (final r in d.refunds)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '${formatXof(r['amount'] is int ? r['amount'] as int : 0)} · '
              '${_refundLabel(_string(r['status']))} · ${_string(r['reason'])}',
            ),
          ),
      ],
    ]);
  }

  String _refundLabel(String status) => switch (status) {
    'SUCCEEDED' => 'effectué',
    'PENDING' || 'PROCESSING' => 'en cours',
    'MANUAL_REQUIRED' => 'à confirmer manuellement',
    'FAILED' => 'échoué',
    'CANCELED' => 'annulé',
    _ => status,
  };

  Widget _deliverySection(AdminOrderDetail d) {
    final delivery = d.delivery;
    final driver = d.driver;
    final lat = d.order.address['lat'], lng = d.order.address['lng'];
    final ticket = d.ticket;
    final readyAt = DateTime.tryParse(_string(ticket?['estimatedReadyAt']));
    return _section('Livraison', Icons.local_shipping_outlined, [
      _field('Adresse', _addressLine(d.order.address)),
      if (lat is num && lng is num)
        _field(
          'Position GPS',
          '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)} (adresse du client)',
        ),
      // Les consignes du client (champ unique) figurent avec les articles.
      _field(
        'Livreur',
        driver == null
            ? 'Aucun livreur affecté'
            : [
                _string(driver['name']),
                _string(driver['vehicleType']),
                _string(driver['vehiclePlate']),
              ].where((v) => v.isNotEmpty).join(' · '),
      ),
      if (driver != null && _string(driver['phone']).isNotEmpty)
        _field('Contact livreur', _string(driver['phone'])),
      if (['CONFIRMED', 'FULFILLING'].contains(d.order.status))
        OrderEtaPanel(
          api: widget.api,
          orderId: widget.orderId,
          inDelivery: d.order.operationalStatus == 'in_delivery',
        )
      else
        _field(
          'Prête estimée',
          readyAt == null ? 'Non estimée par la cuisine' : formatTime(readyAt),
        ),
      _field(
        'Récupérée à',
        formatDateTime(DateTime.tryParse(_string(delivery?['pickedUpAt']))),
      ),
      _field(
        'Livrée à',
        formatDateTime(DateTime.tryParse(_string(delivery?['deliveredAt']))),
      ),
      if (d.deliveryId != null && widget.api.allows('dispatch.read'))
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => _openDispatch(d),
            icon: const Icon(Icons.map_outlined),
            label: const Text('Mission, suivi et incidents'),
          ),
        ),
    ]);
  }

  Widget _timelineSection(AdminOrderDetail d) {
    final events = [...d.events]
      ..sort(
        (a, b) => _string(a['createdAt']).compareTo(_string(b['createdAt'])),
      );
    return _section('Chronologie', Icons.timeline, [
      if (events.isEmpty)
        const Text(
          'Aucun événement enregistré.',
          style: TextStyle(color: AdminColors.muted),
        ),
      for (final event in events)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Icon(
                  Icons.circle,
                  size: 9,
                  color: timelineColor(_string(event['type'])),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 118,
                child: Text(
                  formatDateTime(
                    DateTime.tryParse(_string(event['createdAt'])),
                  ),
                  style: const TextStyle(
                    color: AdminColors.muted,
                    fontSize: 12,
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      timelineLabel(_string(event['type'])),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    if (_eventDetail(event).isNotEmpty)
                      Text(
                        _eventDetail(event),
                        style: const TextStyle(
                          color: AdminColors.muted,
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) => RecordHistory(api: widget.api, id: d.order.id),
          ),
          icon: const Icon(Icons.history),
          label: const Text('Historique complet et dossiers associés'),
        ),
      ),
    ]);
  }

  String _eventDetail(Map<String, dynamic> event) {
    final payload = event['payload'];
    if (payload is! Map) return '';
    final parts = <String>[];
    final code = payload['reasonCode'];
    if (code is String && cancelReasons[code] != null) {
      parts.add('Motif : ${cancelReasons[code]}');
    }
    if (payload['note'] is String) parts.add(payload['note'] as String);
    final amount = payload['refundedAmount'] ?? payload['amount'];
    if (amount is int && amount > 0) parts.add(formatXof(amount));
    if (payload['returnRequired'] == true) {
      parts.add('Retour de la commande demandé au livreur');
    }
    return parts.join(' · ');
  }
}

String _string(dynamic value) => value is String ? value : '';

/// Ouvre la fiche en grand panneau (plein écran sur mobile).
Future<void> showOrderDetail(
  BuildContext context, {
  required AdminApiClient api,
  required String orderId,
  VoidCallback? onChanged,
}) => showDialog<void>(
  context: context,
  builder: (_) =>
      OrderDetailDialog(api: api, orderId: orderId, onChanged: onChanged),
);

/// Fiche actionnable en panneau ; partagée par la liste et les liens `/orders/:id`.
class OrderDetailDialog extends StatelessWidget {
  const OrderDetailDialog({
    required this.api,
    required this.orderId,
    this.onChanged,
    super.key,
  });
  final AdminApiClient api;
  final String orderId;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) {
    final view = OrderDetailView(
      api: api,
      orderId: orderId,
      onChanged: onChanged,
    );
    final link = CopyAdminLink(location: AdminLocation(page: 1, id: orderId));
    if (MediaQuery.sizeOf(context).width < 720) {
      return Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(
            title: Text('Commande ${shortOrderId(orderId)}'),
            actions: [link],
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: view,
          ),
        ),
      );
    }
    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1100),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                link,
                IconButton(
                  tooltip: 'Fermer',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                child: view,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
