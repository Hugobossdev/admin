/// Local feedback supplements the authoritative server validation
/// (`validateCatalog` in the Core API `admin.rules.ts`).
Map<String, String> configurationIssues(List<dynamic> groups) {
  final errors = <String, String>{};
  final all = [
    for (final g in groups)
      for (final o in g['options'] as List) o,
  ];
  final defaults = all.where((o) => o['isDefault'] == true).toList();
  for (final g in groups) {
    final options = g['options'] as List;
    final min = g['min'] as int, max = g['max'] as int;
    final when = g['visibleWhen'] as List? ?? const [];
    String? problem;
    if (options.any((o) => quantityOf(o) < 1 || quantityOf(o) > 20)) {
      problem = 'La quantité maximale d’une option va de 1 à 20.';
    } else if (options.length > 50 ||
        min > 50 ||
        max > 50 ||
        min < 0 ||
        max < 1 ||
        min > max ||
        // The group limits count units: an option may be taken several times.
        max > units(options) ||
        min > units(options.where((o) => o['available'] == true))) {
      problem = 'Vérifiez minimum ≤ maximum, le nombre d’options et les choix disponibles.';
    } else if (g['selection'] == 'single' &&
        (max != 1 || options.any((o) => quantityOf(o) > 1))) {
      problem = 'Un choix unique exige un maximum de 1 et une quantité de 1.';
    } else if (options.where((o) => o['isDefault'] == true).length > max) {
      problem = 'Trop de valeurs par défaut pour le maximum du groupe.';
    } else if (options.any(
      (o) =>
          o['isDefault'] == true &&
          (o['available'] != true ||
              (o['incompatibleWith'] as List).any(
                (id) => defaults.any((d) => d['id'] == id),
              )),
    )) {
      problem = 'Une valeur par défaut est indisponible ou incompatible avec un autre défaut.';
    } else if (when.length > 20 ||
        when.any(
          (id) => !groups.any(
            (other) =>
                other != g &&
                ((other['visibleWhen'] as List?)?.isEmpty ?? true) &&
                (other['options'] as List).any((o) => o['id'] == id),
          ),
        )) {
      problem = 'Condition invalide : le déclencheur doit appartenir à un autre groupe non conditionnel.';
    }
    if (problem == null &&
        options.any(
          (o) => o['mixOf'] is List && (o['mixOf'] as List).toSet().length != 2,
        )) {
      problem = 'Un mélange réunit deux bases différentes de ce groupe.';
    }
    if (problem != null) errors['${g['id']}'] = problem;
  }
  return errors;
}

/// Absent `maxQuantity` means 1 (the default is never written).
int quantityOf(dynamic option) => option['maxQuantity'] as int? ?? 1;

int units(Iterable options) => options.fold(0, (n, o) => n + quantityOf(o));

/// Label rule of a removable ingredient: 1–60 characters, unique ignoring
/// case. Only the later duplicate is flagged, so fixing it clears the error.
String? removableLabelIssue(List removable, Map row, String? value) {
  final label = (value ?? '').trim();
  if (label.isEmpty || label.length > 60) return 'De 1 à 60 caractères.';
  return removable
          .take(removable.indexOf(row))
          .any(
            (o) => '${o['label']}'.trim().toLowerCase() == label.toLowerCase(),
          )
      ? 'Ce libellé existe déjà.'
      : null;
}
