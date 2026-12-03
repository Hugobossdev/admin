import 'package:flutter/material.dart';

import 'admin_tokens.dart';
import 'pills.dart';

class _StateIcon extends StatelessWidget {
  const _StateIcon(this.icon, this.tone);
  final IconData icon;
  final Color tone;
  @override
  Widget build(BuildContext context) => Container(
    width: 40,
    height: 40,
    decoration: BoxDecoration(
      color: tone.withValues(alpha: .12),
      shape: BoxShape.circle,
    ),
    child: Icon(icon, size: 20, color: AdminColors.onTint(tone)),
  );
}

/// Liste ou section sans donnée.
class EmptyState extends StatelessWidget {
  const EmptyState({
    required this.icon,
    required this.message,
    this.framed = true,
    super.key,
  });
  final IconData icon;
  final String message;

  /// Faux dans une carte déjà titrée (SectionCard) : pas de double bordure.
  final bool framed;

  @override
  Widget build(BuildContext context) {
    final body = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AdminSpace.xl,
        vertical: AdminSpace.xxl,
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _StateIcon(icon, AdminColors.subtle),
            const SizedBox(height: AdminSpace.m),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AdminColors.muted),
            ),
          ],
        ),
      ),
    );
    return framed ? Card(child: body) : body;
  }
}

/// Chargement en échec, avec relance facultative.
class ErrorState extends StatelessWidget {
  const ErrorState({
    required this.title,
    required this.detail,
    this.onRetry,
    super.key,
  });
  final String title;
  final String detail;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Card(
    color: const Color(0xFFFFF8F1),
    child: Padding(
      padding: const EdgeInsets.all(AdminSpace.l),
      child: Row(
        children: [
          const _StateIcon(Icons.cloud_off_outlined, AdminColors.warning),
          const SizedBox(width: AdminSpace.m),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: AdminSpace.xs),
                Text(
                  detail,
                  style: const TextStyle(
                    color: AdminColors.muted,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          if (onRetry != null) ...[
            const SizedBox(width: AdminSpace.s),
            OutlinedButton(onPressed: onRetry, child: const Text('Réessayer')),
          ],
        ],
      ),
    ),
  );
}

/// Module ou action hors du périmètre du rôle.
class PermissionState extends StatelessWidget {
  const PermissionState({required this.title, required this.detail, super.key});
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(AdminSpace.l),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(AdminRadius.card),
      border: Border.all(color: AdminColors.hairline),
    ),
    child: Row(
      children: [
        const _StateIcon(Icons.lock_outline, AdminColors.subtle),
        const SizedBox(width: AdminSpace.m),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 3),
              Text(
                detail,
                style: const TextStyle(color: AdminColors.muted, fontSize: 12),
              ),
            ],
          ),
        ),
        const LabelPill(label: 'Accès limité', color: AdminColors.subtle),
      ],
    ),
  );
}

/// Bandeau d'information neutre, sous la topbar ou en tête de module.
class InfoBanner extends StatelessWidget {
  const InfoBanner({required this.text, super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(
      horizontal: AdminSpace.l,
      vertical: AdminSpace.s + 2,
    ),
    decoration: const BoxDecoration(
      color: Color(0xFFF1F3F5),
      border: Border(bottom: BorderSide(color: AdminColors.hairline)),
    ),
    child: Row(
      children: [
        const Icon(Icons.info_outline, size: 18, color: AdminColors.info),
        const SizedBox(width: AdminSpace.s),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(color: AdminColors.info, fontSize: 13),
          ),
        ),
      ],
    ),
  );
}
