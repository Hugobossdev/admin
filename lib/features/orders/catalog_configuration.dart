import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import 'allergen_reference.dart';
import 'dish_sheet.dart';

/// Configuration uses the shared versioned catalogue endpoint and pricing engine.
class CatalogConfigurationPage extends StatefulWidget {
  const CatalogConfigurationPage({super.key, required this.api});
  final AdminApiClient api;
  @override
  State<CatalogConfigurationPage> createState() =>
      _CatalogConfigurationPageState();
}

class _CatalogConfigurationPageState extends State<CatalogConfigurationPage> {
  late final AdminCatalogController controller;
  @override
  void initState() {
    super.initState();
    controller = AdminCatalogController(
      widget.api,
      kitchenId: widget.api.kitchenScope.selectedId,
    )..load();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<void> edit(AdminProductRecord product) async {
    final saved = await showDishSheet(
      context,
      api: widget.api,
      productId: product.id,
      initialTab: DishTab.options,
      kitchenId: product.kitchenId,
    );
    if (saved && mounted) await controller.load();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) => ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Food Builder',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            ),
            TextButton.icon(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => AllergenReferenceDialog(api: widget.api),
              ),
              icon: const Icon(Icons.health_and_safety_outlined),
              label: const Text('Référentiel allergènes'),
            ),
          ],
        ),
        const Text(
          'Options, contraintes et allergènes du catalogue. La prévisualisation calcule le prix sans valider le stock ni ouvrir les commandes.',
        ),
        const SizedBox(height: 14),
        TextField(
          onChanged: controller.searchChanged,
          decoration: const InputDecoration(labelText: 'Rechercher un article'),
        ),
        if (controller.loading) const LinearProgressIndicator(),
        if (controller.error != null) Text(controller.error!),
        if (!controller.loading && controller.items.isEmpty)
          const Text('Aucun article dans cette cuisine.'),
        for (final p in controller.items)
          Card(
            child: ListTile(
              title: Text(p.name),
              subtitle: Text(
                '${p.modifierGroups.length} groupes · version ${p.version}',
              ),
              trailing: TextButton(
                onPressed: controller.busy ? null : () => edit(p),
                child: const Text('Configurer / vérifier le prix'),
              ),
            ),
          ),
        Wrap(
          children: [
            TextButton(
              onPressed: controller.query.page > 1 && !controller.busy
                  ? () => controller.goToPage(controller.query.page - 1)
                  : null,
              child: const Text('Précédent'),
            ),
            TextButton(
              onPressed: controller.query.hasNext && !controller.busy
                  ? () => controller.goToPage(controller.query.page + 1)
                  : null,
              child: const Text('Suivant'),
            ),
            TextButton(
              onPressed: controller.busy ? null : controller.load,
              child: const Text('Actualiser'),
            ),
          ],
        ),
      ],
    ),
  );
}
