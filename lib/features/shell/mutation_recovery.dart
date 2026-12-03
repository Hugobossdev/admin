import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import 'pagination_bar.dart';

import 'package:miadounou_admin/features/shell/operation_records.dart';

import '../../ui/admin_tokens.dart';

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

/// Opérations à reprendre : icône avec compteur dans la barre du haut, à la
/// place d'un bandeau permanent qui finissait par ne plus être lu.
class MutationRecoveryButton extends StatelessWidget {
  const MutationRecoveryButton({required this.api, super.key});
  final AdminApiClient api;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: api.mutations,
    builder: (context, _) {
      final store = api.mutations;
      if (store.items.isEmpty && store.error == null) {
        return const SizedBox.shrink();
      }
      final count = store.query.total > 0
          ? store.query.total
          : store.items.length;
      return IconButton(
        key: const ValueKey('mutation-recovery'),
        tooltip: store.error == null
            ? 'Opérations à reprendre ($count) : à vérifier ou classer'
            : 'Le suivi des reprises doit être vérifié',
        onPressed: () => _open(context),
        icon: Badge(
          backgroundColor: AdminColors.warning,
          textColor: AdminColors.ink,
          label: Text(store.error == null ? '$count' : '!'),
          child: const Icon(Icons.history),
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
                        style: const TextStyle(color: AdminColors.error),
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
                                    color: AdminColors.errorText,
                                  ),
                                ),
                              if (item.createdAt != null)
                                Text(
                                  'Lancée par vous le ${displayValue(item.createdAt!.toIso8601String())}'
                                  '${item.updatedAt == null || item.updatedAt == item.createdAt ? '' : ' · dernier état le ${displayValue(item.updatedAt!.toIso8601String())}'}',
                                  style: const TextStyle(
                                    color: AdminColors.muted,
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
