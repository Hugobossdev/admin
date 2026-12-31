import 'package:flutter/material.dart';

import '../../../ui/admin_tokens.dart';

/// Vocabulaire de la gestion des commandes : libellés et couleurs des statuts
/// opérationnels calculés par le serveur (jamais recalculés ici), motifs
/// d'annulation, moyens de paiement et événements de chronologie.

const _ink = AdminColors.ink;
const _muted = AdminColors.muted;
const _coral = AdminColors.brand;
const _success = AdminColors.success;
const _warning = AdminColors.warning;
const _danger = AdminColors.error;
const _violet = AdminColors.info;
const _blue = AdminColors.info;

class OperationalStatusStyle {
  const OperationalStatusStyle(this.label, this.color, this.icon);
  final String label;
  final Color color;
  final IconData icon;
}

/// Ordre du cycle de vie : sert aux filtres et à la frise de progression.
const operationalStatusOrder = [
  'new',
  'pending_confirmation',
  'confirmed',
  'preparing',
  'ready',
  'driver_assigned',
  'in_delivery',
  'delivered',
  'cancelled',
  'delivery_failed',
];

const operationalStatusStyles = {
  'new': OperationalStatusStyle('Nouvelle', _blue, Icons.fiber_new_outlined),
  'pending_confirmation': OperationalStatusStyle(
    'À confirmer',
    _warning,
    Icons.hourglass_top_rounded,
  ),
  'confirmed': OperationalStatusStyle(
    'Confirmée',
    _coral,
    Icons.check_circle_outline,
  ),
  'preparing': OperationalStatusStyle(
    'En préparation',
    _violet,
    Icons.soup_kitchen_outlined,
  ),
  'ready': OperationalStatusStyle(
    'Prête',
    _success,
    Icons.inventory_2_outlined,
  ),
  'driver_assigned': OperationalStatusStyle(
    'Livreur affecté',
    _blue,
    Icons.badge_outlined,
  ),
  'in_delivery': OperationalStatusStyle(
    'En livraison',
    _coral,
    Icons.delivery_dining_outlined,
  ),
  'delivered': OperationalStatusStyle('Livrée', _success, Icons.task_alt),
  'cancelled': OperationalStatusStyle('Annulée', _muted, Icons.block),
  'delivery_failed': OperationalStatusStyle(
    'Échec de livraison',
    _danger,
    Icons.report_gmailerrorred_outlined,
  ),
};

OperationalStatusStyle operationalStyle(String status) =>
    operationalStatusStyles[status] ??
    const OperationalStatusStyle('Statut inconnu', _muted, Icons.help_outline);

/// Étapes de la frise (le chemin nominal) ; annulée/échec s'affichent à part.
const progressSteps = [
  ('new', 'Reçue'),
  ('pending_confirmation', 'À confirmer'),
  ('confirmed', 'Confirmée'),
  ('preparing', 'Préparation'),
  ('ready', 'Prête'),
  ('driver_assigned', 'Livreur'),
  ('in_delivery', 'En livraison'),
  ('delivered', 'Livrée'),
];

const cancelReasons = {
  'CUSTOMER_REQUEST': 'Demande du client',
  'PRODUCT_UNAVAILABLE': 'Produit indisponible',
  'PAYMENT_NOT_CONFIRMED': 'Paiement non confirmé',
  'ADDRESS_OUT_OF_ZONE': 'Adresse hors zone',
  'CUSTOMER_UNREACHABLE': 'Client injoignable',
  'DUPLICATE': 'Doublon',
  'FRAUD_SUSPECTED': 'Suspicion de fraude',
  'KITCHEN_CLOSED': 'Fermeture cuisine',
  'OTHER': 'Autre (préciser)',
};

const paymentMethodLabels = {
  'paydunya': 'Mobile Money · PayDunya',
  'saspay': 'Mobile Money · SasPay',
  'cash': 'Paiement à la livraison',
  'free': 'Offert',
  'mock': 'Simulation (test)',
};

/// Référence technique posée à la création d'une tentative (pas encore celle
/// du prestataire) : à ne pas montrer à l'opérateur. Les préfixes PayDunya
/// restent reconnus pour les paiements historiques.
bool isTechnicalPaymentReference(String reference) =>
    reference.isEmpty ||
    reference.startsWith('saspay_creating_') ||
    reference.startsWith('paydunya_creating_');

const paymentChannelLabels = {
  'orange-money-ci': 'Orange Money',
  'mtn-ci': 'MTN MoMo',
  'moov-ci': 'Moov Money',
  'wave-ci': 'Wave',
  'card': 'Carte bancaire',
};

/// « Orange Money · SasPay » quand le client a choisi un canal ; sinon le moyen seul.
/// `sandbox` ajoute « (test) » : paiement de test, aucun débit réel.
String paymentMethodLabel(
  String method, {
  String channel = '',
  bool sandbox = false,
}) {
  final channelLabel = paymentChannelLabels[channel];
  final base =
      channelLabel != null && (method == 'paydunya' || method == 'saspay')
      ? '$channelLabel · ${method == 'saspay' ? 'SasPay' : 'PayDunya'}'
      : paymentMethodLabels[method] ?? (method.isEmpty ? '—' : method);
  return sandbox ? '$base (test)' : base;
}

const paymentStatusLabels = {
  'PENDING': 'En attente',
  'PROCESSING': 'En cours',
  'SUCCEEDED': 'Confirmé',
  'FAILED': 'Échoué',
  'CANCELED': 'Annulé',
  'PARTIALLY_REFUNDED': 'Remboursé partiellement',
  'REFUNDED': 'Remboursé',
};

String paymentStatusLabel(String status, {String method = ''}) {
  if (status == 'PENDING' && method == 'cash') return 'À encaisser à la remise';
  if (method == 'free') {
    if (status == 'SUCCEEDED') return 'Rien à payer';
    if (status == 'REFUNDED') return 'Annulée, rien à rembourser';
  }
  return paymentStatusLabels[status] ?? status;
}

Color paymentStatusColor(String status) => switch (status) {
  'SUCCEEDED' => _success,
  'FAILED' || 'CANCELED' => _danger,
  'REFUNDED' || 'PARTIALLY_REFUNDED' => _violet,
  _ => _warning,
};

const sortLabels = {
  'created_desc': 'Plus récentes',
  'created_asc': 'Plus anciennes',
  'total_desc': 'Montant décroissant',
  'total_asc': 'Montant croissant',
};

/// Libellés de la chronologie. Un type inconnu reste affiché tel quel :
/// l'historique n'est jamais filtré silencieusement.
const timelineLabels = {
  'order.created': 'Commande reçue',
  'payment.intent_created': 'Paiement initié',
  'payment.succeeded': 'Paiement confirmé',
  'payment.failed': 'Paiement échoué',
  'order.confirmed': 'Commande enregistrée',
  'order.accepted': 'Commande confirmée par l’équipe',
  'order.preparing': 'Préparation commencée',
  'kds.updated': 'Suivi de production mis à jour',
  'order.ready': 'Commande prête',
  'delivery.offered': 'Mission proposée',
  'delivery.assigned': 'Livreur affecté',
  'delivery.reassigned': 'Livreur réaffecté',
  'delivery.at_pickup': 'Livreur en cuisine',
  'delivery.picked_up': 'Commande récupérée',
  'delivery.to_dropoff': 'En route vers le client',
  'delivery.arrived': 'Livreur arrivé',
  'delivery.delivered': 'Commande livrée',
  'delivery.failed': 'Échec de livraison',
  'order.canceled': 'Commande annulée',
  'order.payment_expired': 'Annulée : délai de paiement dépassé',
  'order.stock_loss': 'Stock consommé enregistré en perte',
  'payment.refund_pending': 'Remboursement demandé',
  'payment.refund_manual_required': 'Remboursement à exécuter à la main',
  'payment.refund_manual_confirmed': 'Remboursement confirmé manuellement',
  'payment.refunded': 'Remboursement effectué',
  'payment.orphan_paid': 'Paiement reçu après clôture : à rembourser',
  'payment.reconciliation_required':
      'Paiement non vérifié : à contrôler dans SasPay',
  'delivery.return_required': 'Retour en cuisine demandé',
  'delivery.returned': 'Colis revenu en cuisine',
  'order.acceptance_late': 'Alerte : confirmation en retard',
  'order.preparation_late': 'Alerte : préparation en retard',
  'order.unassigned_late': 'Alerte : commande prête sans livreur',
  'order.pickup_late': 'Alerte : commande non retirée par le livreur',
  'order.return_late': 'Alerte : retour en cuisine non confirmé',
  'order.delivery_late': 'Alerte : livraison en retard',
  'order.incident_opened': 'Incident ouvert',
  'order.incident_taken': 'Incident pris en charge',
  'order.incident_resolved': 'Incident résolu',
  'order.incident_closed': 'Incident clôturé',
  'order.incident_reopened': 'Incident rouvert',
};

/// Retards détectés par le serveur.
const delayLabels = {
  'order.acceptance_late': 'Confirmation en retard',
  'order.preparation_late': 'Préparation en retard',
  'order.unassigned_late': 'Sans livreur',
  'order.pickup_late': 'Retrait en retard',
  'order.return_late': 'Retour non confirmé',
  'order.delivery_late': 'Livraison en retard',
};

/// Pourquoi une commande prête n'a pas de livreur (`cause` de l'alerte).
const unassignedCauses = {
  'NO_ANSWER': 'aucun livreur n’a répondu',
  'CASH_LIMIT': 'tous au plafond d’espèces',
  'ALL_BUSY': 'tous en mission',
  'NO_DRIVER_AVAILABLE': 'aucun livreur disponible',
};

/// Libellé d'un retard de la fiche, avec sa cause quand le serveur la donne.
String delayText(Map<String, dynamic> delay) {
  final type = '${delay['type'] ?? ''}';
  final cause = unassignedCauses[delay['cause']];
  final label = delayLabels[type] ?? type;
  return cause == null ? label : '$label : $cause';
}

/// Types d'incident qu'un membre de l'équipe peut déclarer (les 9 du cahier des charges + Autre).
const staffIncidentTypes = {
  'PRODUCT_UNAVAILABLE': 'Produit indisponible',
  'ORDER_ERROR': 'Erreur de commande',
  'ADDRESS_INCORRECT': 'Adresse incorrecte',
  'CUSTOMER_UNREACHABLE': 'Client injoignable',
  'DRIVER_UNAVAILABLE': 'Livreur indisponible',
  'DELIVERY_DELAY': 'Retard de livraison',
  'PAYMENT_NOT_CONFIRMED': 'Paiement non confirmé',
  'ORDER_NOT_PICKED_UP': 'Commande non récupérée',
  'DELIVERY_FAILED': 'Échec de livraison',
  'OTHER': 'Autre',
};

const incidentStatusLabels = {
  'OPEN': 'Ouvert',
  'IN_PROGRESS': 'En cours',
  'RESOLVED': 'Résolu',
  'CLOSED': 'Clôturé',
};

Color incidentStatusColor(String status) => switch (status) {
  'OPEN' => _danger,
  'IN_PROGRESS' => _warning,
  'RESOLVED' => _success,
  _ => _muted,
};

const incidentSourceLabels = {
  'DRIVER': 'Livreur',
  'STAFF': 'Équipe',
  'SYSTEM': 'Automatique',
};

/// Écarts relevés par le rapprochement du Core API ; un identifiant peut suivre « : ».
String reconciliationIssueLabel(String issue) {
  final code = issue.split(':').first;
  return const {
        'ORDER_MISSING': 'Commande introuvable',
        'AMOUNT_MISMATCH': 'Montant payé différent du total de la commande',
        'REFUND_EXCEEDS_CAPTURE': 'Remboursements supérieurs au montant payé',
        'REFUND_STATUS_MISMATCH':
            'Paiement marqué remboursé sans remboursement intégral',
        'LEDGER_MISSING': 'Écriture d’encaissement absente',
        'CAPTURE_LEDGER_MISMATCH': 'Écriture d’encaissement incohérente',
        'REFUND_LEDGER_MISMATCH': 'Écriture de remboursement incohérente',
      }[code] ??
      issue;
}

String timelineLabel(String type) => timelineLabels[type] ?? type;

Color timelineColor(String type) {
  if (type.contains('failed') ||
      type.contains('late') ||
      type.contains('incident_opened') ||
      type.contains('return_required') ||
      type.contains('canceled') ||
      type.contains('expired') ||
      type.contains('loss')) {
    return _danger;
  }
  if (type.contains('refund')) return _violet;
  if (type.contains('succeeded') ||
      type.contains('delivered') ||
      type.contains('accepted') ||
      type.contains('ready')) {
    return _success;
  }
  return _ink;
}

/// Badge de statut opérationnel, identique dans la liste et la fiche.
class OperationalStatusBadge extends StatelessWidget {
  const OperationalStatusBadge({required this.status, super.key});
  final String status;

  @override
  Widget build(BuildContext context) {
    final style = operationalStyle(status);
    return Semantics(
      label: 'Statut : ${style.label}',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: style.color.withValues(alpha: .11),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(style.icon, size: 13, color: style.color),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                style.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: style.color,
                  fontWeight: FontWeight.w800,
                  fontSize: 11,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String shortOrderId(String id) =>
    id.length > 8 ? '#${id.substring(0, 8).toUpperCase()}' : '#$id';

String formatDateTime(DateTime? value) {
  if (value == null) return '—';
  final local = value.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(local.day)}/${two(local.month)}/${local.year} ${two(local.hour)}:${two(local.minute)}';
}

String formatTime(DateTime? value) {
  if (value == null) return '—';
  final local = value.toLocal();
  return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
}
