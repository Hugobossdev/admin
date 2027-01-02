import 'package:flutter/material.dart';

final _isoDate = RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}');
final _uuid = RegExp(
  r'\b([0-9a-f]{8})-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\b',
  caseSensitive: false,
);

/// Remplace chaque UUID par le numéro court affiché dans Commandes (#04ED7838).
String shortenIds(String text) =>
    text.replaceAllMapped(_uuid, (m) => '#${m[1]!.toUpperCase()}');

const _technicalLabels = {
  'ADMIN': 'Administrateur',
  'STAFF': 'Équipe cuisine',
  'DRIVER': 'Livreur',
  'CUSTOMER': 'Client',
  'super_admin': 'Super administrateur',
  'direction': 'Direction',
  'chef': 'Chef de cuisine',
  'preparateur': 'Préparateur',
  'stock': 'Stock',
  'achats': 'Achats',
  'dispatcher': 'Dispatcher',
  'finance': 'Finance',
  'marketing': 'Marketing',
  'support': 'Assistance',
  'auditeur': 'Auditeur',
  'administrateur': 'Administrateur',
  'catalogue': 'Catalogue',
  'commandes': 'Commandes',
  'OWNER_DECLARED': 'Déclaré par l’exploitant (à compter)',
  'OPENING_DECLARED': 'Stock d’ouverture déclaré',
  'COUNTED': 'Compté',
};

const _actionEntities = {
  'order': 'Commande',
  'orders': 'Commandes',
  'driver': 'Livreur',
  'drivers': 'Livreurs',
  'delivery': 'Livraison',
  'inventory': 'Inventaire',
  'catalog': 'Catalogue',
  'payment': 'Paiement',
  'cake': 'Devis gâteau',
  'allergen': 'Allergène',
  'dispatch': 'Dispatch',
  'purchase': 'Achat',
  'purchases': 'Achats',
  'privacy': 'Données personnelles',
  'category': 'Catégorie',
  'kitchen': 'Cuisine',
  'kitchens': 'Cuisines',
  'ingredient': 'Ingrédient',
  'settings': 'Paramètres',
  'kds': 'Poste de cuisine',
  'customer': 'Client',
  'customers': 'Clients',
  'system': 'Système',
  'support': 'Assistance',
  'stock': 'Stock',
  'review': 'Avis',
  'reports': 'Rapports',
  'recipe': 'Recette',
  'loyalty': 'Fidélité',
  'finance': 'Finance',
  'supplier': 'Fournisseur',
  'staff': 'Personnel',
  'production': 'Production',
  'product': 'Produit',
  'notification': 'Notification',
  'marketing': 'Marketing',
  'coupon': 'Coupon',
  'checkout': 'Paiement',
  'cart': 'Panier',
  'refund': 'Remboursement',
  'offer': 'Offre',
  'iam': 'Accès',
  'subscription': 'Abonnement',
  'subscription-plan': 'Formule d’abonnement',
  'meals': 'Repas prévus',
};
const _actionVerbs = {
  'activated': 'activation',
  'paused': 'pause',
  'resumed': 'reprise',
  'request_expired': 'demande expirée',
  'request_canceled': 'demande annulée',
  'automation_allowed': 'commande automatique autorisée',
  'automation_revoked': 'commande automatique retirée',
  'accepted': 'acceptation',
  'adjusted': 'ajustement',
  'applied': 'application',
  'approved': 'approbation',
  'archived': 'archivage',
  'assigned': 'attribution',
  'canceled': 'annulation',
  'changed': 'modification',
  'checked': 'vérification',
  'closed': 'clôture',
  'completed': 'clôture',
  'confirmed': 'confirmation',
  'counted': 'comptage',
  'created': 'création',
  'deleted': 'suppression',
  'exported': 'export',
  'failed': 'échec',
  'offered': 'proposition',
  'opened': 'ouverture',
  'prepared': 'préparation',
  'published': 'publication',
  'quoted': 'calcul du montant',
  'reassigned': 'réattribution',
  'rejected': 'refus',
  'reordered': 'réorganisation',
  'refunded': 'remboursement',
  'requested': 'demande',
  'returned': 'retour',
  'saved': 'enregistrement',
  'submitted': 'soumission',
  'succeeded': 'réussite',
  'suspended': 'suspension',
  'updated': 'mise à jour',
  'validated': 'validation',
  'withdrawn': 'retrait',
  'reactivated': 'réactivation',
  'ready': 'prête',
  'preparing': 'en préparation',
  'received': 'réception',
  'revoked': 'révocation',
  'verified': 'vérification',
};

/// Code d'action serveur (« checkout.quoted ») en libellé lisible ; null si ce n'est pas un code connu.
String? actionLabel(String code) {
  final m = RegExp(r'^([a-z-]+)\.([a-z_]+)$').firstMatch(code);
  final entity = m == null ? null : _actionEntities[m[1]];
  if (entity == null) return null;
  final verb = _actionVerbs[m![2]] ?? m[2]!.replaceAll('_', ' ');
  return '$entity — $verb';
}

/// Valeur technique (rôle, profil, provenance, code d'action) traduite ; sinon la chaîne avec ses UUID raccourcis.
String technicalLabel(String value) =>
    _technicalLabels[value] ?? actionLabel(value) ?? shortenIds(value);

/// Date serveur ISO affichée à l'heure locale ; toute autre chaîne reste inchangée.
String _readableDate(String value) {
  final parsed = _isoDate.hasMatch(value) ? DateTime.tryParse(value) : null;
  if (parsed == null) return value;
  final local = parsed.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(local.day)}/${two(local.month)}/${local.year} ${two(local.hour)}:${two(local.minute)}';
}

String displayValue(dynamic value) => value == null
    ? 'Non renseigné'
    : value is String && _isoDate.hasMatch(value)
    ? _readableDate(value)
    : value is bool
    ? (value ? 'Oui' : 'Non')
    : value is Map
    ? value.entries
          .map((e) => '${fieldLabel('${e.key}')} : ${displayValue(e.value)}')
          .join(' · ')
    : value is List
    ? (value.isEmpty ? 'Aucun' : value.map(displayValue).join('\n'))
    : value == 'legacy_staff'
    ? 'Personnel historique (à réattribuer)'
    : value is String
    ? technicalLabel(value)
    : '$value';
String fieldLabel(String key) =>
    const {
      'profile': 'Profil',
      'history': 'Historique',
      'delivery': 'Livraison',
      'order': 'Commande',
      'incidents': 'Incidents',
      'status': 'Statut',
      'paymentStatus': 'Paiement',
      'productionStatus': 'Préparation',
      'deliveryStatus': 'Livraison',
      'fullName': 'Nom',
      'city': 'Ville',
      'vehicleType': 'Véhicule',
      'vehiclePlate': 'Immatriculation',
      'documents': 'Justificatifs',
      'kind': 'Type',
      'fileId': 'Référence du fichier',
      'consentTracking': 'Consentement de suivi',
      'availability': 'Disponibilité',
      'fee': 'Rémunération prévue (XOF)',
      'createdAt': 'Création',
      'updatedAt': 'Mise à jour',
      'ticket': 'Ticket',
      'subject': 'Sujet',
      'customer': 'Client',
      'accountRequest': 'Revue de compte',
      'stage': 'Étape',
      'effectiveDeletion': 'Suppression effective',
      'deletionScheduledAt': 'Anonymisation prévue',
      'anonymizedAt': 'Anonymisation effectuée',
      'confirmationAvailable': 'Confirmation de suppression disponible',
      'displayName': 'Nom',
      'body': 'Message',
      'messages': 'Messages',
      'author': 'Auteur',
      'byKitchen': 'Par cuisine',
      'byStatus': 'Par statut',
      'byPayment': 'Par paiement',
      'production': 'Production',
      'currency': 'Devise',
      'period': 'Période',
      '_count': 'Nombre',
      '_sum': 'Somme',
      '_avg': 'Moyenne',
      'total': 'Total (XOF)',
      'coveredAmount': 'Couvert par l’abonnement (XOF)',
      'automatic': 'Commande automatique',
      'id': 'Référence',
      'orderId': 'Commande',
      'kitchenId': 'Cuisine',
      'driverId': 'Livreur',
      'userId': 'Compte',
      'deletionRequested': 'Demande de suppression',
      'reviewedAt': 'Revue effectuée le',
    }[key] ??
    key;

class RecordDetails extends StatelessWidget {
  const RecordDetails({super.key, required this.data});
  final dynamic data;
  @override
  Widget build(BuildContext context) => data is Map
      ? Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final entry in (data as Map).entries)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: SelectableText(
                  '${fieldLabel('${entry.key}')} : ${displayValue(entry.value)}',
                ),
              ),
          ],
        )
      : SelectableText(displayValue(data));
}
