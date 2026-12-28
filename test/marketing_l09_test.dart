import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:miadounou_admin/features/marketing/campaign_detail.dart';
import 'package:miadounou_admin/features/shell/operation_actions.dart';
import 'package:miadounou_admin/features/shell/operation_form.dart';

import 'catalog_editor_test.dart' as f;
import 'kitchens_l07_test.dart' as h;

Map<String, dynamic> campaignFixture({String status = 'DRAFT'}) => {
  'id': f.p,
  'name': 'Campagne synthétique',
  'title': 'Offre de test',
  'body': 'Message synthétique sans diffusion réelle.',
  'status': status,
  'version': 3,
  'audienceTag': 'Habitués',
  'couponId': null,
  'archivedAt': null,
  'scheduledAt': status == 'DRAFT'
      ? null
      : status == 'SCHEDULED'
      ? '2026-11-15T10:00:00Z'
      : '2026-10-30T10:00:00Z',
  'recipients': status == 'SCHEDULED'
      ? {'QUEUED': 5}
      : {'READY': 4, 'SKIPPED_CONSENT': 1},
  'deliveries': status == 'SCHEDULED'
      ? {}
      : {'SENT': 2, 'FAILED': 1, 'UNKNOWN': 1},
  'readInApp': status == 'SCHEDULED' ? 0 : 1,
};
Map<String, dynamic> previewFixture({int eligible = 5}) => {
  'version': 3,
  'eligible': eligible,
  'withPushDevice': eligible > 4 ? 4 : eligible,
  'audienceHash': 'a' * 64,
};
void main() {
  testWidgets(
    'L09 an uncertain approval remains recoverable after the campaign starts',
    (t) async {
      final writes = <http.Request>[];
      final api = f.apiFor((r) async {
        if (r.method == 'POST') {
          writes.add(r);
          return writes.length == 1
              ? http.Response('{}', 503)
              : f.ok(campaignFixture(status: 'SCHEDULED'));
        }
        return f.ok(campaignFixture(status: 'SCHEDULED'));
      })..permissions = {'marketing.read', 'marketing.write'};
      try {
        await api.saveRecoverable('POST', '/admin/campaigns/${f.p}/approve', {
          'expectedVersion': 3,
          'audienceHash': 'a' * 64,
          'reason': 'Validation test',
        });
      } catch (_) {}
      await h.host(t, (_) => CampaignDetail(api: api, id: f.p));
      await t.tap(find.text('Vérifier une demande en attente'));
      await t.pumpAndSettle();
      await t.tap(find.text('Vérifier l’envoi initial'));
      await t.pumpAndSettle();
      expect(writes.length, 2);
      expect(writes[1].body, writes[0].body);
      expect(
        writes[1].headers['idempotency-key'],
        writes[0].headers['idempotency-key'],
      );
    },
  );

  test('L09 dates reject normalization of invalid calendar and time', () {
    for (final value in [
      '2026-11-31T10:00:00Z',
      '2026-02-29T10:00:00Z',
      '2026-11-15T24:00:00Z',
      '2026-11-15T10:60:00Z',
      '2026-11-15T10:00:00+25:00',
    ]) {
      expect(validOperationDate(value), isFalse);
    }
    expect(validOperationDate('2028-02-29T10:30:00Z'), isTrue);
    expect(validOperationDate('2026-11-15'), isTrue);
  });

  testWidgets('L09 draft previews consented audience without claiming sends', (
    t,
  ) async {
    final api = f.apiFor((r) async {
      expect(r.headers['authorization'], 'Bearer synthetic');
      return f.ok(
        r.url.path.endsWith('/preview') ? previewFixture() : campaignFixture(),
      );
    })..permissions = {'marketing.read', 'marketing.write'};
    await h.host(t, (_) => CampaignDetail(api: api, id: f.p));
    expect(find.text('Brouillon'), findsOneWidget);
    expect(find.textContaining('5 clients consentants'), findsOneWidget);
    expect(find.text('Acceptés par le prestataire'), findsNothing);
    expect(
      t
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Valider et planifier'),
          )
          .onPressed,
      isNotNull,
    );
  });
  testWidgets('L09 empty audience cannot be approved', (t) async {
    final api = f.apiFor(
      (r) async => f.ok(
        r.url.path.endsWith('/preview')
            ? previewFixture(eligible: 0)
            : campaignFixture(),
      ),
    )..permissions = {'marketing.read', 'marketing.write'};
    await h.host(t, (_) => CampaignDetail(api: api, id: f.p));
    expect(
      t
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Valider et planifier'),
          )
          .onPressed,
      isNull,
    );
    expect(find.textContaining('Audience vide'), findsOneWidget);
  });
  testWidgets(
    'L09 approval sends version and exact reviewed audience with recoverable key',
    (t) async {
      final sent = <http.Request>[];
      final api = f.apiFor((r) async {
        if (r.method == 'POST') {
          sent.add(r);
          return sent.length == 1
              ? http.Response('{"message":"Timeout"}', 503)
              : f.ok(campaignFixture(status: 'SCHEDULED'));
        }
        return f.ok(
          r.url.path.endsWith('/preview')
              ? previewFixture()
              : campaignFixture(),
        );
      })..permissions = {'marketing.read', 'marketing.write'};
      await h.host(t, (_) => CampaignDetail(api: api, id: f.p));
      await t.tap(find.text('Valider et planifier'));
      await t.pumpAndSettle();
      await t.enterText(
        h.field('Motif (3 à 500 caractères)'),
        'Audience vérifiée',
      );
      await t.tap(find.text('Confirmer'));
      await t.pumpAndSettle();
      expect(find.text('Vérifier l’envoi initial'), findsOneWidget);
      expect(jsonDecode(sent.single.body), {
        'expectedVersion': 3,
        'audienceHash': 'a' * 64,
        'reason': 'Audience vérifiée',
      });
      await t.tap(find.text('Fermer'));
      await t.pumpAndSettle();
      await t.tap(find.text('Valider et planifier'));
      await t.pumpAndSettle();
      expect(find.text('Audience vérifiée'), findsOneWidget);
      await t.tap(find.text('Vérifier l’envoi initial'));
      await t.pumpAndSettle();
      expect(sent[1].body, sent[0].body);
      expect(
        sent[1].headers['idempotency-key'],
        sent[0].headers['idempotency-key'],
      );
    },
  );
  testWidgets('L09 scheduling requires explicit timezone', (t) async {
    final api = f.apiFor((_) async => throw StateError('must not send'))
      ..permissions = {'marketing.write'};
    await h.host(
      t,
      (_) => OperationDialog(
        api: api,
        action: OperationAction(
          'Planifier',
          '/admin/campaigns/${f.p}/approve',
          'marketing.write',
          const [campaignScheduleInput, reasonInput],
          recoverable: true,
          defaults: {'expectedVersion': 3, 'audienceHash': 'a' * 64},
        ),
        record: const {},
      ),
    );
    await t.enterText(h.field('Date UTC'), '2026-11-15T10:00:00');
    await t.enterText(h.field('Motif (3 à 500 caractères)'), 'Validation');
    await t.tap(find.text('Confirmer'));
    await t.pumpAndSettle();
    expect(find.textContaining('Ajoutez le fuseau'), findsOneWidget);
  });
  testWidgets('date fields offer a calendar that fills AAAA-MM-JJ', (t) async {
    final api = f.apiFor((_) async => throw StateError('must not send'))
      ..permissions = {'marketing.write'};
    await h.host(
      t,
      (_) => OperationDialog(
        api: api,
        action: const OperationAction(
          'Coupon',
          '/admin/coupons',
          'marketing.write',
          couponFields,
        ),
        record: const {},
      ),
    );
    await t.tap(find.byTooltip('Choisir une date').first);
    await t.pumpAndSettle();
    await t.tap(find.text('15'));
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    final now = DateTime.now();
    final month = now.month.toString().padLeft(2, '0');
    expect(find.text('${now.year}-$month-15'), findsOneWidget);
  });
  testWidgets(
    'L09 actual results distinguish accepted, failed, unknown and read',
    (t) async {
      final api = f.apiFor(
        (_) async => f.ok(campaignFixture(status: 'COMPLETED')),
      )..permissions = {'marketing.read'};
      await h.host(t, (_) => CampaignDetail(api: api, id: f.p));
      for (final label in [
        'Traitement terminé',
        'Acceptés par le prestataire',
        'Refusés par le prestataire',
        'Résultat inconnu — sans relance',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      expect(
        find.text('Notifications lues dans l’application : 1'),
        findsOneWidget,
      );
      expect(find.text('Archiver'), findsNothing);
      expect(find.text('Valider et planifier'), findsNothing);
    },
  );
  testWidgets('L09 load failure can be retried', (t) async {
    var fail = true;
    final api = f.apiFor(
      (r) async => fail
          ? http.Response(
              '{"error":{"message":"Indisponible","code":"UNAVAILABLE"}}',
              503,
            )
          : f.ok(
              r.url.path.endsWith('/preview')
                  ? previewFixture()
                  : campaignFixture(),
            ),
    )..permissions = {'marketing.read'};
    await h.host(t, (_) => CampaignDetail(api: api, id: f.p));
    expect(find.text('Indisponible'), findsOneWidget);
    fail = false;
    await t.tap(find.byTooltip('Actualiser'));
    await t.pumpAndSettle();
    expect(find.text('Campagne synthétique'), findsOneWidget);
  });
  testWidgets(
    'L09 context change hides data and discards late global response',
    (t) async {
      final late = Completer<http.Response>();
      final api = f.apiFor((_) => late.future)
        ..permissions = {'marketing.read', 'marketing.write'};
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CampaignDetail(api: api, id: f.p),
          ),
        ),
      );
      await t.pump();
      api.kitchenScope.select(f.b);
      late.complete(f.ok(campaignFixture()));
      await t.pumpAndSettle();
      expect(find.text('Campagne synthétique'), findsNothing);
      expect(find.textContaining('Le contexte a changé'), findsOneWidget);
    },
  );
  test('L09 coupon rewards are immutable through marketing actions and edits are recoverable', () {
    expect(
      operationsFor('/admin/coupons', {'id': f.p, 'ownerId': f.c}, 'ADMIN'),
      isEmpty,
    );
    final action = operationsFor('/admin/coupons', {
      'id': f.p,
      'version': 4,
    }, 'ADMIN').single;
    expect(action.recoverable, isTrue);
    expect(action.defaults['expectedVersion'], 4);
    expect(action.fields.map((f) => f.key), contains('reason'));
  });
  test('coupon form offers an optional percentage and an optional cap', () {
    final percent = couponFields.singleWhere((i) => i.key == 'discountPercent');
    expect(percent.optional, isTrue);
    expect(percent.type, 'int');
    expect(percent.maximum, 100);
    final cap = couponFields.singleWhere((i) => i.key == 'maxDiscount');
    expect(cap.optional, isTrue);
    expect(cap.type, 'int');
  });
  Future<List<Map<String, dynamic>>> couponForm(
    WidgetTester t,
    Map<String, String> typed, {
    Map<String, dynamic>? record,
  }) async {
    final sent = <Map<String, dynamic>>[];
    final api = f.apiFor((r) async {
      sent.add(jsonDecode(r.body) as Map<String, dynamic>);
      return f.ok({...sent.last, 'id': f.p, 'version': 1});
    })..permissions = {'marketing.read', 'marketing.write'};
    await f.host(
      t,
      () => OperationDialog(
        api: api,
        action: operationsFor('/admin/coupons', record, 'ADMIN').single,
        record: record ?? const {},
      ),
    );
    for (final entry in {
      'Code': 'DIX',
      'Libellé': 'Dix pour cent',
      'Remise en XOF': '0',
      'Minimum en XOF': '0',
      'Nombre maximal d’utilisations': '10',
      'Début (AAAA-MM-JJ)': '2026-12-28',
      'Fin (AAAA-MM-JJ)': '2027-01-31',
      'Motif (3 à 500 caractères)': 'Création vérifiée',
      ...typed,
    }.entries) {
      await f.enter(t, entry.key, entry.value);
    }
    await f.press(t, 'Confirmer');
    return sent;
  }

  testWidgets('coupon form sends an empty percentage and cap as 0', (t) async {
    final sent = await couponForm(t, {'Remise en XOF': '500'});
    expect(sent.single['discount'], 500);
    expect(sent.single['discountPercent'], 0);
    expect(sent.single['maxDiscount'], 0);
  });
  testWidgets('coupon form sends a typed percentage and cap as integers', (
    t,
  ) async {
    final sent = await couponForm(t, {
      'Remise en % (1 à 100)': '10',
      'Plafond de la remise en XOF': '2000',
    });
    expect(sent.single['discountPercent'], 10);
    expect(sent.single['maxDiscount'], 2000);
  });
  testWidgets(
    'editing a coupon shows its percentage and sends 0 once cleared',
    (t) async {
      final sent = await couponForm(
        t,
        {
          'Remise en XOF': '500',
          'Remise en % (1 à 100)': '',
          'Plafond de la remise en XOF': '',
        },
        record: {
          'id': f.p,
          'version': 4,
          'discountPercent': 10,
          'maxDiscount': 2000,
        },
      );
      expect(sent.single['expectedVersion'], 4);
      expect(sent.single['discountPercent'], 0);
      expect(sent.single['maxDiscount'], 0);
    },
  );
  testWidgets('editing a coupon keeps its stored percentage when untouched', (
    t,
  ) async {
    final sent = await couponForm(
      t,
      {},
      record: {'id': f.p, 'version': 4, 'discountPercent': 10},
    );
    expect(sent.single['discountPercent'], 10);
  });
  testWidgets('coupon form refuses a percentage above 100 before sending', (
    t,
  ) async {
    final sent = await couponForm(t, {'Remise en % (1 à 100)': '101'});
    expect(sent, isEmpty);
    expect(find.text('Entier entre 0 et 100 requis.'), findsOneWidget);
  });
}
