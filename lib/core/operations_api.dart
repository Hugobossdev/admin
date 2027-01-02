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
    this.filters = const {},
  });
  final String title, path, permission;
  final Map<String, String> columns;
  final bool offset, search, scoped, detail;
  final String? note;
  final Map<String, String> filters;
}

const operationResources = <int, List<AdminResource>>{
  6: [
    AdminResource('Cuisines', '/admin/kitchens', 'kitchens.read', {
      'name': 'Cuisine',
    }, search: false),
    AdminResource('Fournisseurs', '/admin/suppliers', 'purchases.read', {
      'name': 'Nom',
      'phone': 'Téléphone',
      'email': 'Email',
      'active': 'Actif',
    }),
    AdminResource(
      'Achats',
      '/admin/purchase-orders',
      'purchases.read',
      {'id': 'Référence', 'status': 'Statut', 'createdAt': 'Création'},
      scoped: true,
      detail: true,
      search: false,
    ),
  ],
  7: [
    AdminResource(
      'Missions',
      '/admin/dispatch/jobs',
      'dispatch.read',
      // Ce qu'un répartiteur trie d'un coup d'œil ; la rémunération reste dans la mission.
      {
        'orderId': 'Commande',
        'status': 'Livraison',
        'productionStatus': 'Cuisine',
        'createdAt': 'En attente',
        'district': 'Zone',
        'driverId': 'Livreur',
      },
      offset: true,
      search: false,
      scoped: true,
      detail: true,
    ),
    AdminResource(
      'Historique des missions',
      '/admin/dispatch/jobs',
      'dispatch.read',
      {'orderId': 'Commande', 'status': 'Livraison', 'driverId': 'Livreur'},
      offset: true,
      search: false,
      scoped: true,
      detail: true,
      filters: {'view': 'history'},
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
        'lastSeenAt': 'Dernière activité',
      },
      offset: true,
      search: false,
      detail: true,
    ),
  ],
  10: [
    AdminResource('Clients', '/admin/customers', 'customers.read', {
      'id': 'Identifiant',
      'displayName': 'Nom',
      'email': 'Email',
      'phone': 'Téléphone',
      'completedOrders': 'Commandes terminées',
      'totalSpent': 'Total dépensé (XOF)',
    }, detail: true),
  ],
  11: [
    AdminResource('Coupons', '/admin/coupons', 'marketing.read', {
      'code': 'Code',
      'label': 'Libellé',
      'discount': 'Remise (XOF)',
      'discountPercent': 'Remise (%)',
      'maxDiscount': 'Plafond (XOF)',
      'active': 'Actif',
      'expiresAt': 'Expiration',
    }),
    AdminResource(
      'Campagnes',
      '/admin/campaigns',
      'marketing.read',
      {
        'name': 'Nom',
        'title': 'Titre',
        'body': 'Message',
        'status': 'Statut',
        'scheduledAt': 'Date prévue',
        'archivedAt': 'Archivage',
      },
      detail: true,
      note: 'Validez une audience consentante depuis le détail. Les résultats distinguent acceptation, échec et résultat inconnu.',
    ),
    AdminResource(
      'Formules',
      '/admin/subscription-plans',
      'marketing.read',
      {
        'name': 'Nom',
        'price': 'Prix (XOF)',
        'days': 'Durée (jours)',
        'meals': 'Repas',
        'cap': 'Plafond par repas (XOF)',
        'deliveryIncluded': 'Livraison comprise',
        'status': 'Statut',
      },
      note: 'Abonnements repas. Modifier ou retirer une formule ne change pas les périodes déjà payées.',
    ),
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
      'actorName': 'Responsable',
      'action': 'Action',
      'resourceId': 'Ressource',
      'reason': 'Motif',
      'before': 'Avant',
      'after': 'Après',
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
    Map<String, String> extra = const {},
  }) async {
    final query = <String, String>{
      ...resource.filters,
      ...extra,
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

extension AdminDriversApi on AdminApiClient {
  /// Nombre de dossiers livreur en attente d'examen (SUBMITTED), calculé par le serveur.
  Future<int> driversToReview() async {
    final data = await get('/admin/drivers/to-review', authenticated: true);
    final count = data is Map ? data['toReview'] : null;
    if (count is! int || count < 0) {
      throw const AdminApiException(
        502,
        'INVALID_RESOURCE',
        'Réponse du serveur invalide.',
      );
    }
    return count;
  }
}

extension AdminDispatchApi on AdminApiClient {
  Future<Map<String, dynamic>> dispatchDetail(
    String id, {
    int page = 1,
  }) async => _dispatchMap(
    await get(
      '/admin/dispatch/jobs/$id?limit=13&offset=${(page - 1) * 12}',
      authenticated: true,
    ),
  );
  Future<List<Map<String, dynamic>>> dispatchOffers(
    String id, {
    int page = 1,
  }) async {
    final data = await get(
      '/admin/dispatch/jobs/$id/offers?limit=13&offset=${(page - 1) * 12}',
      authenticated: true,
    );
    if (data is! List || data.any((e) => e is! Map<String, dynamic>)) {
      throw const FormatException('Offres invalides');
    }
    return data.cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>> driverDossier(
    String id, {
    int page = 1,
  }) async => _dispatchMap(
    await get(
      '/admin/drivers/$id?limit=13&offset=${(page - 1) * 12}${kitchenScope.selectedId == null ? '' : '&kitchenId=${kitchenScope.selectedId}'}',
      authenticated: true,
    ),
  );
  Future<Map<String, dynamic>> pickupCode(String orderId) async {
    final data = _dispatchMap(
      await request(
        'POST',
        '/admin/dispatch/orders/$orderId/pickup-code',
        body: {},
        authenticated: true,
      ),
    );
    if (data['code'] is! String ||
        data['code'].isEmpty ||
        DateTime.tryParse('${data['expiresAt']}') == null) {
      throw const FormatException('Code invalide');
    }
    return data;
  }
}

Map<String, dynamic> _dispatchMap(dynamic data) {
  if (data is! Map<String, dynamic>) {
    throw const FormatException('Réponse invalide');
  }
  return data;
}
