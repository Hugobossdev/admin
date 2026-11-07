import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/admin_api.dart';

void main() {
  test('le dashboard lit les compteurs catalogue et les alertes', () {
    final s = AdminDashboardSnapshot.fromJson({
      'orders': 3,
      'paidOrderValue': 1000,
      'averageBasket': 500,
      'pendingProduction': 1,
      'lowStock': 0,
      'recentOrders': [],
      'kitchens': [],
      'ordersByStatus': {'CREATED': 2, 'CONFIRMED': 1},
      'catalog': {
        'active': 130, 'draft': 0, 'archived': 40, 'availableNow': 128,
        'unavailable': 2, 'configurable': 2, 'allergensVerified': 0,
        'allergensUnverified': 130, 'incomplete': 2, 'categories': 9,
        'stockStates': {'DISPONIBLE': 1, 'FAIBLE': 1, 'RUPTURE': 1, 'INDISPONIBLE': 0, 'INCONNU': 127},
        'alerts': [
          {'code': 'PRODUCTS_INCOMPLETE', 'severity': 'warning', 'count': 2},
        ],
      },
    });
    expect(s.catalog!.active, 130);
    expect(s.catalog!.alerts.single.label, contains('2 produit(s) actif(s) incomplet(s)'));
    expect(s.ordersByStatus['CREATED'], 2);
    expect(s.catalog!.stockStates['INCONNU'], 127);
    expect(stockStateLabel('RUPTURE'), 'Rupture');
    expect(stockStateLabel(null), contains('non fourni'));
  });

  test('le dashboard lit les étapes de commande et la dernière synchronisation', () {
    final s = AdminDashboardSnapshot.fromJson({
      'orders': 3, 'averageBasket': 0, 'pendingProduction': 0, 'lowStock': 0,
      'recentOrders': [], 'kitchens': [],
      'ordersByProduction': {'READY': 2},
      'ordersByDelivery': {'DELIVERED': 1},
      'sync': {'lastPublishedAt': '2026-11-06T10:42:39.983Z'},
      'catalog': {
        'total': 170, 'stockStale': 4,
        'alerts': [{'code': 'STOCK_STALE', 'severity': 'warning', 'count': 4}],
      },
    });
    expect(s.ordersByProduction['READY'], 2);
    expect(s.ordersByDelivery['DELIVERED'], 1);
    expect(s.lastSyncAt, DateTime.parse('2026-11-06T10:42:39.983Z'));
    expect(s.catalog!.total, 170);
    expect(s.catalog!.alerts.single.label, contains('à recompter'));
  });

  test('les filtres produits ne transmettent que les valeurs actives', () {
    expect(const AdminProductFilters().query, isEmpty);
    expect(const AdminProductFilters().active, isFalse);
    final query = const AdminProductFilters(
      status: 'DRAFT', available: false, stockState: 'RUPTURE', stockStale: true,
      updatedWithinDays: 7, sort: 'updated',
    ).query;
    expect(query['status'], 'DRAFT');
    expect(query['available'], 'false');
    expect(query['stockState'], 'RUPTURE');
    expect(query['stockStale'], 'true');
    expect(query['sort'], 'updated');
    expect(DateTime.parse(query['updatedFrom']!).isBefore(DateTime.now()), isTrue);
  });

  test('une catégorie lit image et nombre d’articles', () {
    final c = AdminCategoryRecord.fromJson({
      'id': 'a', 'name': 'Boissons', 'slug': 'boissons', 'sortOrder': 10,
      'imageUrl': 'https://exemple.test/b.png', 'productCount': 3,
    });
    expect(c.imageUrl, 'https://exemple.test/b.png');
    expect(c.productCount, 3);
  });

  test('un ancien serveur sans catalogue reste lisible', () {
    final s = AdminDashboardSnapshot.fromJson({
      'orders': 0, 'averageBasket': 0, 'pendingProduction': 0, 'lowStock': 0,
      'recentOrders': [], 'kitchens': [],
    });
    expect(s.catalog, isNull);
    expect(s.ordersByStatus, isEmpty);
  });
}
