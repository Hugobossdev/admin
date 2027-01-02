import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../shell/kitchen_selector.dart';
import 'catalog_advanced.dart';
import 'catalog_editor.dart';
import 'catalog_preparation.dart';
import 'configuration/configuration_editor.dart';
import 'option_availability.dart';
import 'preparation_actions.dart';
import 'record_history.dart';

enum DishTab { infos, options, publication, history }

/// Ouvre la fiche d'un plat (création quand [productId] est null). Renvoie
/// `true` quand quelque chose a été enregistré : l'appelant recharge sa liste.
Future<bool> showDishSheet(
  BuildContext context, {
  required AdminApiClient api,
  String? productId,
  DishTab initialTab = DishTab.infos,
  required String? kitchenId,
  List<AdminCategoryRecord> categories = const [],
  String? notice,
}) async {
  final result = await showDialog<Object>(
    context: context,
    barrierDismissible: false,
    builder: (_) => DishSheet(
      api: api,
      productId: productId,
      initialTab: initialTab,
      kitchenId: kitchenId,
      categories: categories,
      notice: notice,
    ),
  );
  // Une chaîne est l'identifiant d'une copie à ouvrir aussitôt.
  if (result is String && context.mounted) {
    await showDishSheet(
      context,
      api: api,
      productId: result,
      kitchenId: kitchenId,
      categories: categories,
      notice: 'Copie créée en brouillon',
    );
    return true;
  }
  return result == true;
}

/// La boîte « Archiver <nom> ? » avec motif ; `true` si le plat est archivé.
Future<bool> archiveDish(
  BuildContext context,
  AdminApiClient api,
  AdminProductRecord product,
) async {
  final reason = TextEditingController();
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text('Archiver ${product.name} ?'),
      content: TextField(
        controller: reason,
        minLines: 2,
        maxLines: 4,
        decoration: const InputDecoration(labelText: 'Motif obligatoire'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: () => reason.text.trim().length < 3
              ? null
              : Navigator.pop(dialogContext, true),
          child: const Text('Archiver'),
        ),
      ],
    ),
  );
  final reasonValue = reason.text.trim();
  reason.dispose();
  if (confirmed != true) return false;
  try {
    await api.archiveProduct(product.id, reasonValue);
    return true;
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            e is AdminApiException ? e.message : 'Article non archivé',
          ),
        ),
      );
    }
    return false;
  }
}

/// La cuisine qui proposera aussi le plat, et le motif ; null si abandonné.
Future<({AdminDashboardKitchen kitchen, String reason})?> _chooseKitchen(
  BuildContext context,
  List<AdminDashboardKitchen> kitchens,
) {
  final form = GlobalKey<FormState>();
  AdminDashboardKitchen? kitchen;
  var reason = '';
  return showDialog(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Proposer dans une autre cuisine'),
      content: SizedBox(
        width: 460,
        child: Form(
          key: form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Un brouillon lié est créé dans cette cuisine. Son prix, son stock, sa recette et sa publication restent à compléter là-bas.',
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Cuisine'),
                  items: [
                    for (final k in kitchens)
                      DropdownMenuItem(
                        value: k.id,
                        child: Text(kitchenShortName(k.name)),
                      ),
                  ],
                  onChanged: (id) =>
                      kitchen = kitchens.firstWhere((k) => k.id == id),
                  validator: (id) => id == null ? 'Choisis une cuisine' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  decoration: const InputDecoration(
                    labelText: 'Motif obligatoire',
                  ),
                  maxLength: 500,
                  onChanged: (value) => reason = value.trim(),
                  validator: (value) => (value ?? '').trim().length < 3
                      ? '3 caractères minimum'
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Annuler'),
        ),
        FilledButton(
          onPressed: () {
            if (form.currentState!.validate()) {
              Navigator.pop(dialogContext, (kitchen: kitchen!, reason: reason));
            }
          },
          child: const Text('Créer le brouillon'),
        ),
      ],
    ),
  );
}

class DishSheet extends StatefulWidget {
  const DishSheet({
    super.key,
    required this.api,
    this.productId,
    this.initialTab = DishTab.infos,
    required this.kitchenId,
    this.categories = const [],
    this.notice,
  });
  final AdminApiClient api;
  final String? productId;
  final DishTab initialTab;
  final String? kitchenId;
  final List<AdminCategoryRecord> categories;

  /// Message affiché dans la fiche à son ouverture.
  final String? notice;
  @override
  State<DishSheet> createState() => _DishSheetState();
}

class _DishSheetState extends State<DishSheet> {
  late String? id = widget.productId;
  late DishTab tab = id == null ? DishTab.infos : widget.initialTab;
  Map<String, dynamic>? raw, preparation;
  String? error;
  bool loading = false, dirty = false, saved = false, busy = false;

  /// Messagerie propre à la fiche : celle de la page est cachée sous la boîte.
  final messenger = GlobalKey<ScaffoldMessengerState>();
  bool get unloaded => raw == null && id != null;

  void say(String text) =>
      messenger.currentState?.showSnackBar(SnackBar(content: Text(text)));

  /// Change à chaque relecture : les éditeurs repartent de la nouvelle version.
  int generation = 0;

  AdminApiClient get api => widget.api;
  AdminProductRecord? get product =>
      raw == null ? null : AdminProductRecord.fromJson(raw!);
  bool get global => api.kitchenScope.selectedId == null;
  bool get readOnly => global || raw?['status'] == 'ARCHIVED';
  bool get canWrite => api.allows('catalog.write') && !global;

  late final int revision;
  Route<dynamic>? route;

  /// Changer de cuisine ferme la fiche (et toute boîte ouverte dessus) : elle
  /// ne doit plus écrire ailleurs.
  void scopeChanged() {
    if (!mounted || api.kitchenScope.revision == revision) return;
    // Hors de la notification : le navigateur peut être verrouillé ou la fiche
    // déjà fermée par un autre écouteur.
    scheduleMicrotask(() {
      final nav = route?.navigator;
      if (!mounted || route?.isActive != true || nav == null) return;
      nav.popUntil((r) => r == route);
      nav.pop(saved);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    route ??= ModalRoute.of(context);
  }

  @override
  void initState() {
    super.initState();
    revision = api.kitchenScope.revision;
    api.kitchenScope.addListener(scopeChanged);
    if (id != null) reload();
    final notice = widget.notice;
    if (notice != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => say(notice));
    }
  }

  @override
  void dispose() {
    api.kitchenScope.removeListener(scopeChanged);
    super.dispose();
  }

  Future<void> reload() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final value = await api.get(
        '/admin/catalog/products/$id',
        authenticated: true,
      );
      if (value is! Map<String, dynamic> || value['id'] != id) {
        throw const FormatException();
      }
      Map<String, dynamic>? row;
      try {
        final r = await api.get(
          '/admin/catalog/products/$id/preparation',
          authenticated: true,
        );
        if (r is Map<String, dynamic> && r['id'] == id) row = r;
      } catch (_) {
        // Le bilan manquant n'empêche pas d'éditer le plat.
      }
      if (!mounted) return;
      setState(() {
        raw = value;
        preparation = row;
        generation++;
        dirty = false;
      });
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is AdminApiException
              ? e.message
              : 'Plat illisible. Réessayez.',
        );
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> onSaved(String savedId) async {
    final created = id == null;
    saved = true;
    dirty = false;
    id = savedId;
    say('Plat enregistré');
    await reload();
    if (created && mounted && raw != null) {
      setState(() => tab = DishTab.options);
    }
  }

  void onDirty(bool value) => dirty = value;

  Future<bool> confirmLeave() async {
    if (!dirty) return true;
    final leave = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Modifications non enregistrées'),
        content: const Text('Les changements de cet onglet seront perdus.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Rester'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Quitter sans enregistrer'),
          ),
        ],
      ),
    );
    return leave == true;
  }

  Future<void> show(DishTab next) async {
    if (next == tab || !await confirmLeave() || !mounted) return;
    // Le message concernait l'onglet quitté ; il ne doit pas masquer les boutons du suivant.
    messenger.currentState?.hideCurrentSnackBar();
    setState(() {
      dirty = false;
      tab = next;
    });
  }

  Future<void> close() async {
    if (await confirmLeave() && mounted) Navigator.pop(context, saved);
  }

  Future<void> duplicate() async {
    if (!await confirmLeave() || !mounted) return;
    setState(() => busy = true);
    try {
      final copy = await api.duplicateProduct(id!);
      if (mounted) Navigator.pop(context, copy.id);
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is AdminApiException
              ? e.message
              : 'Copie non confirmée. Réessayez.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  List<AdminDashboardKitchen> get otherKitchens => api.kitchenScope.kitchens
      .where((k) => k.id != raw?['kitchenId'])
      .toList();

  /// Le brouillon n'est pas ouvert : la fiche n'écrit que dans la cuisine affichée.
  Future<void> offerElsewhere() async {
    if (!await confirmLeave() || !mounted) return;
    final choice = await _chooseKitchen(context, otherKitchens);
    if (choice == null || !mounted) return;
    setState(() => busy = true);
    try {
      await api.offerProductInKitchen(
        id!,
        targetKitchenId: choice.kitchen.id,
        reason: choice.reason,
      );
      say(
        'Brouillon créé dans ${kitchenShortName(choice.kitchen.name)}. Affiche cette cuisine pour le compléter et le publier.',
      );
      await reload();
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is AdminApiException
              ? e.message
              : 'Brouillon non confirmé. Réessayez.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> archive() async {
    if (!await confirmLeave() || !mounted) return;
    if (await archiveDish(context, api, product!) && mounted) {
      saved = true;
      await reload();
    }
  }

  Future<void> setAvailable(bool value) async {
    if (!await confirmLeave() || !mounted) return;
    setState(() => busy = true);
    try {
      await api.setProductAvailability(id!, value);
      saved = true;
      await reload();
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is AdminApiException
              ? e.message
              : 'Disponibilité non modifiée.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> correct(String target) async {
    if (!await confirmLeave() || !mounted) return;
    final next = switch (target) {
      'product' => DishTab.infos,
      'configuration' => DishTab.options,
      'advanced' => DishTab.publication,
      _ => null,
    };
    if (next != null) {
      setState(() {
        dirty = false;
        tab = next;
      });
      return;
    }
    try {
      await correctPreparation(context, api, preparation!, target);
      if (mounted) await reload();
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is AdminApiException
              ? e.message
              : 'Le formulaire est indisponible. Réessayez.',
        );
      }
    }
  }

  Future<void> optionAvailability() async {
    if (!await confirmLeave() || !mounted) return;
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) => OptionAvailabilityDialog(api: api, product: product!),
    );
    if (changed == true && mounted) {
      saved = true;
      await reload();
    }
  }

  String get statusLabel => switch (raw?['status']) {
    'ACTIVE' => 'Publié',
    'ARCHIVED' => 'Archivé',
    _ => 'Brouillon',
  };

  Widget header() {
    final kitchen = api.kitchenScope.nameOf(
      raw?['kitchenId'] as String? ?? widget.kitchenId,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 8, 0),
      child: Row(
        children: [
          Expanded(
            child: Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  raw?['name'] as String? ?? 'Nouvel article',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                if (raw != null) Chip(label: Text(statusLabel)),
                if (kitchen != null) Text(kitchenShortName(kitchen)),
                if (raw != null &&
                    canWrite &&
                    raw!['status'] != 'ARCHIVED' &&
                    otherKitchens.isNotEmpty)
                  TextButton.icon(
                    onPressed: busy ? null : offerElsewhere,
                    icon: const Icon(Icons.storefront_outlined),
                    label: const Text('Proposer dans une autre cuisine'),
                  ),
              ],
            ),
          ),
          if (raw != null && canWrite)
            TextButton.icon(
              onPressed: busy ? null : duplicate,
              icon: const Icon(Icons.copy_outlined),
              label: const Text('Dupliquer'),
            ),
          if (raw != null && canWrite && raw!['status'] != 'ARCHIVED')
            TextButton.icon(
              onPressed: busy ? null : archive,
              icon: const Icon(Icons.archive_outlined),
              label: const Text('Archiver'),
            ),
          IconButton(
            tooltip: 'Fermer',
            onPressed: close,
            icon: const Icon(Icons.close),
          ),
        ],
      ),
    );
  }

  Widget tabs() => Padding(
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SegmentedButton<DishTab>(
          // Quatre parts égales : tient sans défiler dès 360 px.
          expandedInsets: EdgeInsets.zero,
          showSelectedIcon: false,
          segments: [
            for (final (value, label) in const [
              (DishTab.infos, 'Infos'),
              (DishTab.options, 'Options'),
              (DishTab.publication, 'Publication'),
              (DishTab.history, 'Historique'),
            ])
              ButtonSegment(
                value: value,
                label: Text(label),
                enabled: value == DishTab.infos || raw != null,
              ),
          ],
          selected: {tab},
          onSelectionChanged: (s) => show(s.first),
        ),
        if (id == null)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('Enregistre d\'abord les infos du plat'),
          ),
        if (loading) const LinearProgressIndicator(),
        if (error != null && !unloaded)
          Semantics(
            liveRegion: true,
            child: Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
      ],
    ),
  );

  Widget infos() {
    final record = product;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (record != null && api.allows('catalog.availability'))
          SwitchListTile(
            title: const Text('Disponible'),
            value: record.available,
            onChanged: readOnly || busy ? null : setAvailable,
          ),
        Expanded(
          child: CatalogEditorDialog(
            key: ValueKey('infos$generation'),
            api: api,
            kind: CatalogEditorKind.product,
            kitchenId: widget.kitchenId,
            product: record,
            categories: widget.categories,
            embedded: true,
            readOnly: record != null && readOnly,
            onSaved: onSaved,
            onDirtyChanged: onDirty,
          ),
        ),
      ],
    );
  }

  Widget publication() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(
        child: CatalogAdvancedDialog(
          key: ValueKey('advanced$generation'),
          api: api,
          product: raw!,
          embedded: true,
          onSaved: onSaved,
          onDirtyChanged: onDirty,
        ),
      ),
      if (product!.modifierGroups.isNotEmpty)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: readOnly || busy ? null : optionAvailability,
            icon: const Icon(Icons.toggle_on_outlined),
            label: const Text('Ruptures d\'options'),
          ),
        ),
      const Divider(),
      Expanded(
        child: preparation == null
            ? const Center(child: Text('Bilan de mise en vente indisponible.'))
            : CatalogPreparationDetail(
                key: ValueKey('preparation$generation'),
                api: api,
                row: preparation!,
                embedded: true,
                onCorrect: correct,
              ),
      ),
    ],
  );

  Widget body() {
    if (unloaded) {
      // Après une création, `id` est déjà celui du plat : Réessayer relit, ne recrée jamais.
      if (error == null || loading) return const SizedBox.shrink();
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(onPressed: reload, child: const Text('Réessayer')),
          ],
        ),
      );
    }
    return switch (tab) {
      DishTab.infos => infos(),
      DishTab.options => ConfigurationEditor(
        key: ValueKey('options$generation'),
        api: api,
        product: product!,
        embedded: true,
        onSaved: onSaved,
        onDirtyChanged: onDirty,
      ),
      DishTab.publication => publication(),
      DishTab.history => RecordHistory(
        key: ValueKey('history$generation'),
        api: api,
        id: id!,
        catalog: true,
        embedded: true,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header(),
        tabs(),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: body(),
          ),
        ),
      ],
    );
    final content = ScaffoldMessenger(
      key: messenger,
      child: Scaffold(backgroundColor: Colors.transparent, body: column),
    );
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) close();
      },
      child: MediaQuery.sizeOf(context).width < 720
          ? Dialog.fullscreen(child: Material(child: content))
          : Dialog(
              insetPadding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1100),
                child: content,
              ),
            ),
    );
  }
}
