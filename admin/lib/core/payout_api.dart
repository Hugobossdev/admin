import 'admin_api.dart';

const payoutLabels = {
  'REQUESTED': 'Demandé',
  'APPROVED': 'Approuvé',
  'PROCESSING': 'En traitement',
  'PAID': 'Payé',
  'REJECTED': 'Rejeté',
  'FAILED': 'Échoué',
};

Never _invalid() => throw const AdminApiException(
  502,
  'INVALID_PAYOUT',
  'Réponse de règlement invalide. Recharge les données.',
);

class DriverPayout {
  DriverPayout.fromJson(Map<String, dynamic> json)
    : id = json['id'] is String ? json['id'] as String : _invalid(),
      driverId = json['driverId'] is String
          ? json['driverId'] as String
          : _invalid(),
      amount = json['amount'] is int && json['amount'] > 0
          ? json['amount'] as int
          : _invalid(),
      version = json['version'] is int && json['version'] >= 0
          ? json['version'] as int
          : _invalid(),
      status = payoutLabels.containsKey(json['status'])
          ? json['status'] as String
          : _invalid(),
      reference = json['reference'] is String
          ? json['reference'] as String
          : _invalid(),
      paymentReference = json['paymentReference'] as String?,
      paymentMethod = json['paymentMethod'] as String?,
      proofFileId = json['proofFileId'] as String?,
      paidAt = _date(json['paidAt'], optional: true),
      createdAt = _date(json['createdAt'])!;

  final String id, driverId, status, reference;
  final int amount, version;
  final String? paymentReference, paymentMethod;
  final String? proofFileId;
  final DateTime createdAt;
  final DateTime? paidAt;
  String get label => payoutLabels[status]!;
}

DateTime? _date(dynamic value, {bool optional = false}) {
  if (value == null && optional) return null;
  final result = value is String ? DateTime.tryParse(value) : null;
  return result ?? _invalid();
}

class PayoutBalance {
  PayoutBalance.fromJson(Map<String, dynamic> json)
    : values = Map.unmodifiable({
        for (final key in [
          'earned',
          'requested',
          'approved',
          'processing',
          'paid',
          'reserved',
          'available',
        ])
          key: json[key] is int && json[key] >= 0
              ? json[key] as int
              : _invalid(),
      }) {
    if (json['currency'] != 'XOF') _invalid();
  }
  final Map<String, int> values;
}

class PayoutDetail {
  PayoutDetail(Map<String, dynamic> json)
    : payout = DriverPayout.fromJson(json),
      balance = json['balance'] is Map<String, dynamic>
          ? PayoutBalance.fromJson(json['balance'])
          : _invalid();
  final DriverPayout payout;
  final PayoutBalance balance;
}

class PayoutPage {
  PayoutPage(Map<String, dynamic> json)
    : items = json['items'] is List
          ? List.unmodifiable(
              (json['items'] as List).map(
                (row) => row is Map<String, dynamic>
                    ? DriverPayout.fromJson(row)
                    : _invalid(),
              ),
            )
          : _invalid(),
      total = json['total'] is int && json['total'] >= 0
          ? json['total'] as int
          : _invalid(),
      page = json['page'] is int && json['page'] > 0
          ? json['page'] as int
          : _invalid(),
      hasMore = json['hasMore'] is bool ? json['hasMore'] as bool : _invalid();
  final List<DriverPayout> items;
  final int total, page;
  final bool hasMore;
}

extension AdminPayoutReads on AdminApiClient {
  void _requirePayoutRead() {
    if (!allows('finance.read')) {
      throw const AdminApiException(
        403,
        'FORBIDDEN',
        'Permission de consultation financière requise.',
      );
    }
  }

  Future<PayoutPage> payouts({int page = 1, String? status}) async {
    _requirePayoutRead();
    if (page < 1 || status != null && !payoutLabels.containsKey(status)) {
      throw ArgumentError('Page ou statut invalide');
    }
    final query = Uri(
      queryParameters: {
        'page': '$page',
        'limit': '20',
        if (status != null) 'status': status,
      },
    ).query;
    final data = await get(
      '/admin/finance/payouts?$query',
      authenticated: true,
    );
    return data is Map<String, dynamic> ? PayoutPage(data) : _invalid();
  }

  Future<PayoutDetail> payout(String id) async {
    _requirePayoutRead();
    final data = await get(
      '/admin/finance/payouts/${Uri.encodeComponent(id)}',
      authenticated: true,
    );
    return data is Map<String, dynamic> ? PayoutDetail(data) : _invalid();
  }
}
