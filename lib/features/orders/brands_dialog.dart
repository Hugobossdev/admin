import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../ui/admin_tokens.dart';

/// Marque retenue pour un article ; `id` nul = aucune marque.
typedef BrandChoice = ({String? id, String? name});

typedef _Brand = ({String id, String name, int productCount});

/// Choisir la marque d'un article et, avec le droit d'écrire le catalogue,
/// créer, renommer ou supprimer des marques. Rend le choix, ou `null` si
/// rien ne doit changer sur l'article.
class BrandsDialog extends StatefulWidget {
  const BrandsDialog({super.key, required this.api, this.selectedId});
  final AdminApiClient api;
  final String? selectedId;
  @override
  State<BrandsDialog> createState() => _BrandsDialogState();
}

class _BrandsDialogState extends State<BrandsDialog> {
  static const path = '/admin/catalog/brands';
  final name = TextEditingController();
  List<_Brand>? brands;
  String? selected, error;
  bool busy = false, lostSelection = false, changed = false;

  // Le serveur réserve l'écriture des marques au rôle ADMIN, comme pour les catégories.
  bool get canManage =>
      widget.api.allows('catalog.write') &&
      widget.api.kitchenScope.globalAllowed;

  @override
  void initState() {
    super.initState();
    selected = widget.selectedId;
    load();
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  String message(Object exception, {bool loading = false}) =>
      exception is AdminApiException
      ? (loading && exception.statusCode == 404
            ? 'Le serveur ne propose pas encore les marques.'
            : exception.message)
      : 'Action impossible. Vérifie le réseau puis réessaie.';

  Future<void> load() async {
    try {
      final data = await widget.api.get(path, authenticated: true);
      final rows = [
        for (final raw in (data as Map)['items'] as List)
          (
            id: '${raw['id']}',
            name: '${raw['name']}',
            productCount: (raw['productCount'] as num?)?.toInt() ?? 0,
          ),
      ];
      if (!mounted) return;
      setState(() {
        brands = rows;
        // La marque de l'article a pu être supprimée, ici ou par quelqu'un d'autre.
        if (selected != null && !rows.any((b) => b.id == selected)) {
          selected = null;
          lostSelection = widget.selectedId != null;
        }
      });
    } catch (exception) {
      if (mounted) setState(() => error = message(exception, loading: true));
    }
  }

  /// Une écriture puis la relecture de la liste ; rend `true` si elle a réussi.
  Future<bool> write(Future<dynamic> Function() action) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
      changed = true;
      await load();
      return true;
    } catch (exception) {
      if (mounted) setState(() => error = message(exception));
      return false;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> add() async {
    final body = {'name': name.text.trim()};
    if (await write(
          () => widget.api.post(path, authenticated: true, body: body),
        ) &&
        mounted) {
      setState(name.clear);
    }
  }

  Future<void> rename(_Brand brand) async {
    var typed = brand.name;
    final next = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Renommer la marque'),
        content: TextFormField(
          initialValue: brand.name,
          onChanged: (value) => typed = value,
          autofocus: true,
          maxLength: 60,
          decoration: const InputDecoration(labelText: 'Nouveau nom'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, typed.trim()),
            child: const Text('Renommer'),
          ),
        ],
      ),
    );
    if (next == null || next.length < 2 || next == brand.name || !mounted) {
      return;
    }
    await write(
      () => widget.api.put(
        '$path/${brand.id}',
        authenticated: true,
        body: {'name': next},
      ),
    );
  }

  Future<void> remove(_Brand brand) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Supprimer « ${brand.name} » ?'),
        content: Text(switch (brand.productCount) {
          0 => 'Aucun article ne porte cette marque.',
          1 => 'Son article restera au catalogue, sans marque.',
          final n => 'Ses $n articles resteront au catalogue, sans marque.',
        }),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Garder'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await write(
      () => widget.api.delete('$path/${brand.id}', authenticated: true),
    );
  }

  Widget row(String? id, String label, {String? detail, _Brand? brand}) {
    final chosen = selected == id;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: chosen,
      child: ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        leading: Icon(
          chosen ? Icons.radio_button_checked : Icons.radio_button_unchecked,
          color: chosen ? AdminColors.action : AdminColors.muted,
        ),
        title: Text(label),
        subtitle: detail == null ? null : Text(detail),
        onTap: busy ? null : () => setState(() => selected = id),
        trailing: brand == null || !canManage
            ? null
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Renommer ${brand.name}',
                    onPressed: busy ? null : () => rename(brand),
                    icon: const Icon(Icons.edit_outlined),
                  ),
                  IconButton(
                    tooltip: 'Supprimer ${brand.name}',
                    onPressed: busy ? null : () => remove(brand),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = brands;
    return AlertDialog(
      scrollable: true,
      title: const Text('Marques'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (list == null && error == null)
              const Center(child: CircularProgressIndicator()),
            if (list != null) ...[
              row(null, 'Aucune'),
              for (final brand in list)
                row(
                  brand.id,
                  brand.name,
                  brand: brand,
                  detail: switch (brand.productCount) {
                    0 => 'Aucun article',
                    1 => '1 article',
                    final n => '$n articles',
                  },
                ),
              if (canManage)
                Padding(
                  padding: const EdgeInsets.only(top: AdminSpace.l),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: name,
                          enabled: !busy,
                          maxLength: 60,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Nouvelle marque',
                          ),
                        ),
                      ),
                      const SizedBox(width: AdminSpace.m),
                      FilledButton(
                        onPressed: busy || name.text.trim().length < 2
                            ? null
                            : add,
                        child: const Text('Ajouter'),
                      ),
                    ],
                  ),
                ),
            ],
            if (error != null)
              Semantics(
                liveRegion: true,
                child: Padding(
                  padding: const EdgeInsets.only(top: AdminSpace.s),
                  child: Text(
                    error!,
                    style: const TextStyle(color: AdminColors.errorText),
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          // Sans validation, la fiche apprend quand même que sa marque a
          // disparu ou changé de nom.
          onPressed: busy
              ? null
              : () {
                  final original = list
                      ?.where((b) => b.id == widget.selectedId)
                      .firstOrNull;
                  Navigator.pop<BrandChoice>(
                    context,
                    lostSelection
                        ? (id: null, name: null)
                        : changed && original != null
                        ? (id: original.id, name: original.name)
                        : null,
                  );
                },
          child: const Text('Annuler'),
        ),
        if (list != null)
          FilledButton(
            onPressed: busy
                ? null
                : () => Navigator.pop<BrandChoice>(context, (
                    id: selected,
                    name: list.where((b) => b.id == selected).firstOrNull?.name,
                  )),
            child: const Text('Valider'),
          ),
      ],
    );
  }
}
