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

/// Cellule d'une ligne de mission : nom du livreur, état cuisine et attente
/// lisibles sans ouvrir la mission. Les anciennes réponses (sans ces champs)
/// retombent sur l'identifiant ou « — ».
String missionValue(String key, Map<String, dynamic> row, DateTime now) {
  String time(DateTime t) =>
      '${t.toLocal().hour.toString().padLeft(2, '0')}:${t.toLocal().minute.toString().padLeft(2, '0')}';
  switch (key) {
    case 'driverId':
      return row['driverName'] is String
          ? row['driverName'] as String
          : row['driverId'] == null
          ? 'Non attribuée'
          : dispatchLabel(row['driverId']);
    case 'district':
      return row['district'] is String && (row['district'] as String).isNotEmpty
          ? row['district'] as String
          : '—';
    case 'productionStatus':
      final status = row['productionStatus'];
      if (status == null) return '—';
      final eta = DateTime.tryParse('${row['estimatedReadyAt']}');
      return ['QUEUED', 'PREPARING'].contains(status) && eta != null
          ? '${dispatchLabel(status)} · vers ${time(eta)}'
          : dispatchLabel(status);
    case 'createdAt':
      final created = DateTime.tryParse('${row['createdAt']}');
      if (created == null) return '—';
      if (['DELIVERED', 'FAILED'].contains(row['status'])) return time(created);
      final minutes = now.difference(created).inMinutes;
      if (minutes >= 24 * 60) {
        // Au-delà d'un jour, l'heure seule tromperait : on donne la date.
        final local = created.toLocal();
        return '${minutes ~/ (24 * 60)} j · depuis le ${local.day.toString().padLeft(2, '0')}/${local.month.toString().padLeft(2, '0')}';
      }
      final wait = minutes < 60
          ? '$minutes min'
          : '${minutes ~/ 60} h ${(minutes % 60).toString().padLeft(2, '0')}';
      return '$wait · depuis ${time(created)}';
  }
  return dispatchLabel(row[key]);
}
