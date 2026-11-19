import 'package:flutter/material.dart';
import 'package:miadounou_admin/core/money.dart';
import 'package:miadounou_admin/core/order_snapshot.dart';

/// Shared by order detail and the real KDS. Text remains fully accessible.
class PreparationDetails extends StatelessWidget {
  const PreparationDetails({
    super.key,
    required this.items,
    required this.instructions,
    this.showPrices = false,
  });
  final List<AdminOrderedItem> items;
  final String instructions;

  /// Suppléments facturés affichés (détail de commande) ; jamais en cuisine.
  final bool showPrices;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (items.isEmpty)
        const Text('Composition non renseignée dans la commande.'),
      for (var index = 0; index < items.length; index++) ...[
        if (index > 0) const Divider(height: 24),
        Text(
          items[index].quantity > 0
              ? '${items[index].quantity} × ${items[index].name}'
              : items[index].name,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        if (items[index].quantity <= 0) const Text('Quantité non renseignée'),
        if (items[index].variantLabel.isNotEmpty)
          Text('Variante : ${items[index].variantLabel}'),
        if (items[index].variantLabel.isEmpty &&
            items[index].variantId.isNotEmpty)
          Text('Variante : libellé manquant (${items[index].variantId})'),
        for (final option in items[index].options)
          Text(
            '${option.groupTitle.isEmpty ? 'Option' : option.groupTitle} : ${option.label.isNotEmpty
                ? (showPrices ? option.labelWithPrice(formatXof, quantity: items[index].quantity) : option.labelWithCount)
                : option.optionId.isNotEmpty
                ? 'Libellé manquant (${option.optionId})'
                : 'Libellé non renseigné'}',
          ),
        for (final removal in items[index].removals)
          Text(
            'SANS ${removal.toUpperCase()}',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: Theme.of(context).colorScheme.error,
            ),
          ),
        if (items[index].options.isEmpty && items[index].details.isNotEmpty)
          Text('Composition enregistrée : ${items[index].details}'),
        if (items[index].manualDescription.isNotEmpty)
          Text('Proposition acceptée : ${items[index].manualDescription}'),
        if (items[index].cakeMessage.isNotEmpty)
          SelectableText('Message sur le gâteau : ${items[index].cakeMessage}'),
        if (items[index].referenceImageUrl.isNotEmpty)
          SelectableText(
            'Référence du gâteau : ${items[index].referenceImageUrl}',
          ),
        if (items[index].hasReferencePhoto)
          const Text(
            'Photo de référence jointe : à voir dans le devis gâteau.',
          ),
        if (items[index].note.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Note article : ${items[index].note}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        const SizedBox(height: 4),
        if (!items[index].allergensVerified)
          const Text(
            'Vérification des allergènes : à confirmer avec la cuisine.',
          ),
        Text(
          !items[index].allergensKnown
              ? 'Allergènes : informations non renseignées'
              : items[index].allergens.isEmpty
              ? 'Allergènes : aucun déclaré dans la commande'
              : 'Allergènes déclarés : ${items[index].allergens.join(', ')}',
          style: TextStyle(
            color: items[index].allergens.isNotEmpty
                ? const Color(0xFFB42318)
                : const Color(0xFF667085),
          ),
        ),
      ],
      if (instructions.isNotEmpty) ...[
        const SizedBox(height: 12),
        const Text(
          'Consignes générales',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        Text(instructions),
      ],
      if (items.isNotEmpty) ...[
        const SizedBox(height: 8),
        const Text(
          'Cuisine partagée : des traces d’allergènes peuvent être présentes.',
          style: TextStyle(fontSize: 11, color: Color(0xFF667085)),
        ),
      ],
    ],
  );
}
