import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/main.dart';

Widget _host(Widget child, {double width = 600}) => MaterialApp(
  theme: adminTheme(),
  home: Scaffold(
    body: Center(
      child: SizedBox(width: width, child: child),
    ),
  ),
);

void main() {
  testWidgets('AttentionItem sans action n’affiche pas « Ouvrir »', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const AttentionItem(
          icon: Icons.inventory_2_outlined,
          title: 'Stock faible',
          detail: '3 ingrédients',
          tone: AdminColors.warning,
        ),
      ),
    );
    expect(find.text('Stock faible'), findsOneWidget);
    expect(find.text('Ouvrir'), findsNothing);
  });

  testWidgets('AttentionItem avec action appelle le rappel', (tester) async {
    var opened = 0;
    await tester.pumpWidget(
      _host(
        AttentionItem(
          icon: Icons.inventory_2_outlined,
          title: 'Stock faible',
          detail: '3 ingrédients',
          tone: AdminColors.warning,
          onOpen: () => opened++,
        ),
      ),
    );
    await tester.tap(find.text('Ouvrir'));
    expect(opened, 1);
  });

  testWidgets('ErrorState propose « Réessayer »', (tester) async {
    var retried = false;
    await tester.pumpWidget(
      _host(
        ErrorState(
          title: 'Indisponible',
          detail: 'Réseau',
          onRetry: () => retried = true,
        ),
      ),
    );
    await tester.tap(find.text('Réessayer'));
    expect(retried, isTrue);
  });

  testWidgets('StatCard étroite ne déborde pas', (tester) async {
    await tester.pumpWidget(
      _host(
        const StatCard(
          label: 'Valeur commandes payées',
          value: '1 250 000 F',
          icon: Icons.payments_outlined,
          color: AdminColors.success,
          trend: 'Avant remboursements',
        ),
        width: 150,
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Valeur commandes payées'), findsOneWidget);
  });

  testWidgets('EmptyState et SectionCard affichent leur contenu', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const SectionCard(
          title: 'Attention requise',
          child: EmptyState(
            icon: Icons.check_circle_outline,
            message: 'Rien à traiter',
          ),
        ),
      ),
    );
    expect(find.text('Attention requise'), findsOneWidget);
    expect(find.text('Rien à traiter'), findsOneWidget);
  });
}
