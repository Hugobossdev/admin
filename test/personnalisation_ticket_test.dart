import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/core/money.dart';
import 'package:miadounou_admin/features/orders/management/order_receipt.dart';
import 'package:miadounou_admin/features/orders/preparation_details.dart';

import 'order_management_test.dart' as orders;

Map<String, dynamic> _json({bool legacy = false}) {
  final json = orders.orderJson();
  final item = (json['items'] as List).first as Map<String, dynamic>;
  item['modifiers'] = [
    {
      'groupId': 'extra',
      'groupTitle': 'Supplément',
      'optionId': 'fromage',
      'optionLabel': 'Fromage',
      'priceDelta': 300,
      if (!legacy) 'quantity': 2,
      if (!legacy) 'lineDelta': 600,
    },
  ];
  if (!legacy) {
    item['removals'] = [
      {'id': 'tomate', 'label': 'Tomate'},
    ];
  }
  return json;
}

Future<void> _show(
  WidgetTester t,
  Map<String, dynamic> json, {
  bool prices = true,
}) async {
  final items = AdminOrderDetail.fromJson(json).order.orderedItems;
  await t.pumpWidget(
    MaterialApp(
      theme: ThemeData(colorScheme: const ColorScheme.light()),
      home: Scaffold(
        body: PreparationDetails(
          items: items,
          instructions: '',
          showPrices: prices,
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('ticket shows quantity and highlighted removal', (t) async {
    await _show(t, _json());
    expect(
      find.text('Supplément : 2× Fromage (+${formatXof(600)} / u)'),
      findsOneWidget,
    );
    final sans = t.widget<Text>(find.text('SANS TOMATE'));
    expect(sans.style?.fontWeight, FontWeight.w800);
    expect(sans.style?.color, const ColorScheme.light().error);
  });

  testWidgets('kitchen view (no prices) still shows 2x', (t) async {
    final json = _json();
    ((json['items'] as List).first['modifiers'] as List).first['quantity'] =
        2.0;
    await _show(t, json, prices: false);
    expect(find.text('Supplément : 2× Fromage'), findsOneWidget);
    expect(find.text('SANS TOMATE'), findsOneWidget);
  });

  testWidgets('legacy snapshot has no 1x and no removals', (t) async {
    await _show(t, _json(legacy: true));
    expect(
      find.text('Supplément : Fromage (+${formatXof(300)} / u)'),
      findsOneWidget,
    );
    expect(find.textContaining('1×'), findsNothing);
    expect(find.textContaining('SANS'), findsNothing);
  });

  test('printed receipt contains SANS TOMATE and line amount', () {
    final html = orderReceiptHtml(AdminOrderDetail.fromJson(_json()));
    expect(html, contains('<div class="sans">SANS TOMATE</div>'));
    expect(html, contains('2× Fromage (+${formatXof(600)} / u)'));
    expect(
      orderReceiptHtml(AdminOrderDetail.fromJson(_json(legacy: true))),
      isNot(contains('SANS')),
    );
  });
}
