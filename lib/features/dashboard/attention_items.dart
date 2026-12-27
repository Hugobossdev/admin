import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../ui/admin_tokens.dart';

/// Élément « Attention requise » : un compteur du serveur et l'écran qui le traite.
class AttentionEntry {
  const AttentionEntry({
    required this.icon,
    required this.title,
    required this.detail,
    required this.tone,
    required this.page,
    this.problems = false,
  });
  final IconData icon;
  final String title, detail;
  final Color tone;
  final int page;

  /// Ouvre la liste des commandes sur le filtre « Problèmes ».
  final bool problems;
}

/// Page qui traite une alerte catalogue (numéros de `adminPaths`).
int alertPage(String code) => switch (code) {
  'CAKE_QUOTES_TO_QUOTE' => 18,
  'INVENTORY_TO_VALIDATE' => 20,
  'STOCK_UNATTRIBUTED' => 5,
  'OUTBOX_BACKLOG' => 19,
  _ => 3,
};

String _alertTitle(String code) => switch (code) {
  'CAKE_QUOTES_TO_QUOTE' => 'Devis gâteau',
  'INVENTORY_TO_VALIDATE' => 'Inventaire',
  'STOCK_UNATTRIBUTED' ||
  'STOCK_OUT' ||
  'STOCK_LOW' ||
  'STOCK_STALE' ||
  'STOCK_UNKNOWN' => 'Stock produits',
  'OUTBOX_BACKLOG' => 'Synchronisation',
  'ALLERGENS_UNVERIFIED' => 'Allergènes',
  _ => 'Catalogue',
};

/// Uniquement des compteurs non nuls fournis par le Core API ; les alertes
/// de niveau information restent dans la carte « Activité ».
List<AttentionEntry> attentionEntries(AdminDashboardSnapshot d) => [
  if (d.blockedOrders > 0)
    AttentionEntry(
      icon: Icons.schedule,
      title: 'Commandes bloquées',
      detail: '${d.blockedOrders} commande(s) à débloquer',
      tone: AdminColors.warning,
      page: 1,
      problems: true,
    ),
  if (d.lowStock > 0)
    AttentionEntry(
      icon: Icons.inventory_2_outlined,
      title: 'Stock faible',
      detail: '${d.lowStock} ingrédient(s) à réapprovisionner',
      tone: AdminColors.warning,
      page: 5,
    ),
  if (d.pendingProduction > 0)
    AttentionEntry(
      icon: Icons.soup_kitchen_outlined,
      title: 'Production',
      detail: '${d.pendingProduction} ticket(s) en cours',
      tone: AdminColors.info,
      page: 2,
    ),
  for (final alert in d.catalog?.alerts ?? const <AdminDashboardAlert>[])
    if (alert.severity == 'warning' && alert.count > 0)
      AttentionEntry(
        icon: Icons.warning_amber_outlined,
        title: _alertTitle(alert.code),
        detail: alert.label,
        tone: AdminColors.warning,
        page: alertPage(alert.code),
      ),
];
