/// Immutable preparation information from the ordered snapshot, never catalog data.
class AdminOrderedOption {
  const AdminOrderedOption({
    required this.groupId,
    required this.groupTitle,
    required this.optionId,
    required this.label,
    this.priceDelta = 0,
    this.quantity = 1,
    this.role = '',
    this.servings = const [],
    int? lineDelta,
  }) : lineDelta = lineDelta ?? priceDelta * quantity;
  final String groupId;
  final String groupTitle;
  final String optionId;
  final String label;

  /// Supplément figé au moment de la commande (XOF), 0 si absent.
  final int priceDelta;

  /// Quantité de l'option (« 2× Fromage ») ; 1 pour les anciennes commandes.
  final int quantity;

  /// Place dans l'assiette et quantités servies, figées avec la commande ;
  /// vides pour un plat qui n'est pas une formule.
  final String role;
  final List<({int quantity, String unit, String label})> servings;

  /// Supplément total de la ligne (unitaire × quantité).
  final int lineDelta;

  factory AdminOrderedOption.fromJson(Map<String, dynamic> json) =>
      AdminOrderedOption(
        groupId: _text(json['groupId']),
        groupTitle: _text(json['groupTitle']),
        optionId: _text(json['optionId']),
        label: _text(json['optionLabel']),
        priceDelta: json['priceDelta'] is num
            ? (json['priceDelta'] as num).round()
            : 0,
        quantity: json['quantity'] is num && json['quantity'] >= 1
            ? (json['quantity'] as num).round()
            : 1,
        role: _text(json['role']),
        servings: [
          if (json['servings'] is List)
            for (final s in json['servings'] as List)
              if (s case {
                'quantity': final int quantity,
                'unit': final String unit,
                'label': final String label,
              })
                (quantity: quantity, unit: unit, label: label),
        ],
        lineDelta: json['lineDelta'] is num
            ? (json['lineDelta'] as num).round()
            : null,
      );

  /// Intitulé devant le choix : la sauce d'une formule part dans son pot.
  String get heading => role == 'sauce'
      ? 'Sauce à part'
      : groupTitle.isEmpty
      ? 'Option'
      : groupTitle;

  /// « 2× Fromage » (sans « 1× » pour une seule unité), sans prix.
  String get labelWithCount => quantity > 1 ? '$quantity× $label' : label;

  /// « Œuf (+500 F CFA) », ou « / u » pour plusieurs unités : le supplément
  /// est compris dans le prix unitaire. Une réduction s'affiche avec « − ».
  String labelWithPrice(String Function(num) format, {int quantity = 1}) {
    final name = labelWithCount;
    if (lineDelta == 0) return name;
    final sign = lineDelta > 0 ? '+' : '−';
    final unit = quantity > 1 ? ' / u' : '';
    return '$name ($sign${format(lineDelta.abs())}$unit)';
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
    this.removals = const [],
    this.cakeMessage = '',
    this.referenceImageUrl = '',
    this.hasReferencePhoto = false,
    this.manualDescription = '',
    this.memberName = '',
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
  final List<String> removals;
  final List<String> allergens;
  final bool allergensKnown;
  final bool allergensVerified;
  final String cakeMessage, referenceImageUrl, manualDescription;

  /// Commande de groupe : pour qui emballer ce plat.
  final String memberName;

  /// A customer photo is attached (viewable from the cake quote).
  final bool hasReferencePhoto;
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
        removals: List.unmodifiable(
          json['removals'] is List
              ? (json['removals'] as List)
                    .whereType<Map<String, dynamic>>()
                    .map((r) => _text(r['label']).trim())
                    .where((label) => label.isNotEmpty)
              : <String>[],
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
        hasReferencePhoto:
            json['cake'] is Map &&
            json['cake']['referenceImageFileId'] is String,
        manualDescription: _text(json['manualDescription']),
        memberName: _text(json['memberName']),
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

/// « Par assiette : 150 g Attiéké · … », puis le total quand il y en a plusieurs.
List<String> servingLines(AdminOrderedItem item) {
  final servings = [for (final o in item.options) ...o.servings];
  String text(int plates) => servings
      .map((s) => '${s.quantity * plates} ${s.unit} ${s.label}')
      .join(' · ');
  return [
    if (servings.isNotEmpty) 'Par assiette : ${text(1)}',
    if (servings.isNotEmpty && item.quantity > 1)
      'Pour ${item.quantity} assiettes : ${text(item.quantity)}',
  ];
}

/// Avertit quand la même formule est commandée avec des compositions
/// différentes : deux assiettes presque identiques ne doivent pas se confondre.
String? recipeHeading(List<AdminOrderedItem> items, int index) {
  final item = items[index];
  if (!item.options.any((o) => o.role.isNotEmpty)) return null;
  String recipe(AdminOrderedItem i) => [
    i.variantId,
    ...i.options.map((o) => '${o.optionId}×${o.quantity}'),
    ...i.removals.map((r) => 'sans $r'),
    i.note,
  ].join('|');
  final recipes = {
    for (final i in items)
      if (i.productId == item.productId) recipe(i),
  }.toList();
  return recipes.length < 2
      ? null
      : 'RECETTE ${recipes.indexOf(recipe(item)) + 1} SUR ${recipes.length} : compositions différentes';
}

/// « Pour Awa » devant le premier de ses plats ; le serveur les range par personne.
String? memberHeading(List<AdminOrderedItem> items, int index) {
  final name = items[index].memberName;
  return name.isEmpty || index > 0 && items[index - 1].memberName == name
      ? null
      : 'Pour $name';
}

List<AdminOrderedItem> orderedSnapshot(dynamic value) => List.unmodifiable(
  value is List
      ? value.whereType<Map<String, dynamic>>().map(AdminOrderedItem.fromJson)
      : <AdminOrderedItem>[],
);

String _text(dynamic value) => value is String ? value : '';
