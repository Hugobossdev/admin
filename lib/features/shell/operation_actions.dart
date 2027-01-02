import '../../core/operations_api.dart';

class OperationInput {
  const OperationInput(
    this.key,
    this.label, {
    this.type = 'text',
    this.optional = false,
    this.choices,
    this.choiceLabels = const {},
    this.reference,
    this.minimum = 0,
    this.maximum = 100000000,
    this.helperText,
  });
  final String key, label, type;
  final bool optional;
  final List<String>? choices;
  final Map<String, String> choiceLabels;
  final AdminResource? reference;
  final int minimum, maximum;
  final String? helperText;
}

class OperationAction {
  const OperationAction(
    this.title,
    this.path,
    this.permission,
    this.fields, {
    this.method = 'POST',
    this.scoped = false,
    this.operation,
    this.defaults = const {},
    this.recoverable = false,
  });
  final String title, path, permission, method;
  final List<OperationInput> fields;
  final bool scoped, recoverable;
  final String? operation;
  final Map<String, dynamic> defaults;
}

const reasonInput = OperationInput('reason', 'Motif (3 à 500 caractères)');
const profileNames = [
  'super_admin',
  'administrateur',
  'catalogue',
  'commandes',
  'direction',
  'chef',
  'preparateur',
  'stock',
  'achats',
  'dispatcher',
  'finance',
  'marketing',
  'support',
  'auditeur',
];
const supplierFields = [
  OperationInput('name', 'Nom'),
  OperationInput('phone', 'Téléphone international (+…)'),
  OperationInput('email', 'Email', optional: true),
  OperationInput('active', 'Actif', type: 'bool'),
];
const campaignFields = [
  OperationInput('name', 'Nom'),
  OperationInput('title', 'Titre'),
  OperationInput(
    'body',
    'Message',
    type: 'multiline',
    helperText: '1 000 caractères maximum.',
  ),
  OperationInput(
    'audienceTag',
    'Étiquette CRM',
    optional: true,
    helperText: 'Sans étiquette : tous les clients consentants.',
  ),
  OperationInput(
    'couponId',
    'Coupon public',
    optional: true,
    helperText: 'Facultatif. La campagne peut être envoyée sans coupon.',
    reference: AdminResource('Coupons', '/admin/coupons', 'marketing.read', {
      'code': 'Code',
    }),
  ),
  reasonInput,
];
const campaignScheduleInput = OperationInput(
  'scheduledAt',
  'Date UTC',
  type: 'date',
  optional: true,
  helperText: 'Vide : envoi dès validation. Pour planifier, choisissez date et heure (convertie en UTC), dans les 90 jours.',
);
const couponFields = [
  OperationInput('code', 'Code'),
  OperationInput('label', 'Libellé'),
  OperationInput(
    'discount',
    'Remise en XOF',
    type: 'int',
    helperText: '0 si la remise est en pourcentage ou si seule la livraison est offerte.',
  ),
  OperationInput(
    'discountPercent',
    'Remise en % (1 à 100)',
    type: 'int',
    optional: true,
    maximum: 100,
    helperText:
        'Sur le total des articles, hors livraison. Vide : remise en francs.',
  ),
  OperationInput(
    'maxDiscount',
    'Plafond de la remise en XOF',
    type: 'int',
    optional: true,
    helperText:
        'Pour une remise en pourcentage seulement. Vide : sans plafond.',
  ),
  OperationInput('freeDelivery', 'Livraison offerte', type: 'bool'),
  OperationInput('minimumTotal', 'Minimum en XOF', type: 'int'),
  OperationInput('maxUses', 'Nombre maximal d’utilisations', type: 'int'),
  OperationInput('startsAt', 'Début (AAAA-MM-JJ)', type: 'date'),
  OperationInput(
    'expiresAt',
    'Fin (AAAA-MM-JJ)',
    type: 'date',
    helperText: 'Valable jusqu’à la fin de cette journée.',
  ),
  OperationInput('active', 'Actif', type: 'bool'),
];

const planLabels = {
  'DRAFT': 'Brouillon',
  'PUBLISHED': 'Publiée',
  'WITHDRAWN': 'Retirée',
};
List<OperationInput> planFields(String? status) => [
  const OperationInput('name', 'Nom'),
  const OperationInput('description', 'Description', optional: true),
  const OperationInput('price', 'Prix en XOF', type: 'int'),
  const OperationInput(
    'days',
    'Durée',
    type: 'int',
    choices: ['7', '30'],
    choiceLabels: {'7': '7 jours', '30': '30 jours'},
  ),
  const OperationInput('meals', 'Nombre de repas', type: 'int', maximum: 100),
  const OperationInput(
    'cap',
    'Prix de plat couvert par repas, en XOF',
    type: 'int',
    helperText: 'Au-delà, le client paie la différence.',
  ),
  const OperationInput(
    'categoryIds',
    'Catégories couvertes',
    type: 'multi',
    reference: AdminResource(
      'Catégories',
      '/admin/subscription-plans/choices',
      'marketing.read',
      {},
      search: false,
      filters: {'kind': 'categories'},
    ),
  ),
  const OperationInput('deliveryIncluded', 'Livraison comprise', type: 'bool'),
  const OperationInput(
    'deliveryDays',
    'Jours de livraison',
    type: 'multi',
    choices: ['1', '2', '3', '4', '5', '6', '7'],
    choiceLabels: {
      '1': 'lundi',
      '2': 'mardi',
      '3': 'mercredi',
      '4': 'jeudi',
      '5': 'vendredi',
      '6': 'samedi',
      '7': 'dimanche',
    },
  ),
  const OperationInput(
    'zoneIds',
    'Zones',
    type: 'multi',
    helperText: 'Aucune zone choisie : toutes les zones.',
    reference: AdminResource(
      'Zones',
      '/admin/subscription-plans/choices',
      'marketing.read',
      {},
      search: false,
      filters: {'kind': 'zones'},
    ),
  ),
  OperationInput(
    'status',
    'Statut',
    // Une formule publiée se retire ; elle ne redevient pas un brouillon.
    choices: [
      if (status == null || status == 'DRAFT') 'DRAFT',
      'PUBLISHED',
      'WITHDRAWN',
    ],
    choiceLabels: planLabels,
    helperText: 'Seule une formule publiée est proposée aux clients.',
  ),
  reasonInput,
];

List<OperationAction> operationsFor(
  String path,
  Map<String, dynamic>? row,
  String role,
) {
  final id = row?['id'] ?? row?['userId'];
  if (path == '/admin/purchase-orders') {
    return row == null
        ? [
            OperationAction(
              'Nouvel achat',
              path,
              'purchases.write',
              const [],
              scoped: true,
            ),
          ]
        : [];
  }
  if (path == '/admin/suppliers') {
    return [
      OperationAction(
        row == null ? 'Nouveau fournisseur' : 'Modifier',
        row == null ? path : '$path/$id',
        'purchases.write',
        [...supplierFields, reasonInput],
        recoverable: true,
        defaults: {'expectedVersion': row?['version'] ?? 0},
        method: row == null ? 'POST' : 'PUT',
      ),
    ];
  }
  if (path == '/admin/coupons') {
    if (row?['ownerId'] != null) return [];
    return [
      OperationAction(
        row == null ? 'Nouveau coupon' : 'Modifier',
        row == null ? path : '$path/$id',
        'marketing.write',
        [...couponFields, reasonInput],
        method: row == null ? 'POST' : 'PUT',
        recoverable: true,
        defaults: {'expectedVersion': row?['version'] ?? 0},
      ),
    ];
  }
  if (path == '/admin/subscription-plans') {
    return [
      OperationAction(
        row == null ? 'Nouvelle formule' : 'Modifier',
        row == null ? path : '$path/$id',
        'marketing.write',
        planFields(row?['status'] as String?),
        method: row == null ? 'POST' : 'PATCH',
        recoverable: true,
        defaults: {
          'expectedVersion': row?['version'] ?? 0,
          'description': '',
          'deliveryIncluded': false,
        },
      ),
    ];
  }
  if (path == '/admin/campaigns') {
    return row == null || row['status'] == 'DRAFT'
        ? [
            OperationAction(
              row == null ? 'Nouveau brouillon' : 'Modifier le brouillon',
              row == null ? path : '$path/$id',
              'marketing.write',
              campaignFields,
              method: row == null ? 'POST' : 'PUT',
              recoverable: true,
              defaults: {
                'expectedVersion': row?['version'] ?? 0,
                'audienceTag': null,
                'couponId': null,
              },
            ),
          ]
        : [];
  }
  if (path == '/admin/staff') {
    return [
      if (row != null)
        OperationAction(
          'Configurer l’accès',
          '$path/$id/security',
          'iam.manage',
          const [],
          method: 'GET',
        ),
      if (row != null)
        OperationAction(
          'Droits',
          '$path/$id/permissions',
          'iam.manage',
          const [],
          method: 'GET',
        ),
      OperationAction(
        row == null ? 'Créer un membre' : 'Modifier le membre',
        row == null ? path : '$path/$id',
        'iam.manage',
        [
          const OperationInput('displayName', 'Nom'),
          if (row == null) const OperationInput('email', 'Email'),
          const OperationInput('role', 'Rôle', choices: ['ADMIN', 'STAFF']),
          OperationInput(
            'adminProfile',
            row?['adminProfile'] == 'legacy_staff'
                ? 'Profil métier (vide : conserver le profil historique)'
                : 'Profil métier',
            choices: profileNames,
            optional: row?['adminProfile'] == 'legacy_staff',
          ),
          const OperationInput(
            'kitchenId',
            'Cuisine (obligatoire pour STAFF)',
            optional: true,
            reference: AdminResource('Cuisines', '/admin/kitchens', '', {
              'name': 'Cuisine',
            }),
          ),

          if (row != null) ...[
            const OperationInput('active', 'Actif', type: 'bool'),
            reasonInput,
          ],
        ],
        method: row == null ? 'POST' : 'PATCH',
      ),
    ];
  }
  if (row == null) return [];
  if (path == '/admin/purchase-orders' && row['status'] == 'ORDERED') {
    return [
      OperationAction(
        'Réceptionner la totalité',
        '$path/$id/receive',
        'purchases.write',
        [reasonInput],
        scoped: true,
        operation: 'purchase.receive',
      ),
    ];
  }
  if (path == '/admin/drivers') {
    return [
      if (row['status'] == 'APPROVED' || row['status'] == 'SUSPENDED')
        OperationAction(
          row['status'] == 'APPROVED'
              ? 'Suspendre le livreur'
              : 'Réactiver le livreur',
          '$path/$id/${row['status'] == 'APPROVED' ? 'suspend' : 'reactivate'}',
          'drivers.write',
          [reasonInput],
        ),
      if (row['status'] == 'APPROVED' || row['status'] == 'SUSPENDED')
        OperationAction(
          'Modifier le dossier',
          '$path/$id',
          'drivers.write',
          const [
            OperationInput('city', 'Ville'),
            OperationInput(
              'vehicleType',
              'Véhicule',
              choices: ['MOTORCYCLE', 'BICYCLE', 'CAR'],
              choiceLabels: {
                'MOTORCYCLE': 'Moto',
                'BICYCLE': 'Vélo',
                'CAR': 'Voiture',
              },
            ),
            OperationInput(
              'vehiclePlate',
              'Immatriculation',
              optional: true,
              helperText: 'Inutile pour un vélo.',
            ),
            reasonInput,
          ],
          method: 'PATCH',
        ),
      if (row['status'] == 'SUBMITTED') ...[
        OperationAction(
          'Approuver le dossier',
          '$path/$id/approve',
          'drivers.write',
          [reasonInput],
        ),
        OperationAction(
          'Rejeter le dossier',
          '$path/$id/reject',
          'drivers.write',
          [reasonInput],
        ),
      ],
    ];
  }
  if (path == '/admin/dispatch/jobs' &&
      [
        'UNASSIGNED',
        'OFFERED',
        'ASSIGNED',
        'TO_PICKUP',
        'AT_PICKUP',
      ].contains(row['status'])) {
    return [
      for (final op
          in (['UNASSIGNED', 'OFFERED'].contains(row['status'])
              ? ['offer', 'assign']
              : ['reassign']))
        OperationAction(
          {
            'offer': 'Proposer à un livreur',
            'assign': 'Attribuer',
            'reassign': 'Transférer',
          }[op]!,
          '$path/$id/${op == 'offer' ? 'offers' : op}',
          'dispatch.write',
          [
            OperationInput(
              'driverId',
              'Livreur',
              reference: AdminResource(
                'Livreurs',
                '$path/$id/candidates',
                'dispatch.write',
                {'fullName': 'Nom'},
                offset: true,
                search: false,
              ),
            ),
            if (op != 'offer') reasonInput,
            if (op == 'offer')
              const OperationInput(
                'expiresInSeconds',
                'Validité (15–300 s)',
                type: 'int',
              ),
          ],
          scoped: true,
          operation: 'dispatch.$op',
          defaults: op == 'offer' ? const {'expiresInSeconds': 60} : const {},
        ),
    ];
  }
  // EXPRESS last mile: a dispatcher closes a failed delivery after pickup.
  if (path == '/admin/dispatch/jobs' &&
      ['PICKED_UP', 'TO_DROPOFF', 'ARRIVED'].contains(row['status'])) {
    return [
      OperationAction(
        'Déclarer l’échec de livraison',
        '$path/$id/fail',
        'dispatch.write',
        const [reasonInput],
        scoped: true,
      ),
    ];
  }
  return [];
}
