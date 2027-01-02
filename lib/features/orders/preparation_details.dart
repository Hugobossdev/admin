import 'package:flutter/material.dart';
import 'package:miadounou_admin/core/money.dart';
import 'package:miadounou_admin/core/order_snapshot.dart';

import '../../ui/admin_tokens.dart';

/// Shared by order detail and the real KDS. Text remains fully accessible.
class PreparationDetails extends StatelessWidget {
  const PreparationDetails({
    super.key,
    required this.items,
    required this.instructions,
    this.showPrices = false,
    this.only,
  });
  final List<AdminOrderedItem> items;
  final String instructions;

  /// Suppléments facturés affichés (détail de commande) ; jamais en cuisine.
  final bool showPrices;

  /// Un seul des plats, quand l'écran les détaille un par un.
  final int? only;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (items.isEmpty)
        const Text('Composition non renseignée dans la commande.'),
      for (
        var index = only ?? 0;
        index < (only == null ? items.length : only! + 1);
        index++
      ) ...[
        if (only == null && index > 0) const Divider(height: 24),
        if (index == 0 && items[index].memberName.isNotEmpty)
          const Text('Commande de groupe'),
        if (memberHeading(items, index) case final heading?)
          Semantics(
            header: true,
            child: Text(
              heading,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
          ),
        Text(
          items[index].quantity > 0
              ? '${items[index].quantity} × ${items[index].name}'
              : items[index].name,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        if (recipeHeading(items, index) case final heading?)
          Text(
            heading,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: Theme.of(context).colorScheme.error,
            ),
          ),
        for (final line in servingLines(items[index]))
          Text(line, style: const TextStyle(fontWeight: FontWeight.w700)),
        if (items[index].quantity <= 0) const Text('Quantité non renseignée'),
        if (items[index].variantLabel.isNotEmpty)
          Text('Variante : ${items[index].variantLabel}'),
        if (items[index].variantLabel.isEmpty &&
            items[index].variantId.isNotEmpty)
          Text('Variante : libellé manquant (${items[index].variantId})'),
        for (final option in items[index].options)
          Text(
            '${option.heading} : ${option.label.isNotEmpty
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
        // Information facultative : rien quand aucun allergène n'est déclaré.
        if (items[index].allergens.isNotEmpty)
          Text(
            'Allergènes : ${items[index].allergens.join(', ')}',
            style: const TextStyle(color: AdminColors.errorText),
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
    ],
  );
}
