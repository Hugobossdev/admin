import 'package:flutter/material.dart';

final _isoDate = RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}');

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
