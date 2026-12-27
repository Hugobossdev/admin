import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/dashboard/attention_items.dart';
import 'package:miadounou_admin/main.dart';

AdminDashboardCatalog _catalog(List<AdminDashboardAlert> alerts) =>
    AdminDashboardCatalog(
      active: 4,
      draft: 1,
      archived: 0,
      availableNow: 3,
      unavailable: 1,
      configurable: 2,
      allergensVerified: 3,
      allergensUnverified: 1,
      incomplete: 0,
      categories: 2,
      alerts: alerts,
      total: 5,
    );

AdminDashboardSnapshot _snapshot({
  int lowStock = 0,
  int pendingProduction = 0,
  int blockedOrders = 0,
  List<AdminDashboardAlert> alerts = const [],
  List<AdminDashboardOrder> recentOrders = const [],
}) => AdminDashboardSnapshot(
  orders: 0,
  grossRevenue: 0,
  averageBasket: 0,
  pendingProduction: pendingProduction,
  lowStock: lowStock,
  blockedOrders: blockedOrders,
  recentOrders: recentOrders,
  kitchens: const [],
  catalog: _catalog(alerts),
);

Future<void> _pump(
  WidgetTester tester,
  AdminDashboardSnapshot snapshot, {
  bool Function(int)? canOpen,
  ValueChanged<int>? goTo,
  VoidCallback? openBlockedOrders,
  ui.Size size = const ui.Size(1280, 900),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: adminTheme(),
      home: Scaffold(
        body: DashboardPage(
          store: AdminStore(),
          goTo: goTo ?? (_) {},
          onOpenBlockedOrders: openBlockedOrders,
          dashboard: snapshot,
          canOpen: canOpen,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('seuls les compteurs non nuls deviennent des éléments à traiter', () {
    expect(attentionEntries(_snapshot()), isEmpty);
    final low = attentionEntries(_snapshot(lowStock: 3));
    expect(low, hasLength(1));
    expect(low.single.page, 5);
    expect(low.single.detail, contains('3'));
    final cake = attentionEntries(
      _snapshot(
        alerts: const [
          AdminDashboardAlert(
            code: 'CAKE_QUOTES_TO_QUOTE',
            severity: 'warning',
            count: 2,
          ),
          AdminDashboardAlert(
            code: 'PRODUCTS_UNAVAILABLE',
            severity: 'info',
            count: 1,
          ),
        ],
      ),
    );
    expect(cake, hasLength(1));
    expect(cake.single.page, 18);
  });

  testWidgets('rien à traiter : état vide et aucun bouton', (tester) async {
    await _pump(tester, _snapshot());
    expect(find.text('Attention requise'), findsOneWidget);
    expect(find.text('Rien à traiter pour cette période'), findsOneWidget);
    expect(find.text('Ouvrir'), findsNothing);
  });

  testWidgets('page non autorisée : élément visible sans action', (
    tester,
  ) async {
    await _pump(tester, _snapshot(lowStock: 2), canOpen: (p) => p != 5);
    expect(find.text('Stock faible'), findsOneWidget);
    expect(find.text('Ouvrir'), findsNothing);
  });

  testWidgets('« Ouvrir » mène à l’écran qui traite l’élément', (tester) async {
    final opened = <int>[];
    await _pump(tester, _snapshot(lowStock: 2), goTo: opened.add);
    await tester.tap(find.text('Ouvrir'));
    expect(opened, [5]);
  });

  testWidgets('commandes bloquées : compteur, ouvre la liste sur Problèmes', (
    tester,
  ) async {
    expect(attentionEntries(_snapshot()), isEmpty);
    final opened = <int>[];
    var blocked = 0;
    await _pump(
      tester,
      _snapshot(blockedOrders: 2),
      goTo: opened.add,
      openBlockedOrders: () => blocked++,
    );
    expect(find.text('Commandes bloquées'), findsOneWidget);
    expect(find.text('2 commande(s) à débloquer'), findsOneWidget);
    await tester.tap(find.text('Ouvrir'));
    expect(blocked, 1);
    expect(opened, isEmpty);
  });

  test(
    'tableau de bord d’un serveur plus ancien : pas de compteur, pas d’erreur',
    () {
      final d = AdminDashboardSnapshot.fromJson({'orders': 0});
      expect(d.blockedOrders, 0);
    },
  );

  testWidgets('tableau de bord lisible à 390 px', (tester) async {
    await _pump(
      tester,
      _snapshot(lowStock: 2, pendingProduction: 4),
      size: const ui.Size(390, 800),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Commandes créées'), findsOneWidget);
  });

  testWidgets('commandes récentes : statut opérationnel du serveur, ID court', (
    tester,
  ) async {
    AdminDashboardOrder order(String id, String operational) =>
        AdminDashboardOrder(
          id: id,
          customer: 'Afi Kossi',
          items: '',
          total: 6500,
          createdAt: DateTime.utc(2026, 12, 2, 16, 22),
          // Commercialement confirmée, mais la cuisine ne l'a pas acceptée.
          status: 'CONFIRMED',
          operationalStatus: operational,
        );
    await _pump(
      tester,
      _snapshot(
        recentOrders: [
          order('fbd188d7-0000-4000-8000-000000000001', 'pending_confirmation'),
          order('3c379e3f-0000-4000-8000-000000000002', ''),
        ],
      ),
    );
    expect(find.text('À confirmer'), findsOneWidget);
    expect(find.text('Statut inconnu'), findsOneWidget);
    expect(find.text('En préparation'), findsNothing);
    expect(find.text('#FBD188D7'), findsOneWidget);
    expect(find.textContaining('fbd188d7-0000'), findsNothing);
  });
}
