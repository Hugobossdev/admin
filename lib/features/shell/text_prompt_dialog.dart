import 'package:flutter/material.dart';

/// Demande un texte et le renvoie à la fermeture. La fenêtre possède son contrôleur :
/// il reste valide pendant l'animation de fermeture.
class TextPromptDialog extends StatefulWidget {
  const TextPromptDialog({
    super.key,
    required this.title,
    required this.label,
    required this.action,
    this.detail,
    this.cancel = 'Annuler',
    this.minLength = 3,
    this.multiline = true,
  });
  final String title, label, action, cancel;
  final String? detail;
  final int minLength;
  final bool multiline;

  @override
  State<TextPromptDialog> createState() => _TextPromptDialogState();
}

class _TextPromptDialogState extends State<TextPromptDialog> {
  final input = TextEditingController();
  String? error;

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  void submit() {
    final value = input.text.trim();
    if (value.length < widget.minLength) {
      setState(() => error = '${widget.minLength} caractères minimum.');
      return;
    }
    Navigator.pop(context, value);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.detail != null) ...[
          Text(widget.detail!),
          const SizedBox(height: 12),
        ],
        TextField(
          controller: input,
          autofocus: true,
          minLines: 1,
          maxLines: widget.multiline ? 3 : 1,
          decoration: InputDecoration(
            labelText: widget.label,
            errorText: error,
          ),
          onSubmitted: widget.multiline ? null : (_) => submit(),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(widget.cancel),
      ),
      FilledButton(onPressed: submit, child: Text(widget.action)),
    ],
  );
}
