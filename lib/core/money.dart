/// Montant XOF entier, séparateur de milliers en espace (ex. « 12 500 F »).
String formatXof(num amount) {
  final raw = amount.round().toString();
  return '${raw.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ' ')} F';
}
