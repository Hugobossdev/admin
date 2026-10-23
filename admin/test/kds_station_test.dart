import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/widgets/kds_station.dart';

void main() {
  testWidgets('station filter validates, normalizes and clears', (
    tester,
  ) async {
    final values = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: KdsStationFilter(onApply: values.add)),
      ),
    );
    await tester.enterText(find.byType(TextField), 'bad code');
    await tester.tap(find.text('Filtrer le poste'));
    await tester.pump();
    expect(values, isEmpty);
    await tester.enterText(find.byType(TextField), ' cuisson ');
    await tester.tap(find.text('Filtrer le poste'));
    await tester.pump();
    expect(values, ['CUISSON']);
    await tester.tap(find.text('Vue d’ensemble'));
    await tester.pump();
    expect(values.last, '');
  });
  testWidgets('only available tasks expose an action and scope disables it', (
    tester,
  ) async {
    final tasks = [
      for (final state in ['AVAILABLE', 'BLOCKED', 'COMPLETED'])
        AdminStationTask.fromJson({
          'lineIndex': 0,
          'stepIndex': 1,
          'name': 'Repas',
          'quantity': 2,
          'label': 'Assembler',
          'state': state,
          'blockedReason': state == 'BLOCKED' ? 'PREVIOUS_STEP' : null,
        }),
    ];
    var calls = 0;
    Future<void> show(bool enabled) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: KdsStationTasks(
              tasks: tasks,
              enabled: enabled,
              onComplete: (_) => calls++,
            ),
          ),
        ),
      ),
    );
    await show(false);
    expect(find.text('Terminer cette tâche'), findsOneWidget);
    await tester.tap(find.text('Terminer cette tâche'));
    expect(calls, 0);
    await show(true);
    await tester.tap(find.text('Terminer cette tâche'));
    expect(calls, 1);
    expect(tester.takeException(), isNull);
  });
}
