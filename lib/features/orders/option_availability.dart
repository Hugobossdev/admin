import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../ui/admin_tokens.dart';

/// Ruptures d'options pour la cuisine (permission `catalog.availability`) :
/// seule la disponibilité de chaque option change. Le serveur refuse une
/// rupture qui rendrait un choix obligatoire impossible ; désactiver alors
/// l'article entier.
class OptionAvailabilityDialog extends StatefulWidget {
  const OptionAvailabilityDialog({
    super.key,
    required this.api,
    required this.product,
  });
  final AdminApiClient api;
  final AdminProductRecord product;
  @override
  State<OptionAvailabilityDialog> createState() =>
      _OptionAvailabilityDialogState();
}

class _OptionAvailabilityDialogState extends State<OptionAvailabilityDialog> {
  late AdminProductRecord product = widget.product;
  String? busyOption, error;
  bool changed = false;

  Future<void> toggle(String optionId, bool available) async {
    setState(() {
      busyOption = optionId;
      error = null;
    });
    try {
      final payload = await widget.api.patch(
        '/admin/catalog/products/${product.id}/options/${Uri.encodeComponent(optionId)}/availability',
        body: {
          'available': available,
          if (product.version > 0) 'expectedVersion': product.version,
        },
        authenticated: true,
      );
      if (payload is! Map<String, dynamic>) throw const FormatException();
      if (mounted) {
        setState(() {
          product = AdminProductRecord.fromJson(payload);
          changed = true;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is AdminApiException
              ? e.message
              : 'Disponibilité de l’option non modifiée.',
        );
      }
    } finally {
      if (mounted) setState(() => busyOption = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final groups = product.modifierGroups;
    return AlertDialog(
      title: Text('Ruptures — ${product.name}'),
      content: SizedBox(
        width: 480,
        child: ListView(
          shrinkWrap: true,
          children: [
            const Text(
              'Une option désactivée n’est plus proposée aux clients. Une option par défaut perd ce statut pendant la rupture et le retrouve à sa remise en vente si la configuration le permet encore.',
              style: TextStyle(color: AdminColors.muted),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  error!,
                  style: const TextStyle(color: AdminColors.errorText),
                ),
              ),
            if (groups.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text('Cet article n’a pas d’options.'),
              ),
            for (final g in groups) ...[
              Padding(
                padding: const EdgeInsets.only(top: 14, bottom: 4),
                child: Text(
                  '${g['title'] ?? g['id']}'
                  '${(g['min'] as num? ?? 0) > 0 ? ' · obligatoire' : ''}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              for (final o
                  in (g['options'] as List? ?? const []).whereType<Map>())
                SwitchListTile(
                  dense: true,
                  title: Text('${o['label'] ?? o['id']}'),
                  subtitle: o['isDefault'] == true
                      ? const Text('Choix par défaut')
                      : null,
                  value: o['available'] != false,
                  onChanged: busyOption != null
                      ? null
                      : (v) => toggle('${o['id']}', v),
                ),
            ],
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context, changed),
          child: const Text('Fermer'),
        ),
      ],
    );
  }
}
