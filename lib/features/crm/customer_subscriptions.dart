import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../core/money.dart';
import '../kitchens/kitchen_widgets.dart';
import '../shell/operation_actions.dart';
import '../shell/operation_form.dart';
import 'customer_detail.dart' show crmDate;

const _statusLabels = {
  'PENDING_PAYMENT': 'Paiement en attente',
  'ACTIVE': 'Actif',
  'PAUSED': 'En pause',
  'ENDED': 'Terminé, renouvelable',
  'EXPIRED': 'Terminé',
  'CANCELED': 'Annulé',
};

/// Abonnement repas du client : compteurs et périodes payées. Une lecture en échec ne masque pas le dossier.
class CustomerSubscriptions extends StatefulWidget {
  const CustomerSubscriptions({
    super.key,
    required this.api,
    required this.userId,
  });
  final AdminApiClient api;
  final String userId;
  @override
  State<CustomerSubscriptions> createState() => _CustomerSubscriptionsState();
}

class _CustomerSubscriptionsState extends State<CustomerSubscriptions> {
  List<Map<String, dynamic>>? items;
  String? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() => error = null);
    try {
      final data = kitchenObject(
        await widget.api.get(
          '/admin/subscriptions?userId=${widget.userId}',
          authenticated: true,
        ),
      );
      if (mounted) setState(() => items = kitchenRows(data['items']));
    } catch (e) {
      if (mounted) setState(() => error = kitchenError(e));
    }
  }

  Future<void> refund(Map<String, dynamic> period) async {
    final done = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => OperationDialog(
        api: widget.api,
        action: OperationAction(
          'Rembourser « ${period['name']} »',
          '/admin/subscriptions/${period['id']}/refund',
          'finance.refund',
          [
            OperationInput(
              'amount',
              'Montant en XOF',
              type: 'int',
              minimum: 1,
              maximum: period['refundable'] as int,
              helperText:
                  'Au plus ${formatXof(period['refundable'] as int)}. '
                  'Les repas restants sont retirés, quel que soit le montant.',
            ),
            reasonInput,
          ],
          recoverable: true,
        ),
        record: const {},
      ),
    );
    if (done == true && mounted) await load();
  }

  static String _count(num n, String one) => '$n $one${n > 1 ? 's' : ''}';

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Abonnement repas',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        if (error != null) ...[
          kitchenErrorText(error),
          TextButton(onPressed: load, child: const Text('Réessayer')),
        ] else if (items == null)
          const LinearProgressIndicator()
        else if (items!.isEmpty)
          const Text('Aucun abonnement.'),
        for (final item in items ?? <Map<String, dynamic>>[]) ..._item(item),
      ],
    ),
  );

  List<Widget> _item(Map<String, dynamic> item) {
    final shown = (item['current'] ?? item['last'] ?? item['request']) as Map?;
    final meals = item['meals'] as Map;
    return [
      const SizedBox(height: 8),
      Text(
        '${shown?['terms']?['name'] ?? 'Ancienne demande'} · ${_statusLabels[item['status']] ?? item['status']}'
        '${item['cancelAtEnd'] == true ? ' · résilié, utilisable jusqu’à la fin' : ''}',
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      if (shown?['endsAt'] != null)
        Text(
          // La fin est à minuit : le dernier jour utilisable est la veille.
          'Du ${crmDate(shown!['startsAt'])} au ${crmDate(DateTime.parse('${shown['endsAt']}').subtract(const Duration(milliseconds: 1)))}',
        ),
      if (shown?['endsAt'] != null)
        Text(
          'Repas : ${_count(meals['available'], 'disponible')} (dont ${_count(meals['carried'], 'reporté')}), '
          '${_count(meals['reserved'], 'réservé')}, ${_count(meals['consumed'], 'consommé')}, ${_count(meals['returned'], 'rendu')}',
        ),
      for (final grace in item['grace'] as List)
        Text(
          '${grace['meals']} repas rendu(s) après la fin, utilisable(s) jusqu’au ${crmDate(grace['until'])}',
        ),
      for (final period in kitchenRows(item['periods'])) ...[
        const SizedBox(height: 8),
        Text(
          '${period['name']} · ${formatXof(period['price'] as int)} · payée le ${crmDate(period['paidAt'])}'
          '${(period['refunded'] as int) > 0 ? ' · ${formatXof(period['refunded'] as int)} remboursés' : ''}',
        ),
        if ((period['refundable'] as int) > 0 &&
            widget.api.allows('finance.refund'))
          TextButton(
            onPressed: () => refund(period),
            child: const Text('Rembourser la période'),
          ),
      ],
    ];
  }
}
