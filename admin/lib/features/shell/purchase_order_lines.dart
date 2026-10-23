import 'package:flutter/material.dart';

String purchaseStatusLabel(dynamic status) =>
    const {'ORDERED': 'Commandé', 'RECEIVED': 'Réceptionné'}[status] ??
    '$status';

class PurchaseOrderLines extends StatelessWidget {
  const PurchaseOrderLines({super.key, required this.items});
  final dynamic items;
  String label(dynamic value, String fallback) =>
      value is String && value.trim().isNotEmpty ? value : fallback;
  String money(dynamic value) =>
      value is int && value >= 0 ? '$value XOF' : 'Non renseigné';
  @override
  Widget build(BuildContext context) {
    final rows = items;
    if (rows is! List || rows.isEmpty) {
      return const Text(
        'Lignes indisponibles. Actualise le bon avant sa réception.',
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final row in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: row is! Map
                ? const Text('Une ligne est illisible. Actualise le bon.')
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SelectableText(
                        label(row['name'], 'Ingrédient non renseigné'),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      SelectableText(
                        'Quantité : ${row['quantity'] is int && row['quantity'] > 0 ? row['quantity'] : 'Non renseignée'} ${label(row['unit'], '')}'
                            .trim(),
                      ),
                      SelectableText(
                        'Coût unitaire : ${money(row['unitCostMinor'])}',
                      ),
                      SelectableText(
                        'Total de la ligne : ${money(row['lineTotal'])}',
                      ),
                      SelectableText(
                        'Fournisseur : ${label(row['supplierName'], 'Non renseigné')}',
                      ),
                    ],
                  ),
          ),
      ],
    );
  }
}
