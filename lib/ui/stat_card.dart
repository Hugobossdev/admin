import 'package:flutter/material.dart';

import 'admin_tokens.dart';

/// Indicateur chiffré : la valeur vient toujours du serveur.
class StatCard extends StatelessWidget {
  const StatCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    this.trend,
    super.key,
  });
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final String? trend;

  // Les grilles appelantes fixent le ratio des cartes : le contenu se réduit
  // (FittedBox) plutôt que de déborder ou de tronquer un montant.
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(AdminSpace.l),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: color.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(AdminRadius.control),
              ),
              child: Icon(icon, size: 20, color: AdminColors.onTint(color)),
            ),
            const SizedBox(width: AdminSpace.m),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    color: AdminColors.muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: AdminSpace.xs),
                Text(
                  value,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 22,
                    letterSpacing: -0.3,
                    color: AdminColors.ink,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                if (trend != null)
                  Text(
                    trend!,
                    style: const TextStyle(
                      color: AdminColors.muted,
                      fontSize: 11,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
