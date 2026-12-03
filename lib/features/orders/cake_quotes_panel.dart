import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../core/admin_navigation.dart';
import '../dispatch/dispatch_labels.dart';
import '../kitchens/kitchen_widgets.dart';
import '../shell/operation_actions.dart';
import '../shell/operation_form.dart';
import '../../ui/admin_tokens.dart';

String cakeAdminDate(dynamic raw) {
  final d = DateTime.tryParse('$raw')?.toLocal();
  if (d == null) return 'Date indisponible';
  return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year} à ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

/// Échéance d'une demande à chiffrer : « dans 22 h » ; urgente à moins de 48 h ou dépassée.
({String text, bool urgent}) cakeDeadline(dynamic raw, DateTime now) {
  final d = DateTime.tryParse('$raw');
  if (d == null) return (text: 'Date indisponible', urgent: false);
  final left = d.difference(now);
  if (left.isNegative) return (text: 'échéance dépassée', urgent: true);
  final h = left.inHours;
  final text = h < 1
      ? 'dans ${left.inMinutes} min'
      : h < 48
      ? 'dans $h h'
      : 'dans ${left.inDays} jours';
  return (text: text, urgent: h < 48);
}

String cakeStatus(dynamic value) =>
    const {
      'REQUESTED': 'À chiffrer',
      'OFFERED': 'Proposition envoyée',
      'ACCEPTED': 'Accepté — voir le paiement de la commande',
      'CANCELED': 'Annulé par le client',
      'WITHDRAWN': 'Retiré par la cuisine',
    }[value] ??
    '$value';

class CakeQuotesPanel extends StatefulWidget {
  const CakeQuotesPanel({super.key, required this.api});
  final AdminApiClient api;
  @override
  State<CakeQuotesPanel> createState() => _CakeQuotesPanelState();
}

class _CakeQuotesPanelState extends State<CakeQuotesPanel> {
  List<Map<String, dynamic>> rows = [];
  int page = 1, total = 0, toQuote = 0, generation = 0;
  DateTime? nextDeadline;
  bool busy = true;
  String? error;
  @override
  void initState() {
    super.initState();
    widget.api.kitchenScope.addListener(changed);
    widget.api.sessionVersion.addListener(changed);
    load();
  }

  void changed() {
    page = 1;
    rows = [];
    load();
  }

  @override
  void dispose() {
    generation++;
    widget.api.kitchenScope.removeListener(changed);
    widget.api.sessionVersion.removeListener(changed);
    super.dispose();
  }

  Future<void> load() async {
    final g = ++generation;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.api.get(
        '/admin/cake-quotes?page=$page&limit=25',
        authenticated: true,
      );
      if (mounted && g == generation) {
        setState(() {
          rows = kitchenRows(result['items']);
          total = (result['total'] as num).toInt();
          toQuote = (result['toQuote'] as num?)?.toInt() ?? 0;
          nextDeadline = DateTime.tryParse('${result['nextDeadline']}');
        });
      }
    } catch (e) {
      if (mounted && g == generation) setState(() => error = kitchenError(e));
    } finally {
      if (mounted && g == generation) setState(() => busy = false);
    }
  }

  Future<void> open(String id) async {
    if (AdminNavigationScope.open(
      context,
      18,
      id: id,
      kitchen: widget.api.kitchenScope.selectedId ?? 'all',
    )) {
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (_) => CakeQuoteDetail(api: widget.api, id: id),
    );
    if (mounted) load();
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      Text('Devis gâteau', style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 8),
      const Text(
        'Prix et réalisation validés par la cuisine. Paiement intégral requis avant production ; le stock et la capacité sont revérifiés à l’acceptation.',
      ),
      const SizedBox(height: 16),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          onPressed: busy ? null : load,
          icon: const Icon(Icons.refresh),
          label: const Text('Actualiser'),
        ),
      ),
      if (toQuote > 0)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            '$toQuote devis à chiffrer'
            '${nextDeadline == null ? '' : ' · prochaine échéance ${cakeAdminDate(nextDeadline!.toIso8601String())} (${cakeDeadline(nextDeadline!.toIso8601String(), DateTime.now()).text})'}',
            key: const ValueKey('cake-to-quote'),
            style: const TextStyle(
              color: AdminColors.errorText,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      if (busy) const LinearProgressIndicator(),
      if (error != null) Semantics(liveRegion: true, child: Text(error!)),
      if (!busy && error == null && rows.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Text('Aucune demande de devis dans ce périmètre.'),
        ),
      for (final row in rows)
        ListTile(
          title: Text(cakeStatus(row['status'])),
          subtitle: Text(
            '${row['description'] ?? 'Demande de gâteau personnalisé'}\nDate : ${cakeAdminDate(row['requestedAt'])}'
            '${row['status'] == 'REQUESTED' ? ' · ${cakeDeadline(row['requestedAt'], DateTime.now()).text}' : ''}',
            style:
                row['status'] == 'REQUESTED' &&
                    cakeDeadline(row['requestedAt'], DateTime.now()).urgent
                ? const TextStyle(color: AdminColors.errorText)
                : null,
          ),
          isThreeLine: true,
          trailing: const Icon(Icons.chevron_right),
          onTap: () => open('${row['id']}'),
        ),
      Wrap(
        spacing: 12,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('Page $page · $total devis'),
          TextButton(
            onPressed: busy || page == 1
                ? null
                : () {
                    page--;
                    load();
                  },
            child: const Text('Précédente'),
          ),
          TextButton(
            onPressed: busy || page * 25 >= total
                ? null
                : () {
                    page++;
                    load();
                  },
            child: const Text('Suivante'),
          ),
        ],
      ),
    ],
  );
}

class CakeQuoteDetail extends StatefulWidget {
  const CakeQuoteDetail({super.key, required this.api, required this.id});
  final AdminApiClient api;
  final String id;
  @override
  State<CakeQuoteDetail> createState() => _CakeQuoteDetailState();
}

class _CakeQuoteDetailState extends State<CakeQuoteDetail> {
  Map<String, dynamic>? data, linkedOrder;
  String? orderError;
  String? error;
  int generation = 0;
  bool stale = false, busy = true;
  @override
  void initState() {
    super.initState();
    widget.api.kitchenScope.addListener(changed);
    widget.api.sessionVersion.addListener(changed);
    load();
  }

  void changed() {
    generation++;
    setState(() {
      stale = true;
      data = null;
      linkedOrder = null;
      orderError = null;
      error = 'Contexte modifié. Ferme puis rouvre ce dossier.';
      busy = false;
    });
  }

  @override
  void dispose() {
    generation++;
    widget.api.kitchenScope.removeListener(changed);
    widget.api.sessionVersion.removeListener(changed);
    super.dispose();
  }

  Future<void> load() async {
    final g = ++generation;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.api.get(
        '/admin/cake-quotes/${widget.id}',
        authenticated: true,
      );
      final selected = widget.api.kitchenScope.selectedId;
      if (selected != null && result['kitchenId'] != selected) {
        throw const AdminApiException(
          409,
          'KITCHEN_CONTEXT_CHANGED',
          'Ce devis appartient à une autre cuisine. Ouvre-le depuis son périmètre.',
        );
      }
      if (mounted && g == generation) {
        setState(() {
          data = Map<String, dynamic>.from(result);
          linkedOrder = null;
          orderError = null;
        });
        if (data!['orderId'] != null && widget.api.allows('orders.read')) {
          try {
            final order = await widget.api.get(
              '/admin/orders/${data!['orderId']}',
              authenticated: true,
            );
            if (mounted && g == generation) {
              setState(() => linkedOrder = Map<String, dynamic>.from(order));
            }
          } catch (_) {
            if (mounted && g == generation) {
              setState(
                () => orderError = 'États de commande et de paiement non actualisés. Réessayez la lecture.',
              );
            }
          }
        }
      }
    } catch (e) {
      if (mounted && g == generation) setState(() => error = kitchenError(e));
    } finally {
      if (mounted && g == generation) setState(() => busy = false);
    }
  }

  Future<void> act(bool offer) async {
    final d = data!;
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => OperationDialog(
        api: widget.api,
        record: {...d, 'requestedTime': d['requestedAt']},
        action: OperationAction(
          offer ? 'Envoyer la proposition' : 'Retirer le devis',
          '/admin/cake-quotes/${widget.id}/${offer ? 'offer' : 'withdraw'}',
          'cake.write',
          [
            if (offer) ...const [
              OperationInput(
                'unitPriceMinor',
                'Prix du gâteau (XOF)',
                type: 'int',
                minimum: 1,
              ),
              OperationInput(
                'requestedTime',
                'Livraison prévue (UTC)',
                type: 'date-fr',
                helperText: 'Jour/mois/année et heure UTC, par exemple 20/11/2026 14:00. La date souhaitée est préremplie.',
              ),
              OperationInput(
                'description',
                'Réalisation convenue',
                type: 'multiline',
                helperText:
                    '3 à 1 000 caractères. Décris ce que le client recevra.',
              ),
            ],
            reasonInput,
          ],
          defaults: {'version': d['version']},
          recoverable: true,
        ),
      ),
    );
    if (mounted && !stale) load();
  }

  @override
  Widget build(BuildContext context) {
    final d = data,
        request = d?['request'] as Map?,
        item = request?['item'] as Map?;
    final writable =
        !busy &&
        !stale &&
        d != null &&
        ['REQUESTED', 'OFFERED'].contains(d['status']) &&
        widget.api.allows('cake.write');
    return AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Text('Devis gâteau'),
      content: SizedBox(
        width: 620,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (busy) const LinearProgressIndicator(),
              if (error != null)
                Semantics(liveRegion: true, child: Text(error!)),
              if (d != null) ...[
                Text('Demande : ${cakeStatus(d['status'])}'),
                Text(
                  'Proposition : ${d['status'] == 'OFFERED' && DateTime.tryParse('${d['expiresAt']}')?.isBefore(DateTime.now()) == true
                      ? 'expirée ; nouvelle proposition nécessaire'
                      : d['status'] == 'OFFERED'
                      ? 'en attente d’accord client'
                      : d['status'] == 'ACCEPTED'
                      ? 'acceptée par le client'
                      : d['status'] == 'WITHDRAWN'
                      ? 'retirée'
                      : 'aucune proposition en cours'}',
                ),
                if (d['orderId'] == null) ...[
                  const Text('Commande : non créée'),
                  const Text('Paiement : aucun paiement de commande'),
                ] else ...[
                  Text(
                    'Commande : ${linkedOrder == null ? 'consulter le dossier lié' : dispatchLabel(linkedOrder!['status'])}',
                  ),
                  Text(
                    'Paiement : ${linkedOrder == null ? 'à vérifier dans la commande' : dispatchLabel(linkedOrder!['paymentStatus'])}',
                  ),
                ],
                if (orderError != null) Text(orderError!),
                const SizedBox(height: 12),
                SelectableText('Demande : ${d['id']}'),
                Text(
                  'Gâteau : ${request?['summary']?['productName'] ?? 'Produit indisponible'}',
                ),
                Text(
                  'Date souhaitée : ${cakeAdminDate(request?['requestedTime'])}',
                ),
                Text('Date proposée : ${cakeAdminDate(d['requestedAt'])}'),
                Text(
                  'Options : ${(request?['summary']?['options'] as List? ?? []).join(', ')}',
                ),
                Text('Détails : ${item?['note'] ?? 'Aucun'}'),
                if (item?['cake']?['message'] != null)
                  Text('Message : ${item?['cake']?['message']}'),
                if (item?['cake']?['referenceImageUrl'] != null)
                  SelectableText(
                    'Image de référence : ${item?['cake']?['referenceImageUrl']}',
                  ),
                if (item?['cake']?['referenceImageFileId'] != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: () => showCakeReferencePhoto(
                        context,
                        widget.api,
                        '${d['id']}',
                      ),
                      icon: const Icon(Icons.image_outlined),
                      label: const Text('Voir la photo de référence'),
                    ),
                  ),
                if (item?['cake']?['imagePrinting'] == true)
                  const Text(
                    'Impression demandée : à confirmer dans la réalisation.',
                  ),
                if (d['description'] != null)
                  Text('Réalisation : ${d['description']}'),
                if (d['quote'] != null) ...[
                  Text('Gâteau : ${d['unitPriceMinor']} XOF'),
                  Text(
                    'Livraison : ${d['quote']['totals']['deliveryFee']} XOF',
                  ),
                  Text(
                    'Total à payer : ${d['quote']['totals']['total']} XOF',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text('Expiration : ${cakeAdminDate(d['expiresAt'])}'),
                ],
                const SizedBox(height: 12),
                const Text(
                  'Validité maximale : 48 h. Une acceptation ne vaut pas paiement. Les règles d’annulation et de remboursement des commandes restent applicables.',
                ),
                if (d['orderId'] != null)
                  TextButton(
                    onPressed: () => AdminNavigationScope.open(
                      context,
                      1,
                      id: '${d['orderId']}',
                      kitchen: '${d['kitchenId']}',
                    ),
                    child: const Text('Voir la commande et ses paiements'),
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        const CopyAdminLink(),
        if (!stale && !busy && (error != null || orderError != null))
          TextButton(onPressed: load, child: const Text('Réessayer')),
        if (writable)
          TextButton(onPressed: () => act(false), child: const Text('Retirer')),
        if (writable)
          FilledButton(
            onPressed: () => act(true),
            child: const Text('Proposer un prix'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Fermer'),
        ),
      ],
    );
  }
}

/// Customer's reference photo, read through a 120 s link from the API (the
/// file itself stays in private storage).
Future<void> showCakeReferencePhoto(
  BuildContext context,
  AdminApiClient api,
  String quoteId,
) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: const Text('Photo de référence'),
    content: SizedBox(
      width: 480,
      child: FutureBuilder<dynamic>(
        future: api.get(
          '/admin/cake-quotes/$quoteId/reference-image',
          authenticated: true,
        ),
        builder: (context, snapshot) {
          final url = snapshot.data is Map ? snapshot.data['url'] : null;
          if (snapshot.hasError) {
            return Text(
              snapshot.error is AdminApiException
                  ? (snapshot.error as AdminApiException).message
                  : 'Photo indisponible.',
            );
          }
          if (url is! String) {
            return const SizedBox(
              height: 120,
              child: Center(child: CircularProgressIndicator()),
            );
          }
          return Image.network(
            url,
            fit: BoxFit.contain,
            semanticLabel: 'Photo de référence envoyée par le client',
            errorBuilder: (_, _, _) =>
                const Text('Photo indisponible (stockage injoignable).'),
          );
        },
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Fermer'),
      ),
    ],
  ),
);
