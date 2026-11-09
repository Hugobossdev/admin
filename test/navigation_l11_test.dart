import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/admin_navigation.dart';
import 'package:miadounou_admin/main.dart';

void main() {
  const id = '11111111-1111-4111-8111-111111111111';
  test('routes contain only known modules and well formed identifiers', () {
    final route = AdminLocation.parse(Uri.parse('/orders/$id?kitchen=$id'));
    expect(route.page, 1);
    expect(route.id, id);
    expect(route.uri.toString(), '/orders/$id?kitchen=$id');
    expect(AdminLocation.parse(Uri.parse('/')).landing, isTrue);
    expect(
      AdminLocation.parse(Uri.parse('/cake-quotes/$id?kitchen=all')).uri
          .toString(),
      '/cake-quotes/$id?kitchen=all',
    );
    for (final invalid in [
      '/unknown',
      '/orders/private-name',
      '/reports/$id',
      '/orders/$id/extra',
      '/orders?token=secret',
      '/orders?kitchen=bad',
      '/orders?kitchen=all&kitchen=$id',
      'https://example.test/orders',
      'https://example.test/',
    ]) {
      expect(
        AdminLocation.parse(Uri.parse(invalid)).valid,
        false,
        reason: invalid,
      );
    }
  });
  testWidgets('mobile menu opens, selects a module, keeps URL and store', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(const MiadounouAdminApp(demo: true));
    await tester.pumpAndSettle();
    final firstStore = tester.widget<AdminShell>(find.byType(AdminShell)).store;
    await tester.tap(find.byTooltip('Ouvrir la navigation'));
    await tester.pumpAndSettle();
    expect(find.text('Commandes').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Commandes').hitTestable());
    await tester.pumpAndSettle();
    final ctx = tester.element(find.byType(AdminShell));
    expect(AdminNavigationScope.read(ctx)!.location.page, 1);
    expect(
      tester.widget<AdminShell>(find.byType(AdminShell)).store,
      same(firstStore),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, isNotNull);
    expect(tester.takeException(), isNull);
  });
  testWidgets('module semantics preserve focus and keyboard activation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(const MiadounouAdminApp(demo: true));
      await tester.pumpAndSettle();
      final commands = find.bySemanticsLabel('Commandes');
      expect(
        tester.getSemantics(commands).flagsCollection.isFocused,
        isNot(Tristate.none),
      );
      for (
        var i = 0;
        i < 30 &&
            tester.getSemantics(commands).flagsCollection.isFocused !=
                Tristate.isTrue;
        i++
      ) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
      }
      expect(
        tester.getSemantics(commands).flagsCollection.isFocused,
        Tristate.isTrue,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(
        AdminNavigationScope.read(tester.element(find.byType(AdminShell)))!
            .location
            .page,
        1,
      );
      expect(tester.takeException(), isNull);
    } finally {
      handle.dispose();
    }
  });
  testWidgets(
    'browser route changes select modules and invalid links are explicit',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(const MiadounouAdminApp(demo: true));
      await tester.pumpAndSettle();
      final navigation = AdminNavigationScope.read(
        tester.element(find.byType(AdminShell)),
      )!;
      await navigation.setNewRoutePath(const AdminLocation(page: 13));
      await tester.pumpAndSettle();
      expect(navigation.currentConfiguration.uri.path, '/reports');
      await navigation.setNewRoutePath(const AdminLocation(valid: false));
      await tester.pumpAndSettle();
      expect(find.text('Lien indisponible'), findsOneWidget);
      await navigation.setNewRoutePath(const AdminLocation());
      await tester.pumpAndSettle();
      expect(find.text('Bonjour Jean'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
