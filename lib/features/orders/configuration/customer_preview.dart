import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/money.dart';
import '../configuration_validation.dart';

/// Local, indicative rendering of the draft as the customer would compose it.
/// Its own choices drive which conditional groups show; only the server
/// preview (`onCheckPrice`) is authoritative.
class CustomerPreview extends StatefulWidget {
  const CustomerPreview({
    super.key,
    required this.draft,
    required this.removable,
    this.onCheckPrice,
    this.onSelectionChanged,
  });
  final Map draft;
  final List<Map> removable;

  /// Receives `{modifiers, removals?}` for the server preview; null disables it.
  final ValueChanged<Map<String, dynamic>>? onCheckPrice;
  final VoidCallback? onSelectionChanged;

  @override
  State<CustomerPreview> createState() => _CustomerPreviewState();
}

class _CustomerPreviewState extends State<CustomerPreview> {
  final quantities = <String, int>{};
  final removals = <String>{};
  int plates = 1;

  List get groups => widget.draft['modifierGroups'] as List;

  @override
  void initState() {
    super.initState();
    for (final g in groups) {
      for (final o in g['options'] as List) {
        if (o['isDefault'] == true) quantities['${o['id']}'] = 1;
      }
    }
  }

  bool visible(Map g) {
    final when = g['visibleWhen'] as List? ?? const [];
    return when.isEmpty || when.any((id) => (quantities[id] ?? 0) > 0);
  }

  /// Quantity really taken: hidden groups, unavailable options and a lowered
  /// maximum in the draft are ignored.
  int count(Map g, Map o) => visible(g) && o['available'] == true
      ? math.min(quantities['${o['id']}'] ?? 0, quantityOf(o))
      : 0;

  int used(Map g) =>
      (g['options'] as List).fold(0, (n, o) => n + count(g, o as Map));

  void set(Map g, Map o, int n) {
    setState(() {
      if (g['selection'] == 'single') {
        for (final other in g['options'] as List) {
          quantities.remove('${other['id']}');
        }
      }
      n > 0 ? quantities['${o['id']}'] = n : quantities.remove('${o['id']}');
      // A group hidden by this choice loses its selections, as in Express.
      for (final other in groups) {
        if (visible(other)) continue;
        for (final x in other['options'] as List) {
          quantities.remove('${x['id']}');
        }
      }
    });
    widget.onSelectionChanged?.call();
  }

  void setPlates(int n) {
    setState(() => plates = n);
    widget.onSelectionChanged?.call();
  }

  Map<String, dynamic> selection() {
    final removed = [
      for (final r in widget.removable)
        if (removals.contains(r['id'])) r['id'],
    ];
    return {
      'modifiers': [
        for (final g in groups)
          for (final o in g['options'] as List)
            if (count(g, o) > 0)
              {
                'groupId': g['id'],
                'optionId': o['id'],
                if (count(g, o) > 1) 'quantity': count(g, o),
              },
      ],
      if (removed.isNotEmpty) 'removals': removed,
      if (plates > 1) 'quantity': plates,
    };
  }

  static String price(int amount) => amount > 0 ? ' +${formatXof(amount)}' : '';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    var total = widget.draft['basePriceMinor'] as int? ?? 0;
    final lines = <String>[];
    for (final g in groups) {
      for (final o in g['options'] as List) {
        final n = count(g, o);
        if (n == 0) continue;
        final delta = (o['priceDelta'] as int? ?? 0) * n;
        total += delta;
        lines.add('${n > 1 ? '$n× ' : ''}${o['label']}${price(delta)}');
      }
    }
    for (final r in widget.removable) {
      if (removals.contains(r['id'])) lines.add('Sans ${r['label']}');
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Vue client', style: theme.textTheme.titleMedium),
            Text(
              'Aperçu indicatif du brouillon, choix propres à l’aperçu.',
              style: muted,
            ),
            const SizedBox(height: 12),
            Text('${widget.draft['name']}', style: theme.textTheme.titleLarge),
            Text(formatXof(widget.draft['basePriceMinor'] as int? ?? 0)),
            for (final g in groups)
              if (visible(g)) group(context, g, muted),
            if (widget.removable.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                'Retirer des ingrédients (gratuit)',
                style: theme.textTheme.titleSmall,
              ),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final r in widget.removable)
                    FilterChip(
                      label: Text('${r['label']}'),
                      selected: removals.contains(r['id']),
                      onSelected: (v) {
                        setState(
                          () => v
                              ? removals.add('${r['id']}')
                              : removals.remove(r['id']),
                        );
                        widget.onSelectionChanged?.call();
                      },
                    ),
                ],
              ),
            ],
            const Divider(height: 28),
            for (final line in lines) Text(line),
            const SizedBox(height: 8),
            Text(
              'Prix indicatif : ${formatXof(total)}',
              style: theme.textTheme.titleMedium,
            ),
            Text(
              'Calcul local, hors variante. Seul le prix serveur fait foi.',
              style: muted,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: Text('Assiettes à vérifier : $plates')),
                IconButton(
                  tooltip: 'Retirer une assiette',
                  icon: const Icon(Icons.remove),
                  onPressed: plates > 1 ? () => setPlates(plates - 1) : null,
                ),
                IconButton(
                  tooltip: 'Ajouter une assiette',
                  icon: const Icon(Icons.add),
                  onPressed: plates < 20 ? () => setPlates(plates + 1) : null,
                ),
              ],
            ),
            OutlinedButton(
              onPressed: widget.onCheckPrice == null
                  ? null
                  : () => widget.onCheckPrice!(selection()),
              child: const Text('Vérifier le prix serveur'),
            ),
          ],
        ),
      ),
    );
  }

  Widget group(BuildContext context, Map g, TextStyle? muted) {
    final theme = Theme.of(context);
    final max = g['max'] as int? ?? 1;
    final single = g['selection'] == 'single';
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            children: [
              Text('${g['title']}', style: theme.textTheme.titleSmall),
              if ((g['min'] as int? ?? 0) > 0)
                Text(
                  'Obligatoire',
                  style: muted?.copyWith(color: theme.colorScheme.primary),
                ),
              if (max > 1) Text('jusqu’à $max', style: muted),
            ],
          ),
          if (g['subtitle'] != null) Text('${g['subtitle']}', style: muted),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final o in g['options'] as List)
                if (!single && quantityOf(o) > 1)
                  counter(g, o as Map, max)
                else if (single)
                  ChoiceChip(
                    label: Text(
                      '${o['label']}${price(o['priceDelta'] as int? ?? 0)}',
                    ),
                    selected: count(g, o) > 0,
                    onSelected: o['available'] == true
                        ? (v) => set(g, o, v ? 1 : 0)
                        : null,
                  )
                else
                  FilterChip(
                    label: Text(
                      '${o['label']}${price(o['priceDelta'] as int? ?? 0)}',
                    ),
                    selected: count(g, o) > 0,
                    onSelected:
                        o['available'] == true &&
                            (count(g, o) > 0 || used(g) < max)
                        ? (v) => set(g, o, v ? 1 : 0)
                        : null,
                  ),
            ],
          ),
        ],
      ),
    );
  }

  /// `[−] n [+]`, capped by the option and by what the group still allows.
  Widget counter(Map g, Map o, int max) {
    final n = count(g, o);
    final label = '${o['label']}';
    return Container(
      padding: const EdgeInsets.only(left: 12),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: Text('$label${price(o['priceDelta'] as int? ?? 0)}')),
          IconButton(
            tooltip: 'Diminuer $label',
            icon: const Icon(Icons.remove),
            onPressed: n > 0 ? () => set(g, o, n - 1) : null,
          ),
          Text('$n'),
          IconButton(
            tooltip: 'Ajouter $label',
            icon: const Icon(Icons.add),
            onPressed:
                o['available'] == true && n < quantityOf(o) && used(g) < max
                ? () => set(g, o, n + 1)
                : null,
          ),
        ],
      ),
    );
  }
}
