import 'package:flutter/material.dart';

class ProductVariantsEditor extends StatelessWidget {
  const ProductVariantsEditor({
    super.key,
    required this.variants,
    required this.locked,
    required this.changed,
  });
  final List<Map<String, dynamic>> variants;
  final bool locked;
  final VoidCallback changed;

  Widget field(
    Map<String, dynamic> v,
    String key,
    String label, {
    bool number = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextFormField(
      initialValue: '${v[key] ?? ''}',
      enabled: !locked,
      decoration: InputDecoration(labelText: label),
      keyboardType: number ? TextInputType.number : TextInputType.text,
      validator: (text) {
        final value = (text ?? '').trim();
        if (number) {
          final n = int.tryParse(value);
          return n == null || n < 0 || n > 100000000
              ? 'Prix entier de 0 à 100 000 000 XOF.'
              : null;
        }
        if (key == 'sku') {
          return RegExp(r'^[A-Za-z0-9_-]{1,80}$').hasMatch(value)
              ? null
              : '1 à 80 lettres, chiffres, tirets ou _.';
        }
        return value.isEmpty || value.length > 120
            ? 'Nom de 1 à 120 caractères.'
            : null;
      },
      onChanged: (text) {
        v[key] = number ? int.tryParse(text.trim()) : text.trim();
      },
    ),
  );
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Variantes', style: Theme.of(context).textTheme.titleMedium),
      const Text(
        'Le prix de la variante remplace le prix de base. Les suppléments s’ajoutent ensuite.',
      ),
      for (final v in variants)
        Padding(
          key: ObjectKey(v),
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            children: [
              field(v, 'name', 'Nom de la variante'),
              field(v, 'sku', 'Référence unique (SKU)'),
              field(v, 'priceMinor', 'Prix de la variante · XOF', number: true),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Disponible'),
                value: v['available'] == true,
                onChanged: locked
                    ? null
                    : (value) {
                        v['available'] = value;
                        if (!value) v['isDefault'] = false;
                        changed();
                      },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Variante par défaut'),
                value: v['isDefault'] == true,
                onChanged: locked || v['available'] != true
                    ? null
                    : (value) {
                        for (final other in variants) {
                          other['isDefault'] = identical(v, other) && value;
                        }
                        changed();
                      },
              ),
              TextButton.icon(
                onPressed: locked
                    ? null
                    : () {
                        variants.remove(v);
                        changed();
                      },
                icon: const Icon(Icons.remove_circle_outline),
                label: const Text('Retirer cette variante'),
              ),
              const Divider(),
            ],
          ),
        ),
      OutlinedButton.icon(
        onPressed: locked || variants.length >= 50
            ? null
            : () {
                variants.add({
                  'name': '',
                  'sku': '',
                  'priceMinor': '',
                  'isDefault': false,
                  'available': true,
                });
                changed();
              },
        icon: const Icon(Icons.add),
        label: const Text('Ajouter une variante'),
      ),
      const SizedBox(height: 16),
    ],
  );
}
