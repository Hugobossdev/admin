import '../../core/operations_api.dart';

class OperationInput {
  const OperationInput(
    this.key,
    this.label, {
    this.type = 'text',
    this.optional = false,
    this.choices,
    this.reference,
  });
  final String key, label, type;
  final bool optional;
  final List<String>? choices;
  final AdminResource? reference;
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
  });
  final String title, path, permission, method;
  final List<OperationInput> fields;
  final bool scoped;
  final String? operation;
  final Map<String, dynamic> defaults;
}

const reasonInput = OperationInput('reason', 'Motif (3 à 500 caractères)');
const profileNames = [
  'super_admin',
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
  OperationInput('body', 'Message', type: 'multiline'),
];
const couponFields = [
  OperationInput('code', 'Code'),
  OperationInput('label', 'Libellé'),
  OperationInput('discount', 'Remise en XOF', type: 'int'),
  OperationInput('freeDelivery', 'Livraison offerte', type: 'bool'),
  OperationInput('minimumTotal', 'Minimum en XOF', type: 'int'),
  OperationInput('maxUses', 'Nombre maximal d’utilisations', type: 'int'),
  OperationInput('startsAt', 'Début (date ISO 8601)', type: 'date'),
  OperationInput('expiresAt', 'Fin (date ISO 8601)', type: 'date'),
  OperationInput('active', 'Actif', type: 'bool'),
];

List<OperationAction> operationsFor(
  String path,
  Map<String, dynamic>? row,
  String role,
) {
  final id = row?['id'] ?? row?['userId'];
  if (path == '/admin/suppliers') {
    return [
      OperationAction(
        row == null ? 'Nouveau fournisseur' : 'Modifier',
        row == null ? path : '$path/$id',
        'purchases.write',
        supplierFields,
        method: row == null ? 'POST' : 'PUT',
      ),
    ];
  }
  if (path == '/admin/coupons') {
    return [
      OperationAction(
        row == null ? 'Nouveau coupon' : 'Modifier',
        row == null ? path : '$path/$id',
        'marketing.write',
        couponFields,
        method: row == null ? 'POST' : 'PUT',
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
            ),
            if (row != null)
              OperationAction('Archiver', '$path/$id', 'marketing.write', [
                reasonInput,
              ], method: 'DELETE'),
          ]
        : [];
  }
  if (path == '/admin/staff') {
    return [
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
          if (row == null)
            const OperationInput(
              'password',
              'Mot de passe (12 caractères minimum)',
              type: 'password',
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
      !['DELIVERED', 'FAILED', 'CANCELLED'].contains(row['status'])) {
    return [
      for (final op in ['offer', 'assign', 'reassign'])
        OperationAction(
          {
            'offer': 'Proposer à un livreur',
            'assign': 'Attribuer',
            'reassign': 'Transférer',
          }[op]!,
          '$path/$id/${op == 'offer' ? 'offers' : op}',
          'dispatch.write',
          [
            const OperationInput(
              'driverId',
              'Livreur',
              reference: AdminResource(
                'Livreurs',
                '/admin/drivers',
                'drivers.read',
                {'fullName': 'Nom'},
                offset: true,
                search: false,
              ),
            ),
            if (op != 'offer') reasonInput,
          ],
          scoped: true,
          operation: 'dispatch.$op',
        ),
    ];
  }
  return [];
}
