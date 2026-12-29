import '../dispatch/dispatch_labels.dart';

import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import 'kitchen_form.dart';
import 'kitchen_widgets.dart';
import 'zone_form.dart';

import 'package:miadounou_admin/features/shell/operation_records.dart';

class KitchensPanel extends StatefulWidget {
  const KitchensPanel({super.key, required this.api});
  final AdminApiClient api;
  @override
  State<KitchensPanel> createState() => _KitchensPanelState();
}

class _KitchensPanelState extends State<KitchensPanel> {
  final search = TextEditingController();
  String filter = 'all';
  int page = 1, generation = 0;
  bool busy = true, hasMore = false, selectorBusy = false;
  String? error, selectorError;
  List<Map<String, dynamic>> rows = [];
  @override
  void initState() {
    super.initState();
    widget.api.sessionVersion.addListener(changed);
    widget.api.kitchenScope.addListener(changed);
    load();
  }

  @override
  void dispose() {
    generation++;
    search.dispose();
    widget.api.sessionVersion.removeListener(changed);
    widget.api.kitchenScope.removeListener(changed);
    super.dispose();
  }

  void changed() {
    page = 1;
    selectorError = null;
    load();
  }

  Future<void> load() async {
    final g = ++generation;
    setState(() {
      busy = true;
      error = null;
      rows = [];
    });
    try {
      final q = Uri(
        queryParameters: {
          'page': '$page',
          'limit': '20',
          'state': filter,
          if (search.text.trim().isNotEmpty) 'search': search.text.trim(),
        },
      ).query;
      final data = kitchenObject(
        await widget.api.get(
          '/admin/kitchens/management?$q',
          authenticated: true,
        ),
      );
      final items = kitchenRows(data['items']);
      if (mounted && g == generation) {
        setState(() {
          rows = items;
          hasMore = data['hasMore'] == true;
        });
      }
    } catch (e) {
      if (mounted && g == generation) setState(() => error = kitchenError(e));
    } finally {
      if (mounted && g == generation) setState(() => busy = false);
    }
  }

  Future<void> open([Map<String, dynamic>? row]) async {
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => row == null
          ? KitchenForm(api: widget.api)
          : KitchenDetail(api: widget.api, id: '${row['id']}'),
    );
    if (!mounted) return;
    await syncSelector();
    if (mounted) await load();
  }

  Future<void> syncSelector() async {
    if (selectorBusy) return;
    final session = widget.api.sessionVersion.value;
    setState(() => selectorBusy = true);
    try {
      final choices = await widget.api.fetchAuthorizedKitchens();
      if (!mounted || session != widget.api.sessionVersion.value) return;
      widget.api.kitchenScope.reconcile(choices);
      setState(() => selectorError = null);
    } catch (e) {
      if (mounted && session == widget.api.sessionVersion.value) {
        setState(
          () => selectorError =
              'Sélecteur de cuisines non actualisé : ${kitchenError(e)}',
        );
      }
    } finally {
      if (mounted) setState(() => selectorBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      Text('Cuisines', style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 8),
      const Text(
        'Prépare les cuisines et pilote leur ouverture aux nouvelles commandes.',
      ),
      const SizedBox(height: 20),
      Wrap(
        spacing: 12,
        runSpacing: 12,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SizedBox(
            width: 240,
            child: DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: filter,
              decoration: const InputDecoration(
                labelText: 'Ouverture commerciale',
              ),
              items: const [
                DropdownMenuItem(
                  value: 'all',
                  child: Text('Toutes les cuisines'),
                ),
                DropdownMenuItem(
                  value: 'active',
                  child: Text('Ouvertes aux commandes'),
                ),
                DropdownMenuItem(
                  value: 'inactive',
                  child: Text('Fermées aux commandes'),
                ),
              ],
              onChanged: busy
                  ? null
                  : (v) {
                      filter = v!;
                      page = 1;
                      load();
                    },
            ),
          ),
          OutlinedButton.icon(
            onPressed: busy ? null : load,
            icon: const Icon(Icons.refresh),
            label: const Text('Actualiser'),
          ),
          if (widget.api.allows('kitchens.write'))
            FilledButton.icon(
              onPressed: busy ? null : () => open(),
              icon: const Icon(Icons.add),
              label: const Text('Préparer une cuisine'),
            ),
        ],
      ),
      const SizedBox(height: 16),
      TextField(
        controller: search,
        maxLength: 100,
        decoration: const InputDecoration(
          labelText: 'Rechercher une cuisine ou une adresse',
          suffixIcon: Icon(Icons.search),
        ),
        onSubmitted: busy
            ? null
            : (_) {
                page = 1;
                load();
              },
      ),
      kitchenErrorText(error),
      if (selectorError != null) ...[
        kitchenErrorText(selectorError),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: selectorBusy ? null : syncSelector,
            icon: const Icon(Icons.refresh),
            label: Text(
              selectorBusy
                  ? 'Actualisation du sélecteur…'
                  : 'Réessayer le sélecteur',
            ),
          ),
        ),
      ],
      if (busy) const LinearProgressIndicator(),
      if (!busy && error == null && rows.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Text('Aucune cuisine ne correspond à cette recherche.'),
        ),
      for (final row in rows) ...[
        const Divider(),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(
            '${row['name']}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              '${row['active'] == true ? 'Ouverte aux commandes' : 'Fermée aux commandes'} · capacité ${row['capacity']}\n${row['address'] == '' ? 'Adresse à renseigner' : row['address']}',
            ),
          ),
          onTap: () => open(row),
          trailing: const Icon(Icons.chevron_right),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => open(row),
            child: const Text('Consulter la cuisine'),
          ),
        ),
      ],
      const SizedBox(height: 20),
      kitchenPagination(page, hasMore, busy, (p) {
        page = p;
        load();
      }),
    ],
  );
}

String kitchenStateLabel(dynamic value) =>
    const {
      'CREATED': 'Créée',
      'CONFIRMED': 'Confirmée',
      'FULFILLING': 'En cours',
      'COMPLETED': 'Terminée',
      'ACTIVE': 'Publié',
      'ARCHIVED': 'Archivé',
      'NOT_STARTED': 'Non commencée',
    }[value] ??
    dispatchLabel(value);

const _resourceLabels = {
  'zones': 'Zones de livraison',
  'catalog': 'Catalogue',
  'inventory': 'Stock',
  'staff': 'Personnel',
  'orders': 'Commandes',
  'deliveries': 'Missions',
};

class KitchenDetail extends StatefulWidget {
  const KitchenDetail({super.key, required this.api, required this.id});
  final AdminApiClient api;
  final String id;
  @override
  State<KitchenDetail> createState() => _KitchenDetailState();
}

class _KitchenDetailState extends State<KitchenDetail> {
  Map<String, dynamic>? data;
  List<Map<String, dynamic>> rows = [];
  String tab = 'zones';
  bool busy = true, hasMore = false, selectorBusy = false;
  int page = 1, generation = 0;
  String? error;
  late final int revision, session;
  bool get current =>
      mounted &&
      revision == widget.api.kitchenScope.revision &&
      session == widget.api.sessionVersion.value;
  @override
  void initState() {
    super.initState();
    revision = widget.api.kitchenScope.revision;
    session = widget.api.sessionVersion.value;
    widget.api.kitchenScope.addListener(changed);
    widget.api.sessionVersion.addListener(changed);
    load();
  }

  void changed() {
    generation++;
    if (mounted) {
      setState(() {
        data = null;
        rows = [];
        busy = false;
        error = 'La session ou la cuisine a changé. Ferme cette fiche.';
      });
    }
  }

  @override
  void dispose() {
    generation++;
    widget.api.kitchenScope.removeListener(changed);
    widget.api.sessionVersion.removeListener(changed);
    super.dispose();
  }

  Future<void> load() async {
    if (!current) return;
    final g = ++generation;
    setState(() {
      busy = true;
      error = null;
      rows = [];
    });
    try {
      final d = kitchenObject(
        await widget.api.get(
          '/admin/kitchens/${widget.id}',
          authenticated: true,
        ),
      );
      if (!current || g != generation) return;
      if (tab != 'zones' && !(d['resources'] as List).contains(tab)) {
        tab = 'zones';
      }
      final suffix = tab == 'zones'
          ? 'zones?page=$page&limit=10'
          : 'resources?kind=$tab&page=$page&limit=10';
      final resource = kitchenObject(
        await widget.api.get(
          '/admin/kitchens/${widget.id}/$suffix',
          authenticated: true,
        ),
      );
      if (current && g == generation) {
        setState(() {
          data = d;
          rows = kitchenRows(resource['items']);
          hasMore = resource['hasMore'] == true;
        });
      }
    } catch (e) {
      if (current && g == generation) setState(() => error = kitchenError(e));
    } finally {
      if (current && g == generation) setState(() => busy = false);
    }
  }

  Future<void> edit({bool zone = false, Map<String, dynamic>? row}) async {
    if (!current || busy || !widget.api.allows('kitchens.write')) return;
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => zone
          ? KitchenZoneForm(api: widget.api, kitchenId: widget.id, zone: row)
          : KitchenForm(api: widget.api, kitchen: data),
    );
    if (current && result == true) await load();
  }

  String coverageLabel(Map<String, dynamic> row) {
    final areas = row['effectiveCoverage'];
    if (areas is! List || areas.isEmpty) {
      return 'Périmètre géographique non renseigné';
    }
    return areas
        .map(
          (a) => a is Map && a['radiusMeters'] != null
              ? 'Cercle de ${a['radiusMeters']} m · ${a['lat']}, ${a['lng']}'
              : 'Périmètre polygonal',
        )
        .join(' · ');
  }

  Widget record(Map<String, dynamic> row) {
    if (tab == 'zones') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${row['name']} · ${row['city']}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          Text(
            '${row['served'] == true ? 'Desservie' : 'Non desservie'} · ${row['deliveryFee']} FCFA · ${row['etaMinutes']} min',
          ),
          Text(coverageLabel(row)),
          if (widget.api.allows('kitchens.write'))
            TextButton(
              onPressed: busy || !current
                  ? null
                  : () => edit(zone: true, row: row),
              child: const Text('Modifier la zone'),
            ),
        ],
      );
    }
    final title = row['name'] ?? row['displayName'] ?? row['id'];
    final subtitle = switch (tab) {
      'catalog' =>
        '${kitchenStateLabel(row['status'])} · ${row['basePriceMinor']} FCFA · stock ${row['stockQuantity']} / réservé ${row['reservedQuantity']}',
      'inventory' =>
        '${row['quantity']} ${row['unit']} · réservé ${row['reserved']} · seuil ${row['threshold']}',
      'staff' =>
        '${row['role'] == 'ADMIN' ? 'Administrateur' : 'Personnel'} · ${row['adminProfile'] ?? 'Sans profil'} · ${row['active'] == true ? 'Compte actif' : 'Compte inactif'}',
      'orders' =>
        '${kitchenStateLabel(row['status'])} · préparation ${kitchenStateLabel(row['productionStatus'])} · livraison ${kitchenStateLabel(row['deliveryStatus'])}',
      _ =>
        '${kitchenStateLabel(row['status'])} · commande ${shortenIds('${row['orderId']}')}',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SelectableText(
          '$title',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        Text(subtitle),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    return AlertDialog(
      title: Text(d == null ? 'Cuisine' : '${d['name']}'),
      content: SizedBox(
        width: 900,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (d != null) ...[
                Text(
                  d['active'] == true
                      ? 'Ouverte aux nouvelles commandes, selon les horaires.'
                      : 'Fermée aux nouvelles commandes. Les opérations internes restent accessibles.',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 12),
                Text(
                  '${d['address'] == '' ? 'Adresse à renseigner' : d['address']}',
                ),
                Text(
                  d['latitude'] == null
                      ? 'Coordonnées à renseigner'
                      : 'Position : ${d['latitude']}, ${d['longitude']}',
                ),
                Text('Capacité : ${d['capacity']} commandes simultanées'),
                Text(
                  d['slotPortions'] == null
                      ? 'Créneaux : aucune limite de plats'
                      : 'Créneaux : ${d['slotPortions']} plats par 30 min',
                ),
                const SizedBox(height: 16),
                Text(
                  'Horaires',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if ((d['schedules'] as List).isEmpty)
                  const Text(
                    'Aucun horaire renseigné. Configuration historique sans restriction horaire.',
                  ),
                for (final s in kitchenRows(d['schedules']))
                  Text(
                    '${kitchenDays[(s['dayOfWeek'] as int) - 1]} · ${s['opensAt']}–${s['closesAt']} · ${s['timezone']}',
                  ),
                const SizedBox(height: 16),
                if ((d['activity'] as Map).isNotEmpty)
                  Wrap(
                    spacing: 18,
                    runSpacing: 8,
                    children: [
                      if (d['activity']['activeOrders'] != null)
                        Text(
                          'Commandes en cours : ${d['activity']['activeOrders']}',
                        ),
                      if (d['activity']['completedOrders'] != null)
                        Text(
                          'Commandes terminées : ${d['activity']['completedOrders']}',
                        ),
                      if (d['activity']['activeDeliveries'] != null)
                        Text(
                          'Missions en cours : ${d['activity']['activeDeliveries']}',
                        ),
                    ],
                  ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: busy || !current ? null : load,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Actualiser la fiche'),
                    ),
                    if (widget.api.allows('kitchens.write'))
                      FilledButton(
                        onPressed: busy || !current ? null : () => edit(),
                        child: const Text('Modifier la cuisine'),
                      ),
                  ],
                ),
                const SizedBox(height: 24),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final kind in [
                      'zones',
                      ...(d['resources'] as List).cast<String>(),
                    ])
                      ChoiceChip(
                        label: Text(_resourceLabels[kind] ?? kind),
                        selected: kind == tab,
                        onSelected: busy || !current
                            ? null
                            : (_) {
                                tab = kind;
                                page = 1;
                                load();
                              },
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                if (tab == 'zones' && widget.api.allows('kitchens.write'))
                  OutlinedButton.icon(
                    onPressed: busy || !current ? null : () => edit(zone: true),
                    icon: const Icon(Icons.add),
                    label: const Text('Ajouter une zone'),
                  ),
              ],
              kitchenErrorText(error),
              if (busy) const LinearProgressIndicator(),
              if (!busy && error == null && rows.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 18),
                  child: Text('Aucun élément dans cette rubrique.'),
                ),
              for (final row in rows) ...[
                const Divider(),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: record(row),
                ),
              ],
              if (d != null)
                kitchenPagination(page, hasMore, busy || !current, (p) {
                  page = p;
                  load();
                }),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Fermer'),
        ),
      ],
    );
  }
}
