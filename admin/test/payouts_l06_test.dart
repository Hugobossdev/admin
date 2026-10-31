import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:miadounou_admin/features/finance/payouts_panel.dart';
import 'package:miadounou_admin/features/shell/operation_actions.dart';
import 'package:miadounou_admin/features/shell/operation_form.dart';

import 'catalog_editor_test.dart' as f;

Map<String, dynamic> payout({String status = 'REQUESTED'}) => {
  'id': f.r,
  'driverId': f.b,
  'driverName': 'Livreur synthétique',
  'amount': 700,
  'status': status,
  'version': 1,
  'createdAt': '2026-10-31T10:00:00Z',
  'submittedAt': null,
  'ledgerIssues': <String>[],
};
final provider = {
  'configured': false,
  'provider': 'GeniusPay',
  'environment': 'geniuspay:unconfigured',
  'unavailableReason': 'Les versements GeniusPay ne sont pas encore activés.',
};
Map<String, dynamic> detail({String status = 'REQUESTED'}) => {
  'payout': payout(status: status),
  'provider': provider,
  'balance': {'available': 1300, 'reserved': 700, 'paid': 0},
  'ledger': <dynamic>[],
  'history': {'items': <dynamic>[], 'hasMore': false, 'total': 0},
};

void main() {
  testWidgets('payouts paginate globally without a kitchen filter', (
    tester,
  ) async {
    final requests = <http.Request>[];
    final api = f.apiFor((r) async {
      requests.add(r);
      return f.ok({
        'items': [payout()],
        'provider': provider,
        'summary': {'reserved': 700, 'paid': 0},
        'total': 26,
        'hasMore': r.url.queryParameters['offset'] == '0',
      });
    })..permissions = {'finance.read', 'finance.payout'};
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: PayoutsPanel(api: api)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Suivant'));
    await tester.tap(find.text('Suivant'));
    await tester.pumpAndSettle();
    expect(requests.last.url.queryParameters['offset'], '25');
    expect(
      requests.every((r) => !r.url.queryParameters.containsKey('kitchenId')),
      isTrue,
    );
    expect(find.text('Page 2'), findsOneWidget);
  });
  testWidgets(
    'GeniusPay not activated disables validation and never offers manual paid',
    (tester) async {
      final api = f.apiFor((r) async => f.ok(detail()))
        ..permissions = {'finance.read', 'finance.payout'};
      await f.host(tester, () => PayoutDetail(api: api, id: f.r));
      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Valider le règlement'),
      );
      expect(button.onPressed, isNull);
      expect(
        find.text('Les versements GeniusPay ne sont pas encore activés.'),
        findsOneWidget,
      );
      expect(find.text('Marquer payé'), findsNothing);
      expect(find.text('Refuser la demande'), findsOneWidget);
    },
  );
  testWidgets(
    'lost finance decision keeps same key and body across reopening and kitchen change',
    (tester) async {
      final requests = <http.Request>[];
      final api = f.apiFor((r) async {
        requests.add(r);
        if (requests.length == 1) {
          throw http.ClientException('Synthetic lost response');
        }
        return f.ok({...payout(), 'status': 'REJECTED', 'version': 2});
      })..permissions = {'finance.read', 'finance.payout'};
      const path = '/admin/payouts/${f.r}/reject';
      await f.host(
        tester,
        () => OperationDialog(
          api: api,
          record: payout(),
          action: const OperationAction(
            'Refuser la demande',
            path,
            'finance.payout',
            [reasonInput],
            recoverable: true,
            defaults: {'expectedVersion': 1},
          ),
        ),
      );
      await f.enter(
        tester,
        'Motif (3 à 500 caractères)',
        'Demande vérifiée avec le livreur',
      );
      await f.press(tester, 'Confirmer');
      expect(api.pendingCatalogWrite(path), isNotNull);
      await f.press(tester, 'Fermer');
      api.kitchenScope.select(f.b);
      await f.press(tester, 'Ouvrir');
      await f.press(tester, 'Vérifier l’envoi initial');
      expect(requests.length, 2);
      expect(
        requests[1].headers['idempotency-key'],
        requests[0].headers['idempotency-key'],
      );
      expect(jsonDecode(requests[1].body), jsonDecode(requests[0].body));
      expect(api.pendingCatalogWrite(path), isNull);
    },
  );
  testWidgets('session changes clear sensitive payout details', (tester) async {
    final api = f.apiFor((r) async => f.ok(detail()))
      ..permissions = {'finance.read', 'finance.payout'};
    await f.host(tester, () => PayoutDetail(api: api, id: f.r));
    api.sessionVersion.value++;
    await tester.pumpAndSettle();
    expect(find.textContaining('Livreur synthétique'), findsNothing);
    expect(
      find.text('La session a changé. Ferme cette fiche.'),
      findsOneWidget,
    );
  });
}
