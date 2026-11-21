import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/admin_api.dart';

/// Cuisine visible sur les commandes — données synthétiques de test.
void main() {
  test('fromJson lit kitchenId, null si absent ou vide', () {
    expect(
      AdminOrderRecord.fromJson({'id': 'o1', 'kitchenId': 'k1'}).kitchenId,
      'k1',
    );
    expect(AdminOrderRecord.fromJson({'id': 'o1'}).kitchenId, isNull);
    expect(
      AdminOrderRecord.fromJson({'id': 'o1', 'kitchenId': ''}).kitchenId,
      isNull,
    );
  });

  test('nameOf donne le nom, « Cuisine inconnue » ou null', () {
    final scope = AdminKitchenScope()
      ..configure(const [
        AdminDashboardKitchen(id: 'k1', name: 'Hôtel Tiama — Plateau'),
      ], role: 'ADMIN');
    expect(scope.nameOf('k1'), 'Hôtel Tiama — Plateau');
    expect(scope.nameOf('k9'), 'Cuisine inconnue');
    expect(scope.nameOf(null), isNull);
    expect(scope.nameOf(''), isNull);
  });
}
