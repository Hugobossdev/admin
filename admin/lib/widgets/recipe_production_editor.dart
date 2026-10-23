import 'package:flutter/material.dart';

class _StepDraft {
  _StepDraft(Map<String, dynamic> step)
    : station = TextEditingController(
        text: step['station'] as String? ?? 'PREPARATION',
      ),
      label = TextEditingController(
        text: step['label'] as String? ?? 'Préparer',
      );
  final TextEditingController station;
  final TextEditingController label;
  bool get valid =>
      RegExp(r'^[A-Z][A-Z0-9_]{0,31}$').hasMatch(station.text.trim()) &&
      label.text.trim().isNotEmpty &&
      label.text.trim().length <= 120;
  Map<String, dynamic> get value => {
    'station': station.text.trim(),
    'label': label.text.trim(),
  };
  void dispose() {
    station.dispose();
    label.dispose();
  }
}

class RecipeProductionEditor extends StatefulWidget {
  const RecipeProductionEditor({
    super.key,
    required this.initialSteps,
    required this.onChanged,
  });
  final List<Map<String, dynamic>> initialSteps;
  final ValueChanged<List<Map<String, dynamic>>?> onChanged;
  @override
  State<RecipeProductionEditor> createState() => _RecipeProductionEditorState();
}

class _RecipeProductionEditorState extends State<RecipeProductionEditor> {
  late final List<_StepDraft> steps;
  @override
  void initState() {
    super.initState();
    steps = widget.initialSteps.map(_StepDraft.new).toList();
    _emit();
  }

  void _emit() => widget.onChanged(
    steps.every((step) => step.valid)
        ? steps.map((step) => step.value).toList()
        : null,
  );
  void _change(VoidCallback change) {
    setState(change);
    _emit();
  }

  @override
  void dispose() {
    for (final step in steps) {
      step.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 16),
      const Text(
        'Postes et étapes KDS',
        style: TextStyle(fontWeight: FontWeight.w800),
      ),
      const Text(
        'Les étapes se suivent dans cet ordre pour chaque article. Les autres articles peuvent avancer en parallèle.',
      ),
      if (steps.isEmpty)
        const Text('Sans étape personnalisée : Préparation → Préparer.'),
      for (var index = 0; index < steps.length; index++)
        Padding(
          key: ObjectKey(steps[index]),
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(child: Text('Étape ${index + 1}')),
                  IconButton(
                    tooltip: 'Monter l’étape',
                    onPressed: index == 0
                        ? null
                        : () => _change(() {
                            final step = steps.removeAt(index);
                            steps.insert(index - 1, step);
                          }),
                    icon: const Icon(Icons.arrow_upward, size: 18),
                  ),
                  IconButton(
                    tooltip: 'Descendre l’étape',
                    onPressed: index == steps.length - 1
                        ? null
                        : () => _change(() {
                            final step = steps.removeAt(index);
                            steps.insert(index + 1, step);
                          }),
                    icon: const Icon(Icons.arrow_downward, size: 18),
                  ),
                  IconButton(
                    tooltip: 'Retirer l’étape',
                    onPressed: () => _change(() {
                      steps.removeAt(index).dispose();
                    }),
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                ],
              ),
              TextField(
                controller: steps[index].station,
                maxLength: 32,
                decoration: InputDecoration(
                  labelText: 'Code du poste',
                  helperText: 'Majuscules sans espace, par exemple CUISSON',
                  errorText:
                      RegExp(r'^[A-Z][A-Z0-9_]{0,31}$')
                          .hasMatch(steps[index].station.text.trim())
                      ? null
                      : 'Code de poste invalide',
                ),
                onChanged: (_) => _change(() {}),
              ),
              TextField(
                controller: steps[index].label,
                maxLength: 120,
                decoration: InputDecoration(
                  labelText: 'Action à réaliser',
                  errorText: steps[index].label.text.trim().isEmpty
                      ? 'Action requise'
                      : null,
                ),
                onChanged: (_) => _change(() {}),
              ),
            ],
          ),
        ),
      OutlinedButton.icon(
        onPressed: steps.length >= 12
            ? null
            : () => _change(() => steps.add(_StepDraft({}))),
        icon: const Icon(Icons.add, size: 18),
        label: const Text('Ajouter une étape de production'),
      ),
    ],
  );
}
