import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../ui/admin_tokens.dart';

const _weekdays = [
  'lundis',
  'mardis',
  'mercredis',
  'jeudis',
  'vendredis',
  'samedis',
  'dimanches',
];

/// Commandes attendues heure par heure, aujourd'hui ou demain. Chargée à part
/// du tableau de bord : si la lecture échoue (serveur plus ancien), la carte
/// disparaît plutôt que d'afficher une erreur.
String _n(num value) => value == value.roundToDouble()
    ? '${value.round()}'
    : value.toStringAsFixed(1).replaceAll('.', ',');

class DemandForecastCard extends StatefulWidget {
  const DemandForecastCard({required this.load, this.revision, super.key});
  final Future<AdminDemandForecast> Function(bool tomorrow) load;

  /// Change quand le tableau de bord est actualisé : la prévision est relue.
  final Object? revision;

  @override
  State<DemandForecastCard> createState() => _DemandForecastCardState();
}

class _DemandForecastCardState extends State<DemandForecastCard> {
  bool tomorrow = false;
  // Route absente (serveur plus ancien) : carte masquée. Autre panne : visible.
  bool missing = false;
  bool failed = false;
  AdminDemandForecast? forecast;

  @override
  void didUpdateWidget(DemandForecastCard old) {
    super.didUpdateWidget(old);
    if (!identical(old.revision, widget.revision) &&
        old.revision != widget.revision) {
      _load(tomorrow);
    }
  }

  @override
  void initState() {
    super.initState();
    _load(false);
  }

  int _request = 0;

  Future<void> _load(bool day) async {
    final request = ++_request;
    setState(() {
      tomorrow = day;
      forecast = null;
      failed = false;
    });
    AdminDemandForecast? result;
    var absent = false;
    try {
      result = await widget.load(day);
    } on AdminApiException catch (error) {
      absent = error.statusCode == 404;
    } catch (_) {}
    // Seule la dernière demande compte.
    if (!mounted || request != _request) return;
    setState(() {
      forecast = result;
      missing = absent;
      failed = result == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (missing) return const SizedBox.shrink();
    final f = forecast;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 16,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text(
                  'Commandes attendues',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: false, label: Text('Aujourd’hui')),
                    ButtonSegment(value: true, label: Text('Demain')),
                  ],
                  selected: {tomorrow},
                  onSelectionChanged: (choice) => _load(choice.first),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (failed)
              Row(
                children: [
                  const Expanded(child: Text('Prévision indisponible.')),
                  TextButton(
                    onPressed: () => _load(tomorrow),
                    child: const Text('Réessayer'),
                  ),
                ],
              )
            else if (f == null)
              const LinearProgressIndicator()
            else if (!f.enough)
              const Text('Pas assez d’historique pour ce jour de la semaine.')
            else
              ..._figures(f),
          ],
        ),
      ),
    );
  }

  List<Widget> _figures(AdminDemandForecast f) {
    // Plage utile : de la première à la dernière heure avec une commande
    // attendue ou reçue.
    final busy = [
      for (final h in f.hours)
        if ((h.expected ?? 0) > 0 || (h.actual ?? 0) > 0) h.hour,
    ];
    final rows = busy.isEmpty
        ? const <DemandHour>[]
        : f.hours
              .where((h) => h.hour >= busy.first && h.hour <= busy.last)
              .toList();
    final max = rows.fold<num>(
      0.1,
      (m, h) => (h.expected ?? 0) > m ? h.expected! : m,
    );
    final peak = f.peakHour == null
        ? null
        : f.hours.where((h) => h.hour == f.peakHour).firstOrNull;
    final date = DateTime.tryParse(f.day);
    return [
      Text(
        (f.total ?? 0) == 0
            ? 'Aucune commande attendue.'
            : 'Environ ${_n(f.total!)} commande${f.total! < 2 ? '' : 's'}${peak == null ? '' : ' · pointe vers ${peak.hour} h (environ ${_n(peak.expected ?? 0)})'}',
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 12),
      for (final h in rows)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: MergeSemantics(
            child: Row(
              children: [
                SizedBox(width: 44, child: Text('${h.hour} h')),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: ((h.expected ?? 0) / max).clamp(0.01, 1.0),
                      child: Container(
                        height: 14,
                        decoration: BoxDecoration(
                          color: (h.expected ?? 0) == 0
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
                  width: 110,
                  child: Text(
                    h.actual == null
                        ? _n(h.expected ?? 0)
                        : '${_n(h.expected ?? 0)} · ${h.actual} reçue${h.actual! < 2 ? '' : 's'}',
                    textAlign: TextAlign.right,
                  ),
                ),
              ],
            ),
          ),
        ),
      const SizedBox(height: 6),
      Text(
        'Moyenne des ${f.weeks} derniers ${date == null ? 'jours identiques' : _weekdays[date.weekday - 1]}. Une estimation, pas une promesse.',
        style: const TextStyle(fontSize: 12, color: AdminColors.subtle),
      ),
    ];
  }
}
