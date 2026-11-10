import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/core/money.dart';
import 'package:miadounou_admin/core/order_snapshot.dart';
import 'package:miadounou_admin/features/orders/management/order_receipt.dart';
import 'package:miadounou_admin/features/orders/preparation_details.dart';

import 'order_management_test.dart' as orders;

final _modifiers = [
  {
    'groupId': 'extra',
    'groupTitle': 'Supplément',
    'optionId': 'oeuf',
    'optionLabel': 'Œuf',
    'priceDelta': 500,
  },
  {
    'groupId': 'sauce',
    'groupTitle': 'Sauce',
    'optionId': 'tomate',
    'optionLabel': 'Tomate',
    'priceDelta': 0,
  },
];

void main() {
  test('supplement price is read from the ordered snapshot', () {
    final options = _modifiers.map(AdminOrderedOption.fromJson).toList();
    expect(options.map((o) => o.priceDelta), [500, 0]);
    expect(options.first.labelWithPrice(formatXof), 'Œuf (+${formatXof(500)})');
    expect(options.last.labelWithPrice(formatXof), 'Tomate');
    expect(
      AdminOrderedOption.fromJson({'optionLabel': 'Ancien'}).priceDelta,
      0,
    );
    final discount = AdminOrderedOption.fromJson({
      'optionLabel': 'Sans sauce',
      'priceDelta': -200,
    });
    expect(
      discount.labelWithPrice(formatXof),
      'Sans sauce (−${formatXof(200)})',
    );
    expect(
      options.first.labelWithPrice(formatXof, quantity: 2),
      'Œuf (+${formatXof(500)} / u)',
    );
  });

  testWidgets('order detail shows supplements, kitchen view does not', (
    t,
  ) async {
    final json = orders.orderJson();
    (json['items'] as List).first['modifiers'] = _modifiers;
    final items = AdminOrderDetail.fromJson(json).order.orderedItems;
    Future<void> show(bool prices) => t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PreparationDetails(
            items: items,
            instructions: '',
            showPrices: prices,
          ),
        ),
      ),
    );
    await show(true);
    expect(
      find.text('Supplément : Œuf (+${formatXof(500)} / u)'),
      findsOneWidget,
    );
    expect(find.text('Sauce : Tomate'), findsOneWidget);
    await show(false);
    expect(find.text('Supplément : Œuf'), findsOneWidget);
    expect(find.textContaining('+'), findsNothing);
  });

  test('receipt lists the supplement price next to the option', () {
    final json = orders.orderJson();
    (json['items'] as List).first['modifiers'] = _modifiers;
    final html = orderReceiptHtml(
      AdminOrderDetail.fromJson(json),
      printedAt: DateTime.utc(2026, 11, 10, 12),
    );
    expect(html, contains('Œuf (+${formatXof(500)} / u)'));
    expect(html, contains('Tomate'));
    expect(html, isNot(contains('Tomate (+')));
  });
}
