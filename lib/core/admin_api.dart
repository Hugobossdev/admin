import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'order_snapshot.dart';
import 'kitchen_scope.dart';
import 'list_query.dart';
import 'report_period.dart';
import 'mutation_intent.dart';
import 'server_messages.dart';
export 'kitchen_scope.dart';
export 'list_query.dart';
export 'report_period.dart';
export 'mutation_intent.dart';

class AdminApiException implements Exception {
  const AdminApiException(this.statusCode, this.code, this.message);

  final int statusCode;
  final String code;
  final String message;

  @override
  String toString() => 'AdminApiException($statusCode, $code): $message';
}

class AdminUser {
  const AdminUser({
    required this.displayName,
    required this.email,
    required this.role,
    this.kitchenId,
  });

  final String displayName;
  final String email;
  final String role;
  final String? kitchenId;

  factory AdminUser.fromJson(Map<String, dynamic> json) => AdminUser(
    displayName: _string(json['displayName'], fallback: 'Administrateur'),
    email: _string(json['email']),
    role: _string(json['role']),
    kitchenId: _nullableString(json['kitchenId']),
  );
}

class AdminDashboardOrder {
  const AdminDashboardOrder({
    required this.id,
    required this.customer,
    required this.items,
    required this.total,
    required this.createdAt,
    required this.status,
    this.operationalStatus = '',
  });

  final String id;
  final String customer;
  final String items;
  final int total;
  final DateTime? createdAt;
  final String status;

  /// Statut opérationnel calculé par le serveur ; vide si l'API ne l'envoie pas.
  final String operationalStatus;

  factory AdminDashboardOrder.fromJson(Map<String, dynamic> json) {
    final customerJson = json['customer'];
    final customer = customerJson is Map<String, dynamic>
        ? _string(customerJson['displayName'], fallback: 'Client')
        : 'Client';
    return AdminDashboardOrder(
      id: _string(json['id'], fallback: 'Commande'),
      customer: customer,
      items: _formatItems(json['items']),
      total: _int(json['total']),
      createdAt: DateTime.tryParse(_string(json['createdAt'])),
      status: _string(json['status'], fallback: 'CREATED'),
      operationalStatus: _string(json['operationalStatus']),
    );
  }
}

class AdminDashboardSnapshot {
  const AdminDashboardSnapshot({
    required this.orders,
    required this.grossRevenue,
    required this.averageBasket,
    required this.pendingProduction,
    required this.lowStock,
    required this.recentOrders,
    required this.kitchens,
    this.blockedOrders = 0,
    this.period,
    this.generatedAt,
    this.paidOrders,
    this.catalog,
    this.ordersByStatus = const {},
    this.ordersByProduction = const {},
    this.ordersByDelivery = const {},
    this.ordersByOperationalStatus = const {},
    this.daily = const [],
    this.lastSyncAt,
  });

  final AdminDashboardCatalog? catalog;
  final Map<String, int> ordersByStatus, ordersByProduction, ordersByDelivery;

  /// Statut opérationnel dérivé par le serveur (mêmes clés que la liste des commandes).
  final Map<String, int> ordersByOperationalStatus;

  /// Jours civils du fuseau métier, sans trou ; vide sur un ancien serveur.
  final List<AdminDashboardDay> daily;
  final DateTime? lastSyncAt;
  final AdminReportPeriod? period;
  final DateTime? generatedAt;
  final int? paidOrders;
  final int orders;
  final int grossRevenue;
  final int averageBasket;
  final int pendingProduction;
  final int lowStock;

  /// Commandes avec une alerte du serveur, encore en cours ou au colis à rapporter.
  final int blockedOrders;
  final List<AdminDashboardOrder> recentOrders;
  final List<AdminDashboardKitchen> kitchens;

  factory AdminDashboardSnapshot.fromJson(Map<String, dynamic> json) {
    final ordersJson = json['recentOrders'];
    final kitchensJson = json['kitchens'];
    return AdminDashboardSnapshot(
      period: AdminReportPeriod.parse(json['period']),
      generatedAt: DateTime.tryParse(_string(json['generatedAt'])),
      paidOrders: json['paidOrders'] is num ? _int(json['paidOrders']) : null,
      orders: _int(json['orders']),
      grossRevenue: _int(json['paidOrderValue'] ?? json['grossRevenue']),
      averageBasket: _int(json['averageBasket']),
      pendingProduction: _int(json['pendingProduction']),
      lowStock: _int(json['lowStock']),
      blockedOrders: _int(json['blockedOrders']),
      catalog: json['catalog'] is Map<String, dynamic>
          ? AdminDashboardCatalog.fromJson(
              json['catalog'] as Map<String, dynamic>,
            )
          : null,
      ordersByStatus: _counters(json['ordersByStatus']),
      ordersByProduction: _counters(json['ordersByProduction']),
      ordersByDelivery: _counters(json['ordersByDelivery']),
      ordersByOperationalStatus: _counters(json['ordersByOperationalStatus']),
      daily: json['daily'] is List
          ? (json['daily'] as List)
                .whereType<Map<String, dynamic>>()
                .map(AdminDashboardDay.fromJson)
                .toList(growable: false)
          : const [],
      lastSyncAt: json['sync'] is Map
          ? DateTime.tryParse(
              '${(json['sync'] as Map)['lastPublishedAt'] ?? ''}',
            )
          : null,
      recentOrders: ordersJson is List
          ? ordersJson
                .whereType<Map<String, dynamic>>()
                .map(AdminDashboardOrder.fromJson)
                .toList(growable: false)
          : const [],
      kitchens: kitchensJson is List
          ? kitchensJson
                .whereType<Map<String, dynamic>>()
                .map(AdminDashboardKitchen.fromJson)
                .toList(growable: false)
          : const [],
    );
  }
}

// Estimations à une décimale : une petite cuisine attend 0,3 commande par heure.
typedef DemandHour = ({int hour, num? expected, int? actual});

/// Commandes attendues par heure d'un jour : moyenne du même jour de semaine
/// sur les dernières semaines. Sans historique suffisant, aucun chiffre.
class AdminDemandForecast {
  const AdminDemandForecast({
    required this.day,
    required this.weeks,
    required this.enough,
    this.total,
    this.peakHour,
    this.hours = const [],
  });
  final String day;
  final int weeks;
  final bool enough;
  final num? total;
  final int? peakHour;
  final List<DemandHour> hours;

  factory AdminDemandForecast.fromJson(Map<String, dynamic> json) {
    int? number(dynamic v) => v is num ? v.round() : null;
    return AdminDemandForecast(
      day: _string(json['day']),
      weeks: _int(json['weeks']),
      enough: json['enough'] == true,
      total: json['total'] is num ? json['total'] as num : null,
      peakHour: number(json['peakHour']),
      hours: [
        for (final h
            in json['hours'] is List ? json['hours'] as List : const [])
          if (h is Map)
            (
              hour: _int(h['hour']),
              expected: h['expected'] is num ? h['expected'] as num : null,
              actual: number(h['actual']),
            ),
      ],
    );
  }
}

class AdminDashboardDay {
  const AdminDashboardDay({
    required this.date,
    required this.orders,
    required this.paidOrders,
    required this.paidOrderValue,
  });

  /// Date civile `YYYY-MM-DD` du fuseau métier.
  final String date;
  final int orders, paidOrders, paidOrderValue;

  factory AdminDashboardDay.fromJson(Map<String, dynamic> json) =>
      AdminDashboardDay(
        date: _string(json['date']),
        orders: _int(json['orders']),
        paidOrders: _int(json['paidOrders']),
        paidOrderValue: _int(json['paidOrderValue']),
      );
}

class AdminDashboardCatalog {
  const AdminDashboardCatalog({
    required this.active,
    required this.draft,
    required this.archived,
    required this.availableNow,
    required this.unavailable,
    required this.configurable,
    required this.allergensVerified,
    required this.allergensUnverified,
    required this.incomplete,
    required this.categories,
    required this.alerts,
    this.stockStates = const {},
    this.total = 0,
    this.stockStale = 0,
  });

  final int total, stockStale;
  final int active,
      draft,
      archived,
      availableNow,
      unavailable,
      configurable,
      allergensVerified,
      allergensUnverified,
      incomplete,
      categories;
  final List<AdminDashboardAlert> alerts;
  final Map<String, int> stockStates;

  factory AdminDashboardCatalog.fromJson(Map<String, dynamic> json) =>
      AdminDashboardCatalog(
        total: _int(json['total']),
        stockStale: _int(json['stockStale']),
        active: _int(json['active']),
        draft: _int(json['draft']),
        archived: _int(json['archived']),
        availableNow: _int(json['availableNow']),
        unavailable: _int(json['unavailable']),
        configurable: _int(json['configurable']),
        allergensVerified: _int(json['allergensVerified']),
        allergensUnverified: _int(json['allergensUnverified']),
        incomplete: _int(json['incomplete']),
        categories: _int(json['categories']),
        stockStates: json['stockStates'] is Map
            ? {
                for (final e in (json['stockStates'] as Map).entries)
                  '${e.key}': _int(e.value),
              }
            : const {},
        alerts: json['alerts'] is List
            ? (json['alerts'] as List)
                  .whereType<Map<String, dynamic>>()
                  .map(AdminDashboardAlert.fromJson)
                  .toList(growable: false)
            : const [],
      );
}

class AdminDashboardAlert {
  const AdminDashboardAlert({
    required this.code,
    required this.severity,
    required this.count,
  });
  final String code, severity;
  final int count;

  factory AdminDashboardAlert.fromJson(Map<String, dynamic> json) =>
      AdminDashboardAlert(
        code: _string(json['code']),
        severity: _string(json['severity']),
        count: _int(json['count']),
      );

  String get label => switch (code) {
    'PRODUCTS_INCOMPLETE' =>
      '$count produit(s) actif(s) incomplet(s) (description, image, prix ou catégorie)',
    'ALLERGENS_UNVERIFIED' =>
      '$count produit(s) actif(s) aux allergènes non vérifiés',
    'PRODUCTS_UNAVAILABLE' => '$count produit(s) actif(s) indisponible(s)',
    'STOCK_OUT' => '$count produit(s) actif(s) en rupture',
    'STOCK_LOW' => '$count produit(s) actif(s) à stock faible',
    'STOCK_STALE' => '$count produit(s) au comptage obsolète : à recompter',
    'INVENTORY_TO_VALIDATE' => '$count inventaire(s) à valider',
    'CAKE_QUOTES_TO_QUOTE' => '$count devis gâteau à chiffrer',
    'STOCK_UNATTRIBUTED' =>
      '$count mouvement(s) de stock sans origine déclarée : à examiner',
    'OUTBOX_BACKLOG' => '$count événement(s) en attente de synchronisation',
    'STOCK_UNKNOWN' =>
      '$count produit(s) actif(s) au stock non compté (déclaré, de test ou absent) : faire un comptage réel',
    _ => '$count alerte(s) $code',
  };
}

class AdminProductRecord {
  const AdminProductRecord({
    this.imageUrl,
    required this.id,
    required this.kitchenId,
    required this.name,
    required this.slug,
    required this.description,
    required this.categoryName,
    required this.categoryId,
    this.brandId,
    this.brandName,
    required this.status,
    required this.basePriceMinor,
    required this.available,
    required this.prepMinutes,
    required this.configurable,
    required this.allergens,
    required this.tags,
    required this.variants,
    required this.modifierGroups,
    this.removableIngredients = const [],
    required this.stockQuantity,
    required this.reservedQuantity,
    this.stockState,
    this.stockStale = false,
    this.updatedAt,
    required this.version,
  });

  final String? imageUrl;
  final String id;
  final String kitchenId;
  final String name;
  final String slug;
  final String description;
  final String categoryName;
  final String? categoryId;

  /// Marque de rangement (interne) ; le nom manque avec un serveur plus ancien.
  final String? brandId, brandName;
  final String status;
  final int basePriceMinor;
  final bool available;
  final int prepMinutes;
  final bool configurable;
  final List<String> allergens;
  final List<String> tags;
  final List<Map<String, dynamic>> variants;
  final List<Map<String, dynamic>> modifierGroups;

  /// Ingrédients que le client peut retirer gratuitement (`{id, label}`).
  final List<Map<String, dynamic>> removableIngredients;
  final int stockQuantity;
  final String? stockState;
  final bool stockStale;
  final DateTime? updatedAt;
  final int reservedQuantity;
  final int version;

  factory AdminProductRecord.fromJson(Map<String, dynamic> json) {
    final category = json['category'];
    return AdminProductRecord(
      imageUrl: _nullableString(json['imageUrl']),
      id: _string(json['id']),
      kitchenId: _string(json['kitchenId']),
      name: _string(json['name'], fallback: 'Article'),
      slug: _string(json['slug']),
      description: _string(json['description']),
      categoryName: category is Map<String, dynamic>
          ? _string(category['name'], fallback: 'Sans catégorie')
          : 'Sans catégorie',
      categoryId: _nullableString(json['categoryId']),
      brandId: _nullableString(json['brandId']),
      brandName: json['brand'] is Map<String, dynamic>
          ? _nullableString(json['brand']['name'])
          : null,
      status: _string(json['status'], fallback: 'DRAFT'),
      basePriceMinor: _int(json['basePriceMinor']),
      available: json['available'] != false,
      prepMinutes: _int(json['prepMinutes'], fallback: 20),
      configurable: json['configurable'] == true,
      allergens: _strings(json['allergens']),
      tags: _strings(json['tags']),
      variants: _maps(json['variants']),
      modifierGroups: _maps(json['modifierGroups']),
      removableIngredients: _maps(json['removableIngredients']),
      stockState: json['stockState'] is String
          ? json['stockState'] as String
          : null,
      stockStale: json['stockStale'] == true,
      updatedAt: DateTime.tryParse(_string(json['updatedAt'])),
      stockQuantity: _int(json['stockQuantity']),
      reservedQuantity: _int(json['reservedQuantity']),
      version: json['version'] is int && (json['version'] as int) > 0
          ? json['version'] as int
          : 0,
    );
  }

  Map<String, dynamic> toPayload({required String kitchenId}) => {
    'imageUrl': imageUrl,
    'expectedVersion': id.isEmpty ? 0 : version,
    'kitchenId': kitchenId,
    'name': name,
    'slug': slug,
    'description': description,
    'status': status,
    'basePriceMinor': basePriceMinor,
    'available': available,
    'prepMinutes': prepMinutes,
    'configurable': configurable,
    'allergens': allergens,
    'tags': tags,
    'variants': [
      for (final variant in variants)
        {
          for (final key in [
            'id',
            'name',
            'sku',
            'priceMinor',
            'isDefault',
            'available',
          ])
            if (variant.containsKey(key)) key: variant[key],
        },
    ],
    'modifierGroups': modifierGroups,
    'categoryId': categoryId,
  };
}

class AdminProductsPage {
  const AdminProductsPage({required this.items, required this.total});

  final List<AdminProductRecord> items;
  final int total;

  factory AdminProductsPage.fromJson(Map<String, dynamic> json) =>
      AdminProductsPage(
        items: _mapItems(json['items'], AdminProductRecord.fromJson),
        total: _int(json['total']),
      );
}

class AdminIngredientRecord {
  const AdminIngredientRecord({
    this.updatedAt,
    required this.id,
    required this.kitchenId,
    required this.name,
    required this.unit,
    required this.quantity,
    required this.reserved,
    required this.availableQuantity,
    required this.threshold,
    required this.costMinor,
    required this.allergens,
    required this.lowStock,
  });

  final String? updatedAt;
  final String id;
  final String kitchenId;
  final String name;
  final String unit;
  final int quantity;
  final int reserved;
  final int availableQuantity;
  final int threshold;
  final int costMinor;
  final List<String> allergens;
  final bool lowStock;

  factory AdminIngredientRecord.fromJson(Map<String, dynamic> json) =>
      AdminIngredientRecord(
        updatedAt: _nullableString(json['updatedAt']),
        id: _string(json['id']),
        kitchenId: _string(json['kitchenId']),
        name: _string(json['name'], fallback: 'Ingrédient'),
        unit: _string(json['unit'], fallback: 'piece'),
        quantity: _int(json['quantity']),
        reserved: _int(json['reserved']),
        availableQuantity: _int(
          json['availableQuantity'],
          fallback: _int(json['quantity']) - _int(json['reserved']),
        ),
        threshold: _int(json['threshold']),
        costMinor: _int(json['costMinor']),
        allergens: _strings(json['allergens']),
        lowStock: json['lowStock'] == true,
      );

  Map<String, dynamic> toPayload({required String kitchenId}) => {
    if (updatedAt != null) 'expectedUpdatedAt': updatedAt,
    'kitchenId': kitchenId,
    'name': name,
    'unit': unit,
    'threshold': threshold,
    'costMinor': costMinor,
    'allergens': allergens,
  };
}

class AdminIngredientsPage {
  const AdminIngredientsPage({required this.items, required this.total});

  final List<AdminIngredientRecord> items;
  final int total;

  factory AdminIngredientsPage.fromJson(Map<String, dynamic> json) =>
      AdminIngredientsPage(
        items: _mapItems(json['items'], AdminIngredientRecord.fromJson),
        total: _int(json['total']),
      );
}

class AdminStockMovementRecord {
  const AdminStockMovementRecord({
    this.kind = 'LEGACY',
    required this.ingredientId,
    required this.quantity,
    required this.reason,
    required this.createdAt,
  });

  final String kind;
  final String ingredientId;
  final int quantity;
  final String reason;
  final DateTime? createdAt;

  factory AdminStockMovementRecord.fromJson(Map<String, dynamic> json) =>
      AdminStockMovementRecord(
        kind: _string(json['kind'], fallback: 'LEGACY'),
        ingredientId: _string(json['ingredientId']),
        quantity: _int(json['quantity']),
        reason: _string(json['reason'], fallback: 'Mouvement stock'),
        createdAt: DateTime.tryParse(_string(json['createdAt'])),
      );
}

class AdminStockMovementsPage {
  const AdminStockMovementsPage({required this.items, required this.total});

  final List<AdminStockMovementRecord> items;
  final int total;

  factory AdminStockMovementsPage.fromJson(Map<String, dynamic> json) =>
      AdminStockMovementsPage(
        items: _mapItems(json['items'], AdminStockMovementRecord.fromJson),
        total: _int(json['total']),
      );
}

class AdminOrderRecord {
  const AdminOrderRecord({
    required this.id,
    required this.customer,
    required this.items,
    required this.total,
    required this.createdAt,
    required this.status,
    required this.paymentStatus,
    required this.productionStatus,
    required this.instructions,
    required this.zone,
    this.orderedItems = const [],
    this.deliveryStatus = 'UNASSIGNED',
    this.operationalStatus = '',
    this.paymentMethod = '',
    this.paymentChannel = '',
    this.isSandbox = false,
    this.customerPhone = '',
    this.driverName,
    this.estimatedReadyAt,
    this.version = 1,
    this.address = const {},
    this.openIncidents = 0,
    this.delays = const [],
    this.kitchenId,
  });

  /// Incidents ouverts ou en cours sur la commande.
  final int openIncidents;

  /// Retards détectés par le serveur (`order.acceptance_late`, …), seulement tant que la commande est en cours.
  final List<String> delays;

  /// Statut opérationnel dérivé côté serveur (10 valeurs, jamais stocké).
  final String operationalStatus;
  final String paymentMethod;

  /// Dernier canal tenté (orange-money-ci, mtn-ci, moov-ci, wave-ci, card), affichage.
  final String paymentChannel;

  /// Paiement de test (SasPay sandbox) : aucun argent réel, signalé par le serveur.
  final bool isSandbox;
  final String customerPhone;
  final String? driverName;
  final String? kitchenId;
  final DateTime? estimatedReadyAt;
  final int version;
  final Map<String, dynamic> address;
  final String id;
  final String customer;
  final String items;
  final int total;
  final DateTime? createdAt;
  final String status;
  final String paymentStatus;
  final String productionStatus;
  final String deliveryStatus;
  final String instructions;
  final String zone;
  final List<AdminOrderedItem> orderedItems;

  factory AdminOrderRecord.fromJson(Map<String, dynamic> json) {
    final customerJson = json['customer'];
    final customer = customerJson is Map<String, dynamic>
        ? _string(customerJson['displayName'], fallback: 'Client')
        : 'Client';
    final address = json['address'];
    final driver = json['driver'];
    return AdminOrderRecord(
      kitchenId: _string(json['kitchenId']).isEmpty
          ? null
          : _string(json['kitchenId']),
      operationalStatus: _string(json['operationalStatus']),
      paymentMethod: _string(json['paymentMethod']),
      paymentChannel: _string(json['paymentChannel']),
      isSandbox: json['paymentEnvironment'] == 'test',
      customerPhone: customerJson is Map<String, dynamic>
          ? _string(customerJson['phone'])
          : '',
      driverName: driver is Map<String, dynamic>
          ? _nullableString(driver['name'])
          : null,
      estimatedReadyAt: DateTime.tryParse(_string(json['estimatedReadyAt'])),
      version: _int(json['version'], fallback: 1),
      address: address is Map<String, dynamic> ? address : const {},
      openIncidents: _int(json['openIncidents']),
      delays: json['delays'] is List
          ? (json['delays'] as List).whereType<String>().toList(growable: false)
          : const [],
      id: _string(json['id'], fallback: 'Commande'),
      customer: customer,
      items: _formatItems(json['items']),
      orderedItems: orderedSnapshot(json['items']),
      total: _int(json['total']),
      createdAt: DateTime.tryParse(_string(json['createdAt'])),
      status: _string(json['status'], fallback: 'CREATED'),
      paymentStatus: _string(json['paymentStatus'], fallback: 'PENDING'),
      deliveryStatus: _string(json['deliveryStatus'], fallback: 'UNASSIGNED'),
      productionStatus: _string(
        json['productionStatus'],
        fallback: 'NOT_STARTED',
      ),
      instructions: _string(json['instructions']),
      zone: address is Map<String, dynamic>
          ? _string(address['district'], fallback: 'Zone non renseignée')
          : 'Zone non renseignée',
    );
  }
}

class AdminOrderDetail {
  const AdminOrderDetail({
    required this.order,
    required this.customerPhone,
    this.deliveryId,
    this.refundableAmount,
    required this.paymentMethod,
    required this.deliveryStatus,
    required this.subtotal,
    required this.discount,
    this.coveredAmount = 0,
    this.automatic = false,
    this.includedMeals,
    required this.deliveryFee,
    required this.serviceFee,
    required this.payments,
    required this.refunds,
    required this.events,
    required this.ticket,
    this.actions = const [],
    this.delivery,
    this.customerOrders = 0,
    this.recentOrders = const [],
    this.incidents = const [],
    this.delays = const [],
  });

  final List<AdminOrderIncident> incidents;

  /// Retards détectés : `{type, at, minutes, expectedAt}`.
  final List<Map<String, dynamic>> delays;

  /// Actions autorisées par le serveur pour l'utilisateur courant (jamais recalculées côté UI).
  final List<AdminOrderAction> actions;
  final Map<String, dynamic>? delivery;
  final int customerOrders;
  final List<Map<String, dynamic>> recentOrders;
  AdminOrderAction? action(String name) {
    for (final candidate in actions) {
      if (candidate.action == name) return candidate;
    }
    return null;
  }

  bool can(String name) => action(name)?.allowed ?? false;
  Map<String, dynamic>? get driver =>
      delivery?['driver'] is Map<String, dynamic>
      ? delivery!['driver'] as Map<String, dynamic>
      : null;
  final AdminOrderRecord order;
  final String customerPhone;
  final String? deliveryId;
  final int? refundableAmount;
  final String paymentMethod;
  final String deliveryStatus;
  final int subtotal;
  final int discount;

  /// Part des plats payée par l'abonnement du client.
  final int coveredAmount;

  /// Passée par le planning, sans geste du client.
  final bool automatic;

  /// `{quantity, returned, canKeep, returnByDefault}` ; nul sans repas inclus.
  final Map<String, dynamic>? includedMeals;
  final int deliveryFee;
  final int serviceFee;
  final List<Map<String, dynamic>> payments;
  final List<Map<String, dynamic>> refunds;
  final List<Map<String, dynamic>> events;
  final Map<String, dynamic>? ticket;

  factory AdminOrderDetail.fromJson(Map<String, dynamic> json) {
    final customer = json['customer'];
    return AdminOrderDetail(
      order: AdminOrderRecord.fromJson(json),
      deliveryId: _nullableString(json['deliveryId']),
      refundableAmount: json['refundableAmount'] is int
          ? json['refundableAmount'] as int
          : null,
      customerPhone: customer is Map<String, dynamic>
          ? _string(customer['phone'])
          : '',
      paymentMethod: _string(json['paymentMethod'], fallback: '—'),
      deliveryStatus: _string(json['deliveryStatus'], fallback: 'UNASSIGNED'),
      subtotal: _int(json['subtotal']),
      discount: _int(json['discount']),
      coveredAmount: _int(json['coveredAmount']),
      automatic: json['automatic'] == true,
      includedMeals: json['includedMeals'] is Map<String, dynamic>
          ? json['includedMeals'] as Map<String, dynamic>
          : null,
      deliveryFee: _int(json['deliveryFee']),
      serviceFee: _int(json['serviceFee']),
      payments: _maps(json['payments']),
      refunds: _maps(json['refunds']),
      events: _maps(json['events']),
      ticket: json['ticket'] is Map<String, dynamic>
          ? json['ticket'] as Map<String, dynamic>
          : null,
      actions: json['actions'] is List
          ? (json['actions'] as List)
                .whereType<Map<String, dynamic>>()
                .map(AdminOrderAction.fromJson)
                .toList(growable: false)
          : const [],
      delivery: json['delivery'] is Map<String, dynamic>
          ? json['delivery'] as Map<String, dynamic>
          : null,
      customerOrders: json['customerHistory'] is Map<String, dynamic>
          ? _int((json['customerHistory'] as Map)['totalOrders'])
          : 0,
      recentOrders: json['customerHistory'] is Map<String, dynamic>
          ? _maps((json['customerHistory'] as Map)['recent'])
          : const [],
      incidents: _maps(json['incidents'])
          .map(AdminOrderIncident.fromJson)
          .toList(growable: false),
      delays: _maps(json['delays']),
    );
  }
}

/// Incident de commande (cycle OPEN → IN_PROGRESS → RESOLVED → CLOSED).
class AdminOrderIncident {
  const AdminOrderIncident({
    required this.id,
    required this.orderId,
    required this.type,
    required this.typeLabel,
    required this.description,
    required this.status,
    required this.source,
    this.correctiveAction,
    this.ownerName,
    this.reportedByName,
    this.driverName,
    this.createdAt,
    this.resolvedAt,
    this.closedAt,
  });
  final String id;
  final String orderId;
  final String type;
  final String typeLabel;
  final String description;
  final String status;
  final String source;
  final String? correctiveAction;
  final String? ownerName;
  final String? reportedByName;
  final String? driverName;
  final DateTime? createdAt;
  final DateTime? resolvedAt;
  final DateTime? closedAt;
  bool get active => status == 'OPEN' || status == 'IN_PROGRESS';

  static String? _name(Object? value) =>
      value is Map<String, dynamic> ? _nullableString(value['name']) : null;

  factory AdminOrderIncident.fromJson(Map<String, dynamic> json) =>
      AdminOrderIncident(
        id: _string(json['id']),
        orderId: _string(json['orderId']),
        type: _string(json['type']),
        typeLabel: _string(json['typeLabel'], fallback: _string(json['type'])),
        description: _string(json['description']),
        status: _string(json['status'], fallback: 'OPEN'),
        source: _string(json['source']),
        correctiveAction: _nullableString(json['correctiveAction']),
        ownerName: _name(json['owner']),
        reportedByName: _name(json['reportedBy']),
        driverName: _name(json['driver']),
        createdAt: DateTime.tryParse(_string(json['createdAt'])),
        resolvedAt: DateTime.tryParse(_string(json['resolvedAt'])),
        closedAt: DateTime.tryParse(_string(json['closedAt'])),
      );
}

/// Heures prévues et arrivée en direct d'une commande.
class AdminOrderEta {
  const AdminOrderEta({
    this.readyAt,
    this.readyAtEstimated = false,
    this.deliveryAt,
    this.zoneEtaMinutes,
    required this.liveState,
    this.arrivalAt,
    this.durationSeconds,
    this.distanceMeters,
    this.recordedAt,
  });
  final DateTime? readyAt;

  /// Vrai quand readyAt est estimé (début du ticket + temps de préparation des plats), pas saisi par la cuisine.
  final bool readyAtEstimated;
  final DateTime? deliveryAt;
  final int? zoneEtaMinutes;

  /// AVAILABLE, POSITION_UNAVAILABLE, NOT_IN_DELIVERY, NOT_PERMITTED, NOT_REQUESTED, NO_ROUTE, DESTINATION_UNAVAILABLE.
  final String liveState;
  final DateTime? arrivalAt;
  final int? durationSeconds;
  final int? distanceMeters;
  final DateTime? recordedAt;

  factory AdminOrderEta.fromJson(Map<String, dynamic> json) {
    final planned = json['planned'] is Map<String, dynamic>
        ? json['planned'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final live = json['live'] is Map<String, dynamic>
        ? json['live'] as Map<String, dynamic>
        : const <String, dynamic>{};
    return AdminOrderEta(
      readyAt: DateTime.tryParse(_string(planned['readyAt'])),
      readyAtEstimated: planned['readyAtEstimated'] == true,
      deliveryAt: DateTime.tryParse(_string(planned['deliveryAt'])),
      zoneEtaMinutes: planned['zoneEtaMinutes'] is int
          ? planned['zoneEtaMinutes'] as int
          : null,
      liveState: _string(live['state'], fallback: 'NOT_REQUESTED'),
      arrivalAt: DateTime.tryParse(_string(live['arrivalAt'])),
      durationSeconds: live['durationSeconds'] is int
          ? live['durationSeconds'] as int
          : null,
      distanceMeters: live['distanceMeters'] is int
          ? live['distanceMeters'] as int
          : null,
      recordedAt: DateTime.tryParse(_string(live['recordedAt'])),
    );
  }
}

class AdminOrderAction {
  const AdminOrderAction({
    required this.action,
    required this.allowed,
    this.reason,
    this.cancelTier,
  });
  final String action;
  final bool allowed;
  final String? reason;
  final String? cancelTier;
  factory AdminOrderAction.fromJson(Map<String, dynamic> json) =>
      AdminOrderAction(
        action: _string(json['action']),
        allowed: json['allowed'] == true,
        reason: _nullableString(json['reason']),
        cancelTier: _nullableString(json['cancelTier']),
      );
}

/// Filtres serveur de la liste des commandes (appliqués à la page et au total).
class AdminOrderFilters {
  const AdminOrderFilters({
    this.operationalStatus = '',
    this.paymentMethod = '',
    this.driverId = '',
    this.sort = 'created_desc',
    this.from,
    this.to,
  });
  final String operationalStatus;
  final String paymentMethod;
  final String driverId;
  final String sort;
  final DateTime? from;
  final DateTime? to;
  bool get active =>
      operationalStatus.isNotEmpty ||
      paymentMethod.isNotEmpty ||
      driverId.isNotEmpty ||
      from != null ||
      to != null;
  AdminOrderFilters copyWith({
    String? operationalStatus,
    String? paymentMethod,
    String? driverId,
    String? sort,
    DateTime? from,
    DateTime? to,
    bool clearPeriod = false,
  }) => AdminOrderFilters(
    operationalStatus: operationalStatus ?? this.operationalStatus,
    paymentMethod: paymentMethod ?? this.paymentMethod,
    driverId: driverId ?? this.driverId,
    sort: sort ?? this.sort,
    from: clearPeriod ? null : from ?? this.from,
    to: clearPeriod ? null : to ?? this.to,
  );
  Map<String, String> toQuery() => {
    if (operationalStatus.isNotEmpty) 'operationalStatus': operationalStatus,
    if (paymentMethod.isNotEmpty) 'paymentMethod': paymentMethod,
    if (driverId.isNotEmpty) 'driverId': driverId,
    if (sort != 'created_desc') 'sort': sort,
    if (from != null) 'from': from!.toUtc().toIso8601String(),
    if (to != null) 'to': to!.toUtc().toIso8601String(),
  };
}

class AdminPaymentRecord {
  const AdminPaymentRecord({
    required this.id,
    required this.orderId,
    required this.amount,
    required this.currency,
    required this.status,
    required this.provider,
    required this.providerReference,
    required this.createdAt,
    this.isSandbox = false,
  });

  final String id;
  final String orderId;
  final int amount;
  final String currency;
  final String status;
  final String provider;
  final String providerReference;
  final DateTime? createdAt;
  final bool isSandbox;
  String get providerLabel =>
      isSandbox ? '$provider — test (aucun débit réel)' : provider;

  factory AdminPaymentRecord.fromJson(Map<String, dynamic> json) =>
      AdminPaymentRecord(
        id: _string(json['id']),
        orderId: _string(json['orderId']),
        amount: _int(json['amount']),
        currency: _string(json['currency'], fallback: 'XOF'),
        status: _string(json['status'], fallback: 'PENDING'),
        provider: _string(json['provider'], fallback: '—'),
        providerReference: _string(json['providerReference']),
        createdAt: DateTime.tryParse(_string(json['createdAt'])),
        isSandbox:
            ['paydunya', 'saspay'].contains(json['provider']) &&
            json['providerPayload'] is Map &&
            (json['providerPayload'] as Map)['mode'] == 'test',
      );
}

class AdminPaymentsPage {
  const AdminPaymentsPage({required this.items, required this.total});

  final List<AdminPaymentRecord> items;
  final int total;

  factory AdminPaymentsPage.fromJson(Map<String, dynamic> json) =>
      AdminPaymentsPage(
        items: _mapItems(json['items'], AdminPaymentRecord.fromJson),
        total: _int(json['total']),
      );
}

class AdminRefundRecord {
  const AdminRefundRecord({
    required this.id,
    required this.paymentId,
    required this.orderId,
    required this.amount,
    required this.reason,
    required this.status,
    required this.createdAt,
    required this.attemptCount,
    required this.lastError,
  });

  final String id;
  final String paymentId;
  final String orderId;
  final int amount;
  final String reason;
  final String status;
  final DateTime? createdAt;
  final int attemptCount;
  final String lastError;

  factory AdminRefundRecord.fromJson(Map<String, dynamic> json) =>
      AdminRefundRecord(
        id: _string(json['id']),
        paymentId: _string(json['paymentId']),
        orderId: _string(json['orderId']),
        amount: _int(json['amount']),
        reason: _string(json['reason']),
        status: _string(json['status'], fallback: 'PENDING'),
        createdAt: DateTime.tryParse(_string(json['createdAt'])),
        attemptCount: _int(json['attemptCount']),
        lastError: _string(json['lastError']),
      );
}

class AdminRefundsPage {
  const AdminRefundsPage({required this.items, required this.total});

  final List<AdminRefundRecord> items;
  final int total;

  factory AdminRefundsPage.fromJson(Map<String, dynamic> json) =>
      AdminRefundsPage(
        items: _mapItems(json['items'], AdminRefundRecord.fromJson),
        total: _int(json['total']),
      );
}

class AdminFinanceSnapshot {
  const AdminFinanceSnapshot({
    required this.currency,
    required this.grossCollected,
    required this.refunded,
    required this.netCollected,
    required this.pendingRefundAmount,
    required this.ledger,
    this.simulatedCollected = 0,
    this.simulatedRefunded = 0,
    this.period,
    this.generatedAt,
  });

  /// Paiements et remboursements simulés (commandes « mock ») : exclus des encaissements.
  final int simulatedCollected;
  final int simulatedRefunded;

  final AdminReportPeriod? period;
  final DateTime? generatedAt;
  final String currency;
  final int grossCollected;
  final int refunded;
  final int netCollected;
  final int pendingRefundAmount;
  final List<Map<String, dynamic>> ledger;

  factory AdminFinanceSnapshot.fromJson(Map<String, dynamic> json) =>
      AdminFinanceSnapshot(
        period: AdminReportPeriod.parse(json['period']),
        generatedAt: DateTime.tryParse(_string(json['generatedAt'])),
        currency: _string(json['currency'], fallback: 'XOF'),
        grossCollected: _int(json['grossCollected']),
        refunded: _int(json['refunded']),
        netCollected: _int(json['netCollected']),
        pendingRefundAmount: _int(json['pendingRefundAmount']),
        simulatedCollected: _int(json['simulatedCollected']),
        simulatedRefunded: _int(json['simulatedRefunded']),
        ledger: _maps(json['ledger']),
      );
}

class AdminReconciliationRecord {
  const AdminReconciliationRecord({
    required this.payment,
    required this.refunded,
    required this.issues,
    required this.ledger,
  });

  final AdminPaymentRecord payment;
  final int refunded;
  final List<String> issues;
  final List<Map<String, dynamic>> ledger;

  factory AdminReconciliationRecord.fromJson(Map<String, dynamic> json) {
    final payment = json['payment'];
    final paymentJson = payment is Map<String, dynamic>
        ? payment
        : <String, dynamic>{};
    return AdminReconciliationRecord(
      payment: AdminPaymentRecord.fromJson(paymentJson),
      refunded: _int(json['refunded']),
      issues: _strings(json['issues']),
      ledger: _maps(json['ledger']),
    );
  }
}

class AdminReconciliationPage {
  const AdminReconciliationPage({required this.items, required this.total});

  final List<AdminReconciliationRecord> items;
  final int total;

  factory AdminReconciliationPage.fromJson(Map<String, dynamic> json) =>
      AdminReconciliationPage(
        items: _mapItems(json['items'], AdminReconciliationRecord.fromJson),
        total: _int(json['total']),
      );
}

/// Argent en jeu signalé par le serveur : paiement reçu sur une tentative
/// close (à rembourser) ou paiement SasPay invérifiable (à contrôler).
class AdminPaymentAlert {
  const AdminPaymentAlert({
    required this.id,
    required this.type,
    required this.orderId,
    required this.paymentIntentId,
    required this.amount,
    required this.createdAt,
    this.isSandbox = false,
  });

  final String id;
  final String type;
  final String orderId;
  final String paymentIntentId;
  final int amount;
  final DateTime? createdAt;
  final bool isSandbox;

  factory AdminPaymentAlert.fromJson(Map<String, dynamic> json) =>
      AdminPaymentAlert(
        id: _string(json['id']),
        type: _string(json['type']),
        orderId: _string(json['orderId']),
        paymentIntentId: _string(json['paymentIntentId']),
        amount: _int(json['amount']),
        createdAt: DateTime.tryParse(_string(json['createdAt'])),
        isSandbox: json['environment'] == 'test',
      );
}

class AdminCategoryRecord {
  const AdminCategoryRecord({
    required this.id,
    required this.name,
    required this.slug,
    required this.sortOrder,
    this.updatedAt,
    this.imageUrl,
    this.productCount = 0,
    this.usesKitchenSlot = true,
  });

  final String id;
  final String name;
  final String slug;
  final int sortOrder;
  final String? imageUrl;
  final int productCount;

  /// Faux pour les boissons : pas de place prise dans un créneau de cuisine.
  final bool usesKitchenSlot;
  final DateTime? updatedAt;

  factory AdminCategoryRecord.fromJson(Map<String, dynamic> json) =>
      AdminCategoryRecord(
        id: _string(json['id']),
        name: _string(json['name'], fallback: 'Catégorie'),
        slug: _string(json['slug']),
        sortOrder: _int(json['sortOrder']),
        updatedAt: DateTime.tryParse(_string(json['updatedAt'])),
        imageUrl: json['imageUrl'] is String
            ? json['imageUrl'] as String
            : null,
        productCount: _int(json['productCount']),
        usesKitchenSlot: json['usesKitchenSlot'] != false,
      );
}

class AdminCategoriesPage {
  const AdminCategoriesPage({required this.items, required this.total});

  final List<AdminCategoryRecord> items;
  final int total;

  factory AdminCategoriesPage.fromJson(Map<String, dynamic> json) =>
      AdminCategoriesPage(
        items: _mapItems(json['items'], AdminCategoryRecord.fromJson),
        total: _int(json['total']),
      );
}

class AdminRecipeRecord {
  const AdminRecipeRecord({
    this.status = 'ACTIVE',
    this.selectionMode = 'BASE_ONLY',
    this.selectionRules = const [],
    required this.id,
    required this.kitchenId,
    required this.productId,
    required this.name,
    required this.instructions,
    required this.ingredients,
    required this.version,
  });

  final String status;
  final String selectionMode;
  final List<Map<String, dynamic>> selectionRules;
  final String id;
  final String kitchenId;
  final String productId;
  final String name;
  final String instructions;
  final List<Map<String, dynamic>> ingredients;
  final int version;

  factory AdminRecipeRecord.fromJson(Map<String, dynamic> json) =>
      AdminRecipeRecord(
        status: _string(json['status'], fallback: 'ACTIVE'),
        selectionMode: _string(json['selectionMode'], fallback: 'BASE_ONLY'),
        selectionRules: _maps(json['selectionRules']),
        id: _string(json['id']),
        kitchenId: _string(json['kitchenId']),
        productId: _string(json['productId']),
        name: _string(json['name'], fallback: 'Recette'),
        instructions: _string(json['instructions']),
        ingredients: _maps(json['ingredients']),
        version: json['version'] is int && (json['version'] as int) > 0
            ? json['version'] as int
            : 0,
      );
}

class AdminRecipesPage {
  const AdminRecipesPage({required this.items, required this.total});

  final List<AdminRecipeRecord> items;
  final int total;

  factory AdminRecipesPage.fromJson(Map<String, dynamic> json) =>
      AdminRecipesPage(
        items: _mapItems(json['items'], AdminRecipeRecord.fromJson),
        total: _int(json['total']),
      );
}

class AdminOrdersPage {
  const AdminOrdersPage({
    required this.items,
    required this.total,
    required this.page,
    required this.limit,
    required this.hasMore,
  });

  final List<AdminOrderRecord> items;
  final int total;
  final int page;
  final int limit;
  final bool hasMore;

  factory AdminOrdersPage.fromJson(Map<String, dynamic> json) =>
      AdminOrdersPage(
        items: _mapItems(json['items'], AdminOrderRecord.fromJson),
        total: _int(json['total']),
        page: _int(json['page'], fallback: 1),
        limit: _int(json['limit'], fallback: 25),
        hasMore: json['hasMore'] == true,
      );
}

class AdminKdsTicket {
  const AdminKdsTicket({
    required this.id,
    required this.orderId,
    required this.status,
    required this.createdAt,
    required this.items,
    required this.instructions,
    required this.productionStatus,
    this.isSandbox = false,
    this.orderedItems = const [],
    this.version = 1,
    this.priority = 0,
    this.estimatedReadyAt,
    this.expectedReadyAt,
    this.startsAt,
    this.requestedAt,
    this.readyAtEstimated = false,
    this.preparation,
    this.preparationIssue,
  });

  final int version;
  final int priority;
  final DateTime? estimatedReadyAt;

  /// Heure « prête » retenue par le serveur : celle de la cuisine, sinon l'estimation par défaut (readyAtEstimated).
  final DateTime? expectedReadyAt;

  /// Début prévu de la préparation, calculé par le serveur.
  final DateTime? startsAt;

  /// Heure de livraison demandée ; null pour une commande immédiate.
  final DateTime? requestedAt;
  final bool readyAtEstimated;
  final Map<String, dynamic>? preparation;
  final String? preparationIssue;
  List<Map<String, dynamic>> get lines => (preparation?['lines'] as List? ?? [])
      .whereType<Map>()
      .map((e) => Map<String, dynamic>.from(e))
      .toList();
  bool get linesComplete =>
      lines.isNotEmpty &&
      lines.every(
        (e) =>
            e['state'] == 'DONE' &&
            (e['station'] as String? ?? '').trim().isNotEmpty,
      );
  bool get checked =>
      preparation?['quality'] != null && preparation?['packaging'] != null;

  final String id;
  final String orderId;
  final String status;
  final DateTime? createdAt;
  final String items;
  final String instructions;
  final String productionStatus;

  /// Commande réglée en sandbox : à préparer pour un test, pas pour un client payant.
  final bool isSandbox;
  final List<AdminOrderedItem> orderedItems;

  factory AdminKdsTicket.fromJson(Map<String, dynamic> json) {
    final order = json['order'];
    final orderJson = order is Map<String, dynamic> ? order : const {};
    return AdminKdsTicket(
      id: _string(json['id'], fallback: 'Ticket'),
      orderId: _string(json['orderId'], fallback: 'Commande'),
      version: (json['version'] as num?)?.toInt() ?? 1,
      priority: (json['priority'] as num?)?.toInt() ?? 0,
      estimatedReadyAt: DateTime.tryParse(_string(json['estimatedReadyAt'])),
      expectedReadyAt: DateTime.tryParse(_string(json['expectedReadyAt'])),
      startsAt: DateTime.tryParse(_string(json['startsAt'])),
      requestedAt: DateTime.tryParse(_string(orderJson['requestedAt'])),
      readyAtEstimated: json['readyAtEstimated'] == true,
      preparation: json['preparation'] is Map
          ? Map<String, dynamic>.from(json['preparation'])
          : null,
      preparationIssue: json['preparationIssue'] as String?,
      status: _string(json['status'], fallback: 'QUEUED'),
      createdAt: DateTime.tryParse(_string(json['createdAt'])),
      items: _formatItems(orderJson['items']),
      orderedItems: orderedSnapshot(orderJson['items']),
      instructions: _string(orderJson['instructions']),
      isSandbox: orderJson['paymentEnvironment'] == 'test',
      productionStatus: _string(
        orderJson['productionStatus'],
        fallback: 'QUEUED',
      ),
    );
  }
}

class AdminKdsPage {
  const AdminKdsPage({
    required this.items,
    required this.total,
    required this.page,
    required this.limit,
    required this.hasMore,
  });

  final List<AdminKdsTicket> items;
  final int total;
  final int page;
  final int limit;
  final bool hasMore;

  factory AdminKdsPage.fromJson(Map<String, dynamic> json) => AdminKdsPage(
    items: _mapItems(json['items'], AdminKdsTicket.fromJson),
    total: _int(json['total']),
    page: _int(json['page'], fallback: 1),
    limit: _int(json['limit'], fallback: 25),
    hasMore: json['hasMore'] == true,
  );
}

/// An unresolved catalogue write stays in this authenticated session even when
/// its dialog is closed. Only an explicit replay may reuse its frozen request.
class AdminCatalogWrite {
  AdminCatalogWrite(this.method, this.path, Map<String, dynamic> body, this.key)
    : _body = jsonEncode(body),
      createdAt = DateTime.now();
  final String method, path, key, _body;
  final DateTime createdAt;
  bool busy = false;
  bool uncertain = false;
  Map<String, dynamic> get body => jsonDecode(_body) as Map<String, dynamic>;
}

class AdminApiClient {
  AdminApiClient({
    required String baseUrl,
    http.Client? client,
    this.requestTimeout = const Duration(seconds: 20),
  }) : _baseUri = Uri.parse(baseUrl.endsWith('/') ? baseUrl : '$baseUrl/'),
       _client = client ?? http.Client();

  final Uri _baseUri;
  String get realtimeOrigin => _baseUri.origin;
  final http.Client _client;

  /// Client HTTP partagé, pour les transferts directs vers le stockage
  /// (URL signée d'envoi de photo catalogue).
  http.Client get httpClient => _client;
  final Duration requestTimeout;
  final sessionVersion = ValueNotifier<int>(0);
  final recoveryVersion = ValueNotifier<int>(0);
  final liveVersion = ValueNotifier<int>(0);
  String? sessionError;
  Set<String>? permissions;
  bool allows(String permission) =>
      permission.isEmpty || (permissions?.contains(permission) ?? false);

  Future<void> fetchCapabilities() async {
    final payload = await get('/admin/capabilities', authenticated: true);
    if (payload is! Map<String, dynamic> ||
        payload['permissions'] is! List ||
        (payload['permissions'] as List).any((value) => value is! String)) {
      throw const AdminApiException(
        502,
        'INVALID_CAPABILITIES',
        'Permissions administratives invalides.',
      );
    }
    permissions = (payload['permissions'] as List).cast<String>().toSet();
  }

  int _sessionEpoch = 0;
  AdminMutationStore? _mutations;
  AdminMutationStore get mutations => _mutations ??= AdminMutationStore(this);
  String newMutationKey() => _idempotencyKey();

  final _catalogWrites = <String, AdminCatalogWrite>{};
  String _catalogWriteSlot(String path) =>
      (path.startsWith('/admin/kitchens') ||
          path.startsWith('/admin/customers') ||
          path.startsWith('/admin/campaigns') ||
          path.startsWith('/admin/coupons') ||
          path.startsWith('/admin/subscription') ||
          path.startsWith('/support/tickets') ||
          path.startsWith('/admin/support/tickets') ||
          path.startsWith('/admin/catalog/categories') ||
          path.startsWith('/admin/payouts') ||
          path.startsWith('/admin/suppliers'))
      ? path
      : '$path|${kitchenScope.selectedId}';
  AdminCatalogWrite? pendingCatalogWrite(String path) =>
      _catalogWrites[_catalogWriteSlot(path)];

  Future<Map<String, dynamic>> saveRecoverable(
    String method,
    String path,
    Map<String, dynamic> body, {
    bool resume = false,
  }) => _saveCatalog(method, path, body, (data) => data, resume: resume);

  Future<T> _saveCatalog<T>(
    String method,
    String path,
    Map<String, dynamic> body,
    T Function(Map<String, dynamic>) decode, {
    bool resume = false,
  }) async {
    final slot = _catalogWriteSlot(path);
    final previous = _catalogWrites[slot];
    if (resume && previous == null) {
      throw const AdminApiException(
        409,
        'CATALOG_REPLAY_MISSING',
        'Cette demande ne peut plus être reprise. Relis les données.',
      );
    }
    if (previous != null && (!resume || previous.busy)) {
      throw const AdminApiException(
        409,
        'CATALOG_WRITE_PENDING',
        'Un enregistrement reste à vérifier. Reprends uniquement l’envoi initial.',
      );
    }
    if (previous != null &&
        DateTime.now().difference(previous.createdAt) >=
            const Duration(days: 1)) {
      throw const AdminApiException(
        409,
        'CATALOG_REPLAY_EXPIRED',
        'La vérification automatique a expiré. Fais vérifier les données avant une nouvelle opération.',
      );
    }
    final attempt =
        previous ?? AdminCatalogWrite(method, path, body, newMutationKey());
    _catalogWrites[slot] = attempt;
    attempt.busy = true;
    try {
      final payload = await request(
        attempt.method,
        attempt.path,
        body: attempt.body,
        authenticated: true,
        idempotencyKey: attempt.key,
      );
      if (payload is! Map<String, dynamic> ||
          payload['id'] is! String ||
          (payload['id'] as String).isEmpty) {
        throw const AdminApiException(
          502,
          'INVALID_RESPONSE',
          'Enregistrement non confirmé par le serveur.',
        );
      }
      final result = decode(payload);
      if (identical(_catalogWrites[slot], attempt)) _catalogWrites.remove(slot);
      return result;
    } catch (error) {
      // A malformed success or a context change can follow a committed write.
      final uncertain =
          error is! AdminApiException ||
          error.statusCode == 0 ||
          error.statusCode >= 500 ||
          error.statusCode == 408 ||
          [
            'INVALID_RESPONSE',
            'KITCHEN_CONTEXT_CHANGED',
            'UNAUTHENTICATED',
          ].contains(error.code);
      attempt.uncertain = uncertain;
      if (!uncertain && identical(_catalogWrites[slot], attempt)) {
        _catalogWrites.remove(slot);
      }
      rethrow;
    } finally {
      attempt.busy = false;
    }
  }

  void _endSession({String? message}) {
    _catalogWrites.clear();
    _sessionEpoch++;
    _refreshing = null;
    accessToken = null;
    refreshToken = null;
    _accessExpiresAt = null;
    sessionError = message;
    permissions = null;
    _incidentKeys.clear();
    kitchenScope.reset();
    dashboardPeriod.choosePreset('today');
    financePeriod.choosePreset('30d');
    reportsPeriod.choosePreset('30d');
    _mutations?.reset();
    sessionVersion.value++;
  }

  final kitchenScope = AdminKitchenScope();
  final dashboardPeriod = AdminReportSelection('today');
  final financePeriod = AdminReportSelection('30d');
  final reportsPeriod = AdminReportSelection('30d');
  String? accessToken;
  String? refreshToken;
  Future<void>? _refreshing;
  // Renewed slightly before expiry so requests do not collect a 401 first.
  DateTime? _accessExpiresAt;

  void _setAccessExpiry(Object? seconds) => _accessExpiresAt = seconds is num
      ? DateTime.now().add(Duration(seconds: seconds.toInt() * 9 ~/ 10))
      : null;

  Future<void> login({
    required String email,
    required String password,
    required String totp,
  }) async {
    final attempt = ++_sessionEpoch;
    final payload = await post(
      '/admin/auth/login',
      body: {'email': email.trim(), 'password': password, 'totp': totp},
    );
    if (payload is! Map<String, dynamic>) {
      throw const AdminApiException(
        502,
        'INVALID_RESPONSE',
        'Réponse de connexion administrative invalide.',
      );
    }
    final access = payload['accessToken'];
    final refresh = payload['refreshToken'];
    if (access is! String || refresh is! String) {
      throw const AdminApiException(
        502,
        'INVALID_RESPONSE',
        'Jetons de session absents de la réponse.',
      );
    }
    if (attempt != _sessionEpoch) {
      throw const AdminApiException(
        401,
        'UNAUTHENTICATED',
        'Connexion remplacée.',
      );
    }
    accessToken = access;
    refreshToken = refresh;
    _setAccessExpiry(payload['expiresIn']);
    sessionError = null;
  }

  Future<AdminUser> fetchCurrentUser() async {
    final payload = await get('/me', authenticated: true);
    if (payload is! Map<String, dynamic>) {
      throw const AdminApiException(
        502,
        'INVALID_RESPONSE',
        'Profil administratif invalide.',
      );
    }
    return AdminUser.fromJson(payload);
  }

  Future<AdminDashboardSnapshot> fetchDashboard({
    String? from,
    String? to,
    String? range,
  }) async {
    final payload = await get(
      _withQuery('/admin/dashboard', {
        if (from != null) 'from': from,
        if (to != null) 'to': to,
        if (range != null) 'range': range,
      }),
      authenticated: true,
    );
    if (payload is! Map<String, dynamic>) {
      throw const AdminApiException(
        502,
        'INVALID_RESPONSE',
        'Dashboard administratif invalide.',
      );
    }
    return AdminDashboardSnapshot.fromJson(payload);
  }

  Future<AdminDemandForecast> fetchDemandForecast({
    bool tomorrow = false,
  }) async {
    final payload = await get(
      _withQuery('/admin/dashboard/demand-forecast', {
        'day': tomorrow ? 'tomorrow' : 'today',
      }),
      authenticated: true,
    );
    if (payload is! Map<String, dynamic>) {
      throw const AdminApiException(
        502,
        'INVALID_RESPONSE',
        'Prévision de la demande invalide.',
      );
    }
    return AdminDemandForecast.fromJson(payload);
  }

  Future<List<AdminDashboardKitchen>> fetchAuthorizedKitchens() async {
    final kitchens = <AdminDashboardKitchen>[];
    for (var page = 1; page <= 10000; page++) {
      final payload = await get(
        '/admin/kitchens?page=$page&limit=100',
        authenticated: true,
      );
      if (payload is! Map<String, dynamic> ||
          payload['items'] is! List ||
          payload['hasMore'] is! bool) {
        throw const AdminApiException(
          502,
          'INVALID_RESPONSE',
          'Liste des cuisines autorisées invalide.',
        );
      }
      kitchens.addAll(
        _mapItems(payload['items'], AdminDashboardKitchen.fromJson),
      );
      if (payload['hasMore'] == false) return kitchens;
      if ((payload['items'] as List).isEmpty) break;
    }
    throw const AdminApiException(
      502,
      'INVALID_RESPONSE',
      'Pagination des cuisines invalide.',
    );
  }

  Future<dynamic> _collection(
    String path, {
    required bool authenticated,
    int? page,
    int limit = 25,
  }) async {
    if (page == null) return _collectPages(path, authenticated: authenticated);
    if (page < 1 || page > 10000 || limit < 1 || limit > 100) {
      throw const AdminApiException(
        400,
        'INVALID_PAGE',
        'Pagination invalide.',
      );
    }
    final uri = Uri.parse(path);
    final payload = await get(
      uri
          .replace(
            queryParameters: {
              ...uri.queryParameters,
              'page': '$page',
              'limit': '$limit',
            },
          )
          .toString(),
      authenticated: authenticated,
    );
    if (payload is! Map<String, dynamic> ||
        payload['items'] is! List ||
        payload['total'] is! int ||
        (payload['total'] as int) < 0 ||
        (payload['items'] as List).length > limit ||
        (payload['page'] != null && payload['page'] != page)) {
      throw const AdminApiException(
        502,
        'INVALID_RESPONSE',
        'Page de résultats invalide.',
      );
    }
    final rows = payload['items'] as List;
    final total = payload['total'] as int;
    final expected = (total - (page - 1) * limit).clamp(0, limit);
    final ids = <String>{};
    if (rows.length != expected ||
        rows.any((row) {
          final id = row is Map
              ? row['id'] ??
                    (row['payment'] is Map ? row['payment']['id'] : null)
              : null;
          return id is! String || !ids.add(id);
        })) {
      throw const AdminApiException(
        502,
        'INVALID_RESPONSE',
        'Page incomplète ou dupliquée. Actualise les résultats.',
      );
    }
    return payload;
  }

  // Publish only a complete collection. Never present page one as all records.
  Future<dynamic> _collectPages(
    String path, {
    required bool authenticated,
  }) async {
    final uri = Uri.parse(path);
    final revision = kitchenScope.revision;
    final items = <dynamic>[];
    final seen = <String>{};
    int? expectedTotal;
    for (var page = 1; page <= 10000; page++) {
      if (revision != kitchenScope.revision) {
        throw const AdminApiException(
          409,
          'KITCHEN_CONTEXT_CHANGED',
          'Cuisine modifiée pendant le chargement.',
        );
      }
      final payload = await get(
        uri
            .replace(
              queryParameters: {
                ...uri.queryParameters,
                'page': '$page',
                'limit': '100',
              },
            )
            .toString(),
        authenticated: authenticated,
      );
      if (payload is! Map<String, dynamic> ||
          payload['items'] is! List ||
          payload['total'] is! int) {
        throw const AdminApiException(
          502,
          'INVALID_RESPONSE',
          'Pagination invalide.',
        );
      }
      final rows = payload['items'] as List;
      final total = payload['total'] as int;
      expectedTotal ??= total;
      if (total < 0 ||
          total != expectedTotal ||
          (payload['page'] != null && payload['page'] != page)) {
        throw const AdminApiException(
          409,
          'COLLECTION_CHANGED',
          'La liste a changé. Actualise les résultats.',
        );
      }
      for (final row in rows) {
        final id = row is Map
            ? (row['id'] ??
                  (row['payment'] is Map ? row['payment']['id'] : null))
            : null;
        if (id is! String || !seen.add(id)) {
          throw const AdminApiException(
            409,
            'COLLECTION_CHANGED',
            'Résultats incohérents. Actualise la liste.',
          );
        }
        items.add(row);
      }
      if (items.length == total) {
        return {
          ...payload,
          'items': items,
          'page': 1,
          'limit': 100,
          'hasMore': false,
        };
      }
      if (rows.isEmpty || items.length > total || payload['hasMore'] == false) {
        break;
      }
    }
    throw const AdminApiException(
      502,
      'INCOMPLETE_COLLECTION',
      'Liste incomplète. Réessaie le chargement.',
    );
  }

  Future<AdminOrdersPage> fetchOrders({
    String? search,
    String? view,
    int? page,
    int limit = 25,
    AdminOrderFilters filters = const AdminOrderFilters(),
  }) async {
    final query = <String, String>{'page': '1', 'limit': '100'};
    if (search != null && search.trim().isNotEmpty) {
      query['search'] = search.trim();
    }
    if (view != null && view.isNotEmpty) query['view'] = view;
    query.addAll(filters.toQuery());
    final payload = await _collection(
      _withQuery('/admin/orders', query),
      authenticated: true,
      page: page,
      limit: limit,
    );
    if (payload is! Map<String, dynamic>) {
      throw const AdminApiException(
        502,
        'INVALID_RESPONSE',
        'Liste des commandes invalide.',
      );
    }
    return AdminOrdersPage.fromJson(payload);
  }

  Future<AdminOrderDetail> fetchOrderDetail(String id) async {
    final payload = await get('/admin/orders/$id', authenticated: true);
    if (payload is! Map<String, dynamic>) {
      throw const AdminApiException(
        502,
        'INVALID_RESPONSE',
        'Détail commande invalide.',
      );
    }
    return AdminOrderDetail.fromJson(payload);
  }

  Future<dynamic> cancelOrder(
    String id,
    String reason, {
    String? idempotencyKey,
    String? reasonCode,
    int? refundAmount,
    bool? returnMeals,
  }) {
    final body = <String, dynamic>{
      if (reason.trim().isNotEmpty) 'reason': reason.trim(),
      'reasonCode': ?reasonCode,
      'refundAmount': ?refundAmount,
      'returnMeals': ?returnMeals,
    };
    return idempotencyKey != null
        ? post(
            '/admin/orders/$id/cancel',
            body: body,
            authenticated: true,
            idempotencyKey: idempotencyKey,
          )
        : mutations.run('order.cancel', id, body);
  }

  /// Confirme une commande payée en attente : elle part au KDS.
  Future<dynamic> acceptOrder(
    String id, {
    int? expectedVersion,
    String? note,
  }) => mutations.run('order.accept', id, {
    'expectedVersion': ?expectedVersion,
    if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
  });

  /// Refus = annulation motivée (remboursement automatique si payée).
  Future<dynamic> rejectOrder(
    String id, {
    required String reasonCode,
    String reason = '',
  }) => mutations.run('order.reject', id, {
    'reasonCode': reasonCode,
    if (reason.trim().isNotEmpty) 'reason': reason.trim(),
  });

  /// Déclare un incident sur une commande (droit `orders.incidents`).
  Future<dynamic> createOrderIncident(
    String orderId, {
    required String type,
    required String description,
  }) async {
    final body = {'type': type, 'description': description.trim()};
    // Sans réponse, le même incident renvoyé garde sa clé : jamais de doublon.
    final attempt = jsonEncode([orderId, body]);
    final key = _incidentKeys[attempt] ??= newMutationKey();
    try {
      final created = await post(
        '/admin/orders/$orderId/incidents',
        body: body,
        authenticated: true,
        idempotencyKey: key,
      );
      _incidentKeys.remove(attempt);
      return created;
    } on AdminApiException catch (e) {
      if (e.statusCode >= 400 && e.statusCode < 500) {
        _incidentKeys.remove(attempt);
      }
      rethrow;
    }
  }

  final _incidentKeys = <String, String>{};

  /// File des incidents de la cuisine sélectionnée (droit `orders.read`) ;
  /// `active` = ouverts + en cours, chaîne vide = tous.
  Future<
    ({List<AdminOrderIncident> items, int total, int open, int inProgress})
  >
  fetchIncidents({
    String status = 'active',
    int offset = 0,
    int limit = 50,
  }) async {
    final payload = await get(
      _withQuery('/admin/incidents', {
        if (status.isNotEmpty) 'status': status,
        'limit': '$limit',
        'offset': '$offset',
      }),
      authenticated: true,
    );
    final json = payload is Map<String, dynamic>
        ? payload
        : const <String, dynamic>{};
    final counts = json['counts'] is Map ? json['counts'] as Map : const {};
    return (
      items: _mapItems(json['items'], AdminOrderIncident.fromJson),
      total: _int(json['total']),
      open: _int(counts['open']),
      inProgress: _int(counts['inProgress']),
    );
  }

  /// take / resolve (action corrective obligatoire) / close / reopen.
  Future<dynamic> transitionIncident(
    String incidentId,
    String action, {
    String? correctiveAction,
  }) => post(
    '/admin/incidents/$incidentId/transition',
    body: {
      'action': action,
      if (correctiveAction != null && correctiveAction.trim().isNotEmpty)
        'correctiveAction': correctiveAction.trim(),
    },
    authenticated: true,
    idempotencyKey: newMutationKey(),
  );

  /// Mode « cuisine chargée » de la cuisine sélectionnée.
  Future<KitchenBusy> fetchKitchenBusy() async =>
      _kitchenBusy(await get('/admin/kds/busy', authenticated: true));

  /// Ajoute [minutes] au délai annoncé pendant deux heures ; 0 arrête le mode.
  Future<KitchenBusy> setKitchenBusy(int minutes) async => _kitchenBusy(
    await post(
      '/admin/kds/busy',
      body: {'minutes': minutes, 'kitchenId': ?kitchenScope.selectedId},
      authenticated: true,
      idempotencyKey: newMutationKey(),
    ),
  );

  /// Le colis d'une livraison échouée est revenu en cuisine.
  Future<dynamic> returnReceived(String orderId, {String note = ''}) => post(
    '/admin/orders/$orderId/return-received',
    body: {if (note.trim().isNotEmpty) 'note': note.trim()},
    authenticated: true,
    idempotencyKey: newMutationKey(),
  );

  /// Support : remet à zéro les essais du code de remise (verrou après 5 essais).
  Future<dynamic> resetDeliveryProof(String orderId, {String note = ''}) =>
      post(
        '/admin/orders/$orderId/reset-delivery-proof',
        body: {if (note.trim().isNotEmpty) 'note': note.trim()},
        authenticated: true,
        idempotencyKey: newMutationKey(),
      );

  Future<AdminOrderEta> fetchOrderEta(
    String orderId, {
    bool live = false,
  }) async {
    final payload = await get(
      '/admin/orders/$orderId/eta${live ? '?live=1' : ''}',
      authenticated: true,
    );
    if (payload is! Map<String, dynamic>) {
      throw const AdminApiException(
        502,
        'INVALID_RESPONSE',
        'Estimation invalide.',
      );
    }
    return AdminOrderEta.fromJson(payload);
  }

  Future<List<Map<String, dynamic>>> fetchOrderDrivers() async {
    final payload = await get('/admin/orders/drivers', authenticated: true);
    return payload is Map<String, dynamic> ? _maps(payload['items']) : const [];
  }

  Future<dynamic> refundOrder(
    String id, {
    required int amount,
    required String reason,
    String? idempotencyKey,
  }) => idempotencyKey != null
      ? post(
          '/admin/orders/$id/refunds',
          body: {'amount': amount, 'reason': reason.trim()},
          authenticated: true,
          idempotencyKey: idempotencyKey,
        )
      : mutations.run('order.refund', id, {
          'amount': amount,
          'reason': reason.trim(),
        });

  Future<AdminPaymentsPage> fetchPayments({
    String? kitchenId,
    String? search,
    String? from,
    String? to,
    int? page,
    int limit = 25,
  }) async {
    final payload = await _collection(
      _withQuery('/admin/payments', {
        ..._periodQuery(kitchenId: kitchenId, from: from, to: to),
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      }),
      authenticated: true,
      page: page,
      limit: limit,
    );
    if (payload is! Map<String, dynamic>) {
      throw const AdminApiException(
        502,
        'INVALID_RESPONSE',
        'Paiements invalides.',
      );
    }
    return AdminPaymentsPage.fromJson(payload);
  }

  Future<AdminRefundsPage> fetchRefunds({
    String? kitchenId,
    String? search,
    String? from,
    String? to,
    int? page,
    int limit = 25,
  }) async {
    final payload = await _collection(
      _withQuery('/admin/refunds', {
        ..._periodQuery(kitchenId: kitchenId, from: from, to: to),
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      }),
      authenticated: true,
      page: page,
      limit: limit,
    );
    if (payload is! Map<String, dynamic>) {
      throw const AdminApiException(
        502,
        'INVALID_RESPONSE',
        'Remboursements invalides.',
      );
    }
    return AdminRefundsPage.fromJson(payload);
  }

  Future<AdminFinanceSnapshot> fetchFinance({
    String? kitchenId,
    String? range,
    String? from,
    String? to,
  }) async {
    final payload = await get(
      _withQuery('/admin/finance', {
        ..._periodQuery(kitchenId: kitchenId, from: from, to: to),
        if (range != null) 'range': range,
      }),
      authenticated: true,
    );
    if (payload is! Map<String, dynamic>) {
      throw const AdminApiException(
        502,
        'INVALID_RESPONSE',
        'Synthèse financière invalide.',
      );
    }
    return AdminFinanceSnapshot.fromJson(payload);
  }

  Future<AdminReconciliationPage> fetchReconciliation({
    String? kitchenId,
    String? search,
    String? from,
    String? to,
    int? page,
    int limit = 25,
  }) async {
    final payload = await _collection(
      _withQuery('/admin/finance/reconciliation', {
        ..._periodQuery(kitchenId: kitchenId, from: from, to: to),
        if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      }),
      authenticated: true,
      page: page,
      limit: limit,
    );
    if (payload is! Map<String, dynamic>) {
      throw const AdminApiException(
        502,
        'INVALID_RESPONSE',
        'Réconciliation invalide.',
      );
    }
    return AdminReconciliationPage.fromJson(payload);
  }

  /// Toutes les alertes paiement de la période (pages collectées).
  Future<List<AdminPaymentAlert>> fetchPaymentAlerts({
    String? kitchenId,
    String? from,
    String? to,
  }) async {
    final payload = await _collection(
      _withQuery(
        '/admin/finance/payment-alerts',
        _periodQuery(kitchenId: kitchenId, from: from, to: to),
      ),
      authenticated: true,
    );
    if (payload is! Map<String, dynamic>) {
      throw const AdminApiException(
        502,
        'INVALID_RESPONSE',
        'Alertes paiement invalides.',
      );
    }
    return _mapItems(payload['items'], AdminPaymentAlert.fromJson);
  }

  Future<AdminKdsPage> fetchKdsTickets({
    String? status,
    String? search,
    int? page,
    int limit = 25,
  }) async {
    final query = <String, String>{'page': '1', 'limit': '100'};
    if (status != null && status.isNotEmpty) query['status'] = status;
    if (search != null && search.trim().isNotEmpty) {
      query['search'] = search.trim();
    }
    final payload = await _collection(
      _withQuery('/admin/kds/tickets', query),
      authenticated: true,
      page: page,
      limit: limit,
    );
    if (payload is! Map<String, dynamic>) {
      throw const AdminApiException(
        502,
        'INVALID_RESPONSE',
        'Tickets KDS invalides.',
      );
    }
    return AdminKdsPage.fromJson(payload);
  }

  Future<AdminProductsPage> fetchProducts({
    String? search,
    String? kitchenId,
    String? categoryId,
    bool uncategorized = false,
    int? page,
    int limit = 25,
    AdminProductFilters filters = const AdminProductFilters(),
  }) async {
    final query = <String, String>{
      'page': '1',
      'limit': '100',
      ...filters.query,
    };
    if (search != null && search.trim().isNotEmpty) {
      query['search'] = search.trim();
    }
    if (kitchenId != null && kitchenId.isNotEmpty) {
      query['kitchenId'] = kitchenId;
    }
    if (uncategorized) {
      query['uncategorized'] = 'true';
    }
    if (categoryId != null && categoryId.isNotEmpty) {
      query['categoryId'] = categoryId;
    }
    final payload = await _collection(
      _withQuery('/admin/catalog/products', query),
      authenticated: true,
      page: page,
      limit: limit,
    );
    if (payload is! Map<String, dynamic>) {
      throw const AdminApiException(
        502,
        'INVALID_RESPONSE',
        'Catalogue invalide.',
      );
    }
    return AdminProductsPage.fromJson(payload);
  }

  Future<AdminCategoriesPage> fetchCategories() async {
    final payload = await _collectPages(
      _withQuery('/admin/catalog/categories', {'page': '1', 'limit': '100'}),
      authenticated: true,
    );
    if (payload is! Map<String, dynamic>) {
      throw const AdminApiException(
        502,
        'INVALID_RESPONSE',
        'Catégories invalides.',
      );
    }
    return AdminCategoriesPage.fromJson(payload);
  }

  Future<AdminCategoryRecord> saveCategory({
    String? id,
    required Map<String, dynamic> body,
    bool resume = false,
  }) => _saveCatalog(
    id == null ? 'POST' : 'PUT',
    '/admin/catalog/categories${id == null ? '' : '/$id'}',
    body,
    AdminCategoryRecord.fromJson,
    resume: resume,
  );

  Future<dynamic> moveProducts({
    required List<String> productIds,
    required String? targetCategoryId,
    required String reason,
  }) => post(
    '/admin/catalog/categories/move-products',
    body: {
      'productIds': productIds,
      'targetCategoryId': targetCategoryId,
      'reason': reason.trim(),
    },
    authenticated: true,
    idempotencyKey: newMutationKey(),
  );

  Future<dynamic> reorderCategories(List<String> categoryIds, String reason) =>
      post(
        '/admin/catalog/categories/reorder',
        body: {'categoryIds': categoryIds, 'reason': reason.trim()},
        authenticated: true,
        idempotencyKey: newMutationKey(),
      );

  Future<void> deleteCategory(String id, String reason) async {
    await delete(
      '/admin/catalog/categories/$id',
      body: {'reason': reason},
      authenticated: true,
    );
  }

  Future<AdminProductRecord> saveProduct({
    String? id,
    required Map<String, dynamic> body,
    bool resume = false,
  }) => _saveCatalog(
    id == null ? 'POST' : 'PUT',
    '/admin/catalog/products${id == null ? '' : '/$id'}',
    body,
    AdminProductRecord.fromJson,
    resume: resume,
  );

  /// Brouillon lié dans une autre cuisine : le même plat pour les clients, avec
  /// son prix, son stock et sa recette.
  Future<void> offerProductInKitchen(
    String id, {
    required String targetKitchenId,
    required String reason,
  }) => post(
    '/admin/catalog/products/$id/offer-in-kitchen',
    body: {'targetKitchenId': targetKitchenId, 'reason': reason},
    authenticated: true,
    idempotencyKey: newMutationKey(),
  );

  /// Copie brouillon, non disponible, dans la même cuisine.
  Future<AdminProductRecord> duplicateProduct(String id) async {
    final payload = await post(
      '/admin/catalog/products/$id/duplicate',
      authenticated: true,
      idempotencyKey: newMutationKey(),
    );
    if (payload is! Map<String, dynamic> || payload['id'] is! String) {
      throw const AdminApiException(
        502,
        'INVALID_RESPONSE',
        'Copie non confirmée par le serveur.',
      );
    }
    return AdminProductRecord.fromJson(payload);
  }

  Future<AdminProductRecord> setProductAvailability(
    String id,
    bool available,
  ) async {
    final payload = await patch(
      '/admin/catalog/products/$id/availability',
      body: {'available': available},
      authenticated: true,
    );
    if (payload is! Map<String, dynamic>) {
      throw const AdminApiException(
        502,
        'INVALID_RESPONSE',
        'Réponse disponibilité invalide.',
      );
    }
    return AdminProductRecord.fromJson(payload);
  }

  Future<void> archiveProduct(
    String id,
    String reason, {
    String? idempotencyKey,
  }) async {
    if (idempotencyKey != null) {
      await delete(
        '/admin/catalog/products/$id',
        body: {'reason': reason.trim()},
        authenticated: true,
        idempotencyKey: idempotencyKey,
      );
    } else {
      await mutations.run('product.archive', id, {'reason': reason.trim()});
    }
  }

  Future<AdminIngredientsPage> fetchIngredients({
    String? search,
    String? kitchenId,
    int? page,
    int limit = 25,
  }) async {
    final query = <String, String>{'page': '1', 'limit': '100'};
    if (search != null && search.trim().isNotEmpty) {
      query['search'] = search.trim();
    }
    if (kitchenId != null && kitchenId.isNotEmpty) {
      query['kitchenId'] = kitchenId;
    }
    final payload = await _collection(
      _withQuery('/admin/ingredients', query),
      authenticated: true,
      page: page,
      limit: limit,
    );
    if (payload is! Map<String, dynamic>) {
      throw const AdminApiException(
        502,
        'INVALID_RESPONSE',
        'Stocks invalides.',
      );
    }
    return AdminIngredientsPage.fromJson(payload);
  }

  Future<AdminIngredientRecord> saveIngredient({
    String? id,
    required Map<String, dynamic> body,
    bool resume = false,
  }) => _saveCatalog(
    id == null ? 'POST' : 'PUT',
    '/admin/ingredients${id == null ? '' : '/$id'}',
    body,
    AdminIngredientRecord.fromJson,
    resume: resume,
  );

  Future<AdminIngredientRecord> adjustIngredient(
    String id, {
    required int quantity,
    required String reason,
    String? idempotencyKey,
  }) async {
    final payload = idempotencyKey != null
        ? await post(
            '/admin/ingredients/$id/adjustments',
            body: {'quantity': quantity, 'reason': reason.trim()},
            authenticated: true,
            idempotencyKey: idempotencyKey,
          )
        : await mutations.run('ingredient.adjust', id, {
            'quantity': quantity,
            'reason': reason.trim(),
          });
    if (payload is! Map<String, dynamic>) {
      throw const AdminApiException(
        502,
        'INVALID_RESPONSE',
        'Réponse ajustement stock invalide.',
      );
    }
    return AdminIngredientRecord.fromJson(payload);
  }

  Future<AdminStockMovementsPage> fetchStockMovements({
    String? kitchenId,
    String? search,
    String? from,
    String? to,
    int? page,
    int limit = 25,
  }) async {
    final query = _periodQuery(kitchenId: kitchenId, from: from, to: to);
    if (kitchenId != null && kitchenId.isNotEmpty) {
      query['kitchenId'] = kitchenId;
    }
    if (search != null && search.trim().isNotEmpty) {
      query['search'] = search.trim();
    }
    final payload = await _collection(
      _withQuery('/admin/stock-movements', query),
      authenticated: true,
      page: page,
      limit: limit,
    );
    if (payload is! Map<String, dynamic>) {
      throw const AdminApiException(
        502,
        'INVALID_RESPONSE',
        'Mouvements de stock invalides.',
      );
    }
    return AdminStockMovementsPage.fromJson(payload);
  }

  Future<AdminRecipesPage> fetchRecipes({
    String? kitchenId,
    String? search,
    int? page,
    int limit = 25,
  }) async {
    final query = <String, String>{'page': '1', 'limit': '100'};
    if (kitchenId != null && kitchenId.isNotEmpty) {
      query['kitchenId'] = kitchenId;
    }
    if (search != null && search.trim().isNotEmpty) {
      query['search'] = search.trim();
    }
    final payload = await _collection(
      _withQuery('/admin/recipes', query),
      authenticated: true,
      page: page,
      limit: limit,
    );
    if (payload is! Map<String, dynamic>) {
      throw const AdminApiException(
        502,
        'INVALID_RESPONSE',
        'Recettes invalides.',
      );
    }
    return AdminRecipesPage.fromJson(payload);
  }

  Future<AdminRecipeRecord> saveRecipe({
    String? id,
    required Map<String, dynamic> body,
    bool resume = false,
  }) => _saveCatalog(
    id == null ? 'POST' : 'PUT',
    '/admin/recipes${id == null ? '' : '/$id'}',
    body,
    AdminRecipeRecord.fromJson,
    resume: resume,
  );

  Future<void> deleteRecipe(String id, String reason) async {
    await delete(
      '/admin/recipes/$id',
      body: {'reason': reason},
      authenticated: true,
    );
  }

  Future<AdminKdsTicket> fetchKdsTicket(String id) async =>
      AdminKdsTicket.fromJson(
        Map<String, dynamic>.from(
          await get('/admin/kds/tickets/$id', authenticated: true) as Map,
        ),
      );
  Future<dynamic> updateKdsTicket(String id, Map<String, dynamic> body) =>
      mutations.run('kds.update', id, body);
  Future<dynamic> startKdsTicket(
    String id, {
    String? idempotencyKey,
    int? expectedVersion,
  }) {
    final body = {
      if (expectedVersion != null) 'expectedVersion': expectedVersion,
    };
    return idempotencyKey != null
        ? post(
            '/admin/kds/tickets/$id/start',
            authenticated: true,
            idempotencyKey: idempotencyKey,
            body: body,
          )
        : mutations.run('kds.start', id, body);
  }

  Future<dynamic> completeKdsTicket(
    String id, {
    String? idempotencyKey,
    int? expectedVersion,
  }) {
    final body = {
      if (expectedVersion != null) 'expectedVersion': expectedVersion,
    };
    return idempotencyKey != null
        ? post(
            '/admin/kds/tickets/$id/complete',
            authenticated: true,
            idempotencyKey: idempotencyKey,
            body: body,
          )
        : mutations.run('kds.complete', id, body);
  }

  Future<dynamic> receivePurchaseOrder(String id, String reason) =>
      mutations.run('purchase.receive', id, {'reason': reason.trim()});
  Future<dynamic> adjustProductStock(String id, int quantity, String reason) =>
      mutations.run('product.adjust', id, {
        'quantity': quantity,
        'reason': reason.trim(),
      });
  Future<dynamic> dispatchOffer(
    String id,
    String driverId, {
    int? expiresInSeconds,
  }) => mutations.run('dispatch.offer', id, {
    'driverId': driverId,
    if (expiresInSeconds != null) 'expiresInSeconds': expiresInSeconds,
  });
  Future<dynamic> assignDispatchJob(
    String id,
    String driverId,
    String reason, {
    bool reassign = false,
  }) => mutations.run(reassign ? 'dispatch.reassign' : 'dispatch.assign', id, {
    'driverId': driverId,
    'reason': reason.trim(),
  });

  Future<dynamic> get(String path, {bool authenticated = false}) =>
      request('GET', path, authenticated: authenticated);

  Future<dynamic> put(
    String path, {
    Object? body,
    bool authenticated = false,
    String? idempotencyKey,
  }) => request(
    'PUT',
    path,
    body: body,
    authenticated: authenticated,
    idempotencyKey: idempotencyKey,
  );

  Future<dynamic> patch(
    String path, {
    Object? body,
    bool authenticated = false,
  }) => request('PATCH', path, body: body, authenticated: authenticated);

  Future<dynamic> post(
    String path, {
    Object? body,
    bool authenticated = false,
    String? idempotencyKey,
  }) => request(
    'POST',
    path,
    body: body,
    authenticated: authenticated,
    idempotencyKey: idempotencyKey,
  );

  Future<dynamic> delete(
    String path, {
    Object? body,
    bool authenticated = false,
    String? idempotencyKey,
  }) => request(
    'DELETE',
    path,
    body: body,
    authenticated: authenticated,
    idempotencyKey: idempotencyKey,
  );

  Future<dynamic> request(
    String method,
    String path, {
    Object? body,
    bool authenticated = false,
    bool retryAfterRefresh = true,
    String? idempotencyKey,
  }) async {
    method = method.toUpperCase();
    final expiresAt = _accessExpiresAt;
    if (authenticated &&
        refreshToken != null &&
        expiresAt != null &&
        !DateTime.now().isBefore(expiresAt)) {
      await _refreshAccessToken();
    }
    final frozenBody = body == null ? null : jsonDecode(jsonEncode(body));
    var uri = _baseUri.resolve(path.startsWith('/') ? path.substring(1) : path);
    final revision = kitchenScope.revision;
    final sessionEpoch = _sessionEpoch;
    final sentAccess = accessToken;
    final scoped =
        _isKitchenScopedPath(uri.path) &&
        !(uri.path.endsWith('/admin/support/tickets') &&
            uri.queryParameters['kind'] == 'account');
    // Global CRM/ticket access does not require a selected kitchen, but a
    // changed UI context must still invalidate late responses and retries.
    final contextBound =
        scoped ||
        RegExp(r'/(?:admin/)?support/tickets(?:/|$)').hasMatch(uri.path) ||
        RegExp(r'/admin/(customers|campaigns|coupons)(?:/|$)')
            .hasMatch(uri.path);
    final preview =
        method == 'POST' &&
        RegExp(r'/admin/catalog/products/[^/]+/preview$').hasMatch(uri.path);
    final accountReview =
        ['POST', 'PUT'].contains(method) &&
        RegExp(r'/admin/support/tickets/[^/]+/(account-review|management)$')
            .hasMatch(uri.path);
    if (scoped && kitchenScope.configured) {
      if (!kitchenScope.hasAccess && !accountReview) {
        throw const AdminApiException(
          403,
          'NO_KITCHEN',
          'Aucune cuisine autorisée.',
        );
      }
      final selected = kitchenScope.selectedId;
      final requested = uri.queryParameters['kitchenId'];
      if ((requested != null && requested != selected) ||
          (body is Map &&
              body['kitchenId'] != null &&
              body['kitchenId'] != selected)) {
        throw const AdminApiException(
          409,
          'KITCHEN_CONTEXT_CHANGED',
          'Le périmètre cuisine a changé. Recharge les données.',
        );
      }
      if (method == 'GET' &&
          selected != null &&
          _acceptsKitchenFilter(uri.path)) {
        uri = uri.replace(
          queryParameters: {...uri.queryParameters, 'kitchenId': selected},
        );
      }
      if (!['GET', 'HEAD'].contains(method) &&
          !preview &&
          !uri.path.endsWith('/admin/reports/export') &&
          !accountReview &&
          !kitchenScope.canMutate) {
        throw const AdminApiException(
          409,
          'SELECT_KITCHEN',
          'Choisis une cuisine avant de modifier ses données.',
        );
      }
    }
    final headers = <String, String>{
      'Accept': 'application/json',
      'Content-Type': 'application/json',
    };
    if (authenticated && accessToken != null) {
      headers['Authorization'] = 'Bearer $accessToken';
    }
    if (idempotencyKey != null) headers['Idempotency-Key'] = idempotencyKey;
    if (authenticated && sentAccess == null) {
      throw const AdminApiException(401, 'UNAUTHENTICATED', 'Session expirée.');
    }
    try {
      final result = await _exchange(
        http.Request(method, uri)
          ..headers.addAll(headers)
          ..body = frozenBody == null ? '' : jsonEncode(frozenBody),
      );
      if (authenticated && sessionEpoch != _sessionEpoch) {
        throw const AdminApiException(
          401,
          'UNAUTHENTICATED',
          'La session a changé.',
        );
      }
      if (contextBound && revision != kitchenScope.revision) {
        throw const AdminApiException(
          409,
          'KITCHEN_CONTEXT_CHANGED',
          'La réponse concerne une ancienne cuisine.',
        );
      }
      return result;
    } on AdminApiException catch (error) {
      if (authenticated && sessionEpoch != _sessionEpoch) {
        throw const AdminApiException(
          401,
          'UNAUTHENTICATED',
          'La session a changé.',
        );
      }
      if (contextBound && revision != kitchenScope.revision) {
        throw const AdminApiException(
          409,
          'KITCHEN_CONTEXT_CHANGED',
          'Le périmètre cuisine a changé.',
        );
      }
      if (error.statusCode == 401 &&
          authenticated &&
          retryAfterRefresh &&
          refreshToken != null) {
        if (sentAccess == accessToken) await _refreshAccessToken();
        if (sessionEpoch != _sessionEpoch) {
          throw const AdminApiException(
            401,
            'UNAUTHENTICATED',
            'Session expirée.',
          );
        }
        if (contextBound && revision != kitchenScope.revision) {
          throw const AdminApiException(
            409,
            'KITCHEN_CONTEXT_CHANGED',
            'Le périmètre cuisine a changé.',
          );
        }
        return request(
          method,
          path,
          body: frozenBody,
          authenticated: authenticated,
          retryAfterRefresh: false,
          idempotencyKey: idempotencyKey,
        );
      }
      if (error.statusCode == 401 && authenticated) {
        _endSession(message: 'Session expirée. Reconnecte-toi.');
      }
      rethrow;
    }
  }

  Future<dynamic> _exchange(http.Request request) async {
    try {
      return await (() async {
        final response = await _client.send(request);
        return _decode(response);
      })().timeout(requestTimeout);
    } on TimeoutException {
      throw const AdminApiException(
        0,
        'NETWORK_TIMEOUT',
        'Délai réseau dépassé. Vérifie le résultat avant de reprendre une opération.',
      );
    } on AdminApiException {
      rethrow;
    } on Exception {
      throw const AdminApiException(
        0,
        'NETWORK_ERROR',
        'Réseau indisponible. Les opérations non confirmées restent à vérifier.',
      );
    }
  }

  Future<void> logout() async {
    final oldAccess = accessToken;
    // Local exit happens immediately. No refresh and no late remote response can
    // restore these tokens or erase a newer login.
    _endSession();
    if (oldAccess != null) {
      await _exchange(
        http.Request('POST', _baseUri.resolve('auth/logout'))
          ..headers.addAll({
            'Authorization': 'Bearer $oldAccess',
            'Accept': 'application/json',
            'Content-Type': 'application/json',
          }),
      );
    }
  }

  Future<void> _refreshAccessToken() {
    final current = _refreshing;
    if (current != null) return current;
    final refresh = refreshToken;
    if (refresh == null) {
      throw const AdminApiException(401, 'UNAUTHENTICATED', 'Session expirée.');
    }
    late final Future<void> future;
    future = _performRefresh(refresh).whenComplete(() {
      if (identical(_refreshing, future)) _refreshing = null;
    });
    _refreshing = future;
    return future;
  }

  Future<void> _performRefresh(String refresh) async {
    final epoch = _sessionEpoch;
    try {
      final payload = await post(
        '/auth/refresh',
        body: {'refreshToken': refresh},
      );
      if (epoch != _sessionEpoch) {
        throw const AdminApiException(
          401,
          'UNAUTHENTICATED',
          'Connexion remplacée.',
        );
      }
      if (payload is! Map<String, dynamic> ||
          payload['accessToken'] is! String ||
          payload['refreshToken'] is! String) {
        throw const AdminApiException(
          401,
          'UNAUTHENTICATED',
          'Réponse de session invalide.',
        );
      }
      accessToken = payload['accessToken'] as String;
      refreshToken = payload['refreshToken'] as String;
      _setAccessExpiry(payload['expiresIn']);
    } catch (_) {
      // A lost refresh response may already have rotated the secret. Never
      // retry that old refresh token; require a new authenticated login.
      if (epoch == _sessionEpoch) {
        _endSession(
          message: 'Session expirée ou non confirmée. Reconnecte-toi.',
        );
      }
      rethrow;
    }
  }

  Future<dynamic> _decode(http.StreamedResponse response) async {
    final body = await response.stream.bytesToString();
    dynamic json;
    try {
      json = body.isEmpty ? null : jsonDecode(body);
    } catch (_) {
      throw AdminApiException(
        response.statusCode,
        'INVALID_RESPONSE',
        'Réponse JSON invalide.',
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final error = json is Map<String, dynamic> ? json['error'] : null;
      final errorMap = error is Map<String, dynamic> ? error : const {};
      throw AdminApiException(
        response.statusCode,
        _string(errorMap['code'], fallback: 'API_ERROR'),
        serverMessage(
          _string(
            errorMap['message'],
            fallback: response.statusCode == 429
                ? 'Trop de requêtes. Réessaie plus tard.'
                : response.statusCode == 503
                ? 'Service momentanément indisponible.'
                : 'La requête a échoué.',
          ),
        ),
      );
    }
    if (json is Map<String, dynamic> && json.containsKey('data')) {
      return json['data'];
    }
    return json;
  }
}

abstract class AdminKitchenController extends ChangeNotifier {
  AdminKitchenController(this.api) : _revision = api.kitchenScope.revision {
    api.recoveryVersion.addListener(_afterRecovery);
    api.liveVersion.addListener(_afterLiveUpdate);
  }
  Future<void> load();
  bool get loading;
  bool mutating = false;
  bool get busy => loading || mutating;
  void _afterLiveUpdate() {
    if (isCurrentContext && !busy) load();
  }

  void _afterRecovery() {
    if (isCurrentContext) load();
  }

  Future<bool> performMutation(
    Future<dynamic> Function() operation,
    Future<void> Function() refresh,
    void Function(Object) onError,
  ) async {
    if (!allowMutation()) return false;
    mutating = true;
    notifyListeners();
    try {
      await operation();
      if (!isCurrentContext) return false;
      await refresh();
      return true;
    } catch (exception) {
      if (isCurrentContext) onError(exception);
      return false;
    } finally {
      mutating = false;
      if (isCurrentContext) notifyListeners();
    }
  }

  final AdminApiClient api;
  final int _revision;
  bool _disposed = false;
  int _loadId = 0;
  bool get isCurrentContext =>
      !_disposed && _revision == api.kitchenScope.revision;
  Timer? _searchTimer;
  int beginLoad() {
    _searchTimer?.cancel();
    return ++_loadId;
  }

  void debounce(Future<void> Function() operation) {
    beginLoad();
    _searchTimer = Timer(const Duration(milliseconds: 350), () {
      if (isCurrentContext) operation();
    });
  }

  bool isCurrentLoad(int id) => isCurrentContext && id == _loadId;
  bool allowMutation() {
    if (!isCurrentContext || mutating) return false;
    if (!api.kitchenScope.canMutate) {
      mutationScopeError();
      return false;
    }
    return true;
  }

  void mutationScopeError();
  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    api.recoveryVersion.removeListener(_afterRecovery);
    api.liveVersion.removeListener(_afterLiveUpdate);
    _searchTimer?.cancel();
    super.dispose();
  }
}

class AdminOrdersController extends AdminKitchenController {
  AdminOrdersController(super.api);

  List<AdminOrderRecord> items = const [];
  int total = 0;
  @override
  bool loading = false;
  String? error;

  final query = AdminListQuery();
  AdminOrderFilters filters = const AdminOrderFilters();
  String? get retainedSearch => query.search;

  /// Remplace les filtres serveur et revient à la première page.
  Future<void> filtersChanged(AdminOrderFilters next) async {
    filters = next;
    query.reset();
    items = const [];
    await load();
  }

  void searchChanged(String value) {
    query.reset(search: value);
    items = const [];
    loading = true;
    error = null;
    debounce(load);
    notifyListeners();
  }

  Future<void> filterChanged(String view) async {
    query.reset(filter: view);
    items = const [];
    await load();
  }

  Future<void> goToPage(int page) async {
    if (loading || page < 1 || page > query.lastPage) return;
    query.page = page;
    items = const [];
    await load();
  }

  @override
  Future<void> load({String? search}) async {
    if (search != null) {
      query.reset(search: search);
      items = const [];
    }
    if (!isCurrentContext) return;
    final loadId = beginLoad();
    loading = true;
    error = null;
    notifyListeners();
    try {
      final page = await api.fetchOrders(
        search: query.search,
        view: query.filter,
        page: query.page,
        limit: query.limit,
        filters: filters,
      );
      if (!isCurrentLoad(loadId)) return;
      if (!query.acceptTotal(page.total)) {
        await load();
        return;
      }
      items = page.items;
      total = page.total;
    } catch (exception) {
      if (!isCurrentLoad(loadId)) return;
      error = exception is AdminApiException
          ? exception.message
          : 'Chargement des commandes impossible.';
    } finally {
      if (isCurrentLoad(loadId)) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<AdminOrderDetail> detail(String id) => api.fetchOrderDetail(id);

  Future<bool> cancel(String id, String reason) =>
      performMutation(() => api.cancelOrder(id, reason), load, (exception) {
        error = exception is AdminApiException
            ? exception.message
            : 'Annulation impossible.';
      });
  Future<bool> refund(
    String id, {
    required int amount,
    required String reason,
  }) => performMutation(
    () => api.refundOrder(id, amount: amount, reason: reason),
    load,
    (exception) {
      error = exception is AdminApiException
          ? exception.message
          : 'Remboursement impossible.';
    },
  );

  @override
  void mutationScopeError() {
    error = 'Choisis une cuisine pour cette action.';
    notifyListeners();
  }
}

class AdminFinanceController extends AdminKitchenController {
  AdminFinanceController(super.api, {this.kitchenId});

  final String? kitchenId;
  AdminFinanceSnapshot? summary;
  List<AdminPaymentRecord> payments = const [];
  List<AdminRefundRecord> refunds = const [];
  List<AdminReconciliationRecord> reconciliation = const [];
  List<AdminPaymentAlert> paymentAlerts = const [];
  @override
  bool loading = false;
  String? error;

  final paymentsQuery = AdminListQuery();
  final refundsQuery = AdminListQuery();
  final reconciliationQuery = AdminListQuery();
  void searchChanged(AdminListQuery query, String value) {
    query.reset(search: value);
    _clearLists();
    loading = true;
    error = null;
    debounce(load);
    notifyListeners();
  }

  void _clearLists() {
    payments = const [];
    refunds = const [];
    reconciliation = const [];
    paymentAlerts = const [];
  }

  Future<void> goToPage(AdminListQuery query, int page) async {
    if (loading || page < 1 || page > query.lastPage) return;
    query.page = page;
    _clearLists();
    await load();
  }

  AdminReportSelection get selection => api.financePeriod;
  String? get retainedFrom => selection.from;
  String? get retainedTo => selection.to;
  Future<void> selectPeriod(String range) => load(range: range);

  @override
  Future<void> load({
    String? from,
    String? to,
    bool resetPeriod = false,
    String? range,
  }) async {
    if (!isCurrentContext) return;
    if (from != null || to != null || resetPeriod || range != null) {
      paymentsQuery.reset();
      refundsQuery.reset();
      reconciliationQuery.reset();
      _clearLists();
      summary = null;
      if (range != null || resetPeriod) {
        selection.choosePreset(range ?? '30d');
      } else {
        selection.chooseBounds(
          from: from ?? selection.from,
          to: to ?? selection.to,
        );
      }
    }
    final periodRevision = selection.revision;
    final loadId = beginLoad();
    loading = true;
    error = null;
    notifyListeners();
    try {
      final nextSummary = await api.fetchFinance(
        kitchenId: kitchenId,
        from: selection.query['from'],
        to: selection.query['to'],
        range: selection.query['range'],
      );
      if (!isCurrentLoad(loadId) || selection.revision != periodRevision) {
        return;
      }
      final period = nextSummary.period;
      if (period == null) {
        throw const AdminApiException(
          502,
          'INVALID_REPORT_PERIOD',
          'La période du rapport manque. Mets à jour le Core API.',
        );
      }
      selection.accept(period);
      final result = await Future.wait([
        api.fetchPayments(
          page: paymentsQuery.page,
          limit: paymentsQuery.limit,
          search: paymentsQuery.search,
          kitchenId: kitchenId,
          from: retainedFrom,
          to: retainedTo,
        ),
        api.fetchRefunds(
          page: refundsQuery.page,
          limit: refundsQuery.limit,
          search: refundsQuery.search,
          kitchenId: kitchenId,
          from: retainedFrom,
          to: retainedTo,
        ),
        api.fetchReconciliation(
          page: reconciliationQuery.page,
          limit: reconciliationQuery.limit,
          search: reconciliationQuery.search,
          kitchenId: kitchenId,
          from: retainedFrom,
          to: retainedTo,
        ),
        api.fetchPaymentAlerts(
          kitchenId: kitchenId,
          from: retainedFrom,
          to: retainedTo,
        ),
      ]);
      if (!isCurrentLoad(loadId) || selection.revision != periodRevision) {
        return;
      }
      final paymentsPage = result[0] as AdminPaymentsPage;
      final refundsPage = result[1] as AdminRefundsPage;
      final reconciliationPage = result[2] as AdminReconciliationPage;
      final validPayments = paymentsQuery.acceptTotal(paymentsPage.total);
      final validRefunds = refundsQuery.acceptTotal(refundsPage.total);
      final validReconciliation = reconciliationQuery.acceptTotal(
        reconciliationPage.total,
      );
      if (!validPayments || !validRefunds || !validReconciliation) {
        await load();
        return;
      }
      summary = nextSummary;
      payments = (result[0] as AdminPaymentsPage).items;
      refunds = (result[1] as AdminRefundsPage).items;
      reconciliation = (result[2] as AdminReconciliationPage).items;
      paymentAlerts = result[3] as List<AdminPaymentAlert>;
    } catch (exception) {
      if (!isCurrentLoad(loadId) || selection.revision != periodRevision) {
        return;
      }
      error = exception is AdminApiException
          ? exception.message
          : 'Chargement des finances impossible.';
    } finally {
      if (isCurrentLoad(loadId) && selection.revision == periodRevision) {
        loading = false;
        notifyListeners();
      }
    }
  }

  @override
  void mutationScopeError() {
    error = 'Choisis une cuisine pour cette action.';
    notifyListeners();
  }
}

class AdminKdsController extends AdminKitchenController {
  AdminKdsController(super.api);

  List<AdminKdsTicket> items = const [];
  int total = 0;
  @override
  bool loading = false;
  String? error;

  final query = AdminListQuery();

  /// Mode cuisine : toutes les pages sont lues, aucun ticket actif n'est tronqué.
  bool all = false;
  void searchChanged(String value) {
    query.reset(search: value);
    items = const [];
    loading = true;
    error = null;
    debounce(load);
    notifyListeners();
  }

  Future<void> filterChanged(String status) async {
    query.reset(filter: status);
    items = const [];
    await load();
  }

  Future<void> goToPage(int page) async {
    if (loading || page < 1 || page > query.lastPage) return;
    query.page = page;
    items = const [];
    await load();
  }

  @override
  Future<void> load() async {
    if (!isCurrentContext) return;
    final loadId = beginLoad();
    loading = true;
    error = null;
    notifyListeners();
    try {
      final page = await api.fetchKdsTickets(
        // Les critères de la page ne sont pas visibles en mode cuisine.
        status: all ? '' : query.filter,
        search: all ? '' : query.search,
        page: all ? null : query.page,
        limit: query.limit,
      );
      if (!isCurrentLoad(loadId)) return;
      if (!all && !query.acceptTotal(page.total)) {
        await load();
        return;
      }
      items = page.items;
      total = page.total;
    } catch (exception) {
      if (!isCurrentLoad(loadId)) return;
      if (exception is AdminApiException &&
          [401, 403].contains(exception.statusCode)) {
        items = const [];
      }
      error = exception is AdminApiException
          ? exception.message
          : 'Chargement du KDS impossible.';
    } finally {
      if (isCurrentLoad(loadId)) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<bool> start(AdminKdsTicket ticket) => _mutate(
    () => api.startKdsTicket(ticket.id, expectedVersion: ticket.version),
  );

  Future<bool> complete(AdminKdsTicket ticket) => _mutate(
    () => api.completeKdsTicket(ticket.id, expectedVersion: ticket.version),
  );

  Future<bool> _mutate(Future<dynamic> Function() operation) =>
      performMutation(operation, load, (exception) {
        error = exception is AdminApiException
            ? exception.message
            : 'Mise à jour du ticket impossible.';
      });

  @override
  void mutationScopeError() {
    error = 'Choisis une cuisine pour cette action.';
    notifyListeners();
  }
}

class AdminCatalogController extends AdminKitchenController {
  AdminCatalogController(super.api, {this.kitchenId});

  final String? kitchenId;
  List<AdminProductRecord> items = const [];
  List<AdminCategoryRecord> categories = const [];
  int total = 0;
  @override
  bool loading = false;
  String? error;

  final query = AdminListQuery();
  AdminProductFilters filters = const AdminProductFilters();
  void searchChanged(String value) {
    query.reset(search: value);
    items = const [];
    loading = true;
    error = null;
    debounce(load);
    notifyListeners();
  }

  Future<void> filtersChanged(AdminProductFilters next) async {
    filters = next;
    query.reset();
    items = const [];
    await load();
  }

  Future<void> filterChanged(String categoryId) async {
    query.reset(filter: categoryId);
    items = const [];
    await load();
  }

  Future<void> goToPage(int page) async {
    if (loading || page < 1 || page > query.lastPage) return;
    query.page = page;
    items = const [];
    await load();
  }

  @override
  Future<void> load() async {
    if (!isCurrentContext) return;
    final loadId = beginLoad();
    loading = true;
    error = null;
    notifyListeners();
    try {
      final results = await Future.wait([
        api.fetchProducts(
          kitchenId: kitchenId,
          search: query.search,
          categoryId: query.filter == 'uncategorized' ? null : query.filter,
          uncategorized: query.filter == 'uncategorized',
          page: query.page,
          limit: query.limit,
          filters: filters,
        ),
        api.fetchCategories(),
      ]);
      if (!isCurrentLoad(loadId)) return;
      final page = results[0] as AdminProductsPage;
      final categoriesPage = results[1] as AdminCategoriesPage;
      if (!query.acceptTotal(page.total)) {
        await load();
        return;
      }
      items = page.items;
      total = page.total;
      categories = categoriesPage.items;
    } catch (exception) {
      if (!isCurrentLoad(loadId)) return;
      error = exception is AdminApiException
          ? exception.message
          : 'Chargement du catalogue impossible.';
    } finally {
      if (isCurrentLoad(loadId)) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<bool> save({String? id, required Map<String, dynamic> body}) =>
      _mutate(() => api.saveProduct(id: id, body: body));

  Future<bool> setAvailability(String id, bool available) =>
      _mutate(() => api.setProductAvailability(id, available));

  Future<bool> saveCategory({String? id, required Map<String, dynamic> body}) =>
      _mutate(() => api.saveCategory(id: id, body: body));

  Future<bool> deleteCategory(String id, String reason) =>
      _mutate(() => api.deleteCategory(id, reason));

  Future<bool> moveProducts(List<String> ids, String? target, String reason) =>
      _mutate(
        () => api.moveProducts(
          productIds: ids,
          targetCategoryId: target,
          reason: reason,
        ),
      );

  Future<bool> reorderCategories(List<String> ids, String reason) =>
      _mutate(() => api.reorderCategories(ids, reason));

  Future<bool> _mutate(Future<dynamic> Function() operation) =>
      performMutation(operation, load, (exception) {
        error = exception is AdminApiException
            ? exception.message
            : 'Modification du catalogue impossible.';
      });

  @override
  void mutationScopeError() {
    error = 'Choisis une cuisine pour cette action.';
    notifyListeners();
  }
}

class AdminInventoryController extends AdminKitchenController {
  AdminInventoryController(super.api, {this.kitchenId});

  final String? kitchenId;
  List<AdminIngredientRecord> items = const [];
  List<AdminStockMovementRecord> movements = const [];
  List<AdminRecipeRecord> recipes = const [];
  List<AdminProductRecord> products = const [];
  int total = 0;
  @override
  bool loading = false;
  String? error;

  final query = AdminListQuery();
  final movementsQuery = AdminListQuery();
  final recipesQuery = AdminListQuery();
  List<AdminIngredientRecord> recipeIngredients = const [];
  DateTime _movementTo = DateTime.now().toUtc();
  Future<void> refresh() async {
    _movementTo = DateTime.now().toUtc();
    await load();
  }

  void searchChanged(AdminListQuery target, String value) {
    target.reset(search: value);
    _clearLists();
    loading = true;
    error = null;
    debounce(load);
    notifyListeners();
  }

  void _clearLists() {
    items = const [];
    movements = const [];
    recipes = const [];
  }

  Future<void> goToPage(AdminListQuery target, int page) async {
    if (loading || page < 1 || page > target.lastPage) return;
    target.page = page;
    _clearLists();
    await load();
  }

  Future<bool> loadRecipeChoices() async {
    if (!isCurrentContext || loading) return false;
    loading = true;
    error = null;
    notifyListeners();
    final loadId = beginLoad();
    try {
      final result = await Future.wait([
        api.fetchProducts(kitchenId: kitchenId),
        api.fetchIngredients(kitchenId: kitchenId),
      ]);
      if (!isCurrentLoad(loadId)) return false;
      products = (result[0] as AdminProductsPage).items;
      recipeIngredients = (result[1] as AdminIngredientsPage).items;
      return true;
    } catch (exception) {
      if (isCurrentLoad(loadId)) {
        error = exception is AdminApiException
            ? exception.message
            : 'Choix de recette indisponibles.';
      }
      return false;
    } finally {
      if (isCurrentLoad(loadId)) {
        loading = false;
        notifyListeners();
      }
    }
  }

  @override
  Future<void> load() async {
    if (!isCurrentContext) return;
    final loadId = beginLoad();
    loading = true;
    error = null;
    notifyListeners();
    try {
      final results = await Future.wait([
        api.fetchIngredients(
          kitchenId: kitchenId,
          page: query.page,
          limit: query.limit,
          search: query.search,
        ),
        api.fetchStockMovements(
          kitchenId: kitchenId,
          page: movementsQuery.page,
          limit: movementsQuery.limit,
          search: movementsQuery.search,
          from: _movementTo
              .subtract(const Duration(days: 30))
              .toIso8601String(),
          to: _movementTo.toIso8601String(),
        ),
        api.fetchRecipes(
          kitchenId: kitchenId,
          page: recipesQuery.page,
          limit: recipesQuery.limit,
          search: recipesQuery.search,
        ),
      ]);
      if (!isCurrentLoad(loadId)) return;
      final ingredients = results[0] as AdminIngredientsPage;
      final stockMovements = results[1] as AdminStockMovementsPage;
      final recipesPage = results[2] as AdminRecipesPage;
      final validIngredients = query.acceptTotal(ingredients.total);
      final validMovements = movementsQuery.acceptTotal(stockMovements.total);
      final validRecipes = recipesQuery.acceptTotal(recipesPage.total);
      if (!validIngredients || !validMovements || !validRecipes) {
        await load();
        return;
      }
      items = ingredients.items;
      total = ingredients.total;
      movements = stockMovements.items;
      recipes = recipesPage.items;
    } catch (exception) {
      if (!isCurrentLoad(loadId)) return;
      error = exception is AdminApiException
          ? exception.message
          : 'Chargement des stocks impossible.';
    } finally {
      if (isCurrentLoad(loadId)) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<bool> save({String? id, required Map<String, dynamic> body}) =>
      _mutate(() => api.saveIngredient(id: id, body: body));

  Future<bool> adjust(
    String id, {
    required int quantity,
    required String reason,
  }) => _mutate(
    () => api.adjustIngredient(id, quantity: quantity, reason: reason),
  );

  Future<bool> saveRecipe({String? id, required Map<String, dynamic> body}) =>
      _mutate(() => api.saveRecipe(id: id, body: body));

  Future<bool> deleteRecipe(String id, String reason) =>
      _mutate(() => api.deleteRecipe(id, reason));

  Future<bool> _mutate(Future<dynamic> Function() operation) =>
      performMutation(operation, refresh, (exception) {
        error = exception is AdminApiException
            ? exception.message
            : 'Modification du stock impossible.';
      });

  @override
  void mutationScopeError() {
    error = 'Choisis une cuisine pour cette action.';
    notifyListeners();
  }
}

enum AdminSessionState { signedOut, signingIn, authenticated }

class AdminSessionController extends ChangeNotifier {
  AdminSessionController(this.api) {
    api.sessionVersion.addListener(_sessionEnded);
  }
  bool _disposed = false;
  int _attempt = 0;
  void _sessionEnded() {
    _attempt++;
    state = AdminSessionState.signedOut;
    user = null;
    dashboard = null;
    error = api.sessionError ?? error;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    api.sessionVersion.removeListener(_sessionEnded);
    super.dispose();
  }

  final AdminApiClient api;
  AdminSessionState state = AdminSessionState.signedOut;
  AdminUser? user;
  AdminDashboardSnapshot? dashboard;
  String? error;

  Future<void> signIn({
    required String email,
    required String password,
    required String totp,
  }) async {
    final attempt = ++_attempt;
    state = AdminSessionState.signingIn;
    error = null;
    notifyListeners();
    try {
      await api.login(email: email, password: password, totp: totp);
      if (_disposed || attempt != _attempt) return;
      user = await api.fetchCurrentUser();
      if (_disposed || attempt != _attempt) return;
      await api.fetchCapabilities();
      if (_disposed || attempt != _attempt) return;
      final kitchens = await api.fetchAuthorizedKitchens();
      if (_disposed || attempt != _attempt) return;
      api.kitchenScope.configure(
        kitchens,
        role: user!.role,
        staffKitchenId: user!.kitchenId,
      );
      dashboard = api.kitchenScope.hasAccess && api.allows('dashboard.read')
          ? await api.fetchDashboard()
          : null;
      if (_disposed || attempt != _attempt) return;
      state = AdminSessionState.authenticated;
    } catch (exception) {
      if (_disposed || attempt != _attempt) return;
      state = AdminSessionState.signedOut;
      error = exception is AdminApiException
          ? exception.message
          : 'Connexion administrative impossible.';
      try {
        await api.logout();
      } catch (_) {
        // Local invalidation precedes the remote request, even when
        // the network is already unavailable.
      }
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> signOut() async {
    error = null;
    try {
      await api.logout();
    } catch (_) {
      /* Local invalidation already happened; remote failure is not a failed exit. */
    } finally {
      // Do not erase a newer login while the previous remote logout was pending.
      if (!_disposed && api.accessToken == null) {
        state = AdminSessionState.signedOut;
        user = null;
        dashboard = null;
        error = null;
        notifyListeners();
      }
    }
  }
}

String _string(dynamic value, {String fallback = ''}) =>
    value is String && value.trim().isNotEmpty ? value : fallback;

bool _isKitchenScopedPath(String path) {
  final index = path.indexOf('/admin/');
  if (index < 0) return false;
  final resource = path.substring(index + '/admin/'.length);
  // Ticket identity and STAFF scope are enforced server-side, including global account tickets.
  if (RegExp(
    r'^support/tickets/[^/]+(?:/(management|assignees|history|account-review|privacy-preparation))?$',
  ).hasMatch(resource)) {
    return false;
  }
  return [
    'mutation-intents',
    'dashboard',
    'orders',
    'cake-quotes',
    'kds',
    'catalog/products',
    'ingredients',
    'stock-movements',
    'recipes',
    'payments',
    'refunds',
    'finance',
    'dispatch',
    'incidents',
    'purchase-orders',
    'support',
    'analytics',
    'reports',
  ].any((prefix) => resource == prefix || resource.startsWith('$prefix/'));
}

bool _acceptsKitchenFilter(String path) {
  final index = path.indexOf('/admin/');
  if (index < 0) return false;
  return const {
    'mutation-intents',
    'dashboard',
    'dashboard/demand-forecast',
    'orders',
    'cake-quotes',
    'kds/tickets',
    'kds/busy',
    'catalog/products',
    'ingredients',
    'stock-movements',
    'recipes',
    'payments',
    'refunds',
    'finance',
    'finance/reconciliation',
    'finance/payment-alerts',
    'dispatch/jobs',
    'incidents',
    'purchase-orders',
    'support/tickets',
    'analytics',
    'reports',
  }.contains(path.substring(index + '/admin/'.length));
}

/// État du mode « cuisine chargée » : minutes ajoutées et heure de fin locale.
typedef KitchenBusy = ({int extraMinutes, DateTime? until});

KitchenBusy _kitchenBusy(dynamic payload) {
  final map = payload is Map ? payload : const {};
  return (
    extraMinutes: _int(map['extraMinutes']),
    until: DateTime.tryParse('${map['until']}')?.toLocal(),
  );
}

int _int(dynamic value, {int fallback = 0}) =>
    value is num ? value.round() : int.tryParse('$value') ?? fallback;

List<T> _mapItems<T>(dynamic value, T Function(Map<String, dynamic>) mapper) =>
    value is List
    ? value
          .whereType<Map<String, dynamic>>()
          .map(mapper)
          .toList(growable: false)
    : const [];

String? _nullableString(dynamic value) =>
    value is String && value.isNotEmpty ? value : null;

List<String> _strings(dynamic value) => value is List
    ? value.whereType<String>().toList(growable: false)
    : const [];

List<Map<String, dynamic>> _maps(dynamic value) => value is List
    ? value.whereType<Map<String, dynamic>>().toList(growable: false)
    : const [];

String _withQuery(String path, Map<String, String> query) =>
    '$path?${Uri(queryParameters: query).query}';

Map<String, String> _periodQuery({
  String? kitchenId,
  String? from,
  String? to,
}) {
  final query = <String, String>{'page': '1', 'limit': '100'};
  if (kitchenId != null && kitchenId.isNotEmpty) query['kitchenId'] = kitchenId;
  if (from != null && from.isNotEmpty) query['from'] = from;
  if (to != null && to.isNotEmpty) query['to'] = to;
  return query;
}

String _idempotencyKey() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

String _formatItems(dynamic value) {
  if (value is! List) return 'Commande';
  final labels = <String>[];
  for (final item in value.whereType<Map<String, dynamic>>()) {
    final label = _string(
      item['name'],
      fallback: _string(item['productName'], fallback: 'Article'),
    );
    final quantity = _int(item['quantity']);
    labels.add(quantity > 0 ? '$label × $quantity' : label);
  }
  return labels.isEmpty ? 'Commande' : labels.join(' · ');
}

Map<String, int> _counters(Object? value) => value is Map
    ? {for (final e in value.entries) '${e.key}': _int(e.value)}
    : const {};

/// Filtres serveur de la liste des produits. Valeur nulle : filtre inactif.
class AdminProductFilters {
  const AdminProductFilters({
    this.status,
    this.available,
    this.stockState,
    this.stockStale,
    this.updatedWithinDays,
    this.sort = 'created',
  });
  final String? status, stockState;
  final bool? available, stockStale;
  final int? updatedWithinDays;
  final String sort;

  bool get active =>
      status != null ||
      available != null ||
      stockState != null ||
      stockStale != null ||
      updatedWithinDays != null;

  Map<String, String> get query => {
    if (status != null) 'status': status!,
    if (available != null) 'available': '$available',
    if (stockState != null) 'stockState': stockState!,
    if (stockStale != null) 'stockStale': '$stockStale',
    if (updatedWithinDays != null)
      'updatedFrom': DateTime.now()
          .toUtc()
          .subtract(Duration(days: updatedWithinDays!))
          .toIso8601String(),
    if (sort != 'created') 'sort': sort,
  };
}

/// Libellé français d'un état de stock produit renvoyé par le Core API.
String stockStateLabel(String? state) => switch (state) {
  'DISPONIBLE' => 'Disponible',
  'FAIBLE' => 'Stock faible',
  'RUPTURE' => 'Rupture',
  'INDISPONIBLE' => 'Indisponible',
  'INCONNU' => 'Stock non compté',
  _ => 'État de stock non fourni',
};
