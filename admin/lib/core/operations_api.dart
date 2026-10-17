import 'admin_api.dart';

/// Describes existing Core API resources; does not introduce business states.
class AdminResource {
  const AdminResource(
    this.title,
    this.path,
    this.permission,
    this.columns, {
    this.offset = false,
    this.search = true,
    this.scoped = false,
    this.detail = false,
    this.note,
  });
  final String title, path, permission;
  final Map<String, String> columns;
  final bool offset, search, scoped, detail;
  final String? note;
}

const operationResources = <int, List<AdminResource>>{
  6: [
    AdminResource('Cuisines', '/admin/kitchens', '', {
      'name': 'Cuisine',
    }, search: false),
    AdminResource('Fournisseurs', '/admin/suppliers', 'purchases.read', {
      'name': 'Nom',
      'phone': 'Téléphone',
      'email': 'Email',
      'active': 'Actif',
    }),
    AdminResource('Achats', '/admin/purchase-orders', 'purchases.read', {
      'id': 'Référence',
      'status': 'Statut',
      'createdAt': 'Création',
    }, scoped: true),
  ],
  7: [
    AdminResource(
      'Missions',
      '/admin/dispatch/jobs',
      'dispatch.read',
      {
        'orderId': 'Commande',
        'status': 'Livraison',
        'driverId': 'Livreur',
        'fee': 'Rémunération prévue (XOF)',
      },
      offset: true,
      search: false,
      scoped: true,
      detail: true,
    ),
  ],
  8: [
    AdminResource(
      'Livreurs',
      '/admin/drivers',
      'drivers.read',
      {
        'fullName': 'Nom',
        'city': 'Ville',
        'status': 'Dossier',
        'availability': 'Disponibilité',
      },
      offset: true,
      search: false,
      detail: true,
    ),
  ],
  10: [
    AdminResource('Clients', '/admin/customers', 'customers.read', {
      'displayName': 'Nom',
      'email': 'Email',
      'phone': 'Téléphone',
      'completedOrders': 'Commandes terminées',
      'totalSpent': 'Total dépensé (XOF)',
    }),
  ],
  11: [
    AdminResource('Coupons', '/admin/coupons', 'marketing.read', {
      'code': 'Code',
      'label': 'Libellé',
      'discount': 'Remise (XOF)',
      'active': 'Actif',
      'expiresAt': 'Expiration',
    }),
    AdminResource('Campagnes', '/admin/campaigns', 'marketing.read', {
      'name': 'Nom',
      'title': 'Titre',
      'body': 'Message',
      'status': 'Statut',
    }, note: 'Brouillons uniquement : aucun envoi de campagne n’est simulé.'),
  ],
  12: [
    AdminResource('Personnel', '/admin/staff', 'iam.manage', {
      'displayName': 'Nom',
      'email': 'Email',
      'role': 'Rôle',
      'adminProfile': 'Profil métier',
      'active': 'Actif',
    }),
  ],
  14: [
    AdminResource('Audit', '/admin/audit-logs', 'audit.read', {
      'createdAt': 'Date',
      'action': 'Action',
      'resourceId': 'Ressource',
      'reason': 'Motif',
    }),
  ],
  17: [
    AdminResource(
      'Assistance',
      '/admin/support/tickets',
      'support.read',
      {
        'subject': 'Sujet',
        'status': 'Statut',
        'createdAt': 'Création',
        'deletionRequested': 'Demande de suppression',
      },
      scoped: true,
      detail: true,
      note: 'Une revue de compte ou la résolution d’un ticket ne supprime pas effectivement le compte.',
    ),
  ],
};

class AdminResourcePage {
  const AdminResourcePage(this.items, this.hasMore);
  final List<Map<String, dynamic>> items;
  final bool hasMore;
}

extension AdminOperationsApi on AdminApiClient {
  Future<AdminResourcePage> fetchResource(
    AdminResource resource, {
    int page = 1,
    String search = '',
  }) async {
    final query = <String, String>{
      'limit': resource.offset ? '26' : '25',
      if (resource.offset) 'offset': '${(page - 1) * 25}' else 'page': '$page',
      if (resource.search && search.trim().isNotEmpty) 'search': search.trim(),
    };
    final payload = await get(
      '${resource.path}?${Uri(queryParameters: query).query}',
      authenticated: true,
    );
    final dynamic rows = resource.offset
        ? payload
        : (payload is Map ? payload['items'] : null);
    if (rows is! List ||
        rows.any((row) => row is! Map<String, dynamic>) ||
        (!resource.offset &&
            (payload is! Map || payload['hasMore'] is! bool))) {
      throw const AdminApiException(
        502,
        'INVALID_RESOURCE',
        'Réponse du serveur invalide.',
      );
    }
    return AdminResourcePage(
      rows.cast<Map<String, dynamic>>().take(25).toList(),
      resource.offset ? rows.length > 25 : payload['hasMore'] as bool,
    );
  }
}
