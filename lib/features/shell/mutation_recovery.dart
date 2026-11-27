import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import 'pagination_bar.dart';

import 'package:miadounou_admin/features/shell/operation_records.dart';

const mutationLabels = {
  'order.cancel': 'Annulation de commande',
  'order.accept': 'Confirmation de commande',
  'order.reject': 'Refus de commande',
  'order.refund': 'Demande de remboursement',
  'kds.start': 'Démarrage de préparation',
  'kds.complete': 'Commande prête',
  'kds.update': 'Suivi de production',
  'ingredient.count': 'Comptage ingrédient',
  'ingredient.loss': 'Perte ingrédient',
  'purchase.approve': 'Validation fournisseur',
  'purchase.cancel': 'Annulation du reliquat',
  'purchase.invoice': 'Référence de facture',
  'ingredient.adjust': 'Ajustement ingrédient',
  'product.adjust': 'Ajustement produit',
  'product.archive': 'Archivage produit',
  'purchase.receive': 'Réception fournisseur',
  'dispatch.offer': 'Offre de mission',
  'dispatch.assign': 'Affectation livreur',
  'dispatch.reassign': 'Réaffectation livreur',
};
const mutationStates = {
  'PREPARED': 'Non démarrée',
  'IN_PROGRESS': 'En cours',
  'UNKNOWN': 'Résultat à vérifier',
  'CONFIRMED': 'Enregistrée',
  'FAILED': 'Refusée / abandonnée',
};

class MutationRecoveryBanner extends StatelessWidget {
  const MutationRecoveryBanner({required this.api, super.key});
  final AdminApiClient api;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: api.mutations,
    builder: (context, _) {
      final store = api.mutations;
      if (store.items.isEmpty && store.error == null) {
        return const SizedBox.shrink();
      }
      return Material(
        color: const Color(0xFFFFE5D8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                store.error == null
                    ? 'Des opérations restent à vérifier ou classer.'
                    : 'Le suivi des reprises doit être vérifié.',
              ),
              TextButton.icon(
                key: const ValueKey('mutation-recovery'),
                onPressed: () => _open(context),
                icon: const Icon(Icons.history),
                label: const Text('Opérations à reprendre'),
              ),
            ],
          ),
        ),
      );
    },
  );

  Future<void> _open(BuildContext parent) async {
    await api.mutations.load();
    if (!parent.mounted) return;
    await showDialog<void>(
      context: parent,
      builder: (context) => AlertDialog(
        title: const Text('Vérifier les opérations'),
        content: SizedBox(
          width: 680,
          child: AnimatedBuilder(
            animation: api.mutations,
            builder: (context, _) {
              final store = api.mutations;
              Future<void> action(Future<void> Function() task) async {
                try {
                  await task();
                } catch (error) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(parent).showSnackBar(
                      SnackBar(
                        content: Text(
                          error is AdminApiException
                              ? error.message
                              : 'Vérification impossible. Réessaie.',
                        ),
                      ),
                    );
                  }
                }
              }

              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Une reprise conserve la même opération et sa clé. « Enregistrée » confirme l’écriture métier, pas un virement prestataire.',
                    ),
                    if (store.error != null)
                      Text(
                        store.error!,
                        style: const TextStyle(color: Color(0xFFD94A55)),
                      ),
                    AdminPaginationBar(
                      query: store.query,
                      shown: store.items.length,
                      loading: store.loading,
                      error: store.error,
                      onPage: (page) => store.load(page: page),
                    ),
                    if (store.items.isEmpty && !store.loading)
                      const Text(
                        'Aucune opération à reprendre dans ce périmètre.',
                      ),
                    for (final item in store.items)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                mutationLabels[item.operation] ??
                                    item.operation,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                'Référence : ${shortenIds(item.resourceId)}',
                              ),
                              Text(mutationStates[item.state] ?? item.state),
                              if (item.state == 'FAILED' &&
                                  item.failureReason != null)
                                Text(
                                  'Motif du refus : ${item.failureReason}',
                                  style: const TextStyle(
                                    color: Color(0xFFB42318),
                                  ),
                                ),
                              if (item.createdAt != null)
                                Text(
                                  'Lancée par vous le ${displayValue(item.createdAt!.toIso8601String())}'
                                  '${item.updatedAt == null || item.updatedAt == item.createdAt ? '' : ' · dernier état le ${displayValue(item.updatedAt!.toIso8601String())}'}',
                                  style: const TextStyle(
                                    color: Color(0xFF705D55),
                                    fontSize: 12,
                                  ),
                                ),
                              if (item.payload['reason'] != null)
                                Text('Motif : ${item.payload['reason']}'),
                              if (item.payload['amount'] != null)
                                Text('Montant : ${item.payload['amount']} XOF'),
                              if (item.payload['quantity'] != null)
                                Text('Variation : ${item.payload['quantity']}'),
                              if (item.payload['driverId'] != null)
                                Text(
                                  'Livreur : ${shortenIds('${item.payload['driverId']}')}',
                                ),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  OutlinedButton(
                                    onPressed: store.busy(item.resourceId)
                                        ? null
                                        : () => action(() async {
                                            final after = await store.inspect(
                                              item,
                                            );
                                            if (after == null ||
                                                !parent.mounted) {
                                              return;
                                            }
                                            final label =
                                                mutationStates[after.state] ??
                                                after.state;
                                            ScaffoldMessenger.of(
                                              parent,
                                            ).showSnackBar(
                                              SnackBar(
                                                content: Text(
                                                  after.state == item.state
                                                      ? 'Vérifiée : état inchangé (${label.toLowerCase()}).'
                                                      : 'Vérifiée : ${label.toLowerCase()}.',
                                                ),
                                              ),
                                            );
                                          }),
                                    child: const Text('Vérifier'),
                                  ),
                                  if (!item.terminal)
                                    FilledButton.tonal(
                                      onPressed:
                                          store.busy(item.resourceId) ||
                                              api.kitchenScope.selectedId !=
                                                  item.kitchenId
                                          ? null
                                          : () => action(
                                              () => store.recover(item),
                                            ),
                                      child: const Text(
                                        'Reprendre la même opération',
                                      ),
                                    ),
                                  if (item.state == 'PREPARED')
                                    TextButton(
                                      onPressed:
                                          store.busy(item.resourceId) ||
                                              api.kitchenScope.selectedId !=
                                                  item.kitchenId
                                          ? null
                                          : () => action(
                                              () => store.abandon(item),
                                            ),
                                      child: const Text(
                                        'Abandonner avant démarrage',
                                      ),
                                    ),
                                  if (item.terminal)
                                    TextButton(
                                      onPressed:
                                          store.busy(item.resourceId) ||
                                              api.kitchenScope.selectedId !=
                                                  item.kitchenId
                                          ? null
                                          : () => action(
                                              () => store.acknowledge(item),
                                            ),
                                      child: const Text('Classer ce résultat'),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Fermer'),
          ),
        ],
      ),
    );
  }
}
