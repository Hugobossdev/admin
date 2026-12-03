import 'dart:ui';

/// Jetons Design 02 (DESIGN.md, 27/11/2026) pour l'Admin : un seul endroit
/// pour les couleurs, espacements et rayons.
abstract final class AdminColors {
  /// Orange de marque : accents rares (logo, repère actif, graphiques).
  static const brand = Color(0xFFF45116);

  /// Encre d'action : boutons et liens, 5,9:1 sur blanc (l'orange pur : 3,5:1).
  static const action = Color(0xFFB8360F);
  static const canvas = Color(0xFFF7F8FA);
  static const surface = Color(0xFFFFFFFF);
  static const ink = Color(0xFF24211F);
  static const muted = Color(0xFF705D55);

  /// Icônes et légendes secondaires, jamais pour un texte essentiel.
  static const subtle = Color(0xFF8A7A73);
  static const hairline = Color(0xFFE4E7EC);
  static const softBrand = Color(0xFFFFE5D8);
  static const onSoftBrand = Color(0xFF8A2E1B);
  static const success = Color(0xFF16865D);
  static const warning = Color(0xFFEAA238);
  static const error = Color(0xFFD94A55);

  /// Ambre « attente » de DESIGN.md pour le texte (le jaune #EAA238 est trop clair).
  static const warningText = Color(0xFF8F5D00);

  /// Erreur approfondie pour le texte (5,3:1 sur blanc).
  static const errorText = Color(0xFFC23A45);

  /// Information neutre (remplace les violets et bleus hors charte).
  static const info = Color(0xFF4A5A6A);

  /// Texte posé sur un fond teinté par [tone] : teinte foncée vers l'encre.
  static Color onTint(Color tone) => Color.lerp(tone, ink, .45)!;
}

abstract final class AdminSpace {
  static const xs = 4.0, s = 8.0, m = 12.0, l = 16.0, xl = 24.0, xxl = 32.0;
}

abstract final class AdminRadius {
  static const control = 10.0, card = 14.0, pill = 999.0;
}
