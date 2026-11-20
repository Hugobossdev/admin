import '../shell/operation_records.dart';

String dispatchLabel(Object? value) =>
    const {
      'CONFIRMED': 'Confirmée',
      'CREATED': 'Créée',
      'FULFILLING': 'En cours',
      'COMPLETED': 'Terminée',
      'REFUNDED': 'Remboursée',
      'PROCESSING': 'Traitement en cours',
      'UNASSIGNED': 'À attribuer',
      'OFFERED': 'Offres en cours',
      'ASSIGNED': 'Attribuée',
      'TO_PICKUP': 'Vers la cuisine',
      'AT_PICKUP': 'À la cuisine',
      'PICKED_UP': 'Retirée',
      'TO_DROPOFF': 'Vers le client',
      'ARRIVED': 'Chez le client',
      'DELIVERED': 'Livrée',
      'FAILED': 'Échouée',
      'RETURN_REQUIRED': 'Retour nécessaire',
      'PENDING': 'En attente',
      'ACCEPTED': 'Acceptée',
      'REJECTED': 'Refusée',
      'CANCELED': 'Annulée',
      'EXPIRED': 'Expirée',
      'VALID': 'Valide',
      'NONE': 'Non émis',
      'LOCKED': 'Essais épuisés',
      'APPROVED': 'Approuvé',
      'SUBMITTED': 'À examiner',
      'DRAFT': 'Brouillon',
      'SUSPENDED': 'Suspendu',
      'AVAILABLE': 'Disponible',
      'OFFLINE': 'Hors ligne',
      'BUSY': 'En mission',
      'READY': 'Prête',
      'HANDED_OFF': 'Remise au livreur',
      'PREPARING': 'En préparation',
      'QUEUED': 'En attente',
      'SUCCEEDED': 'Payée',
      'PARTIALLY_REFUNDED': 'Partiellement remboursée',
      'FRESH': 'Position récente',
      'STALE': 'Position périmée',
      'INACTIVE': 'Aucune mission active',
      'NOT_AUTHORIZED': 'Suivi non autorisé',
      'UNAVAILABLE': 'Aucune position disponible',
      'IDENTITY': 'Identité',
      'LICENSE': 'Permis',
      'ATTESTATION': 'Attestation',
      'VEHICLE': 'Véhicule',
      'BREAKDOWN': 'Panne',
      'ACCIDENT': 'Accident',
      'CUSTOMER_UNREACHABLE': 'Client injoignable',
      'ADDRESS_ISSUE': 'Adresse introuvable',
      'DAMAGED_ORDER': 'Commande abîmée',
      'OTHER': 'Autre',
      'OPEN': 'Ouvert',
      'MOTORCYCLE': 'Moto',
      'BICYCLE': 'Vélo',
      'CAR': 'Voiture',
    }[value] ??
    (value == null ? 'Non renseigné' : shortenIds('$value'));

String candidateReason(Map<String, dynamic> row, {bool offer = false}) {
  final reasons = (row['reasons'] as List? ?? [])
      .map(
        (r) =>
            const {
              'INACTIVE_ACCOUNT': 'compte inactif',
              'NOT_APPROVED': 'dossier non approuvé',
              'NOT_AVAILABLE': 'indisponible',
              'STALE_PRESENCE': 'inactif depuis trop longtemps',
              'ACTIVE_DELIVERY': 'mission active',
              'CASH_LIMIT': "trop d'espèces à remettre",
              'CURRENT_DRIVER': 'livreur actuel',
            }[r] ??
            '$r',
      )
      .toList();
  if (offer && row['pendingOffer'] == true) reasons.add('offre déjà en cours');
  return reasons.isEmpty
      ? ' · ${row['city'] ?? ''}'
      : ' · ${reasons.join(', ')}';
}
