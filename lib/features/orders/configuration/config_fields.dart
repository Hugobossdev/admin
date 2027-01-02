import 'package:flutter/material.dart';

/// Form primitives shared by the configuration editor sections.

/// Applies a draft mutation (marks the draft dirty, drops the server preview).
typedef DraftChange = void Function(VoidCallback update);

/// Builds the allergen field of a row (reference chips or free text).
typedef AllergenField = Widget Function(
  String label,
  Map row,
  String fallbackLabel,
);

/// Text field of the configuration form; its value is read once (initialValue).
class ConfigField extends StatelessWidget {
  const ConfigField(
    this.label,
    this.initial,
    this.onChanged, {
    super.key,
    required this.enabled,
    this.integer = false,
    this.allowEmpty = false,
    this.minimum = 0,
    this.maximum,
    this.maxLength,
    this.validator,
  });
  final String label;
  final dynamic initial;
  final ValueChanged<String> onChanged;
  final bool enabled, integer, allowEmpty;
  final int minimum;
  final int? maximum, maxLength;

  /// Replaces the default rule and is checked as the user types.
  final FormFieldValidator<String>? validator;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextFormField(
      initialValue: '$initial',
      enabled: enabled,
      decoration: InputDecoration(
        label: Text(label, maxLines: 2),
        errorMaxLines: 3,
      ),
      keyboardType: integer ? TextInputType.number : TextInputType.text,
      autovalidateMode: validator == null
          ? AutovalidateMode.disabled
          : AutovalidateMode.onUserInteraction,
      validator:
          validator ??
          (v) => maxLength != null && (v?.trim().length ?? 0) > maxLength!
              ? '$maxLength caractères maximum.'
              : allowEmpty && (v?.trim().isEmpty ?? true)
              ? null
              : (v?.trim().isEmpty ?? true) ||
                    integer &&
                        (int.tryParse(v!) == null ||
                            int.parse(v) < minimum ||
                            (maximum != null && int.parse(v) > maximum!))
              ? 'Valeur invalide.'
              : null,
      onChanged: onChanged,
    ),
  );
}

class ReorderButtons extends StatelessWidget {
  const ReorderButtons({
    super.key,
    required this.rows,
    required this.row,
    required this.noun,
    required this.enabled,
    required this.onChange,
  });
  final List rows;
  final dynamic row;
  final String noun;
  final bool enabled;
  final DraftChange onChange;

  void move(int by) => onChange(() {
    final index = rows.indexOf(row);
    rows.removeAt(index);
    rows.insert(index + by, row);
  });

  @override
  Widget build(BuildContext context) => Wrap(
    children: [
      IconButton(
        tooltip: 'Monter $noun',
        icon: const Icon(Icons.arrow_upward),
        onPressed: !enabled || rows.indexOf(row) == 0 ? null : () => move(-1),
      ),
      IconButton(
        tooltip: 'Descendre $noun',
        icon: const Icon(Icons.arrow_downward),
        onPressed: !enabled || rows.indexOf(row) == rows.length - 1
            ? null
            : () => move(1),
      ),
    ],
  );
}

/// Removes deleted options from every incompatibility, pairing, mix and
/// condition. A mix left with one base is reported by `configurationIssues`.
void forgetOptions(List groups, Set ids) {
  for (final group in groups) {
    for (final option in group['options'] as List) {
      (option['incompatibleWith'] as List).removeWhere(ids.contains);
      (option['mixOf'] as List?)?.removeWhere(ids.contains);
      final pairs = option['pairsWith'] as List?;
      pairs?.removeWhere(ids.contains);
      if (pairs?.isEmpty ?? false) option.remove('pairsWith');
    }
    final when = group['visibleWhen'] as List?;
    if (when == null) continue;
    when.removeWhere(ids.contains);
    if (when.isEmpty) group.remove('visibleWhen');
  }
}

/// Optional customer-facing text: blank removes the key (the API refuses
/// empty strings).
void setOptionalText(Map row, String key, String value) {
  final trimmed = value.trim();
  trimmed.isEmpty ? row.remove(key) : row[key] = trimmed;
}
