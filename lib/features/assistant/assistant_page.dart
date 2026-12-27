import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../ui/page_frame.dart';
import 'assistant_answers.dart';

/// Assistant à questions prêtes : chaque clic relit le tableau de bord du
/// serveur ; en cas d'échec, aucun chiffre n'est affiché.
class AssistantPage extends StatefulWidget {
  const AssistantPage({
    required this.load,
    required this.onOpen,
    required this.canOpen,
    super.key,
  });
  final Future<AdminDashboardSnapshot> Function() load;
  final void Function(int page) onOpen;
  final bool Function(int page) canOpen;

  @override
  State<AssistantPage> createState() => _AssistantPageState();
}

class _AssistantPageState extends State<AssistantPage> {
  AssistantQuestion? asked;
  List<String>? lines;
  bool busy = false;

  Future<void> _ask(AssistantQuestion question) async {
    setState(() {
      asked = question;
      lines = null;
      busy = true;
    });
    List<String>? answer;
    try {
      answer = question.answer(await widget.load());
    } catch (_) {
      answer = null;
    }
    if (!mounted) return;
    setState(() {
      lines = answer;
      busy = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final question = asked;
    return PageFrame(
      title: 'Assistant',
      subtitle: 'Posez une question sur l’activité en cours.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final q in assistantQuestions)
                OutlinedButton(
                  // Une seule lecture à la fois : la réponse affichée est
                  // toujours celle de la question en titre.
                  onPressed: busy ? null : () => _ask(q),
                  child: Text(q.title),
                ),
            ],
          ),
          if (question != null) ...[
            const SizedBox(height: 20),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Réponse — ${question.title}',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 10),
                    if (busy)
                      const LinearProgressIndicator()
                    else if (lines == null)
                      Text(
                        'Réponse indisponible. Réessayez.',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      )
                    else ...[
                      for (final line in lines!)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: SelectableText(line),
                        ),
                      if (widget.canOpen(question.page))
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: FilledButton.tonal(
                            onPressed: () => widget.onOpen(question.page),
                            child: Text(question.pageLabel),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
