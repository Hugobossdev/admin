import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../../core/admin_api.dart';
import '../../core/maps/google_tile_map.dart';
import 'kitchen_location_picker.dart';
import 'kitchen_widgets.dart';

const kitchenDays = [
  'Lundi',
  'Mardi',
  'Mercredi',
  'Jeudi',
  'Vendredi',
  'Samedi',
  'Dimanche',
];

class KitchenForm extends StatefulWidget {
  const KitchenForm({super.key, required this.api, this.kitchen});
  final AdminApiClient api;
  final Map<String, dynamic>? kitchen;
  @override
  State<KitchenForm> createState() => _KitchenFormState();
}

class _KitchenFormState extends State<KitchenForm> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController(),
      address = TextEditingController(),
      capacity = TextEditingController(),
      slotPortions = TextEditingController(),
      latitude = TextEditingController(),
      longitude = TextEditingController(),
      timezone = TextEditingController(),
      reason = TextEditingController();
  final slots = <Map<String, dynamic>>[];
  bool busy = false, active = false;
  String? error;
  late final int revision, session;
  String get path =>
      '/admin/kitchens${widget.kitchen == null ? '' : '/${widget.kitchen!['id']}'}';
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
    final d = pending?.body ?? widget.kitchen ?? <String, dynamic>{};
    name.text = '${d['name'] ?? ''}';
    address.text = '${d['address'] ?? ''}';
    capacity.text = '${d['capacity'] ?? ''}';
    slotPortions.text =
        '${(d.containsKey('slotPortions') ? d : widget.kitchen)?['slotPortions'] ?? ''}';
    latitude.text = '${d['latitude'] ?? ''}';
    longitude.text = '${d['longitude'] ?? ''}';
    active = d['active'] == true;
    slots.addAll(
      kitchenRows(d['schedules'] ?? [])
          .map((e) => Map<String, dynamic>.from(e)),
    );
    timezone.text = slots.isEmpty ? '' : '${slots.first['timezone'] ?? ''}';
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
    for (final c in [
      name,
      address,
      capacity,
      slotPortions,
      latitude,
      longitude,
      timezone,
      reason,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String? coordinate(String? value, double bound) {
    if (value == null || value.trim().isEmpty) return null;
    final n = double.tryParse(value.trim().replaceAll(',', '.'));
    return n == null || !n.isFinite || n.abs() > bound
        ? 'Coordonnée entre -$bound et $bound'
        : null;
  }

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
    if (!resume &&
        (latitude.text.trim().isEmpty != longitude.text.trim().isEmpty)) {
      setState(() => error = 'Renseigne ensemble latitude et longitude.');
      return;
    }
    if (!resume &&
        active &&
        (slots.isEmpty ||
            address.text.trim().isEmpty ||
            latitude.text.trim().isEmpty)) {
      setState(
        () => error = 'Adresse, coordonnées et horaires sont requis avant l’ouverture aux commandes.',
      );
      return;
    }
    final body = resume
        ? pending!.body
        : <String, dynamic>{
            'name': name.text.trim(),
            'address': address.text.trim(),
            'capacity': int.parse(capacity.text),
            // Envoyé seulement s'il change : un serveur ancien ne le connaît pas.
            if (int.tryParse(slotPortions.text) !=
                widget.kitchen?['slotPortions'])
              'slotPortions': int.tryParse(slotPortions.text),
            'latitude': latitude.text.trim().isEmpty
                ? null
                : double.parse(latitude.text.replaceAll(',', '.')),
            'longitude': longitude.text.trim().isEmpty
                ? null
                : double.parse(longitude.text.replaceAll(',', '.')),
            'schedules': slots
                .map((s) => {...s, 'timezone': timezone.text.trim()})
                .toList(),
            'reason': reason.text.trim(),
            if (widget.kitchen != null) ...{
              'active': active,
              'expectedVersion': widget.kitchen!['version'],
            },
          };
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.api.saveRecoverable(
        widget.kitchen == null ? 'POST' : 'PUT',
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

  Widget field(
    String label,
    TextEditingController controller, {
    String? Function(String?)? validator,
    int max = 120,
    String? hint,
    String? helper,
  }) => TextFormField(
    controller: controller,
    enabled: !locked,
    maxLength: max,
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      helperText: helper,
      helperMaxLines: 3,
      errorMaxLines: 3,
    ),
    validator: validator,
  );
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.kitchen == null ? 'Préparer une cuisine' : 'Modifier la cuisine',
    ),
    content: SizedBox(
      width: 760,
      child: SingleChildScrollView(
        child: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.kitchen == null
                    ? 'La cuisine sera créée fermée aux nouvelles commandes.'
                    : 'La fermeture bloque les nouvelles commandes. Les commandes et missions en cours se poursuivent.',
              ),
              const SizedBox(height: 20),
              kitchenGrid([
                field('Nom de la cuisine', name, validator: kitchenRequired),
                field(
                  'Capacité · commandes simultanées',
                  capacity,
                  max: 6,
                  validator: (v) => kitchenInteger(v, 1, 100000),
                ),
                field(
                  'Plats par créneau de 30 min (facultatif)',
                  slotPortions,
                  max: 5,
                  helper: 'Vide : la limite de commandes simultanées s’applique seule. Les boissons ne comptent pas.',
                  validator: (v) => v == null || v.trim().isEmpty
                      ? null
                      : kitchenInteger(v, 1, 10000),
                ),
                field('Adresse de retrait', address, max: 500),
                field(
                  'Fuseau horaire des créneaux',
                  timezone,
                  max: 80,
                  hint: 'Ex. Africa/Abidjan',
                  validator: (v) => slots.isEmpty ? null : kitchenRequired(v),
                ),
                field(
                  'Latitude',
                  latitude,
                  max: 24,
                  validator: (v) => coordinate(v, 90),
                ),
                field(
                  'Longitude',
                  longitude,
                  max: 24,
                  validator: (v) => coordinate(v, 180),
                ),
              ]),
              if (MapsConfig.enabled)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () async {
                      final lat = double.tryParse(
                        latitude.text.trim().replaceAll(',', '.'),
                      );
                      final lng = double.tryParse(
                        longitude.text.trim().replaceAll(',', '.'),
                      );
                      final valid =
                          lat != null &&
                          lng != null &&
                          lat.abs() <= 90 &&
                          lng.abs() <= 180;
                      final picked = await pickKitchenLocation(
                        context,
                        valid ? LatLng(lat, lng) : null,
                      );
                      if (picked == null || !mounted) return;
                      setState(() {
                        latitude.text = picked.latitude.toStringAsFixed(6);
                        longitude.text = picked.longitude.toStringAsFixed(6);
                      });
                    },
                    icon: const Icon(Icons.map_outlined),
                    label: const Text('Placer la cuisine sur la carte'),
                  ),
                ),
              const SizedBox(height: 12),
              Text(
                'Horaires hebdomadaires',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              const Text(
                'Une fermeture antérieure à l’ouverture termine le créneau le lendemain. 24:00 est accepté en fermeture.',
              ),
              if (slots.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text('Aucun créneau renseigné.'),
                ),
              for (var i = 0; i < slots.length; i++)
                Padding(
                  key: ValueKey(slots[i]),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Column(
                    children: [
                      kitchenGrid([
                        DropdownButtonFormField<int>(
                          initialValue: slots[i]['dayOfWeek'] as int?,
                          decoration: const InputDecoration(labelText: 'Jour'),
                          items: List.generate(
                            7,
                            (d) => DropdownMenuItem(
                              value: d + 1,
                              child: Text(kitchenDays[d]),
                            ),
                          ),
                          onChanged: locked
                              ? null
                              : (v) =>
                                    setState(() => slots[i]['dayOfWeek'] = v),
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                initialValue: '${slots[i]['opensAt']}',
                                enabled: !locked,
                                decoration: const InputDecoration(
                                  labelText: 'Ouverture',
                                  hintText: '08:00',
                                ),
                                validator: (v) =>
                                    RegExp(r'^([01]\d|2[0-3]):[0-5]\d$')
                                        .hasMatch(v ?? '')
                                    ? null
                                    : 'Format HH:mm',
                                onChanged: (v) => slots[i]['opensAt'] = v,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                initialValue: '${slots[i]['closesAt']}',
                                enabled: !locked,
                                decoration: const InputDecoration(
                                  labelText: 'Fermeture',
                                  hintText: '22:00',
                                ),
                                validator: (v) =>
                                    v == '24:00' ||
                                        RegExp(r'^([01]\d|2[0-3]):[0-5]\d$')
                                            .hasMatch(v ?? '')
                                    ? null
                                    : 'Format HH:mm',
                                onChanged: (v) => slots[i]['closesAt'] = v,
                              ),
                            ),
                          ],
                        ),
                      ]),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: locked
                              ? null
                              : () => setState(() => slots.removeAt(i)),
                          icon: const Icon(Icons.remove_circle_outline),
                          label: const Text('Retirer ce créneau'),
                        ),
                      ),
                    ],
                  ),
                ),
              OutlinedButton.icon(
                onPressed: locked || slots.length >= 28
                    ? null
                    : () => setState(
                        () => slots.add({
                          'dayOfWeek': 1,
                          'opensAt': '',
                          'closesAt': '',
                        }),
                      ),
                icon: const Icon(Icons.add),
                label: const Text('Ajouter un créneau'),
              ),
              if (widget.kitchen != null)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Accepter de nouvelles commandes'),
                  subtitle: Text(
                    active
                        ? 'Ouverture commerciale, selon les horaires et la capacité.'
                        : 'Fermée aux nouvelles commandes ; préparation interne autorisée.',
                  ),
                  value: active,
                  onChanged: locked ? null : (v) => setState(() => active = v),
                ),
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
                  'Enregistrement non confirmé. Le contenu est conservé : reprends la même demande pour vérifier son résultat.',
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
