import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/widgets/kds_checklist.dart';

AdminKdsTicket ticket({bool completed = false, bool legacy = false}) =>
    AdminKdsTicket.fromJson({
      'id': 'ticket',
      'orderId': 'order',
      'status': 'PREPARING',
      'checklistVersion': 2,
      'order': {'items': [], 'productionStatus': 'PREPARING'},
      'checklist': legacy
          ? null
          : {
              'schemaVersion': 1,
              'checkedAt': null,
              'lines': [
                {
                  'index': 0,
                  'name': 'Plat',
                  'quantity': 2,
                  'station': 'PREPARATION',
                  'completedAt': completed ? '2026-10-18T00:00:00Z' : null,
                },
                {
                  'index': 1,
                  'name': 'Dessert',
                  'quantity': 1,
                  'station': 'PREPARATION',
                  'completedAt': '2026-10-18T00:00:00Z',
                },
              ],
            },
    });

void main() {
  testWidgets(
    'multi-station steps expose only the next action for each article',
    (tester) async {
      final selected = <String>[];
      final multi = AdminKdsTicket.fromJson({
        'id': 'ticket',
        'orderId': 'order',
        'status': 'PREPARING',
        'checklistVersion': 1,
        'checklist': {
          'schemaVersion': 2,
          'checkedAt': null,
          'lines': [
            {
              'index': 0,
              'name': 'Plat',
              'quantity': 2,
              'station': 'CUISSON',
              'completedAt': null,
              'steps': [
                {
                  'index': 0,
                  'station': 'CUISSON',
                  'label': 'Cuire',
                  'completedAt': null,
                },
                {
                  'index': 1,
                  'station': 'DRESSAGE',
                  'label': 'Assembler',
                  'completedAt': null,
                },
              ],
            },
          ],
        },
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 320,
              child: KdsChecklist(
                ticket: multi,
                enabled: true,
                onInitialize: () {},
                onCompleteLine: (_) => fail('Cannot bypass multiple steps'),
                onCompleteStep: (line, step) => selected.add('$line:$step'),
              ),
            ),
          ),
        ),
      );
      final buttons = find.widgetWithText(TextButton, 'Terminer l’étape');
      expect(tester.widget<TextButton>(buttons.last).onPressed, isNull);
      await tester.tap(buttons.first);
      expect(selected, ['0:0']);
      expect(multi.allLinesCompleted, isFalse);
      expect(tester.takeException(), isNull);
    },
  );
  test('KDS requires every persisted line before final control', () {
    expect(ticket().allLinesCompleted, isFalse);
    expect(ticket(completed: true).allLinesCompleted, isTrue);
    expect(ticket(completed: true).controlChecked, isFalse);
    expect(ticket(legacy: true).allLinesCompleted, isFalse);
    expect(ticket().checklistVersion, 2);
  });

  testWidgets(
    'line actions are explicit and disabled when permission or busy state requires it',
    (tester) async {
      final selected = <int>[];
      Future<void> show(bool enabled) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 320,
              child: KdsChecklist(
                ticket: ticket(),
                enabled: enabled,
                onInitialize: () {},
                onCompleteLine: selected.add,
              ),
            ),
          ),
        ),
      );
      await show(false);
      expect(selected, isEmpty);
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Terminer'))
            .onPressed,
        isNull,
      );
      await show(true);
      await tester.tap(find.text('Terminer'));
      expect(selected, [0]);
      expect(find.text('Dessert × 1'), findsOneWidget);
      expect(find.text('Des articles restent à préparer.'), findsOneWidget);
    },
  );

  testWidgets('legacy tickets require an explicit initialization', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KdsChecklist(
            ticket: ticket(legacy: true),
            enabled: true,
            onInitialize: () => calls++,
            onCompleteLine: (_) {},
          ),
        ),
      ),
    );
    expect(calls, 0);
    await tester.tap(find.text('Initialiser les articles commandés'));
    expect(calls, 1);
  });
}
