import 'dart:ui' as ui;

// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';

import 'package:miadounou_admin/main.dart';

void main() {
  testWidgets('le back-office affiche le tableau de bord', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const ui.Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(const MiadounouAdminApp(demo: true));
    await tester.pumpAndSettle();

    expect(find.text('Bonjour Jean'), findsOneWidget);
    expect(find.text('Commandes récentes'), findsOneWidget);
    expect(find.text('DÉMO LOCALE'), findsOneWidget);

    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  });

  testWidgets('le shell reste exploitable sur tablette étroite', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const ui.Size(768, 900);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(const MiadounouAdminApp(demo: true));
    await tester.pumpAndSettle();

    expect(find.text('Bonjour Jean'), findsOneWidget);
    expect(tester.takeException(), isNull);

    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  });

  testWidgets(
    'les commandes et le KDS partagent les transitions de production',
    (WidgetTester tester) async {
      tester.view.physicalSize = const ui.Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(const MiadounouAdminApp(demo: true));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Poste de cuisine'));
      await tester.pumpAndSettle();
      // Libellé du menu + titre de la page.
      expect(find.text('Poste de cuisine'), findsNWidgets(2));
      expect(find.text('Problèmes'), findsOneWidget);
      expect(find.text('#MD-2043'), findsOneWidget);

      await tester.tap(find.text('Prendre en charge'));
      await tester.pumpAndSettle();
      expect(find.text('Démarrer'), findsOneWidget);

      await tester.tap(find.text('Commandes').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('#MD-2048'));
      await tester.pumpAndSettle();
      expect(find.text('Historique des états'), findsOneWidget);
      expect(find.text('Sauce piment doux · sans oignon'), findsOneWidget);
      expect(find.text('Paiement · Confirmé'), findsOneWidget);

      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
    },
  );

  testWidgets('le Food Builder et les recettes utilisent le stock partagé', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const ui.Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(const MiadounouAdminApp(demo: true));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Food Builder'));
    await tester.pumpAndSettle();
    // Sans Core API, le Food Builder n'affiche aucune donnée simulée.
    expect(
      find.textContaining('Disponible uniquement avec le Core API'),
      findsOneWidget,
    );

    await tester.tap(find.text('Stocks & recettes').first);
    await tester.pumpAndSettle();
    expect(find.text('Recettes de production'), findsOneWidget);
    expect(find.text('Derniers mouvements'), findsOneWidget);

    await tester.ensureVisible(find.text('Préparer en démo').first);
    await tester.tap(find.text('Préparer en démo').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('Préparation simulée'), findsOneWidget);
    expect(tester.takeException(), isNull);

    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  });

  testWidgets('le dispatch, les livreurs et les finances partagent le store', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const ui.Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    final store = AdminStore();
    await tester.pumpWidget(
      MaterialApp(home: AdminShell(store: store, demoMode: true)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Dispatch'));
    await tester.pumpAndSettle();
    expect(find.text('Missions à attribuer'), findsOneWidget);
    await tester.ensureVisible(find.text('Affecter').first);
    await tester.tap(find.text('Affecter').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Kossi Amouzou').last);
    await tester.pumpAndSettle();

    final assignedOrder = store.orders.firstWhere(
      (order) => order.id == '#MD-2046',
    );
    expect(assignedOrder.driver, 'Kossi Amouzou');
    expect(assignedOrder.status, OrderStatus.delivering);

    // Entrée sous la ligne de flottaison depuis la sidebar en sections.
    await tester.ensureVisible(find.text('Livreurs', skipOffstage: false));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Livreurs'));
    await tester.pumpAndSettle();
    expect(find.text('Livreurs & conformité'), findsOneWidget);
    expect(find.text('Documents à vérifier'), findsAtLeastNWidgets(1));
    await tester.ensureVisible(find.text('Valider').first);
    await tester.tap(find.text('Valider').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Valider').last);
    await tester.tap(find.text('Valider').last);
    await tester.pumpAndSettle();
    expect(
      store.drivers
          .firstWhere((driver) => driver.name == 'Afi Mensah')
          .documentsVerified,
      isTrue,
    );

    // Entrée sous la ligne de flottaison depuis la sidebar en sections.
    await tester.ensureVisible(find.text('Finances', skipOffstage: false));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Finances'));
    await tester.pumpAndSettle();
    expect(find.text('Opérations à traiter'), findsOneWidget);
    expect(find.textContaining('#MD-2039'), findsOneWidget);
    await tester.ensureVisible(find.text('Valider').first);
    await tester.tap(find.text('Valider').first);
    await tester.pumpAndSettle();
    expect(store.transactions.first.status, FinanceOperationStatus.confirmed);
    expect(
      store.transactions
          .firstWhere((transaction) => transaction.reference == '#MD-2039')
          .status,
      FinanceOperationStatus.refunded,
    );
    expect(tester.takeException(), isNull);

    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  });

  testWidgets(
    'le CRM, le marketing, le personnel et les rapports partagent le store',
    (WidgetTester tester) async {
      tester.view.physicalSize = const ui.Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      final store = AdminStore();
      await tester.pumpWidget(
        MaterialApp(home: AdminShell(store: store, demoMode: true)),
      );
      await tester.pumpAndSettle();

      // Entrée sous la ligne de flottaison depuis la sidebar en sections.
      await tester.ensureVisible(find.text('Clients', skipOffstage: false));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clients'));
      await tester.pumpAndSettle();
      expect(find.text('Clients & CRM'), findsOneWidget);
      expect(find.text('Base clients'), findsOneWidget);
      final beforeFollowUps = store.pendingFollowUps;
      await tester.tap(find.text('Relancer').first);
      await tester.pumpAndSettle();
      expect(store.pendingFollowUps, beforeFollowUps + 1);

      // Le menu est paresseux : il faut le faire défiler pour construire cette entrée.
      await tester.drag(find.byType(ListView).first, const Offset(0, -120));
      await tester.pumpAndSettle();
      // Entrée sous la ligne de flottaison depuis la sidebar en sections.
      await tester.ensureVisible(find.text('Marketing', skipOffstage: false));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Marketing'));
      await tester.pumpAndSettle();
      expect(find.text('Campagnes actives'), findsOneWidget);
      final beforeCampaigns = store.campaigns.length;
      await tester.tap(find.text('Nouvelle campagne'));
      await tester.pumpAndSettle();
      expect(store.campaigns.length, beforeCampaigns + 1);
      await tester.tap(find.text('Activer').first);
      await tester.pumpAndSettle();
      expect(store.campaigns.first.status, 'Active');

      await tester.drag(find.byType(ListView).first, const Offset(0, -500));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Personnel', skipOffstage: false));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Personnel'));
      await tester.pumpAndSettle();
      expect(find.text('Personnel & accès'), findsOneWidget);
      await tester.tap(find.text('Approuver').first);
      await tester.pumpAndSettle();
      expect(store.pendingStaffInvites, 0);

      await tester.ensureVisible(find.text('Rapports', skipOffstage: false));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rapports'));
      await tester.pumpAndSettle();
      expect(find.text('Rapports & analyses'), findsOneWidget);
      expect(find.text('Commandes par cuisine'), findsOneWidget);
      expect(find.text('${store.orders.length}'), findsOneWidget);
      expect(tester.takeException(), isNull);

      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
    },
  );

  testWidgets('la sécurité, les permissions et les erreurs sont explicites', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const ui.Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    final store = AdminStore();
    await tester.pumpWidget(
      MaterialApp(home: AdminShell(store: store, demoMode: true)),
    );
    await tester.pumpAndSettle();

    await tester.drag(find.byType(ListView).first, const Offset(0, -500));
    await tester.pumpAndSettle();
    // Entrée sous la ligne de flottaison depuis la sidebar en sections.
    await tester.ensureVisible(
      find.text('Audit & sécurité', skipOffstage: false),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Audit & sécurité'));
    await tester.pumpAndSettle();
    expect(find.text('Audit & sécurité'), findsAtLeastNWidgets(1));
    expect(find.text('Journal des interventions'), findsOneWidget);
    final beforeAudit = store.auditLogs.length;
    store.toggleNotifications(false);
    await tester.pumpAndSettle();
    expect(store.auditLogs.length, beforeAudit + 1);
    expect(find.text('Notifications modifiées'), findsOneWidget);

    // Entrée sous la ligne de flottaison depuis la sidebar en sections.
    await tester.ensureVisible(find.text('Paramètres', skipOffstage: false));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Paramètres'));
    await tester.pumpAndSettle();
    expect(find.text('Accès et périmètre'), findsOneWidget);
    expect(find.text('Accès limité'), findsOneWidget);
    await tester.tap(find.text('Simuler hors ligne'));
    await tester.pumpAndSettle();
    expect(find.text('Connexion indisponible'), findsOneWidget);
    await tester.tap(find.text('Rétablir la connexion'));
    await tester.pumpAndSettle();
    expect(find.text('Connexion indisponible'), findsNothing);
    expect(tester.takeException(), isNull);

    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  });
}
