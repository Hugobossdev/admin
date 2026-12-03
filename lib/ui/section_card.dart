import 'package:flutter/material.dart';

import 'admin_tokens.dart';

/// Carte titrée d'une section de module ou du tableau de bord.
class SectionCard extends StatelessWidget {
  const SectionCard({
    required this.title,
    required this.child,
    this.action,
    this.subtitle,
    super.key,
  });
  final String title;
  final String? subtitle;
  final Widget? action;
  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(AdminSpace.xl - 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        title,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AdminColors.muted,
                        ),
                      ),
                  ],
                ),
              ),
              ?action,
            ],
          ),
          const SizedBox(height: AdminSpace.l),
          child,
        ],
      ),
    ),
  );
}

/// Élément à traiter : compteur serveur et accès direct à l'écran concerné.
/// Sans [onOpen] (page non autorisée), aucune action n'est proposée.
class AttentionItem extends StatelessWidget {
  const AttentionItem({
    required this.icon,
    required this.title,
    required this.detail,
    required this.tone,
    this.onOpen,
    super.key,
  });
  final IconData icon;
  final String title, detail;
  final Color tone;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AdminSpace.s - 2),
    child: Row(
      children: [
        Container(
          width: 4,
          height: 36,
          decoration: BoxDecoration(
            color: tone,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: AdminSpace.m),
        Icon(icon, size: 20, color: AdminColors.onTint(tone)),
        const SizedBox(width: AdminSpace.m),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
              Text(
                detail,
                style: const TextStyle(fontSize: 12, color: AdminColors.muted),
              ),
            ],
          ),
        ),
        if (onOpen != null)
          TextButton(onPressed: onOpen, child: const Text('Ouvrir')),
      ],
    ),
  );
}
