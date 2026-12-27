import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/dashboard/order_funnel.dart';
import 'package:miadounou_admin/main.dart';

AdminDashboardSnapshot _snapshot(Map<String, dynamic> extra) =>
    AdminDashboardSnapshot.fromJson({
      'orders': 142,
      'paidOrders': 131,
      'ordersByStatus': {'COMPLETED': 120, 'FULFILLING': 13, 'CANCELED': 9},
      'ordersByProduction': {
        'PREPARING': 6,
        'READY': 7,
        'HANDED_OFF': 120,
        'CANCELED': 9,
      },
      'ordersByDelivery': {'UNASSIGNED': 22, 'DELIVERED': 120},
      ...extra,
    });

Future<void> _pump(WidgetTester tester, AdminDashboardSnapshot d) =>
    tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: OrderFunnelCard(dashboard: d)),
      ),
    );

void main() {
  test('quatre étapes, chacune avec sa part des commandes passées', () {
    final funnel = orderFunnel(_snapshot({}))!;
    expect(funnel.steps, [
      (label: 'Passées', count: 142, percent: 100),
      (label: 'Payées', count: 131, percent: 92),
      (label: 'Prêtes', count: 127, percent: 89),
      (label: 'Livrées', count: 120, percent: 85),
    ]);
    expect(funnel.canceled, 9);
  });

  test('sans commande, pas d’entonnoir', () {
    expect(orderFunnel(_snapshot({'orders': 0})), isNull);
  });

  test('ancien serveur sans compteurs par étape : pas d’entonnoir', () {
    expect(orderFunnel(_snapshot({'ordersByProduction': null})), isNull);
    expect(orderFunnel(_snapshot({'ordersByDelivery': null})), isNull);
  });

  test('sans nombre de commandes payées, l’étape est omise', () {
    final funnel = orderFunnel(_snapshot({'paidOrders': null}))!;
    expect(funnel.steps.map((s) => s.label), ['Passées', 'Prêtes', 'Livrées']);
  });

  testWidgets('la carte écrit les nombres, les parts et les annulées', (
    tester,
  ) async {
    await _pump(tester, _snapshot({}));
    expect(find.text('Parcours des commandes'), findsOneWidget);
    expect(find.text('Passées'), findsOneWidget);
    expect(find.text('142'), findsOneWidget);
    expect(find.text('131 · 92 %'), findsOneWidget);
    expect(find.text('127 · 89 %'), findsOneWidget);
    expect(find.text('120 · 85 %'), findsOneWidget);
    expect(find.text('Annulées : 9'), findsOneWidget);
    expect(
      find.text(
        'Commandes passées sur la période, là où elles en sont maintenant.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('sans entonnoir, la carte n’affiche rien', (tester) async {
    await _pump(tester, _snapshot({'orders': 0}));
    expect(find.text('Parcours des commandes'), findsNothing);
    expect(find.byType(Card), findsNothing);
  });

  testWidgets('une étape incohérente ne déborde pas de la carte', (
    tester,
  ) async {
    await _pump(tester, _snapshot({'paidOrders': 200}));
    expect(find.text('200 · 141 %'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('le tableau de bord affiche le parcours des commandes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DashboardPage(
            store: AdminStore(),
            goTo: (_) {},
            dashboard: _snapshot({}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Parcours des commandes'), findsOneWidget);
    expect(find.text('120 · 85 %'), findsOneWidget);
  });
}
