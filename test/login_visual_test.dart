import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/main.dart';

void main() {
  testWidgets('login reports invalid input and scrolls in a short viewport', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: AdminLoginPage(
          onSubmit: ({required email, required password, required totp}) async {
            calls++;
          },
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('Se connecter'));
    await tester.tap(find.text('Se connecter'));
    await tester.pumpAndSettle();
    expect(find.text('Saisis une adresse email valide.'), findsOneWidget);
    expect(calls, 0);
    expect(tester.takeException(), isNull);
    await tester.enterText(
      find.byType(TextField).at(0),
      ' admin@example.test ',
    );
    await tester.enterText(find.byType(TextField).at(1), 'synthetic-password');
    await tester.enterText(find.byType(TextField).at(2), '123456');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(tester.takeException(), isNull);
  });
}
