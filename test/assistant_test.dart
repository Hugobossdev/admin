import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/features/assistant/assistant_answers.dart';
import 'package:miadounou_admin/features/assistant/assistant_page.dart';
import 'package:miadounou_admin/features/orders/management/order_vocabulary.dart';
import 'package:miadounou_admin/main.dart';

final _busy = AdminDashboardSnapshot.fromJson({
  'period': {
    'from': '2026-12-21T00:00:00.000Z',
    'to': '2026-12-27T23:59:59.000Z',
    'timeZone': 'Africa/Porto-Novo',
    'label': '7 derniers jours',
  },
  'orders': 142,
  'paidOrders': 131,
  'paidOrderValue': 486500,
  'averageBasket': 3710,
  'pendingProduction': 4,
  'lowStock': 3,
  'catalog': {
    'alerts': [
      {'code': 'STOCK_OUT', 'severity': 'warning', 'count': 2},
    ],
  },
  'ordersByOperationalStatus': {
    'preparing': 4,
    'in_delivery': 2,
    'delivered': 0,
  },
  'daily': [
    {'date': '2026-12-25', 'orders': 12, 'paidOrders': 11},
    {'date': '2026-12-26', 'orders': 31, 'paidOrders': 30},
    {'date': '2026-12-27', 'orders': 9, 'paidOrders': 9},
  ],
});
final _stockOut = _busy.catalog!.alerts.single.label;
final _empty = AdminDashboardSnapshot.fromJson(const <String, dynamic>{});

List<String> _answer(String title, AdminDashboardSnapshot d) =>
    assistantQuestions.singleWhere((q) => q.title == title).answer(d);

Future<void> _pump(
  WidgetTester tester,
  Future<AdminDashboardSnapshot> Function() load, {
  bool canOpen = true,
  void Function(int)? onOpen,
}) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: AssistantPage(
          load: load,
          onOpen: onOpen ?? (_) {},
          canOpen: (_) => canOpen,
        ),
      ),
    ),
  ),
);

Future<void> _ask(WidgetTester tester, String title) async {
  await tester.tap(find.text(title));
  await tester.pumpAndSettle();
}

void main() {
  test('l’assistant lit sept jours, pas la seule journée en cours', () {
    expect(assistantRange, '7d');
  });

  test('les quatre questions, dans l’ordre, visent chacune un écran', () {
    expect(
      [for (final q in assistantQuestions) '${q.title} → ${q.page}'],
      [
        'Que dois-je traiter maintenant ? → 0',
        'Comment vont les ventes ? → 13',
        'Où en sont les commandes ? → 1',
        'Comment va le stock ? → 5',
      ],
    );
  });

  test('à traiter : les entrées d’attention du tableau de bord', () {
    expect(_answer('Que dois-je traiter maintenant ?', _busy), [
      'Stock faible : 3 ingrédient(s) à réapprovisionner',
      'Production : 4 ticket(s) en cours',
      'Stock produits : $_stockOut',
    ]);
    expect(_answer('Que dois-je traiter maintenant ?', _empty), [
      'Rien à traiter pour le moment.',
    ]);
  });

  test('ventes : les chiffres du serveur et le meilleur jour', () {
    expect(_answer('Comment vont les ventes ?', _busy), [
      'Sur les 7 derniers jours : 142 commande(s), dont 131 payée(s).',
      'Valeur des commandes payées, avant remboursements : 486 500 F.',
      'Panier moyen : 3 710 F.',
      'Meilleur jour : 26/12 (31 commandes).',
    ]);
    expect(_answer('Comment vont les ventes ?', _empty), [
      'Aucune commande sur les 7 derniers jours.',
    ]);
  });

  test('commandes : une ligne par étape non vide', () {
    expect(_answer('Où en sont les commandes ?', _busy), [
      'Commandes passées sur les 7 derniers jours :',
      '${operationalStyle('preparing').label} : 4',
      '${operationalStyle('in_delivery').label} : 2',
    ]);
    expect(_answer('Où en sont les commandes ?', _empty), [
      'Aucune commande sur les 7 derniers jours.',
    ]);
  });

  test('stock : ingrédients à réapprovisionner et alertes des produits', () {
    expect(_answer('Comment va le stock ?', _busy), [
      '3 ingrédient(s) à réapprovisionner.',
      'Produits : $_stockOut',
    ]);
    expect(_answer('Comment va le stock ?', _empty), [
      'Aucun ingrédient à réapprovisionner.',
      'Aucune alerte de stock sur les produits.',
    ]);
  });

  testWidgets('une question relit le serveur, répond et mène à l’écran', (
    tester,
  ) async {
    var loads = 0;
    int? opened;
    await _pump(tester, () async {
      loads++;
      return _busy;
    }, onOpen: (page) => opened = page);
    expect(loads, 0);
    for (final q in assistantQuestions) {
      expect(find.text(q.title), findsOneWidget);
    }
    await _ask(tester, 'Comment va le stock ?');
    expect(loads, 1);
    expect(find.text('3 ingrédient(s) à réapprovisionner.'), findsOneWidget);
    await tester.tap(find.text('Ouvrir le stock'));
    expect(opened, 5);
    await _ask(tester, 'Comment vont les ventes ?');
    expect(loads, 2);
    expect(find.textContaining('486 500 F'), findsOneWidget);
    expect(find.text('3 ingrédient(s) à réapprovisionner.'), findsNothing);
  });

  testWidgets('un échec efface la réponse précédente et le dit', (
    tester,
  ) async {
    var fail = false;
    await _pump(tester, () async {
      if (fail) throw Exception('réseau');
      return _busy;
    });
    await _ask(tester, 'Comment va le stock ?');
    fail = true;
    await _ask(tester, 'Comment vont les ventes ?');
    expect(find.text('Réponse indisponible. Réessayez.'), findsOneWidget);
    expect(find.text('3 ingrédient(s) à réapprovisionner.'), findsNothing);
    expect(find.textContaining('486 500 F'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sans accès à l’écran visé, pas de bouton', (tester) async {
    await _pump(tester, () async => _busy, canOpen: false);
    await _ask(tester, 'Comment va le stock ?');
    expect(find.text('3 ingrédient(s) à réapprovisionner.'), findsOneWidget);
    expect(find.text('Ouvrir le stock'), findsNothing);
  });

  testWidgets('depuis le menu, une question lit sept jours sur le serveur', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ranges = <String?>[];
    final api =
        AdminApiClient(
            baseUrl: 'http://api.test/api/v1',
            client: MockClient((r) async {
              if (r.url.path.endsWith('/admin/dashboard')) {
                ranges.add(r.url.queryParameters['range']);
              }
              return http.Response(
                '{"data":{"items":[],"lowStock":2}}',
                200,
                headers: {'content-type': 'application/json'},
              );
            }),
          )
          ..accessToken = 'test'
          ..permissions = {'dashboard.read'};
    await tester.pumpWidget(
      MaterialApp(
        home: AdminShell(
          store: AdminStore(),
          api: api,
          onSignOut: () async {},
          user: const AdminUser(
            displayName: 'Opérateur',
            email: '',
            role: 'STAFF',
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.ensureVisible(find.text('Assistant'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Assistant'));
    await tester.pump(const Duration(milliseconds: 300));
    ranges.clear();
    await tester.tap(find.text('Comment va le stock ?'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(ranges, ['7d']);
    expect(find.text('2 ingrédient(s) à réapprovisionner.'), findsOneWidget);
    // Sans le droit du stock, pas de bouton vers l'écran du stock.
    expect(find.text('Ouvrir le stock'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
