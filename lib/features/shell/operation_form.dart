import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../core/operations_api.dart';
import 'operation_actions.dart';
import '../dispatch/dispatch_labels.dart';
import '../../ui/admin_tokens.dart';

/// French operator input, always interpreted in the explicitly displayed UTC zone.
DateTime? parseFrenchOperationDate(String value) {
  final match = RegExp(r'^(\d{2})/(\d{2})/(\d{4}) (\d{2}):(\d{2})$')
      .firstMatch(value.trim());
  if (match == null) return null;
  final day = int.parse(match[1]!),
      month = int.parse(match[2]!),
      year = int.parse(match[3]!),
      hour = int.parse(match[4]!),
      minute = int.parse(match[5]!);
  final date = DateTime.utc(year, month, day, hour, minute);
  return date.year == year &&
          date.month == month &&
          date.day == day &&
          date.hour == hour &&
          date.minute == minute
      ? date
      : null;
}

String frenchOperationDate(dynamic value) {
  final date = DateTime.tryParse('$value')?.toUtc();
  if (date == null) return '';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(date.day)}/${two(date.month)}/${date.year.toString().padLeft(4, '0')} ${two(date.hour)}:${two(date.minute)}';
}

// Dart normalizes dates such as 31 November. Reject those before serialization.
bool validOperationDate(String value) {
  final match = RegExp(
    r'^(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}):(\d{2})(?::(\d{2})(?:\.\d+)?)?(?:Z|[+-](\d{2}):?(\d{2}))?)?$',
  ).firstMatch(value);
  if (match == null || DateTime.tryParse(value) == null) return false;
  final year = int.parse(match[1]!),
      month = int.parse(match[2]!),
      day = int.parse(match[3]!);
  final calendar = DateTime.utc(year, month, day);
  if (calendar.year != year || calendar.month != month || calendar.day != day) {
    return false;
  }
  for (final component in {4: 23, 5: 59, 6: 59, 7: 23, 8: 59}.entries) {
    if (match[component.key] != null &&
        int.parse(match[component.key]!) > component.value) {
      return false;
    }
  }
  return true;
}

/// Un coupon reste valable toute la journée de sa date de fin.
String operationDateIso(String key, String value) {
  final date = DateTime.parse(value);
  return (key == 'expiresAt' && value.length == 10
          ? DateTime(date.year, date.month, date.day, 23, 59, 59, 999)
          : date)
      .toUtc()
      .toIso8601String();
}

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
  bool get marketingForm =>
      widget.action.path.startsWith('/admin/campaigns') ||
      widget.action.path.startsWith('/admin/coupons') ||
      widget.action.path.startsWith('/admin/subscription');
  bool get cakeForm => widget.action.path.startsWith('/admin/cake-quotes/');
  bool get stockForm =>
      RegExp(r'/(stock-counts|stock-adjustments|counts|losses|adjustments)$')
          .hasMatch(widget.action.path);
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
      } else if (field.type == 'multi') {
        values[field.key] = [
          if (initial is List)
            for (final v in initial) '$v',
        ];
      } else if (field.reference != null || field.choices != null) {
        values[field.key] =
            field.reference?.path.endsWith('/candidates') == true
            ? null
            : field.choices == null
            ? initial
            : field.choices!.contains('$initial')
            ? '$initial'
            : null;
      } else {
        inputs[field.key] = TextEditingController(
          text: initial == null
              ? ''
              : field.type == 'csv' && initial is List
              ? initial.join(', ')
              : field.type == 'date-fr'
              ? frenchOperationDate(initial)
              : '$initial',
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

  /// Remplit un champ `date` : AAAA-MM-JJ, ou instant UTC pour une planification horaire.
  Future<void> _pickDate(OperationInput field) async {
    final controller = inputs[field.key]!;
    final now = DateTime.now();
    final current = DateTime.tryParse(controller.text.trim())?.toLocal() ?? now;
    final day = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 5),
    );
    if (day == null || !mounted) return;
    if (field.key != 'scheduledAt') {
      String two(int n) => n.toString().padLeft(2, '0');
      controller.text = '${day.year}-${two(day.month)}-${two(day.day)}';
      return;
    }
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );
    if (time == null || !mounted) return;
    controller.text = DateTime(
      day.year,
      day.month,
      day.day,
      time.hour,
      time.minute,
    ).toUtc().toIso8601String();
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
        // Plaque vidée volontairement (vélo) : envoyée vide pour que l'avant/après soit exact.
        if (field.key == 'vehiclePlate' &&
            widget.action.path.startsWith('/admin/drivers/')) {
          body['vehiclePlate'] = '';
        }
        if (field.key == 'email' &&
            widget.action.path.startsWith('/admin/suppliers')) {
          body['email'] = null;
        }
        // Pourcentage ou plafond vidé : envoyé à 0, sinon le serveur garderait l'ancienne valeur.
        if (field.type == 'int' &&
            widget.action.path.startsWith('/admin/coupons')) {
          body[field.key] = 0;
        }
        continue;
      }
      body[field.key] = field.type == 'csv'
          ? '$value'
                .split(',')
                .map((s) => s.trim())
                .where((s) => s.isNotEmpty)
                .toList()
          : field.type == 'int'
          ? int.parse('$value')
          : field.key == 'deliveryDays'
          ? ((value as List).map((v) => int.parse('$v')).toList()..sort())
          : field.type == 'date'
          ? operationDateIso(field.key, '$value')
          : field.type == 'date-fr'
          ? parseFrenchOperationDate('$value')!.toIso8601String()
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

  /// Plusieurs choix parmi une liste fixe ou lue sur le serveur.
  Widget _multi(OperationInput field) {
    final selected = values[field.key] as List<String>;
    final options =
        field.choices ??
        [for (final r in choices[field.key] ?? []) '${r['id']}'];
    final names = {
      ...field.choiceLabels,
      for (final r in choices[field.key] ?? []) '${r['id']}': '${r['name']}',
    };
    return InputDecorator(
      decoration: InputDecoration(
        labelText: field.label,
        helperText: field.helperText,
        helperMaxLines: 5,
        floatingLabelBehavior: FloatingLabelBehavior.always,
        filled: true,
        fillColor: AdminColors.canvas,
        border: const OutlineInputBorder(),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final option in options)
            FilterChip(
              label: Text(names[option] ?? option),
              selected: selected.contains(option),
              onSelected: busy || uncertain || !current
                  ? null
                  : (on) => setState(
                      () => values[field.key] = on
                          ? [...selected, option]
                          : selected.where((v) => v != option).toList(),
                    ),
            ),
          if (!loading && options.isEmpty)
            const Text('Aucun choix disponible.'),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(widget.action.title),
      content: !current
          ? const Text(
              'Le contexte a changé. Fermez puis rouvrez ce formulaire.',
            )
          : SizedBox(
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
                                      : (v) => setState(
                                          () => values[field.key] = v,
                                        ),
                                )
                              : field.type == 'multi'
                              ? _multi(field)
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
                                        helperText: field.helperText,
                                        helperMaxLines: 5,
                                        filled: true,
                                        fillColor: AdminColors.canvas,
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
                                              child: Text(
                                                field.choiceLabels[v] ?? v,
                                              ),
                                            ),
                                          )
                                        else
                                          ...(choices[field.key] ?? []).map(
                                            (r) => DropdownMenuItem(
                                              value:
                                                  '${r['id'] ?? r['userId']}',
                                              enabled:
                                                  r['eligible'] != false &&
                                                  !(field.key == 'couponId' &&
                                                      r['ownerId'] != null) &&
                                                  !(widget.action.operation ==
                                                          'dispatch.offer' &&
                                                      r['pendingOffer'] ==
                                                          true),
                                              child: Text(
                                                '${r['name'] ?? r['code'] ?? r['fullName'] ?? r['displayName'] ?? r['id']}${candidateReason(r, offer: widget.action.operation == 'dispatch.offer')}',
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
                                          !field.optional &&
                                              (v == null || v.isEmpty)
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
                                                    (choicePages[field.key] ??
                                                            1) <=
                                                        1
                                                ? null
                                                : () => choicePage(field, -1),
                                            child: const Text('Précédent'),
                                          ),
                                          Text(
                                            'Page ${choicePages[field.key] ?? 1}',
                                          ),
                                          TextButton(
                                            onPressed:
                                                busy ||
                                                    loading ||
                                                    choiceMore[field.key] !=
                                                        true
                                                ? null
                                                : () => choicePage(field, 1),
                                            child: const Text('Suivant'),
                                          ),
                                        ],
                                      ),
                                    if (choices[field.key]?.isEmpty == true)
                                      Text(
                                        field.key == 'couponId'
                                            ? 'Aucun coupon disponible. Vous pouvez continuer sans coupon.'
                                            : field.reference?.path ==
                                                  '/admin/drivers'
                                            ? 'Aucun livreur dans cette page.'
                                            : 'Aucun élément disponible dans cette page.',
                                      ),
                                  ],
                                )
                              : TextFormField(
                                  controller: inputs[field.key],
                                  enabled: !busy && !uncertain && current,
                                  obscureText: field.type == 'password',
                                  maxLines: field.type == 'multiline' ? 4 : 1,
                                  decoration: InputDecoration(
                                    labelText: field.label,
                                    helperText: field.helperText,
                                    helperMaxLines: 5,
                                    hintText: field.type == 'date-fr'
                                        ? 'JJ/MM/AAAA HH:mm'
                                        : null,
                                    filled:
                                        marketingForm || cakeForm || stockForm
                                        ? true
                                        : null,
                                    fillColor:
                                        marketingForm || cakeForm || stockForm
                                        ? AdminColors.canvas
                                        : null,
                                    border:
                                        marketingForm || cakeForm || stockForm
                                        ? const OutlineInputBorder()
                                        : null,
                                    enabledBorder: cakeForm || stockForm
                                        ? const OutlineInputBorder(
                                            borderSide: BorderSide(
                                              color: AdminColors.muted,
                                            ),
                                          )
                                        : null,
                                    focusedBorder: cakeForm || stockForm
                                        ? const OutlineInputBorder(
                                            borderSide: BorderSide(
                                              color: AdminColors.action,
                                              width: 2,
                                            ),
                                          )
                                        : null,
                                    floatingLabelBehavior:
                                        FloatingLabelBehavior.always,
                                    errorMaxLines: 3,
                                    suffixIcon: field.type == 'date'
                                        ? IconButton(
                                            tooltip: 'Choisir une date',
                                            icon: const Icon(
                                              Icons.calendar_month_outlined,
                                            ),
                                            onPressed:
                                                busy || uncertain || !current
                                                ? null
                                                : () => _pickDate(field),
                                          )
                                        : null,
                                  ),
                                  keyboardType: field.type == 'int'
                                      ? TextInputType.number
                                      : TextInputType.text,
                                  validator: (v) {
                                    final text = v?.trim() ?? '';
                                    if (field.type == 'csv') {
                                      final items = text
                                          .split(',')
                                          .map((s) => s.trim())
                                          .where((s) => s.isNotEmpty)
                                          .toList();
                                      return items.length > 50 ||
                                              items.toSet().length !=
                                                  items.length ||
                                              items.any((s) => s.length > 80)
                                          ? '50 valeurs maximum, distinctes, de 80 caractères maximum.'
                                          : null;
                                    }
                                    if (field.optional && text.isEmpty) {
                                      return null;
                                    }
                                    if (text.isEmpty) {
                                      return 'Champ obligatoire.';
                                    }
                                    if (field.key == 'scheduledAt' &&
                                        !RegExp(r'(Z|[+-]\d{2}:\d{2})$')
                                            .hasMatch(text)) {
                                      return 'Ajoutez le fuseau, par exemple 2026-11-15T10:00:00Z.';
                                    }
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
                                        !validOperationDate(text)) {
                                      return 'Date invalide (AAAA-MM-JJ).';
                                    }
                                    if (field.type == 'date-fr' &&
                                        parseFrenchOperationDate(text) ==
                                            null) {
                                      return 'Date et heure valides requises : JJ/MM/AAAA HH:mm (UTC).';
                                    }
                                    if (field.key == 'reason' &&
                                        (text.length < 3 ||
                                            text.length > 500)) {
                                      return 'Entre 3 et 500 caractères.';
                                    }
                                    if (field.type == 'password' &&
                                        (text.length < 12 ||
                                            text.length > 128)) {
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
                    !current ||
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
