import 'package:flutter/material.dart';

import '../../core/report_period.dart';

const periodLabels = {
  'today': 'Aujourd’hui',
  'yesterday': 'Hier',
  '7d': '7 jours',
  '30d': '30 jours',
  'month': 'Mois en cours',
  '90d': '90 jours',
  'custom': 'Personnalisée…',
};

List<DropdownMenuItem<String>> periodItems() => [
  for (final e in periodLabels.entries)
    DropdownMenuItem(value: e.key, child: Text(e.value)),
];

/// Demande un premier et un dernier jour, inclus ; null si l'on renonce.
/// shortcut: les jours suivent le fuseau de l'appareil, à revoir si l'on administre depuis un autre fuseau que les cuisines.
Future<({String from, String to})?> pickPeriodBounds(
  BuildContext context,
) async {
  final now = DateTime.now();
  final range = await showDateRangePicker(
    context: context,
    firstDate: DateTime(2025),
    lastDate: now,
    helpText: 'Premier et dernier jour',
    saveText: 'Appliquer',
  );
  if (range == null) return null;
  final end = range.end;
  return (
    from: range.start.toUtc().toIso8601String(),
    to: DateTime(end.year, end.month, end.day, 23, 59, 59, 999)
        .toUtc()
        .toIso8601String(),
  );
}

/// Applique le choix du menu ; false si la personne renonce aux dates.
Future<bool> choosePeriod(
  BuildContext context,
  AdminReportSelection selection,
  String value,
) async {
  if (value != 'custom') {
    selection.choosePreset(value);
    return true;
  }
  final bounds = await pickPeriodBounds(context);
  if (bounds == null) return false;
  selection.chooseBounds(from: bounds.from, to: bounds.to);
  return true;
}
