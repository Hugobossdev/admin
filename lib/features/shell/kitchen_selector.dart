import 'package:flutter/material.dart';
import 'package:miadounou_admin/core/kitchen_scope.dart';

import '../../ui/admin_tokens.dart';

/// Nom sans le préfixe de marque commun (« Miadounou Express — Hôtel Kanty » → « Hôtel Kanty ») :
/// les noms complets se ressemblaient et devenaient indistinguables une fois tronqués.
String kitchenShortName(String name) => name
    .replaceFirst(
      RegExp(r'^Miadounou( Express)?\s*[—–-]\s*', caseSensitive: false),
      '',
    )
    .trim();

class KitchenSelector extends StatelessWidget {
  const KitchenSelector({super.key, required this.scope, this.compact = false});
  final AdminKitchenScope scope;
  final bool compact;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: scope,
    builder: (context, _) {
      if (!scope.hasAccess) {
        return const SizedBox(
          width: 160,
          child: Text(
            'Aucune cuisine autorisée',
            style: TextStyle(fontSize: 12),
          ),
        );
      }
      final selected = scope.kitchens
          .where((k) => k.id == scope.selectedId)
          .firstOrNull;
      return Tooltip(
        message: selected?.name ?? 'Toutes les cuisines',
        child: SizedBox(
          width: compact ? 160 : 260,
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              key: const ValueKey('kitchen-selector'),
              isExpanded: true,
              value: scope.selectedId ?? '__all__',
              hint: const Text('Choisir la cuisine'),
              style: const TextStyle(
                fontSize: 12,
                color: AdminColors.ink,
                fontWeight: FontWeight.w700,
              ),
              items: [
                if (scope.globalAllowed)
                  const DropdownMenuItem(
                    value: '__all__',
                    child: Text('Toutes les cuisines'),
                  ),
                for (final kitchen in scope.kitchens)
                  DropdownMenuItem(
                    value: kitchen.id,
                    child: Text(
                      '${kitchenShortName(kitchen.name)}${kitchen.active ? '' : ' · fermée'}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (value) {
                if (value != null) {
                  scope.select(value == '__all__' ? null : value);
                }
              },
            ),
          ),
        ),
      );
    },
  );
}
