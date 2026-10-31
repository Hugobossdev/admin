import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../core/operations_api.dart';
import 'operation_actions.dart';
import '../dispatch/dispatch_labels.dart';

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
  final choicePages = <String, int>{};
  final choiceMore = <String, bool>{};
  bool busy = false, loading = true, uncertain = false;
  String? error;
  late final int revision;
  late final int sessionRevision;
  late final String key;
  AdminCatalogWrite? get pending => widget.action.recoverable
      ? widget.api.pendingCatalogWrite(widget.action.path)
      : null;
  @override
  void initState() {
    super.initState();
    revision = widget.api.kitchenScope.revision;
    sessionRevision = widget.api.sessionVersion.value;
    key = widget.api.newMutationKey();
    uncertain = pending != null;
    for (final field in widget.action.fields) {
      final initial =
          pending?.body[field.key] ??
          widget.record[field.key] ??
          widget.action.defaults[field.key];
      if (field.type == 'bool') {
        values[field.key] = initial is bool ? initial : true;
      } else if (field.reference != null || field.choices != null) {
        values[field.key] =
            field.reference?.path.endsWith('/candidates') == true
            ? null
            : field.choices != null && !field.choices!.contains(initial)
            ? null
            : initial;
      } else {
        inputs[field.key] = TextEditingController(
          text: initial == null ? '' : '$initial',
        );
      }
    }
    widget.api.kitchenScope.addListener(contextChanged);
    widget.api.sessionVersion.addListener(contextChanged);
    unawaited(loadChoices());
  }

  void contextChanged() {
    if (mounted) setState(() {});
  }

  bool get current =>
      mounted &&
      widget.api.kitchenScope.revision == revision &&
      widget.api.sessionVersion.value == sessionRevision &&
      widget.api.allows(widget.action.permission);
  Future<void> loadChoices() async {
    try {
      for (final field in widget.action.fields.where(
        (f) => f.reference != null,
      )) {
        if (field.reference!.path.endsWith('/candidates')) {
          final result = await widget.api.fetchResource(
            field.reference!,
            page: choicePages[field.key] ?? 1,
          );
          if (!current) return;
          choices[field.key] = result.items;
          choiceMore[field.key] = result.hasMore;
          continue;
        }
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

  void choicePage(OperationInput field, int delta) {
    setState(() {
      choicePages[field.key] = (choicePages[field.key] ?? 1) + delta;
      values[field.key] = null;
      loading = true;
      error = null;
    });
    unawaited(loadChoices());
  }

  @override
  void dispose() {
    widget.api.kitchenScope.removeListener(contextChanged);
    widget.api.sessionVersion.removeListener(contextChanged);
    for (final c in inputs.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> submit({bool resume = false}) async {
    if (busy ||
        loading ||
        (!resume && uncertain) ||
        !current ||
        (!resume && !form.currentState!.validate())) {
      return;
    }
    final body = <String, dynamic>{...widget.action.defaults};
    for (final field in resume ? <OperationInput>[] : widget.action.fields) {
      final value = inputs[field.key]?.text.trim() ?? values[field.key];
      if (field.optional && (value == null || value == '')) {
        if (field.key == 'email' &&
            widget.action.path.startsWith('/admin/suppliers')) {
          body['email'] = null;
        }
        continue;
      }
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
      } else if (widget.action.recoverable) {
        await widget.api.saveRecoverable(
          widget.action.method,
          widget.action.path,
          resume ? pending!.body : body,
          resume: resume,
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
              pending != null ||
              exception is AdminApiException &&
                  (exception.statusCode == 0 || exception.statusCode >= 500);
          error = uncertain && pending != null
              ? 'Résultat incertain. Vérifie l’envoi initial avec le bouton ci-dessous. Les valeurs envoyées sont conservées.'
              : uncertain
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
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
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
                            onChanged: busy || uncertain || !current
                                ? null
                                : (v) => setState(() => values[field.key] = v),
                          )
                        : field.reference != null || field.choices != null
                        ? Column(
                            children: [
                              DropdownButtonFormField<String>(
                                key: ValueKey(
                                  '${field.key}:${choicePages[field.key] ?? 1}',
                                ),
                                isExpanded: true,
                                itemHeight: null,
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
                                decoration: InputDecoration(
                                  labelText: field.label,
                                  filled: true,
                                  fillColor: const Color(0xFFF7F8FA),
                                  border: const OutlineInputBorder(),
                                ),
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
                                        child: Text(field.choiceLabels[v] ?? v),
                                      ),
                                    )
                                  else
                                    ...(choices[field.key] ?? []).map(
                                      (r) => DropdownMenuItem(
                                        value: '${r['id'] ?? r['userId']}',
                                        enabled:
                                            r['eligible'] != false &&
                                            !(widget.action.operation ==
                                                    'dispatch.offer' &&
                                                r['pendingOffer'] == true),
                                        child: Text(
                                          '${r['name'] ?? r['fullName'] ?? r['displayName'] ?? r['id']}${candidateReason(r, offer: widget.action.operation == 'dispatch.offer')}',
                                          overflow: TextOverflow.ellipsis,
                                          maxLines: 3,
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
                              ),
                              if (choiceMore[field.key] == true ||
                                  (choicePages[field.key] ?? 1) > 1)
                                Wrap(
                                  spacing: 8,
                                  children: [
                                    TextButton(
                                      onPressed:
                                          busy ||
                                              loading ||
                                              (choicePages[field.key] ?? 1) <= 1
                                          ? null
                                          : () => choicePage(field, -1),
                                      child: const Text('Précédent'),
                                    ),
                                    Text('Page ${choicePages[field.key] ?? 1}'),
                                    TextButton(
                                      onPressed:
                                          busy ||
                                              loading ||
                                              choiceMore[field.key] != true
                                          ? null
                                          : () => choicePage(field, 1),
                                      child: const Text('Suivant'),
                                    ),
                                  ],
                                ),
                              if (choices[field.key]?.isEmpty == true)
                                const Text('Aucun livreur dans cette page.'),
                            ],
                          )
                        : TextFormField(
                            controller: inputs[field.key],
                            enabled: !busy && !uncertain && current,
                            obscureText: field.type == 'password',
                            maxLines: field.type == 'multiline' ? 4 : 1,
                            decoration: InputDecoration(
                              labelText: field.label,
                              floatingLabelBehavior:
                                  FloatingLabelBehavior.always,
                              errorMaxLines: 3,
                            ),
                            keyboardType: field.type == 'int'
                                ? TextInputType.number
                                : TextInputType.text,
                            validator: (v) {
                              final text = v?.trim() ?? '';
                              if (field.optional && text.isEmpty) return null;
                              if (text.isEmpty) return 'Champ obligatoire.';
                              if (field.type == 'int' &&
                                  (int.tryParse(text) == null ||
                                      int.parse(text) < field.minimum ||
                                      int.parse(text) > field.maximum)) {
                                return 'Entier entre ${field.minimum} et ${field.maximum} requis.';
                              }
                              if (field.key == 'expiresInSeconds' &&
                                  (int.parse(text) < 15 ||
                                      int.parse(text) > 300)) {
                                return 'Entre 15 et 300 secondes.';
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
        if (pending != null)
          FilledButton(
            onPressed: busy || !current ? null : () => submit(resume: true),
            child: const Text('Vérifier l’envoi initial'),
          )
        else
          FilledButton(
            onPressed:
                busy ||
                    loading ||
                    uncertain ||
                    error != null &&
                        choices.isEmpty &&
                        widget.action.fields.any((f) => f.reference != null)
                ? null
                : () => submit(),
            child: Text(busy ? 'Enregistrement…' : 'Confirmer'),
          ),
      ],
    ),
  );
}
