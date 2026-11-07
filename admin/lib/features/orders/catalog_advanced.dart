import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../shell/operation_actions.dart';
import '../shell/operation_form.dart';
import 'allergen_checks.dart';
import 'record_history.dart';

class CatalogAdvancedDialog extends StatefulWidget {
  const CatalogAdvancedDialog({
    super.key,
    required this.api,
    required this.product,
  });
  final AdminApiClient api;
  final Map<String, dynamic> product;
  @override
  State<CatalogAdvancedDialog> createState() => _CatalogAdvancedDialogState();
}

class _CatalogAdvancedDialogState extends State<CatalogAdvancedDialog> {
  final form = GlobalKey<FormState>();
  final inputs = <String, TextEditingController>{};
  late final int scopeRevision, sessionRevision;
  bool busy = false, cakeEnabled = false;
  String? messageOptionId, decorationGroupId, error;
  String priceStatus = '', allergensStatus = '', compositionStatus = 'PROPOSED';
  final quoteSizes = <String>{};
  String get path => '/admin/catalog/products/${widget.product['id']}/advanced';
  AdminCatalogWrite? get pending => widget.api.pendingCatalogWrite(path);
  String get publicationPath =>
      '/admin/catalog/products/${widget.product['id']}/publication';
  AdminCatalogWrite? get pendingPublication =>
      widget.api.pendingCatalogWrite(publicationPath);
  bool get current =>
      scopeRevision == widget.api.kitchenScope.revision &&
      sessionRevision == widget.api.sessionVersion.value;
  bool get writable =>
      current &&
      widget.api.allows('catalog.write') &&
      widget.api.kitchenScope.canMutate &&
      widget.product['status'] != 'ARCHIVED';
  bool get editing =>
      writable && !busy && pending == null && pendingPublication == null;
  List<Map> get groups => (widget.product['modifierGroups'] as List? ?? [])
      .whereType<Map>()
      .toList();
  List<Map> get options => groups
      .expand((g) => (g['options'] as List? ?? []).whereType<Map>())
      .toList();
  @override
  void initState() {
    super.initState();
    scopeRevision = widget.api.kitchenScope.revision;
    sessionRevision = widget.api.sessionVersion.value;
    final metadata = widget.product['metadata'] is Map
        ? widget.product['metadata'] as Map
        : const {};
    final existing = metadata['cakeBuilder'] is Map
        ? metadata['cakeBuilder'] as Map
        : null;
    final saved = pending?.body;
    final cake = saved != null && saved.containsKey('cake')
        ? saved['cake'] as Map?
        : existing;
    cakeEnabled = cake != null;
    compositionStatus =
        (saved?['compositionStatus'] ?? metadata['compositionStatus']) ==
            'CONFIRMED'
        ? 'CONFIRMED'
        : 'PROPOSED';
    priceStatus =
        (saved?['priceStatus'] ?? metadata['priceStatus']) as String? ?? '';
    allergensStatus =
        (saved?['allergensStatus'] ?? metadata['allergensStatus']) as String? ??
        '';
    if (!['PROPOSED', 'CONFIRMED'].contains(priceStatus)) priceStatus = '';
    if (!['UNVERIFIED', 'VERIFIED'].contains(allergensStatus)) {
      allergensStatus = '';
    }
    inputs['portion'] = TextEditingController(
      text: (saved?['portion'] ?? metadata['portion']) as String? ?? '',
    );
    inputs['tags'] = TextEditingController(
      text: ((saved?['tags'] ?? widget.product['tags']) as List? ?? []).join(
        '\n',
      ),
    );
    inputs['reason'] = TextEditingController(
      text: saved?['reason'] as String? ?? '',
    );
    for (final entry in const {
      'minimumLeadHours': 24,
      'maximumAdvanceDays': 180,
      'messageMaxLength': 40,
      'notesMaxLength': 200,
      'quoteDecorationCount': 100,
    }.entries) {
      inputs[entry.key] = TextEditingController(
        text: '${cake?[entry.key] ?? entry.value}',
      );
    }
    messageOptionId = cake?['messageOptionId'] as String? ?? 'cake_message';
    decorationGroupId =
        cake?['decorationGroupId'] as String? ?? 'grp_cake_decoration';
    quoteSizes.addAll(
      (cake?['quoteSizeOptionIds'] as List? ?? []).whereType<String>(),
    );
    widget.api.kitchenScope.addListener(changed);
    widget.api.sessionVersion.addListener(changed);
  }

  void changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.api.kitchenScope.removeListener(changed);
    widget.api.sessionVersion.removeListener(changed);
    for (final c in inputs.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> save({bool resume = false}) async {
    if (!writable ||
        busy ||
        pendingPublication != null ||
        (!resume && !form.currentState!.validate())) {
      return;
    }
    final tags = inputs['tags']!.text
        .split('\n')
        .map((v) => v.trim())
        .where((v) => v.isNotEmpty)
        .toList();
    final body = <String, dynamic>{
      'expectedVersion': widget.product['version'],
      'reason': inputs['reason']!.text.trim(),
      'tags': tags,
      'portion': inputs['portion']!.text.trim().isEmpty
          ? null
          : inputs['portion']!.text.trim(),
      'compositionStatus': compositionStatus,
      if (priceStatus.isNotEmpty) 'priceStatus': priceStatus,
      if (allergensStatus.isNotEmpty) 'allergensStatus': allergensStatus,
      'cake': cakeEnabled
          ? {
              for (final key in [
                'minimumLeadHours',
                'maximumAdvanceDays',
                'messageMaxLength',
                'notesMaxLength',
                'quoteDecorationCount',
              ])
                key: int.tryParse(inputs[key]!.text),
              'messageOptionId': messageOptionId,
              'decorationGroupId': decorationGroupId,
              'quoteSizeOptionIds': quoteSizes.toList(),
            }
          : null,
    };
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.api.saveRecoverable(
        'PATCH',
        path,
        resume ? pending!.body : body,
        resume: resume,
      );
      if (mounted && current) Navigator.pop(context, true);
    } catch (e) {
      if (mounted && current) {
        setState(
          () => error = pending != null
              ? 'Résultat incertain. Reprenez uniquement l’envoi initial.'
              : e is AdminApiException
              ? e.message
              : 'Enregistrement impossible.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> publication(bool publish) async {
    if (!writable || busy || pending != null) return;
    final saved = pendingPublication;
    if (saved != null) publish = saved.body['action'] == 'publish';
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => OperationDialog(
        api: widget.api,
        action: OperationAction(
          saved != null
              ? (publish
                    ? 'Vérifier la publication initiale'
                    : 'Vérifier le retrait initial')
              : publish
              ? 'Publier cet article ?'
              : 'Retirer cet article de la vente ?',
          publicationPath,
          'catalog.write',
          [reasonInput],
          scoped: true,
          recoverable: true,
          defaults: {
            'expectedVersion': widget.product['version'],
            'action': publish ? 'publish' : 'withdraw',
          },
        ),
        record: widget.product,
      ),
    );
    if (mounted && current) {
      if (ok == true) {
        Navigator.pop(context, true);
      } else {
        setState(() {});
      }
    }
  }

  Widget reviewChoice(
    String label,
    String value,
    Map<String, String> choices,
    ValueChanged<String> update,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: DropdownButtonFormField<String>(
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: choices.entries
          .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
          .toList(),
      onChanged: editing ? (v) => setState(() => update(v!)) : null,
    ),
  );

  Widget number(String key, String label, int maximum) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      controller: inputs[key],
      readOnly: !editing,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(label: Text(label, maxLines: 2)),
      validator: (v) {
        final n = int.tryParse(v ?? '');
        return n == null || n < 1 || n > maximum
            ? 'Entier de 1 à $maximum requis.'
            : null;
      },
    ),
  );
  Widget choice(
    String label,
    String? value,
    List<Map> rows,
    ValueChanged<String?> update,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: !editing
        ? InputDecorator(
            decoration: InputDecoration(label: Text(label, maxLines: 2)),
            child: Text(
              rows
                      .where((r) => r['id'] == value)
                      .map(
                        (r) =>
                            '${r['name'] ?? r['label'] ?? r['title'] ?? r['id']}',
                      )
                      .firstOrNull ??
                  'Non renseigné',
            ),
          )
        : DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: rows.any((r) => r['id'] == value) ? value : null,
            decoration: InputDecoration(label: Text(label, maxLines: 2)),
            items: rows
                .map(
                  (r) => DropdownMenuItem(
                    value: '${r['id']}',
                    child: Text(
                      '${r['name'] ?? r['label'] ?? r['title'] ?? r['id']}',
                    ),
                  ),
                )
                .toList(),
            onChanged: editing ? (v) => setState(() => update(v)) : null,
            validator: (v) =>
                v == null ? 'Choisissez une option du catalogue.' : null,
          ),
  );
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text('${widget.product['name']} · réglages avancés'),
      content: SizedBox(
        width: 620,
        child: !current
            ? const Text(
                'Le contexte a changé. Fermez puis rouvrez cet article.',
              )
            : SingleChildScrollView(
                child: Form(
                  key: form,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Version ${widget.product['version']} · ${widget.product['status'] == 'ACTIVE'
                            ? 'Publié'
                            : widget.product['status'] == 'ARCHIVED'
                            ? 'Archivé'
                            : 'Brouillon'}',
                      ),
                      TextButton.icon(
                        onPressed: busy
                            ? null
                            : () => showDialog<void>(
                                context: context,
                                builder: (_) => RecordHistory(
                                  api: widget.api,
                                  id: '${widget.product['id']}',
                                  catalog: true,
                                ),
                              ),
                        icon: const Icon(Icons.history),
                        label: const Text('Consulter les versions'),
                      ),
                      const Text(
                        'La publication et la disponibilité se règlent séparément. Publier ne rend pas le produit disponible.',
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: inputs['portion'],
                        readOnly: !editing,
                        maxLength: 500,
                        minLines: 1,
                        maxLines: 3,
                        decoration: const InputDecoration(
                          labelText: 'Portion réellement servie',
                          helperText: 'Description validée par la cuisine ; ne pas estimer les quantités.',
                          helperMaxLines: 3,
                        ),
                      ),
                      const SizedBox(height: 16),
                      reviewChoice(
                        'Validation de la composition',
                        compositionStatus,
                        const {
                          'PROPOSED': 'À valider en cuisine',
                          'CONFIRMED': 'Composition validée par la cuisine',
                        },
                        (v) => compositionStatus = v,
                      ),
                      reviewChoice('Validation du prix', priceStatus, const {
                        '': 'Non renseignée',
                        'PROPOSED': 'Prix proposé',
                        'CONFIRMED': 'Prix confirmé',
                      }, (v) => priceStatus = v),
                      reviewChoice(
                        'Vérification des allergènes',
                        allergensStatus,
                        const {
                          '': 'Non renseignée',
                          'UNVERIFIED': 'À confirmer',
                          'VERIFIED': 'Vérifiés (tous contrôlés avec source)',
                        },
                        (v) => allergensStatus = v,
                      ),
                      const Text(
                        'Une liste d’allergènes vide ne constitue pas une vérification. Contrôlez la composition, les emballages et les étiquettes avec la cuisine, ainsi que les risques de contamination croisée. Le motif et la version sont conservés dans l’historique.',
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.fact_check_outlined),
                        label: const Text(
                          'Contrôler les allergènes (source, date, auteur)',
                        ),
                        onPressed: busy
                            ? null
                            : () async {
                                final changed = await showDialog<bool>(
                                  context: context,
                                  barrierDismissible: false,
                                  builder: (_) => AllergenChecksDialog(
                                    api: widget.api,
                                    product: widget.product,
                                  ),
                                );
                                if (changed == true && context.mounted) {
                                  Navigator.pop(context, true);
                                }
                              },
                      ),
                      const SizedBox(height: 16),
                      if (!writable)
                        const Text('Consultation seule dans ce contexte.'),
                      if (error != null)
                        Text(
                          error!,
                          style: const TextStyle(color: Color(0xFFD94A55)),
                        ),
                      if (pending != null)
                        const Text(
                          'Un envoi reste à vérifier. Les valeurs envoyées sont conservées.',
                        ),
                      if (pendingPublication != null) ...[
                        Text(
                          pendingPublication!.body['action'] == 'publish'
                              ? 'Une publication reste à vérifier.'
                              : 'Un retrait de la vente reste à vérifier.',
                        ),
                        if (writable)
                          OutlinedButton(
                            onPressed: busy
                                ? null
                                : () => publication(
                                    pendingPublication!.body['action'] ==
                                        'publish',
                                  ),
                            child: Text(
                              pendingPublication!.body['action'] == 'publish'
                                  ? 'Vérifier la publication'
                                  : 'Vérifier le retrait',
                            ),
                          ),
                      ],
                      TextFormField(
                        controller: inputs['tags'],
                        readOnly: !editing,
                        minLines: 2,
                        maxLines: 5,
                        decoration: const InputDecoration(
                          labelText: 'Étiquettes',
                          helperText: 'Une étiquette par ligne, 50 maximum ; 80 caractères chacune.',
                          helperMaxLines: 3,
                        ),
                        validator: (v) {
                          final tags = (v ?? '')
                              .split('\n')
                              .map((s) => s.trim())
                              .where((s) => s.isNotEmpty)
                              .toList();
                          return tags.length > 50 ||
                                  tags.toSet().length != tags.length ||
                                  tags.any((s) => s.length > 80)
                              ? 'Vérifiez les longueurs, le nombre et les doublons.'
                              : null;
                        },
                      ),
                      if (!editing)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Personnalisation Cake'),
                          subtitle: Text(
                            cakeEnabled ? 'Activée' : 'Désactivée',
                          ),
                        )
                      else
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Personnalisation Cake'),
                          value: cakeEnabled,
                          onChanged: editing
                              ? (v) => setState(() => cakeEnabled = v)
                              : null,
                        ),
                      const Text(
                        'Les formats, parfums, garnitures et décors se règlent dans les groupes d’options. Les demandes sur mesure passent par une proposition de la cuisine, puis l’accord du client et le paiement intégral.',
                      ),
                      if (cakeEnabled) ...[
                        const SizedBox(height: 12),
                        number(
                          'minimumLeadHours',
                          'Délai minimal (heures)',
                          4320,
                        ),
                        number(
                          'maximumAdvanceDays',
                          'Anticipation maximale (jours)',
                          180,
                        ),
                        number(
                          'messageMaxLength',
                          'Longueur maximale du message',
                          1000,
                        ),
                        number(
                          'notesMaxLength',
                          'Longueur maximale des instructions',
                          1000,
                        ),
                        choice(
                          'Option permettant le message',
                          messageOptionId,
                          options,
                          (v) => messageOptionId = v,
                        ),
                        choice(
                          'Groupe de décorations',
                          decorationGroupId,
                          groups,
                          (v) => decorationGroupId = v,
                        ),
                        number(
                          'quoteDecorationCount',
                          'Nombre de décorations nécessitant un devis',
                          100,
                        ),
                        const Text(
                          'Tailles nécessitant une proposition de la cuisine',
                        ),
                        if (!editing)
                          Text(
                            quoteSizes.isEmpty
                                ? 'Aucune taille sur devis.'
                                : options
                                      .where(
                                        (o) => quoteSizes.contains(o['id']),
                                      )
                                      .map(
                                        (o) =>
                                            '${o['name'] ?? o['label'] ?? o['id']}',
                                      )
                                      .join(', '),
                          )
                        else
                          Wrap(
                            spacing: 6,
                            children: [
                              for (final option in options)
                                FilterChip(
                                  label: Text(
                                    '${option['name'] ?? option['label'] ?? option['id']}',
                                  ),
                                  selected: quoteSizes.contains(option['id']),
                                  onSelected: editing
                                      ? (selected) => setState(() {
                                          if (selected) {
                                            quoteSizes.add('${option['id']}');
                                          } else {
                                            quoteSizes.remove(option['id']);
                                          }
                                        })
                                      : null,
                                ),
                            ],
                          ),
                      ],
                      const SizedBox(height: 16),
                      if (writable)
                        TextFormField(
                          controller: inputs['reason'],
                          readOnly: !editing,
                          maxLength: 500,
                          decoration: const InputDecoration(
                            label: Text(
                              'Motif de la modification',
                              maxLines: 2,
                            ),
                          ),
                          validator: (v) => (v ?? '').trim().length < 3
                              ? 'Au moins 3 caractères requis.'
                              : null,
                        ),
                      if (writable &&
                          pending == null &&
                          pendingPublication == null)
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton(
                              onPressed: busy ? null : () => publication(true),
                              child: const Text('Publier'),
                            ),
                            OutlinedButton(
                              onPressed: busy ? null : () => publication(false),
                              child: const Text('Retirer de la vente'),
                            ),
                          ],
                        ),
                      const Text(
                        'La publication s’applique à la version enregistrée. Enregistrez d’abord vos changements ci-dessus.',
                      ),
                    ],
                  ),
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('Fermer'),
        ),
        if (writable && pendingPublication == null)
          FilledButton(
            onPressed: busy ? null : () => save(resume: pending != null),
            child: Text(
              busy
                  ? 'Enregistrement…'
                  : pending != null
                  ? 'Vérifier l’envoi initial'
                  : 'Enregistrer',
            ),
          ),
      ],
    ),
  );
}
