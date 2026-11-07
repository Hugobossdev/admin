import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import 'kitchen_widgets.dart';

class KitchenZoneForm extends StatefulWidget {
  const KitchenZoneForm({
    super.key,
    required this.api,
    required this.kitchenId,
    this.zone,
  });
  final AdminApiClient api;
  final String kitchenId;
  final Map<String, dynamic>? zone;
  @override
  State<KitchenZoneForm> createState() => _KitchenZoneFormState();
}

class _KitchenZoneFormState extends State<KitchenZoneForm> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController(),
      city = TextEditingController(),
      fee = TextEditingController(),
      eta = TextEditingController(),
      lat = TextEditingController(),
      lng = TextEditingController(),
      radius = TextEditingController(),
      reason = TextEditingController();
  bool served = false, busy = false, editCoverage = false;
  String? error;
  late final int revision, session;
  String get path =>
      '/admin/kitchens/${widget.kitchenId}/zones${widget.zone == null ? '' : '/${widget.zone!['id']}'}';
  AdminCatalogWrite? get pending => widget.api.pendingCatalogWrite(path);
  bool get current =>
      mounted &&
      revision == widget.api.kitchenScope.revision &&
      session == widget.api.sessionVersion.value;
  bool get locked => busy || pending != null || !current;
  @override
  void initState() {
    super.initState();
    revision = widget.api.kitchenScope.revision;
    session = widget.api.sessionVersion.value;
    final z = pending?.body ?? widget.zone ?? <String, dynamic>{};
    name.text = '${z['name'] ?? ''}';
    city.text = '${z['city'] ?? ''}';
    fee.text = '${z['deliveryFee'] ?? ''}';
    eta.text = '${z['etaMinutes'] ?? ''}';
    served = z['served'] == true;
    editCoverage = widget.zone == null;
    final c = z['coverage'];
    if (c is Map && c['radiusMeters'] != null) {
      lat.text = '${c['lat']}';
      lng.text = '${c['lng']}';
      radius.text = '${c['radiusMeters']}';
    }
    widget.api.kitchenScope.addListener(changed);
    widget.api.sessionVersion.addListener(changed);
  }

  void changed() {
    if (mounted) {
      setState(
        () => error = 'La session ou la cuisine a changé. Ferme ce formulaire.',
      );
    }
  }

  @override
  void dispose() {
    widget.api.kitchenScope.removeListener(changed);
    widget.api.sessionVersion.removeListener(changed);
    for (final c in [name, city, fee, eta, lat, lng, radius, reason]) {
      c.dispose();
    }
    super.dispose();
  }

  String? number(String? v, double min, double max) {
    final n = double.tryParse((v ?? '').replaceAll(',', '.'));
    return n == null || !n.isFinite || n < min || n > max
        ? 'Valeur entre $min et $max'
        : null;
  }

  Widget field(
    String label,
    TextEditingController c, {
    String? Function(String?)? validator,
    int max = 120,
  }) => TextFormField(
    controller: c,
    enabled: !locked,
    maxLength: max,
    decoration: InputDecoration(labelText: label, errorMaxLines: 3),
    validator: validator,
  );
  Future<void> save({bool resume = false}) async {
    if (!current ||
        busy ||
        !widget.api.allows('kitchens.write') ||
        (!resume && locked)) {
      return;
    }
    if (!resume && !validateKitchenForm(form.currentState!)) {
      setState(() => error = 'Corrige le champ indiqué avant d’enregistrer.');
      return;
    }
    final body = resume
        ? pending!.body
        : <String, dynamic>{
            'name': name.text.trim(),
            'city': city.text.trim(),
            'served': served,
            'deliveryFee': int.parse(fee.text),
            'etaMinutes': int.parse(eta.text),
            'reason': reason.text.trim(),
            if (widget.zone != null) 'expectedVersion': widget.zone!['version'],
            if (editCoverage)
              'coverage': {
                'lat': double.parse(lat.text.replaceAll(',', '.')),
                'lng': double.parse(lng.text.replaceAll(',', '.')),
                'radiusMeters': double.parse(radius.text.replaceAll(',', '.')),
              },
          };
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.api.saveRecoverable(
        widget.zone == null ? 'POST' : 'PUT',
        path,
        body,
        resume: resume,
      );
      if (mounted && current) Navigator.pop(context, true);
    } catch (e) {
      if (current) setState(() => error = kitchenError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.zone == null ? 'Ajouter une zone' : 'Modifier la zone'),
    content: SizedBox(
      width: 680,
      child: SingleChildScrollView(
        child: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Les changements concernent les nouvelles commandes. Les devis dont la zone a changé devront être recalculés.',
              ),
              const SizedBox(height: 20),
              kitchenGrid([
                field('Nom de la zone', name, validator: kitchenRequired),
                field('Ville', city, validator: kitchenRequired),
                field(
                  'Frais de livraison · FCFA',
                  fee,
                  max: 8,
                  validator: (v) => kitchenInteger(v, 0, 10000000),
                ),
                field(
                  'Délai de livraison · minutes',
                  eta,
                  max: 4,
                  validator: (v) => kitchenInteger(v, 1, 1440),
                ),
              ]),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Desservir cette zone'),
                value: served,
                onChanged: locked ? null : (v) => setState(() => served = v),
              ),
              if (widget.zone != null)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Remplacer le périmètre par un cercle'),
                  subtitle: const Text(
                    'Sans modification, le périmètre actuel est conservé, y compris les polygones.',
                  ),
                  value: editCoverage,
                  onChanged: locked
                      ? null
                      : (v) => setState(() => editCoverage = v ?? false),
                ),
              if (editCoverage) ...[
                const SizedBox(height: 12),
                Text(
                  'Périmètre de livraison',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                kitchenGrid([
                  field(
                    'Latitude du centre',
                    lat,
                    max: 24,
                    validator: (v) => number(v, -90, 90),
                  ),
                  field(
                    'Longitude du centre',
                    lng,
                    max: 24,
                    validator: (v) => number(v, -180, 180),
                  ),
                  field(
                    'Rayon · mètres',
                    radius,
                    max: 12,
                    validator: (v) => number(v, 1, 500000),
                  ),
                ]),
              ],
              const SizedBox(height: 16),
              field(
                'Motif de la modification',
                reason,
                max: 500,
                validator: (v) => v == null || v.trim().length < 3
                    ? 'Indique un motif de 3 caractères minimum'
                    : null,
              ),
              if (pending != null)
                const Text(
                  'Résultat non confirmé. Reprends la même demande pour le vérifier.',
                ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      kitchenDialogActions(error, [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('Fermer'),
        ),
        if (pending != null)
          FilledButton(
            onPressed: busy || !current ? null : () => save(resume: true),
            child: const Text('Vérifier l’enregistrement'),
          )
        else
          FilledButton(
            onPressed: locked ? null : () => save(),
            child: Text(busy ? 'Enregistrement…' : 'Enregistrer'),
          ),
      ]),
    ],
  );
}
