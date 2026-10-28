import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../core/operations_api.dart';
import 'operation_actions.dart';

class OperationDialog extends StatefulWidget {
  const OperationDialog({
    super.key,
    required this.api,
    required this.action,
    required this.record,
  });
  final AdminApiClient api;
  final OperationAction action;
  final Map<String, dynamic> record;
  @override
  State<OperationDialog> createState() => _OperationDialogState();
}

class _OperationDialogState extends State<OperationDialog> {
  final form = GlobalKey<FormState>();
  final inputs = <String, TextEditingController>{};
  final values = <String, dynamic>{};
  final choices = <String, List<Map<String, dynamic>>>{};
  bool busy = false, loading = true, uncertain = false;
  String? error;
  late final int revision;
  late final int sessionRevision;
  late final String key;
  @override
  void initState() {
    super.initState();
    revision = widget.api.kitchenScope.revision;
    sessionRevision = widget.api.sessionVersion.value;
    key = widget.api.newMutationKey();
    for (final field in widget.action.fields) {
      final initial =
          widget.record[field.key] ?? widget.action.defaults[field.key];
      if (field.type == 'bool') {
        values[field.key] = initial is bool ? initial : true;
      } else if (field.reference != null || field.choices != null) {
        values[field.key] = field.choices != null && !field.choices!.contains(initial)
            ? null
            : initial;
      } else {
        inputs[field.key] = TextEditingController(
          text: initial == null ? '' : '$initial',
        );
      }
    }
    unawaited(loadChoices());
  }

  bool get current =>
      mounted &&
      widget.api.kitchenScope.revision == revision &&
      widget.api.sessionVersion.value == sessionRevision;
  Future<void> loadChoices() async {
    try {
      for (final field in widget.action.fields.where(
        (f) => f.reference != null,
      )) {
        final rows = <Map<String, dynamic>>[];
        for (var page = 1; page <= 10000; page++) {
          final result = await widget.api.fetchResource(
            field.reference!,
            page: page,
          );
          if (!current) return;
          rows.addAll(result.items);
          if (!result.hasMore) break;
          if (page == 10000) throw const FormatException();
        }
        choices[field.key] = rows;
      }
    } catch (exception) {
      if (mounted) {
        error = exception is AdminApiException
            ? exception.message
            : 'Choix indisponibles.';
      }
    }
    if (mounted) setState(() => loading = false);
  }

  @override
  void dispose() {
    for (final c in inputs.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> submit() async {
    if (busy ||
        loading ||
        uncertain ||
        !current ||
        !form.currentState!.validate()) {
      return;
    }
    final body = <String, dynamic>{...widget.action.defaults};
    for (final field in widget.action.fields) {
      final value = inputs[field.key]?.text.trim() ?? values[field.key];
      if (field.optional && (value == null || value == '')) continue;
      body[field.key] = field.type == 'int'
          ? int.parse('$value')
          : field.type == 'date'
          ? DateTime.parse('$value').toUtc().toIso8601String()
          : value;
    }
    if (body['role'] == 'STAFF' && body['kitchenId'] == null) {
      setState(() => error = 'Sélectionne la cuisine du membre STAFF.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final operation = widget.action.operation;
      if (operation != null) {
        await widget.api.mutations.run(
          operation,
          '${widget.record['id'] ?? widget.record['userId']}',
          body,
        );
      } else {
        await widget.api.request(
          widget.action.method,
          widget.action.path,
          body: body,
          authenticated: true,
          idempotencyKey: key,
        );
      }
      if (mounted && current) Navigator.pop(context, true);
    } catch (exception) {
      if (current) {
        setState(() {
          uncertain =
              exception is AdminApiException &&
              (exception.statusCode == 0 || exception.statusCode >= 500);
          error = uncertain
              ? 'Résultat incertain. Ferme puis consulte les données ou le registre de reprise avant toute nouvelle action.'
              : exception is AdminApiException
              ? exception.message
              : 'Action impossible.';
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      title: Text(widget.action.title),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (loading) const LinearProgressIndicator(),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(error!),
                  ),
                for (final field in widget.action.fields)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: field.type == 'bool'
                        ? SwitchListTile(
                            title: Text(field.label),
                            value: values[field.key] == true,
                            onChanged: busy || uncertain
                                ? null
                                : (v) => setState(() => values[field.key] = v),
                          )
                        : field.reference != null || field.choices != null
                        ? DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue:
                                (field.choices ??
                                        (choices[field.key] ?? [])
                                            .map(
                                              (r) =>
                                                  '${r['id'] ?? r['userId']}',
                                            )
                                            .toList())
                                    .contains(values[field.key])
                                ? values[field.key] as String?
                                : null,
                            decoration: InputDecoration(labelText: field.label),
                            items: [
                              if (field.optional)
                                const DropdownMenuItem(
                                  value: '',
                                  child: Text('Aucune'),
                                ),
                              if (field.choices != null)
                                ...field.choices!.map(
                                  (v) => DropdownMenuItem(
                                    value: v,
                                    child: Text(v),
                                  ),
                                )
                              else
                                ...(choices[field.key] ?? []).map(
                                  (r) => DropdownMenuItem(
                                    value: '${r['id'] ?? r['userId']}',
                                    child: Text(
                                      '${r['name'] ?? r['fullName'] ?? r['displayName'] ?? r['id']}',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                            ],
                            onChanged: busy || loading || uncertain
                                ? null
                                : (v) => values[field.key] = v,
                            validator: (v) =>
                                !field.optional && (v == null || v.isEmpty)
                                ? 'Choix obligatoire.'
                                : null,
                          )
                        : TextFormField(
                            controller: inputs[field.key],
                            enabled: !busy && !uncertain,
                            obscureText: field.type == 'password',
                            maxLines: field.type == 'multiline' ? 4 : 1,
                            decoration: InputDecoration(labelText: field.label),
                            keyboardType: field.type == 'int'
                                ? TextInputType.number
                                : TextInputType.text,
                            validator: (v) {
                              final text = v?.trim() ?? '';
                              if (field.optional && text.isEmpty) return null;
                              if (text.isEmpty) return 'Champ obligatoire.';
                              if (field.type == 'int' &&
                                  (int.tryParse(text) == null ||
                                      int.parse(text) < 0 ||
                                      int.parse(text) > 100000000)) {
                                return 'Entier entre 0 et 100 000 000 requis.';
                              }
                              if (field.type == 'date' &&
                                  DateTime.tryParse(text) == null) {
                                return 'Date ISO 8601 invalide.';
                              }
                              if (field.key == 'reason' &&
                                  (text.length < 3 || text.length > 500)) {
                                return 'Entre 3 et 500 caractères.';
                              }
                              if (field.type == 'password' &&
                                  (text.length < 12 || text.length > 128)) {
                                return 'Entre 12 et 128 caractères.';
                              }
                              return null;
                            },
                          ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context, false),
          child: const Text('Fermer'),
        ),
        FilledButton(
          onPressed:
              busy ||
                  loading ||
                  uncertain ||
                  error != null &&
                      choices.isEmpty &&
                      widget.action.fields.any((f) => f.reference != null)
              ? null
              : submit,
          child: Text(busy ? 'Enregistrement…' : 'Confirmer'),
        ),
      ],
    ),
  );
}
