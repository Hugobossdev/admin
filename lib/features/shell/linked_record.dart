import '../orders/cake_quotes_panel.dart';

import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../crm/customer_detail.dart';
import '../dispatch/dispatch_detail.dart';
import '../marketing/campaign_detail.dart';
import '../orders/management/order_detail_view.dart';
import 'support_conversation.dart';

/// Reuses the existing dossiers; no parallel mutation workflow.
class LinkedRecord extends StatefulWidget {
  const LinkedRecord({
    super.key,
    required this.api,
    required this.page,
    required this.id,
    this.isAdmin = false,
  });
  final AdminApiClient api;
  final bool isAdmin;
  final int page;
  final String id;
  @override
  State<LinkedRecord> createState() => _LinkedRecordState();
}

class _LinkedRecordState extends State<LinkedRecord> {
  late Future<dynamic> support;
  @override
  void initState() {
    super.initState();
    if (widget.page == 17) {
      support = widget.api.get(
        '/admin/support/tickets/${widget.id}',
        authenticated: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) => switch (widget.page) {
    18 => CakeQuoteDetail(api: widget.api, id: widget.id),
    1 => OrderDetailDialog(api: widget.api, orderId: widget.id),
    7 => DispatchDetail(api: widget.api, id: widget.id),
    8 => DispatchDetail(api: widget.api, id: widget.id, driver: true),
    10 => CustomerDetail(api: widget.api, id: widget.id),
    11 => CampaignDetail(api: widget.api, id: widget.id),
    17 => FutureBuilder<dynamic>(
      future: support,
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          return SupportConversation(
            api: widget.api,
            id: widget.id,
            detail: snapshot.data,
            isAdmin: widget.isAdmin,
          );
        }
        return AlertDialog(
          title: const Text('Dossier assistance'),
          content: snapshot.hasError
              ? const Text(
                  'Dossier indisponible ou accès refusé. Ferme ce dossier puis réessaie.',
                )
              : Semantics(
                  label: 'Chargement du dossier',
                  child: LinearProgressIndicator(),
                ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Fermer'),
            ),
          ],
        );
      },
    ),
    _ => const SizedBox.shrink(),
  };
}
