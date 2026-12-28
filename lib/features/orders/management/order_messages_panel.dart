import 'package:flutter/material.dart';

import '../../../core/admin_api.dart';
import '../../../ui/admin_tokens.dart';
import 'order_vocabulary.dart';

/// Échanges client-livreur d'une commande, en lecture seule. Rien n'est lu
/// avant le clic : chaque lecture est tracée par le serveur.
class OrderMessagesPanel extends StatefulWidget {
  const OrderMessagesPanel({
    required this.api,
    required this.orderId,
    super.key,
  });
  final AdminApiClient api;
  final String orderId;

  @override
  State<OrderMessagesPanel> createState() => _OrderMessagesPanelState();
}

class _OrderMessagesPanelState extends State<OrderMessagesPanel> {
  Map<String, dynamic>? conversation;
  bool busy = false;
  String? error;

  Future<void> _load() async {
    setState(() {
      busy = true;
      error = null;
    });
    Map<String, dynamic>? loaded;
    String? failure;
    try {
      final payload = await widget.api.get(
        '/admin/orders/${widget.orderId}/messages',
        authenticated: true,
      );
      if (payload is Map<String, dynamic>) {
        loaded = payload;
      } else {
        failure = 'réponse invalide.';
      }
    } catch (e) {
      failure = e is AdminApiException ? e.message : 'réessayez.';
    }
    if (!mounted) return;
    setState(() {
      busy = false;
      conversation = loaded ?? conversation;
      error = failure == null ? null : 'Lecture impossible : $failure';
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = conversation;
    final messages = (c?['messages'] as List? ?? [])
        .whereType<Map<String, dynamic>>()
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (c == null)
          OutlinedButton.icon(
            onPressed: busy ? null : _load,
            icon: const Icon(Icons.forum_outlined),
            label: const Text('Voir la conversation'),
          )
        else ...[
          Text(
            c['open'] == true ? 'Messagerie ouverte.' : 'Messagerie fermée.',
            style: const TextStyle(color: AdminColors.muted),
          ),
          if (messages.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'Aucun message. Les messages sont effacés après 30 jours.',
              ),
            ),
          for (var i = 0; i < messages.length; i++) ...[
            if (i == 0 ||
                messages[i]['driverId'] != messages[i - 1]['driverId'])
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  'Échange avec ${messages[i]['driverName'] ?? 'Livreur'}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '${messages[i]['fromCustomer'] == true ? 'Client' : messages[i]['driverName'] ?? 'Livreur'} · '
                '${formatDateTime(DateTime.tryParse('${messages[i]['createdAt'] ?? ''}'))}',
                style: const TextStyle(color: AdminColors.muted, fontSize: 12),
              ),
            ),
            SelectableText('${messages[i]['body'] ?? ''}'),
          ],
        ],
      ],
    );
  }
}
