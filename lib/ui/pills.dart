import 'package:flutter/material.dart';

import 'admin_tokens.dart';

/// Pastille de statut : fond teinté, texte foncé vers l'encre (≥ 4,5:1).
class LabelPill extends StatelessWidget {
  const LabelPill({required this.label, required this.color, super.key});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .11),
      borderRadius: BorderRadius.circular(AdminRadius.pill),
    ),
    child: Text(
      label,
      style: TextStyle(
        color: AdminColors.onTint(color),
        fontWeight: FontWeight.w700,
        fontSize: 11,
      ),
    ),
  );
}

class StatusText extends StatelessWidget {
  const StatusText({required this.text, super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(
      color: AdminColors.success,
      fontWeight: FontWeight.bold,
      fontSize: 12,
    ),
  );
}
