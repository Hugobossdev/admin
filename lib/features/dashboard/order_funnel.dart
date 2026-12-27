import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../ui/admin_tokens.dart';

typedef FunnelStep = ({String label, int count, int percent});

/// Étapes atteintes par les commandes passées sur la période, chacune en part
/// des commandes passées (les étapes ne s'emboîtent pas strictement).
/// `null` sans commande, ou si le serveur n'envoie pas les compteurs par étape.
({List<FunnelStep> steps, int canceled})? orderFunnel(
  AdminDashboardSnapshot d,
) {
  if (d.orders <= 0 ||
      d.ordersByProduction.isEmpty ||
      d.ordersByDelivery.isEmpty) {
    return null;
  }
  FunnelStep step(String label, int count) =>
      (label: label, count: count, percent: (count * 100 / d.orders).round());
  final production = d.ordersByProduction;
  return (
    steps: [
      step('Passées', d.orders),
      step(
        'Prêtes',
        (production['READY'] ?? 0) + (production['HANDED_OFF'] ?? 0),
      ),
      step('Livrées', d.ordersByDelivery['DELIVERED'] ?? 0),
      // En dernier : une commande payée à la livraison n'est payée qu'à la remise.
      if (d.paidOrders != null) step('Payées', d.paidOrders!),
    ],
    canceled: d.ordersByStatus['CANCELED'] ?? 0,
  );
}

class OrderFunnelCard extends StatelessWidget {
  const OrderFunnelCard({required this.dashboard, super.key});

  final AdminDashboardSnapshot dashboard;

  @override
  Widget build(BuildContext context) {
    final funnel = orderFunnel(dashboard);
    if (funnel == null) return const SizedBox.shrink();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Parcours des commandes',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 14),
            for (final s in funnel.steps)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: MergeSemantics(
                  child: Row(
                    children: [
                      SizedBox(width: 72, child: Text(s.label)),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(
                            // Une étape vide garde un trait ; une étape
                            // incohérente (> 100 %) reste dans la carte.
                            widthFactor: (s.percent / 100).clamp(0.01, 1.0),
                            child: Container(
                              height: 18,
                              decoration: BoxDecoration(
                                color: s.count == 0
                                    ? AdminColors.hairline
                                    : AdminColors.brand,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      SizedBox(
                        width: 96,
                        child: Text(
                          s == funnel.steps.first
                              ? '${s.count}'
                              : '${s.count} · ${s.percent} %',
                          textAlign: TextAlign.right,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (funnel.canceled > 0)
              Text(
                'Annulées : ${funnel.canceled}',
                style: const TextStyle(color: AdminColors.muted),
              ),
            const SizedBox(height: 10),
            const Text(
              'Commandes passées sur la période ayant atteint chaque étape à ce jour.',
              style: TextStyle(fontSize: 12, color: AdminColors.subtle),
            ),
            if (dashboard.paidOrders != null)
              const Text(
                'Une commande payée à la livraison ne compte dans « Payées » qu’une fois remise.',
                style: TextStyle(fontSize: 12, color: AdminColors.subtle),
              ),
          ],
        ),
      ),
    );
  }
}
