import 'package:flutter/material.dart';

import '../../../core/money.dart';
import '../../../core/order_snapshot.dart';
import '../preparation_details.dart';

/// Calcul du serveur pour l'assiette choisie dans l'aperçu : prix, problèmes,
/// matière et ticket. Rien n'est enregistré ni réservé.
class CompositionReport extends StatelessWidget {
  const CompositionReport({
    super.key,
    required this.productName,
    required this.preview,
  });
  final String productName;
  final Map<String, dynamic> preview;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final plates = preview['quantity'] as int? ?? 1;
    final issues = (preview['issues'] as List).cast<Map>();
    final shortages = issues.where((i) => i['code'] == 'SHORTAGE');
    final toFix = issues.where((i) => i['code'] != 'SHORTAGE');
    final material = preview['material'] as Map?;
    Widget title(String text) => Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 4),
      child: Text(text, style: theme.textTheme.titleSmall),
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Calcul du serveur', style: theme.textTheme.titleMedium),
            Text(
              plates > 1
                  ? '${formatXof(preview['unitPrice'] as num)} l’assiette · ${formatXof(preview['lineTotal'] as num)} pour $plates'
                  : formatXof(preview['unitPrice'] as num),
              style: theme.textTheme.titleLarge,
            ),
            if (toFix.isNotEmpty) ...[
              title('À corriger avant publication'),
              for (final i in toFix)
                Text(
                  '${i['label']}',
                  style: TextStyle(color: theme.colorScheme.error),
                ),
            ],
            if (shortages.isNotEmpty) ...[
              title('Rupture passagère : la formule reste valable'),
              for (final i in shortages) Text('${i['label']}'),
            ],
            // Absent without the stock permission.
            if (material != null) ...[
              title(
                plates > 1
                    ? 'Besoin de stock pour $plates assiettes'
                    : 'Besoin de stock',
              ),
              for (final n in (material['needs'] as List).cast<Map>())
                Text(
                  '${n['name']} : ${n['required']} ${n['unit']} nécessaires, ${n['available']} ${n['unit']} disponibles',
                ),
              const SizedBox(height: 8),
              if (material['complete'] == true) ...[
                Text(
                  'Coût matière par assiette : ${formatXof(material['unitCostMinor'] as num)}',
                ),
                Text(
                  'Marge sur matière par assiette : ${formatXof(material['unitMarginMinor'] as num)}',
                ),
              ] else
                const Text('Coût incomplet'),
            ],
            title('Ticket de production'),
            PreparationDetails(
              items: [
                AdminOrderedItem.fromJson({
                  ...preview,
                  'productName': productName,
                }),
              ],
              instructions: '',
            ),
          ],
        ),
      ),
    );
  }
}
