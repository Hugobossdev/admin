/// Immutable preparation information from the ordered snapshot, never catalog data.
class AdminOrderedOption {
  const AdminOrderedOption({
    required this.groupId,
    required this.groupTitle,
    required this.optionId,
    required this.label,
    this.priceDelta = 0,
  });
  final String groupId;
  final String groupTitle;
  final String optionId;
  final String label;

  /// Supplément figé au moment de la commande (XOF), 0 si absent.
  final int priceDelta;

  factory AdminOrderedOption.fromJson(Map<String, dynamic> json) =>
      AdminOrderedOption(
        groupId: _text(json['groupId']),
        groupTitle: _text(json['groupTitle']),
        optionId: _text(json['optionId']),
        label: _text(json['optionLabel']),
        priceDelta: json['priceDelta'] is num
            ? (json['priceDelta'] as num).round()
            : 0,
      );

  /// « Œuf (+500 F CFA) », ou « / u » pour plusieurs unités : le supplément
  /// est compris dans le prix unitaire. Une réduction s'affiche avec « − ».
  String labelWithPrice(String Function(num) format, {int quantity = 1}) {
    if (priceDelta == 0) return label;
    final sign = priceDelta > 0 ? '+' : '−';
    final unit = quantity > 1 ? ' / u' : '';
    return '$label ($sign${format(priceDelta.abs())}$unit)';
  }
}

class AdminOrderedItem {
  const AdminOrderedItem({
    required this.id,
    required this.productId,
    required this.name,
    required this.quantity,
    required this.variantId,
    required this.variantLabel,
    required this.note,
    required this.details,
    required this.options,
    required this.allergens,
    required this.allergensKnown,
    this.allergensVerified = false,
    this.cakeMessage = '',
    this.referenceImageUrl = '',
    this.manualDescription = '',
    required this.productVersion,
    this.unitPrice,
    this.lineTotal,
  });

  /// Prix figés au moment de la commande (snapshot serveur, XOF entiers).
  final int? unitPrice;
  final int? lineTotal;

  final String id;
  final String productId;
  final String name;
  final int quantity;
  final String variantId;
  final String variantLabel;
  final String note;
  final String details;
  final List<AdminOrderedOption> options;
  final List<String> allergens;
  final bool allergensKnown;
  final bool allergensVerified;
  final String cakeMessage, referenceImageUrl, manualDescription;
  final int? productVersion;

  factory AdminOrderedItem.fromJson(Map<String, dynamic> json) =>
      AdminOrderedItem(
        id: _text(json['id']),
        productId: _text(json['productId']),
        name: _text(json['productName']).isNotEmpty
            ? _text(json['productName'])
            : _text(json['name']).isNotEmpty
            ? _text(json['name'])
            : 'Article non renseigné',
        quantity: json['quantity'] is int ? json['quantity'] as int : 0,
        variantId: _text(json['variantId']),
        variantLabel: _text(json['variantLabel']),
        note: _text(json['note']),
        details: _text(json['details']),
        options: List.unmodifiable(
          json['modifiers'] is List
              ? (json['modifiers'] as List)
                    .whereType<Map<String, dynamic>>()
                    .map(AdminOrderedOption.fromJson)
              : <AdminOrderedOption>[],
        ),
        allergens: List.unmodifiable(
          json['allergens'] is List
              ? (json['allergens'] as List).whereType<String>().where(
                  (value) => value.trim().isNotEmpty,
                )
              : <String>[],
        ),
        allergensKnown:
            json['allergens'] is List &&
            (json['allergens'] as List).every(
              (value) => value is String && value.trim().isNotEmpty,
            ),
        cakeMessage: json['cake'] is Map ? _text(json['cake']['message']) : '',
        referenceImageUrl: json['cake'] is Map
            ? _text(json['cake']['referenceImageUrl'])
            : '',
        manualDescription: _text(json['manualDescription']),
        allergensVerified:
            json['provenance'] is Map &&
            json['provenance']['allergensStatus'] == 'VERIFIED',
        productVersion: json['productVersion'] is int
            ? json['productVersion'] as int
            : null,
        unitPrice: json['unitPrice'] is int ? json['unitPrice'] as int : null,
        lineTotal: json['lineTotal'] is int ? json['lineTotal'] as int : null,
      );
}

List<AdminOrderedItem> orderedSnapshot(dynamic value) => List.unmodifiable(
  value is List
      ? value.whereType<Map<String, dynamic>>().map(AdminOrderedItem.fromJson)
      : <AdminOrderedItem>[],
);

String _text(dynamic value) => value is String ? value : '';
