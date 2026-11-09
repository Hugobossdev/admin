/// Local feedback supplements the authoritative server validation.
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
    String? problem;
    if (options.length > 50 ||
        min > 50 ||
        max > 50 ||
        min < 0 ||
        max < 1 ||
        min > max ||
        max > options.length ||
        min > options.where((o) => o['available'] == true).length) {
      problem = 'Vérifiez minimum ≤ maximum, le nombre d’options et les choix disponibles.';
    } else if (g['selection'] == 'single' && max != 1) {
      problem = 'Un choix unique exige un maximum de 1.';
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
    }
    if (problem != null) errors['${g['id']}'] = problem;
  }
  return errors;
}
