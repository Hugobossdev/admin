import 'package:flutter/material.dart';

import '../../../core/admin_api.dart';
import 'order_vocabulary.dart';
import '../../../ui/admin_tokens.dart';

/// Heures prévues (cuisine + délai de zone) et arrivée en direct.
/// L'arrivée en direct n'est calculée qu'à la demande : elle consomme un appel
/// Google Maps et exige une position GPS de moins de 90 secondes.
class OrderEtaPanel extends StatefulWidget {
  const OrderEtaPanel({
    required this.api,
    required this.orderId,
    required this.inDelivery,
    super.key,
  });
  final AdminApiClient api;
  final String orderId;
  final bool inDelivery;

  @override
  State<OrderEtaPanel> createState() => _OrderEtaPanelState();
}

class _OrderEtaPanelState extends State<OrderEtaPanel> {
  AdminOrderEta? eta;
  String? error;
  bool loading = false;

  @override
  void initState() {
    super.initState();
    _load(false);
  }

  @override
  void didUpdateWidget(covariant OrderEtaPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.orderId != widget.orderId ||
        oldWidget.inDelivery != widget.inDelivery) {
      _load(false);
    }
  }

  Future<void> _load(bool live) async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final next = await widget.api.fetchOrderEta(widget.orderId, live: live);
      if (mounted) setState(() => eta = next);
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is AdminApiException
              ? e.message
              : 'Estimation indisponible.',
        );
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  String _liveText(AdminOrderEta e) => switch (e.liveState) {
    'AVAILABLE' =>
      'Arrivée vers ${formatTime(e.arrivalAt)}'
          '${e.distanceMeters == null ? '' : ' · ${(e.distanceMeters! / 1000).toStringAsFixed(1)} km'}'
          ' (position du ${formatTime(e.recordedAt)})',
    'POSITION_UNAVAILABLE' => 'Position indisponible',
    'DESTINATION_UNAVAILABLE' => 'Adresse sans coordonnées GPS',
    'NO_ROUTE' => 'Aucun itinéraire trouvé',
    'NOT_PERMITTED' => 'Réservé au pilotage des livraisons',
    _ => '',
  };

  Widget _row(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 150,
          child: Text(label, style: const TextStyle(color: AdminColors.muted)),
        ),
        Expanded(child: Text(value)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final e = eta;
    if (e == null) {
      return error == null
          ? const SizedBox.shrink()
          : _row('Estimation', error!);
    }
    final live = _liveText(e);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _row(
          'Prête vers',
          e.readyAt == null
              ? 'Non estimée par la cuisine'
              : e.readyAtEstimated
              ? '${formatTime(e.readyAt)} · estimation (temps de préparation des plats)'
              : formatTime(e.readyAt),
        ),
        _row(
          'Livraison prévue',
          e.deliveryAt == null
              ? 'Non calculable (heure de préparation inconnue)'
              : '${formatTime(e.deliveryAt)} · prévision (délai de zone ${e.zoneEtaMinutes} min)',
        ),
        if (live.isNotEmpty) _row('En direct', live),
        if (error != null) _row('Estimation', error!),
        if (widget.inDelivery && e.liveState != 'NOT_PERMITTED')
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('order-eta-live'),
              onPressed: loading ? null : () => _load(true),
              icon: loading
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.route_outlined, size: 18),
              label: const Text('Calculer l’arrivée en direct'),
            ),
          ),
      ],
    );
  }
}
