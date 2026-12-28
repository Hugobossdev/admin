import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../ui/admin_tokens.dart';

/// Modifie le titre et le texte d'une notification à texte fixe. Se ferme
/// avec `true` quand le serveur a enregistré le changement.
class TemplateEditorDialog extends StatefulWidget {
  const TemplateEditorDialog({
    required this.api,
    required this.template,
    super.key,
  });
  final AdminApiClient api;
  final Map<String, dynamic> template;

  @override
  State<TemplateEditorDialog> createState() => _TemplateEditorDialogState();
}

class _TemplateEditorDialogState extends State<TemplateEditorDialog> {
  late final _title = TextEditingController(
    text: '${widget.template['title']}',
  );
  late final _body = TextEditingController(text: '${widget.template['body']}');
  bool _busy = false;
  String? _error;

  String get _path =>
      '/admin/express/notification-templates/${widget.template['event']}';
  bool get _valid =>
      _title.text.trim().isNotEmpty && _body.text.trim().isNotEmpty;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _send(String path, Object? body) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api.post(path, body: body, authenticated: true);
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error is AdminApiException
            ? error.message
            : 'Enregistrement impossible. Réessaie.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final template = widget.template;
    return AlertDialog(
      scrollable: true,
      title: const Text('Modifier la notification'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _title,
              maxLength: 60,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Titre'),
            ),
            TextField(
              controller: _body,
              maxLength: 180,
              maxLines: 3,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Texte'),
            ),
            if (template['modified'] == true)
              Text(
                'Texte d’origine : ${template['defaultTitle']} — ${template['defaultBody']}',
                style: const TextStyle(color: AdminColors.muted, fontSize: 12),
              ),
            const Text(
              'S’applique aux prochaines notifications, pas à celles déjà envoyées.',
              style: TextStyle(color: AdminColors.muted, fontSize: 12),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    _error!,
                    style: const TextStyle(color: AdminColors.errorText),
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        if (template['modified'] == true)
          TextButton(
            onPressed: _busy ? null : () => _send('$_path/reset', null),
            child: const Text('Rétablir le texte d’origine'),
          ),
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: _busy || !_valid
              ? null
              : () => _send(_path, {
                  'title': _title.text.trim(),
                  'body': _body.text.trim(),
                }),
          child: const Text('Enregistrer'),
        ),
      ],
    );
  }
}
