import 'package:flutter/material.dart';

import '../core/admin_api.dart';

class KdsStationFilter extends StatefulWidget {
  const KdsStationFilter({super.key, required this.onApply});
  final ValueChanged<String> onApply;
  @override
  State<KdsStationFilter> createState() => _KdsStationFilterState();
}

class _KdsStationFilterState extends State<KdsStationFilter> {
  final field = TextEditingController();
  String? error;
  @override
  void dispose() {
    field.dispose();
    super.dispose();
  }

  void apply() {
    final value = field.text.trim().toUpperCase();
    if (value.isNotEmpty &&
        !RegExp(r'^[A-Z][A-Z0-9_]{0,31}$').hasMatch(value)) {
      setState(() => error = 'Code de poste invalide (32 caractères maximum).');
      return;
    }
    setState(() => error = null);
    widget.onApply(value);
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      TextField(
        controller: field,
        onSubmitted: (_) => apply(),
        decoration: InputDecoration(
          labelText: 'Poste de recette (ex. CUISSON)',
          errorText: error,
          helperText: 'Les tickets sans checklist sont visibles dans la vue d’ensemble.',
        ),
      ),
      Wrap(
        spacing: 8,
        children: [
          OutlinedButton(
            onPressed: apply,
            child: const Text('Filtrer le poste'),
          ),
          TextButton(
            onPressed: () {
              field.clear();
              setState(() => error = null);
              widget.onApply('');
            },
            child: const Text('Vue d’ensemble'),
          ),
        ],
      ),
    ],
  );
}

class KdsStationTasks extends StatelessWidget {
  const KdsStationTasks({
    super.key,
    required this.tasks,
    required this.enabled,
    required this.onComplete,
  });
  final List<AdminStationTask> tasks;
  final bool enabled;
  final ValueChanged<AdminStationTask> onComplete;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final task in tasks)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${task.quantity} × ${task.name} · ${task.label}'),
              Text(
                task.state == 'COMPLETED'
                    ? 'Terminée'
                    : task.state == 'AVAILABLE'
                    ? 'Disponible'
                    : task.blockedReason == 'PREVIOUS_STEP'
                    ? 'Bloquée : étape précédente requise'
                    : 'Bloquée : commande non préparable',
              ),
              if (task.state == 'AVAILABLE')
                OutlinedButton(
                  onPressed: enabled ? () => onComplete(task) : null,
                  child: const Text('Terminer cette tâche'),
                ),
            ],
          ),
        ),
      const Text('Contrôle final et passage à prête dans la vue d’ensemble.'),
    ],
  );
}
