import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../kitchens/kitchen_form.dart' show kitchenDays;
import 'preparation_actions.dart';

Map<String, dynamic> _map(dynamic v) =>
    v is Map && v.keys.every((key) => key is String)
    ? Map<String, dynamic>.from(v)
    : const {};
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
              'Publication, disponibilité, stock et validation métier sont distincts. Examinez les points restants avant toute ouverture de la vente.',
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
    this.embedded = false,
    this.onSaved,
    this.onDirtyChanged,
    this.onCorrect,
  });
  final AdminApiClient api;
  final Map<String, dynamic> row;

  /// Intégré dans une fiche : sans barre de titre. Ce bilan est en lecture
  /// seule (il n'enregistre rien) : [onSaved] et [onDirtyChanged] n'existent
  /// que pour l'uniformité des éditeurs ; la correction passe par [onCorrect].
  final bool embedded;
  final ValueChanged<String>? onSaved;
  final ValueChanged<bool>? onDirtyChanged;

  /// Reçoit la cible (`product`, `configuration`, `advanced`, `recipe`…) au
  /// lieu d'ouvrir le formulaire de correction.
  final ValueChanged<String>? onCorrect;
  @override
  State<CatalogPreparationDetail> createState() =>
      _CatalogPreparationDetailState();
}

class _CatalogPreparationDetailState extends State<CatalogPreparationDetail> {
  late Map<String, dynamic> row = widget.row;
  late final revision = widget.api.kitchenScope.revision,
      session = widget.api.sessionVersion.value;
  bool busy = false;
  String? error;
  bool get current =>
      mounted &&
      revision == widget.api.kitchenScope.revision &&
      session == widget.api.sessionVersion.value;
  @override
  void initState() {
    super.initState();
    widget.api.kitchenScope.addListener(changedScope);
    widget.api.sessionVersion.addListener(changedScope);
  }

  void changedScope() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.api.kitchenScope.removeListener(changedScope);
    widget.api.sessionVersion.removeListener(changedScope);
    super.dispose();
  }

  Future<void> refresh() async {
    if (!current) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.api.get(
        '/admin/catalog/products/${row['id']}/preparation',
        authenticated: true,
      );
      if (!current) return;
      if (result is! Map<String, dynamic> || result['id'] != row['id']) {
        throw const FormatException();
      }
      setState(() => row = result);
    } catch (e) {
      if (current) {
        setState(
          () => error =
              'Bilan non actualisé. ${e is AdminApiException ? e.message : 'Réessayez la lecture du serveur.'}',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  bool canCorrect(String target) =>
      current &&
      !busy &&
      widget.api.kitchenScope.selectedId == row['kitchenId'] &&
      _map(row['current'])['status'] != 'ARCHIVED' &&
      widget.api.allows(
        target == 'kitchen'
            ? 'kitchens.read'
            : ['stock', 'recipe', 'inventory'].contains(target)
            ? 'inventory.write'
            : 'catalog.write',
      );
  Future<void> correct(String target) async {
    if (!canCorrect(target)) return;
    if (widget.onCorrect != null) return widget.onCorrect!(target);
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await correctPreparation(context, widget.api, row, target);
    } catch (e) {
      if (current) {
        setState(
          () => error = e is AdminApiException
              ? e.message
              : 'Le formulaire est indisponible. Réessayez.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
    if (current && error == null) await refresh();
  }

  Widget title(String text) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 8),
    child: Text(text, style: Theme.of(context).textTheme.titleLarge),
  );
  Widget action(String label, String target) => OutlinedButton(
    onPressed: canCorrect(target) ? () => correct(target) : null,
    child: Text(label),
  );
  @override
  Widget build(BuildContext context) {
    if (!current) {
      return Scaffold(
        appBar: AppBar(title: const Text('Contexte modifié')),
        body: const Center(
          child: Text('Revenez au catalogue pour relire les données.'),
        ),
      );
    }
    final values = _map(row['current']),
        proposal = _map(row['proposal']),
        kitchen = _map(row['kitchen']);
    final blockers = _rows(row['blockers']);
    return Scaffold(
      appBar: widget.embedded ? null : AppBar(title: Text(_text(row['name']))),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (busy) const LinearProgressIndicator(),
          if (error != null)
            Semantics(
              liveRegion: true,
              child: Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          Text(
            'État enregistré · version ${row['version']}',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          Text(
            'Publication : ${values['status'] == 'ACTIVE'
                ? 'publié'
                : values['status'] == 'ARCHIVED'
                ? 'archivé'
                : 'brouillon'}',
          ),
          Text(
            'Disponibilité : ${values['available'] == true ? 'activée' : 'désactivée'}',
          ),
          Text(
            'Stock physique : ${_text(values['stockQuantity'])} · réservé : ${_text(values['reservedQuantity'])} · libre : ${(values['stockQuantity'] as int? ?? 0) - (values['reservedQuantity'] as int? ?? 0)}',
          ),
          Text(
            'Validation métier : ${row['reviewComplete'] == true ? 'bilan renseigné ; checkout à revalider' : 'points restants à examiner'}',
          ),
          const SizedBox(height: 8),
          Text(
            '${_text(values['basePriceMinor'])} FCFA · ${values['priceStatus'] == 'CONFIRMED'
                ? 'prix confirmé'
                : values['priceStatus'] == 'PROPOSED'
                ? 'prix proposé'
                : 'validation du prix à vérifier'}',
          ),
          Text(
            'Composition : ${values['compositionStatus'] == 'CONFIRMED' ? 'validée par la cuisine' : 'à valider'}',
          ),
          Text(
            'Allergènes : ${values['allergensStatus'] == 'VERIFIED' ? 'vérification déclarée par la cuisine' : 'non vérifiés'}',
          ),
          Text('Portion : ${_text(values['portion'])}'),
          Text('Préparation : ${_text(values['prepMinutes'])} min'),
          Text(_text(values['description'])),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: busy ? null : refresh,
                icon: const Icon(Icons.refresh),
                label: const Text('Actualiser ce bilan'),
              ),
              action('Modifier la fiche et la photo', 'product'),
              action('Validations et publication', 'advanced'),
              action('Configurer le menu et les options', 'configuration'),
              action('Recette de production', 'recipe'),
              action('Comptage ou variation de stock', 'stock'),
            ],
          ),
          for (final kind in ['TECHNICAL', 'BUSINESS']) ...[
            title(
              kind == 'TECHNICAL'
                  ? 'Blocages techniques et opérationnels'
                  : 'Validations métier à compléter',
            ),
            if (!blockers.any((b) => (b['kind'] ?? 'BUSINESS') == kind))
              const Text('Aucun point signalé dans cette catégorie.'),
            for (final point in blockers.where(
              (b) => (b['kind'] ?? 'BUSINESS') == kind,
            ))
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_text(point['label'])),
                    if (point['target'] is String)
                      TextButton(
                        onPressed: canCorrect(point['target'] as String)
                            ? () => correct(point['target'] as String)
                            : null,
                        child: const Text('Ouvrir le formulaire de correction'),
                      ),
                  ],
                ),
              ),
          ],
          title('Composition et prix serveur'),
          if (row['preview'] == null)
            const Text(
              'Composition minimale indisponible. Corrigez les groupes et incompatibilités.',
            )
          else
            Text(
              'Composition minimale : ${_map(row['preview'])['unitPrice']} FCFA par article. Choisissez d’autres options dans le configurateur pour recalculer le prix serveur.',
            ),
          title('Recette de production'),
          Text(
            row['recipe'] == null
                ? 'Aucune recette de production enregistrée.'
                : '${_map(row['recipe'])['name']} · ${_map(row['recipe'])['status'] == 'ACTIVE' ? 'active en production' : 'brouillon à valider'}',
          ),
          title('Fiche proposée à la cuisine'),
          Text(_text(proposal['description'])),
          Text(_text(proposal['portion'])),
          Text(_text(proposal['caveat'])),
          for (final item in _rows(proposal['ingredients']))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '${item['name']} — ${item['quantity'] == null ? 'quantité à préciser' : '${item['quantity']} ${item['unit']} proposés'}\n${item['basis']}',
              ),
            ),
          Text(
            'Allergènes à confirmer : ${(proposal['allergensToConfirm'] as List? ?? []).isEmpty ? 'informations insuffisantes ; vérifier chaque ingrédient' : (proposal['allergensToConfirm'] as List).join(', ')}',
          ),
          title('Options et suppléments enregistrés'),
          for (final option in _rows(proposal['options']))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                '${option['group']} · ${option['label']} : ${option['priceDelta']} FCFA · ${option['available'] == true ? 'disponible' : 'indisponible'}',
              ),
            ),
          title('Photo à fournir'),
          Text(_text(proposal['photoBrief'])),
          title('Cuisine et livraison'),
          Text(
            '${_text(kitchen['name'])} · ${kitchen['active'] == true ? 'active' : 'inactive'}',
          ),
          Text(
            'Adresse : ${kitchen['address'] == '' ? 'à renseigner' : _text(kitchen['address'])}',
          ),
          Text('Capacité enregistrée : ${_text(kitchen['capacity'])}'),
          if (_rows(kitchen['schedules']).isEmpty)
            const Text('Horaires non renseignés.'),
          for (final slot in _rows(kitchen['schedules']))
            Text(
              '${slot['dayOfWeek'] is int && (slot['dayOfWeek'] as int) >= 1 && (slot['dayOfWeek'] as int) <= 7 ? kitchenDays[(slot['dayOfWeek'] as int) - 1] : 'Jour à vérifier'} : ${slot['opensAt']}–${slot['closesAt']} · ${slot['timezone']}',
            ),
          if (_rows(row['zones']).isEmpty)
            const Text('Aucune zone de livraison enregistrée.'),
          for (final zone in _rows(row['zones']))
            Text(
              '${zone['name']} : ${zone['served'] == true ? 'desservie' : 'non desservie'} · ${zone['deliveryFee']} FCFA · ${zone['etaMinutes']} min',
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: action(
              'Gérer la cuisine, les horaires et les zones',
              'kitchen',
            ),
          ),
          const SizedBox(height: 16),
          Text(_text(row['notice'])),
        ],
      ),
    );
  }
}
