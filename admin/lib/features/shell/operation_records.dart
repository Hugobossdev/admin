import 'package:flutter/material.dart';

String displayValue(dynamic value) => value == null
    ? 'Non renseigné'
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
