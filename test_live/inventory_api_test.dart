import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/admin_api.dart';

void main() {
  test(
    'Real Admin creates, approves and partially receives a supplier order',
    () async {
      final env = Platform.environment;
      final api = AdminApiClient(baseUrl: env['MIADOUNOU_ADMIN_LIVE_API']!)
        ..accessToken = env['MIADOUNOU_ADMIN_LIVE_ACCESS']
        ..refreshToken = env['MIADOUNOU_ADMIN_LIVE_REFRESH'];
      final user = await api.fetchCurrentUser();
      await api.fetchCapabilities();
      api.kitchenScope.configure(
        await api.fetchAuthorizedKitchens(),
        role: user.role,
        staffKitchenId: user.kitchenId,
      );
      final kitchenId = env['MIADOUNOU_INVENTORY_KITCHEN']!;
      api.kitchenScope.select(kitchenId);
      final ingredientId = env['MIADOUNOU_INVENTORY_INGREDIENT']!;
      final before = (await api.fetchIngredients(kitchenId: kitchenId)).items
          .firstWhere((i) => i.id == ingredientId);
      final po = await api.saveRecoverable('POST', '/admin/purchase-orders', {
        'kitchenId': kitchenId,
        'supplierId': env['MIADOUNOU_INVENTORY_SUPPLIER'],
        'draft': true,
        'items': [
          {'ingredientId': ingredientId, 'quantity': 4, 'unitCostMinor': 7},
        ],
      });
      expect(po['status'], 'DRAFT');
      await api.mutations.run('purchase.approve', po['id'], {
        'expectedVersion': 1,
        'reason': 'Synthetic Dart approval',
      });
      await api.mutations.run('purchase.receive', po['id'], {
        'expectedVersion': 2,
        'reason': 'Synthetic Dart receipt',
        'items': [
          {'ingredientId': ingredientId, 'quantity': 2},
        ],
      });
      final detail = await api.get(
        '/admin/purchase-orders/${po['id']}',
        authenticated: true,
      );
      expect(detail['status'], 'PARTIALLY_RECEIVED');
      expect(detail['lines'][0]['remainingQuantity'], 2);
      await api.mutations.run('purchase.cancel', po['id'], {
        'expectedVersion': 3,
        'reason': 'Synthetic Dart cancellation',
      });
      final after = (await api.fetchIngredients(kitchenId: kitchenId)).items
          .firstWhere((i) => i.id == ingredientId);
      expect(after.quantity, before.quantity + 2);
      expect(after.unit, 'g');
      expect(after.updatedAt, isNotNull);
      await api.mutations.run('ingredient.loss', ingredientId, {
        'reason': 'Synthetic Dart loss',
        'quantity': 1,
        'category': 'DAMAGED',
      });
      final finalStock = (await api.fetchIngredients(kitchenId: kitchenId))
          .items
          .firstWhere((i) => i.id == ingredientId);
      await api.mutations.run('ingredient.count', ingredientId, {
        'reason': 'Synthetic physical count',
        'expectedQuantity': finalStock.quantity,
        'expectedReserved': finalStock.reserved,
        'expectedUpdatedAt': finalStock.updatedAt,
        'countedQuantity': finalStock.quantity,
      });
    },
  );
}
