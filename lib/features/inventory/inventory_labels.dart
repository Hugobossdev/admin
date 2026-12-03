import 'package:flutter/material.dart';

import '../../ui/admin_tokens.dart';

String inventoryStatusLabel(Object? status) => switch (status) {
  'OPEN' => 'En comptage',
  'SUBMITTED' => 'À valider',
  'VALIDATED' => 'Validé',
  'CANCELED' => 'Annulé',
  _ => '$status',
};

Color inventoryStatusColor(Object? status) => switch (status) {
  'OPEN' => AdminColors.info,
  'SUBMITTED' => AdminColors.warning,
  'VALIDATED' => AdminColors.success,
  _ => AdminColors.muted,
};

String inventoryScopeLabel(Object? scope) => switch (scope) {
  'KITCHEN' => 'Cuisine entière',
  'CATEGORY' => 'Catégorie',
  'PRODUCT' => 'Produit',
  _ => '$scope',
};

/// Un stock non compté n'est jamais présenté comme réel.
String stockStatusLabel(Object? status) => switch (status) {
  'COUNTED' => 'Compté',
  'TEST_DATA' => 'Valeur de test',
  'NOT_PROVIDED' => 'Non renseigné',
  'OWNER_DECLARED' => 'Déclaré par l’exploitant (à compter)',
  null => 'Absent',
  _ => '$status',
};

String movementKindLabel(Object? kind) => switch (kind) {
  'BASELINE' => 'Photographie de départ',
  'CREATION' => 'Création',
  'INVENTORY' => 'Inventaire validé',
  'COUNT' => 'Comptage direct',
  'ADJUSTMENT' => 'Ajustement',
  'RESERVATION' => 'Réservation',
  'RELEASE' => 'Libération',
  'CONSUMPTION' => 'Consommation',
  'RESTOCK' => 'Remise en stock',
  'NON_ATTRIBUE' => 'Non attribué',
  _ => '$kind',
};

/// Écart signé et lisible : aucun écart, manque ou surplus.
String varianceLabel(int? variance) {
  if (variance == null) return 'Non compté';
  if (variance == 0) return 'Aucun écart';
  return variance < 0 ? 'Manque ${-variance}' : 'Surplus $variance';
}

Color varianceColor(int? variance) {
  if (variance == null || variance == 0) return AdminColors.muted;
  return variance < 0 ? AdminColors.error : AdminColors.info;
}

String inventoryDate(Object? value) {
  final parsed = DateTime.tryParse('${value ?? ''}');
  if (parsed == null) return '—';
  final local = parsed.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(local.day)}/${two(local.month)}/${local.year} ${two(local.hour)}:${two(local.minute)}';
}

class InventoryPill extends StatelessWidget {
  const InventoryPill(this.label, this.color, {super.key});
  final String label;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .12),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      label,
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        color: Color.lerp(color, AdminColors.ink, .45),
      ),
    ),
  );
}
