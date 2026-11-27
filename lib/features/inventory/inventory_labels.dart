import 'package:flutter/material.dart';

String inventoryStatusLabel(Object? status) => switch (status) {
  'OPEN' => 'En comptage',
  'SUBMITTED' => 'À valider',
  'VALIDATED' => 'Validé',
  'CANCELED' => 'Annulé',
  _ => '$status',
};

Color inventoryStatusColor(Object? status) => switch (status) {
  'OPEN' => const Color(0xFF2583D8),
  'SUBMITTED' => const Color(0xFFB7791F),
  'VALIDATED' => const Color(0xFF16865D),
  _ => const Color(0xFF705D55),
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
  if (variance == null || variance == 0) return const Color(0xFF705D55);
  return variance < 0 ? const Color(0xFFD94A55) : const Color(0xFF2583D8);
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
        color: Color.lerp(color, const Color(0xFF24211F), .45),
      ),
    ),
  );
}
