import 'package:flutter/material.dart';

import '../core/admin_api.dart';

class KdsChecklist extends StatelessWidget {
  const KdsChecklist({
    super.key,
    required this.ticket,
    required this.enabled,
    required this.onInitialize,
    required this.onCompleteLine,
    this.onCompleteStep,
    this.onUpgrade,
  });
  final AdminKdsTicket ticket;
  final bool enabled;
  final VoidCallback onInitialize;
  final ValueChanged<int> onCompleteLine;
  final void Function(int, int)? onCompleteStep;
  final VoidCallback? onUpgrade;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (ticket.productionLines.isEmpty) ...[
        const Text(
          'Ce ticket nécessite une checklist avant de pouvoir être déclaré prêt.',
        ),
        TextButton(
          onPressed: enabled ? onInitialize : null,
          child: const Text('Initialiser les articles commandés'),
        ),
      ] else ...[
        const Text(
          'Étapes de préparation',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        if (ticket.checklistSchema == 1 && onUpgrade != null)
          TextButton(
            onPressed: enabled ? onUpgrade : null,
            child: const Text(
              'Convertir en étapes en conservant la progression',
            ),
          ),
        for (final line in ticket.productionLines)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Icon(
                  line.completed
                      ? Icons.check_circle_outline
                      : Icons.pending_outlined,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(child: Text('${line.name} × ${line.quantity}')),
                if (!line.completed && line.steps.isEmpty)
                  TextButton(
                    onPressed: enabled && !ticket.controlChecked
                        ? () => onCompleteLine(line.index)
                        : null,
                    child: const Text('Terminer'),
                  ),
              ],
            ),
          ),
        for (final line in ticket.productionLines)
          for (final step in line.steps)
            Padding(
              padding: const EdgeInsets.only(left: 8, bottom: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${line.name} · ${step.station} · ${step.label}',
                    ),
                  ),
                  if (step.completed)
                    const Icon(Icons.check_circle_outline, size: 18)
                  else
                    TextButton(
                      onPressed:
                          enabled &&
                              !ticket.controlChecked &&
                              onCompleteStep != null &&
                              line.steps.indexWhere(
                                    (item) => !item.completed,
                                  ) ==
                                  step.index
                          ? () => onCompleteStep!(line.index, step.index)
                          : null,
                      child: const Text('Terminer l’étape'),
                    ),
                ],
              ),
            ),
        Text(
          ticket.controlChecked
              ? 'Contrôle final enregistré'
              : ticket.allLinesCompleted
              ? 'Articles terminés ; contrôle final requis.'
              : 'Des articles restent à préparer.',
        ),
      ],
    ],
  );
}
