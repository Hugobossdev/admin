import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/core/admin_api.dart';
import 'package:miadounou_admin/core/operations_api.dart';
import 'package:miadounou_admin/core/payout_api.dart';
import 'package:miadounou_admin/core/payout_actions.dart';
import 'package:miadounou_admin/core/payout_proofs.dart';
import 'package:miadounou_admin/core/proof_file.dart';

void main() {
  test('the Flutter Admin client consumes the real NestJS contracts', () async {
    final base = Platform.environment['MIADOUNOU_ADMIN_LIVE_API'];
    expect(
      base,
      isNotNull,
      reason: 'Run backend/scripts/verify-flutter-admin.cjs against disposable fixtures.',
    );
    final api = AdminApiClient(baseUrl: base!)
      ..accessToken = Platform.environment['MIADOUNOU_ADMIN_LIVE_ACCESS']
      ..refreshToken = Platform.environment['MIADOUNOU_ADMIN_LIVE_REFRESH'];
    final user = await api.fetchCurrentUser();
    expect(user.role, 'ADMIN');
    await api.fetchCapabilities();
    expect(api.allows('iam.manage'), isTrue);
    final kitchens = await api.fetchAuthorizedKitchens();
    expect(kitchens.single.name, 'Cuisine test Flutter');
    api.kitchenScope.configure(kitchens, role: user.role);
    final products = await api.fetchProducts();
    expect(products.items.single.name, 'Article test Flutter');
    expect((await api.fetchDashboard()).orders, 0);
    for (final resources in operationResources.values) {
      for (final resource in resources) {
        final result = await api.fetchResource(resource);
        if (resource.path == '/admin/kitchens') {
          expect(result.items, hasLength(1));
        }
        if (resource.path == '/admin/staff') expect(result.items, hasLength(1));
      }
    }
    final analytics = await api.get('/admin/analytics', authenticated: true);
    expect(analytics['currency'], 'XOF');
    // Creates a real fixture through the same API used by the supplier form.
    await api.post(
      '/admin/suppliers',
      authenticated: true,
      body: {
        'name': 'Fournisseur test Flutter',
        'phone': '+22890000000',
        'active': true,
      },
      idempotencyKey: api.newMutationKey(),
    );
    final suppliers = await api.fetchResource(operationResources[6]![1]);
    expect(suppliers.items.single['name'], 'Fournisseur test Flutter');
    final ingredient = await api.saveIngredient(
      body: {
        'kitchenId': kitchens.single.id,
        'name': 'Ingrédient test achats Flutter',
        'unit': 'piece',
        'threshold': 0,
        'costMinor': 0,
        'allergens': <String>[],
      },
    );
    final payload = <String, dynamic>{
      'kitchenId': kitchens.single.id,
      'supplierId': suppliers.items.single['id'],
      'items': [
        {'ingredientId': ingredient.id, 'quantity': 3, 'unitCostMinor': 200},
      ],
    };
    final purchase = await api.mutations.run(
      'purchase.create',
      kitchens.single.id,
      payload,
    );
    expect(purchase['status'], 'ORDERED');
    expect(purchase['total'], 600);
    expect((await api.fetchIngredients()).items.single.quantity, 0);
    await api.receivePurchaseOrder(
      purchase['id'] as String,
      'Réception synthétique client Flutter',
    );
    expect((await api.fetchIngredients()).items.single.quantity, 3);
    final purchases = await api.fetchResource(operationResources[6]![2]);
    expect(purchases.items.single['id'], purchase['id']);
    expect(purchases.items.single['status'], 'RECEIVED');
    if (Platform.environment['MIADOUNOU_ADMIN_LIVE_PAYOUTS'] == 'true') {
      api.kitchenScope.select(null);
      final payouts = await api.payouts();
      var payout = payouts.items.single;
      expect(payout.status, 'REQUESTED');
      await api.payoutActions.submit(
        payout,
        'approve',
        'Approbation synthétique client Flutter',
      );
      payout = (await api.payout(payout.id)).payout;
      expect(payout.status, 'APPROVED');
      await api.payoutActions.submit(
        payout,
        'process',
        'Traitement synthétique sans transfert',
      );
      payout = (await api.payout(payout.id)).payout;
      expect(payout.status, 'PROCESSING');
      final file = ProofFile(
        'synthetic.pdf',
        'application/pdf',
        Uint8List.fromList(
          '%PDF-1.4\n% SYNTHETIC QA ONLY - NO BANK TRANSFER\n%%EOF'.codeUnits,
        ),
      );
      final upload = await api.preparePayoutProof(payout.id, file);
      await putPayoutProof(upload, file);
      final proofId = await api.completePayoutProof(payout.id, upload.fileId);
      expect(await api.completePayoutProof(payout.id, upload.fileId), proofId);
      final link = await api.payoutProofLink(payout.id, proofId);
      final download = await http.get(link.uri);
      expect(download.statusCode, 200);
      expect(download.bodyBytes, file.bytes);
      await api.payoutActions.submit(
        payout,
        'confirm_paid',
        'Paiement synthétique uniquement, aucun transfert',
        payment: {
          'amount': payout.amount,
          'paymentReference': 'SYNTHETIC-FLUTTER-EXTERNAL',
          'paymentMethod': 'bank_transfer',
          'paidAt': DateTime.now().toUtc().toIso8601String(),
          'proofFileId': proofId,
        },
      );
      final finalDetail = await api.payout(payout.id);
      expect(finalDetail.payout.status, 'PAID');
      expect(finalDetail.balance.values['paid'], 1200);
      expect(finalDetail.balance.values['reserved'], 0);
      expect(finalDetail.balance.values['available'], 2800);
      expect(api.payoutActions.pendingIds, isEmpty);
    }
    await api.logout();
    expect(api.accessToken, isNull);
    expect(api.permissions, isNull);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
