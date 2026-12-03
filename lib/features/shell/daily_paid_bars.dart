import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../core/money.dart';
import '../../ui/admin_tokens.dart';

/// Histogramme de la valeur payée par jour civil (série du Core API, sans trou).
class DailyPaidBars extends StatelessWidget {
  const DailyPaidBars({required this.days, super.key});

  final List<AdminDashboardDay> days;

  static String _short(String date) {
    final p = date.split('-');
    return p.length == 3 ? '${p[2]}/${p[1]}' : date;
  }

  @override
  Widget build(BuildContext context) {
    final max = days.fold<int>(
      0,
      (m, d) => d.paidOrderValue > m ? d.paidOrderValue : m,
    );
    return Semantics(
      label:
          'Valeur payée par jour, du ${_short(days.first.date)} au ${_short(days.last.date)}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 140,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final day in days)
                  Expanded(
                    child: Tooltip(
                      message:
                          '${_short(day.date)} · ${formatXof(day.paidOrderValue)} · ${day.paidOrders}/${day.orders} commande(s) payée(s)',
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: days.length > 40 ? 0.5 : 2,
                        ),
                        child: FractionallySizedBox(
                          alignment: Alignment.bottomCenter,
                          // Un jour sans vente garde un trait visible pour rester survolable.
                          heightFactor: max == 0
                              ? 0.02
                              : (day.paidOrderValue / max).clamp(0.02, 1.0),
                          child: Container(
                            decoration: BoxDecoration(
                              color: day.paidOrderValue == 0
                                  ? AdminColors.hairline
                                  : AdminColors.brand,
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(4),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _short(days.first.date),
                style: const TextStyle(fontSize: 11, color: AdminColors.muted),
              ),
              Text(
                _short(days.last.date),
                style: const TextStyle(fontSize: 11, color: AdminColors.muted),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
