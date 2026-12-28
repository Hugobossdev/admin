import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../core/money.dart';
import '../../ui/admin_tokens.dart';

/// Histogramme par jour civil (série du Core API, sans trou) : valeur payée,
/// ou nombre de commandes passées.
class DailyPaidBars extends StatefulWidget {
  const DailyPaidBars({required this.days, super.key});

  final List<AdminDashboardDay> days;

  @override
  State<DailyPaidBars> createState() => _DailyPaidBarsState();
}

class _DailyPaidBarsState extends State<DailyPaidBars> {
  bool byOrders = false;

  int _value(AdminDashboardDay day) =>
      byOrders ? day.orders : day.paidOrderValue;

  static String _short(String date) {
    final p = date.split('-');
    return p.length == 3 ? '${p[2]}/${p[1]}' : date;
  }

  @override
  Widget build(BuildContext context) {
    final days = widget.days;
    final max = days.fold<int>(0, (m, d) => _value(d) > m ? _value(d) : m);
    return Semantics(
      label:
          '${byOrders ? 'Commandes passées' : 'Valeur payée'} par jour, du ${_short(days.first.date)} au ${_short(days.last.date)}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: false, label: Text('Valeur')),
                ButtonSegment(value: true, label: Text('Commandes')),
              ],
              selected: {byOrders},
              onSelectionChanged: (choice) =>
                  setState(() => byOrders = choice.first),
            ),
          ),
          if (byOrders)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Toutes les commandes passées, annulées et impayées comprises.',
                style: TextStyle(fontSize: 12, color: AdminColors.muted),
              ),
            ),
          const SizedBox(height: 12),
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
                          // Un jour vide garde un trait visible pour rester survolable.
                          heightFactor: max == 0
                              ? 0.02
                              : (_value(day) / max).clamp(0.02, 1.0),
                          child: Container(
                            decoration: BoxDecoration(
                              color: _value(day) == 0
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
