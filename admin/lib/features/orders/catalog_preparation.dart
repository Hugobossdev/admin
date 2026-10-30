import 'package:flutter/material.dart';

import '../../core/admin_api.dart';

Map<String, dynamic> _map(dynamic v) =>
    v is Map<String, dynamic> ? v : const {};
List<Map<String, dynamic>> _rows(dynamic v) =>
    v is List ? v.whereType<Map<String, dynamic>>().toList() : const [];
String _text(dynamic v) => v == null ? 'À renseigner' : '$v';

class CatalogPreparationController extends AdminKitchenController {
  CatalogPreparationController(super.api);
  List<Map<String, dynamic>> items = [];
  String? error;
  @override
  void mutationScopeError() {
    error = 'Sélectionnez une cuisine autorisée.';
  }

  int page = 1, total = 0;
  @override
  bool loading = false;
  @override
  Future<void> load() async {
    if (!isCurrentContext) return;
    final request = beginLoad();
    loading = true;
    error = null;
    items = [];
    notifyListeners();
    try {
      final query = Uri(
        queryParameters: {
          'page': '$page',
          'limit': '100',
          if (api.kitchenScope.selectedId != null)
            'kitchenId': api.kitchenScope.selectedId!,
        },
      ).query;
      final result = _map(
        await api.get('/admin/catalog/preparation?$query', authenticated: true),
      );
      if (!isCurrentLoad(request)) return;
      items = _rows(result['items']);
      total = result['total'] as int? ?? 0;
    } catch (e) {
      if (isCurrentLoad(request)) {
        error = e is AdminApiException
            ? e.message
            : 'Le bilan est indisponible. Réessayez.';
      }
    } finally {
      if (isCurrentLoad(request)) {
        loading = false;
        notifyListeners();
      }
    }
  }
}

class CatalogPreparationPage extends StatefulWidget {
  const CatalogPreparationPage({super.key, required this.api});
  final AdminApiClient api;
  @override
  State<CatalogPreparationPage> createState() => _CatalogPreparationPageState();
}

class _CatalogPreparationPageState extends State<CatalogPreparationPage> {
  late final controller = CatalogPreparationController(widget.api)..load();
  void changedScope() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    widget.api.kitchenScope.addListener(changedScope);
  }

  @override
  void dispose() {
    widget.api.kitchenScope.removeListener(changedScope);
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Préparer la mise en vente')),
    body: AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        if (!controller.isCurrentContext) {
          return const Center(
            child: Text(
              'La session ou la cuisine a changé. Revenez au catalogue.',
            ),
          );
        }
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              '${controller.total} plats à examiner',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            const Text(
              'Les prix et portions proposés doivent être confirmés par la cuisine. Ce tableau ne met aucun plat en vente.',
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: controller.loading ? null : controller.load,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Actualiser le bilan'),
                ),
                if (controller.page > 1)
                  TextButton(
                    onPressed: controller.loading
                        ? null
                        : () {
                            controller.page--;
                            controller.load();
                          },
                    child: const Text('Précédent'),
                  ),
                if (controller.page * 100 < controller.total)
                  TextButton(
                    onPressed: controller.loading
                        ? null
                        : () {
                            controller.page++;
                            controller.load();
                          },
                    child: const Text('Suivant'),
                  ),
              ],
            ),
            if (controller.loading) const LinearProgressIndicator(),
            if (controller.error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  controller.error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (!controller.loading &&
                controller.error == null &&
                controller.items.isEmpty)
              const Text('Aucun plat dans ce périmètre.'),
            if (controller.items.isNotEmpty &&
                MediaQuery.sizeOf(context).width < 700)
              for (final row in controller.items) ...[
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(_text(row['name'])),
                  subtitle: Text(
                    '${_map(row['current'])['basePriceMinor']} FCFA · stock libre : ${(_map(row['current'])['stockQuantity'] as int? ?? 0) - (_map(row['current'])['reservedQuantity'] as int? ?? 0)}\n${_rows(row['blockers']).length} points à compléter',
                  ),
                  isThreeLine: true,
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            CatalogPreparationDetail(api: widget.api, row: row),
                      ),
                    );
                    if (mounted) controller.load();
                  },
                ),
                const Divider(height: 1),
              ],
            if (controller.items.isNotEmpty &&
                MediaQuery.sizeOf(context).width >= 700)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columns: const [
                    DataColumn(label: Text('Plat')),
                    DataColumn(label: Text('Prix · FCFA'), numeric: true),
                    DataColumn(label: Text('Stock libre'), numeric: true),
                    DataColumn(label: Text('À compléter')),
                    DataColumn(label: Text('Détail')),
                  ],
                  rows: controller.items.map((row) {
                    final current = _map(row['current']);
                    final blockers = _rows(row['blockers']);
                    return DataRow(
                      cells: [
                        DataCell(
                          SizedBox(width: 240, child: Text(_text(row['name']))),
                        ),
                        DataCell(Text(_text(current['basePriceMinor']))),
                        DataCell(
                          Text(
                            '${(current['stockQuantity'] as int? ?? 0) - (current['reservedQuantity'] as int? ?? 0)}',
                          ),
                        ),
                        DataCell(Text('${blockers.length} points')),
                        DataCell(
                          TextButton(
                            onPressed: () async {
                              await Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => CatalogPreparationDetail(
                                    api: widget.api,
                                    row: row,
                                  ),
                                ),
                              );
                              if (mounted) controller.load();
                            },
                            child: const Text('Examiner'),
                          ),
                        ),
                      ],
                    );
                  }).toList(),
                ),
              ),
            const SizedBox(height: 16),
            const Text(
              'Photos : utilisez les portions réellement servies et conservez l’autorisation du photographe. Les recettes proposées ne sont pas des recettes de production.',
            ),
          ],
        );
      },
    ),
  );
}

class CatalogPreparationDetail extends StatefulWidget {
  const CatalogPreparationDetail({
    super.key,
    required this.api,
    required this.row,
  });
  final AdminApiClient api;
  final Map<String, dynamic> row;
  @override
  State<CatalogPreparationDetail> createState() =>
      _CatalogPreparationDetailState();
}

class _CatalogPreparationDetailState extends State<CatalogPreparationDetail> {
  final quantity = TextEditingController(), reason = TextEditingController();
  late final revision = widget.api.kitchenScope.revision;
  bool busy = false, finished = false;
  void changedScope() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    widget.api.kitchenScope.addListener(changedScope);
  }

  String? message;
  @override
  void dispose() {
    widget.api.kitchenScope.removeListener(changedScope);
    quantity.dispose();
    reason.dispose();
    super.dispose();
  }

  Future<void> saveStock() async {
    final delta = int.tryParse(quantity.text.trim());
    if (delta == null ||
        delta <= 0 ||
        delta > 100000000 ||
        reason.text.trim().length < 3) {
      setState(
        () => message =
            'Saisissez un nombre entier positif et un motif de comptage.',
      );
      return;
    }
    if (widget.api.kitchenScope.revision != revision) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await widget.api.adjustProductStock(
        widget.row['id'] as String,
        delta,
        reason.text.trim(),
      );
      if (mounted) {
        setState(() {
          finished = true;
          message = 'Stock enregistré. Revenez au tableau pour relire les quantités. La disponibilité du plat reste inchangée.';
        });
      }
    } catch (e) {
      // A lost response must be reconciled through the existing mutation registry.
      if (mounted) {
        setState(() {
          finished = true;
          message =
              '${e is AdminApiException ? e.message : 'Résultat à vérifier.'} Consultez les opérations à reprendre dans l’Admin avant un nouvel ajustement.';
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (revision != widget.api.kitchenScope.revision) {
      return Scaffold(
        appBar: AppBar(title: const Text('Contexte modifié')),
        body: const Center(
          child: Text('Revenez au catalogue pour relire les données.'),
        ),
      );
    }
    final row = widget.row,
        current = _map(row['current']),
        proposal = _map(row['proposal']);
    final kitchen = _map(row['kitchen']);
    return Scaffold(
      appBar: AppBar(title: Text(_text(row['name']))),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            'État enregistré',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          Text(
            '${_text(current['basePriceMinor'])} FCFA · ${current['priceStatus'] == 'PROPOSED' ? 'prix proposé' : 'validation du prix à vérifier'}',
          ),
          Text(
            'Stock physique : ${_text(current['stockQuantity'])} · réservé : ${_text(current['reservedQuantity'])}',
          ),
          const SizedBox(height: 12),
          for (final item in _rows(row['blockers']))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text('• ${item['label']}'),
            ),
          const Divider(height: 32),
          Text(
            'Fiche proposée à la cuisine',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          Text(_text(proposal['description'])),
          Text(_text(proposal['portion'])),
          const SizedBox(height: 12),
          Text(_text(proposal['caveat'])),
          const SizedBox(height: 12),
          for (final item in _rows(proposal['ingredients']))
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                '${item['name']} — ${item['quantity'] == null ? 'quantité à préciser' : '${item['quantity']} ${item['unit']} proposés'}\n${item['basis']}',
              ),
            ),
          Text(
            'Allergènes à confirmer : ${(proposal['allergensToConfirm'] as List? ?? []).isEmpty ? 'informations insuffisantes ; vérifier chaque ingrédient' : (proposal['allergensToConfirm'] as List).join(', ')}',
          ),
          const SizedBox(height: 16),
          Text(
            'Options et suppléments enregistrés',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          for (final option in _rows(proposal['options']))
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '${option['group']} · ${option['label']} : ${option['priceDelta']} FCFA\nAllergènes déclarés pour cette option : ${(option['allergens'] as List? ?? []).isEmpty ? 'à confirmer' : (option['allergens'] as List).join(', ')}',
              ),
            ),
          const SizedBox(height: 16),
          Text(
            'Photo à fournir',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text(_text(proposal['photoBrief'])),
          const Divider(height: 32),
          Text(
            'Cuisine et livraison',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          Text(
            '${_text(kitchen['name'])} · ${kitchen['active'] == true ? 'active' : 'inactive'}',
          ),
          Text(
            'Adresse : ${kitchen['address'] == '' ? 'à renseigner' : _text(kitchen['address'])}',
          ),
          Text(
            'Capacité enregistrée : ${_text(kitchen['capacity'])} · à confirmer avant ouverture',
          ),
          Text(_text(row['notice'])),
          if (_rows(row['zones']).isEmpty)
            const Text('Aucune zone de livraison enregistrée.'),
          for (final zone in _rows(row['zones']))
            Text(
              '${zone['name']} : ${zone['deliveryFee']} FCFA · ${zone['etaMinutes']} min',
            ),
          if (widget.api.allows('inventory.write') &&
              widget.api.kitchenScope.selectedId == row['kitchenId']) ...[
            const Divider(height: 32),
            Text(
              'Ajouter des portions réellement comptées',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const Text(
              'Saisissez uniquement les portions supplémentaires disponibles. Cette saisie ne valide ni la recette ni la mise en vente.',
            ),
            const SizedBox(height: 20),
            TextField(
              controller: quantity,
              enabled: !busy && !finished,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Nombre de portions à ajouter',
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: reason,
              enabled: !busy && !finished,
              maxLength: 500,
              decoration: const InputDecoration(
                labelText: 'Motif et référence du comptage',
              ),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton(
                onPressed: busy || finished ? null : saveStock,
                child: Text(
                  busy ? 'Enregistrement…' : 'Enregistrer le stock compté',
                ),
              ),
            ),
            if (message != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(message!),
              ),
          ],
        ],
      ),
    );
  }
}
