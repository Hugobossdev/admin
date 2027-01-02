import 'dart:convert';

import 'brands_dialog.dart';
import 'catalog_image.dart';
import 'embedded_editor.dart';
import 'product_variants_editor.dart';
import 'recipe_selection_editor.dart';

import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../ui/admin_tokens.dart';

enum CatalogEditorKind { product, category, recipe }

/// The simple editors share the same version, conflict and uncertain-write flow.
/// Their server DTOs and permissions remain distinct.
class CatalogEditorDialog extends StatefulWidget {
  const CatalogEditorDialog({
    super.key,
    required this.api,
    required this.kind,
    required this.kitchenId,
    this.product,
    this.category,
    this.recipe,
    this.categories = const [],
    this.products = const [],
    this.ingredients = const [],
    this.imagePicker = pickCatalogImage,
    this.embedded = false,
    this.onSaved,
    this.onDirtyChanged,
    this.readOnly = false,
  });
  final AdminApiClient api;
  final CatalogEditorKind kind;
  final String? kitchenId;
  final AdminProductRecord? product;
  final AdminCategoryRecord? category;
  final AdminRecipeRecord? recipe;
  final List<AdminCategoryRecord> categories;
  final List<AdminProductRecord> products;
  final List<AdminIngredientRecord> ingredients;

  /// Sélection locale d'une photo (remplaçable dans les tests).
  final CatalogImagePicker imagePicker;

  /// Intégré dans une fiche : ni cadre de dialogue ni bouton Fermer ; le succès
  /// est signalé par [onSaved] (identifiant du plat) au lieu de `Navigator.pop`.
  final bool embedded;
  final ValueChanged<String>? onSaved;
  final ValueChanged<bool>? onDirtyChanged;

  /// Consultation seule (plat archivé, vue globale) : champs figés, sans
  /// bouton d'enregistrement.
  final bool readOnly;

  @override
  State<CatalogEditorDialog> createState() => _CatalogEditorDialogState();
}

class _RecipeLine {
  _RecipeLine(this.id, String value)
    : quantity = TextEditingController(text: value);
  String? id;
  final TextEditingController quantity;
}

class _CatalogEditorDialogState extends State<CatalogEditorDialog>
    with DirtyReporter<CatalogEditorDialog> {
  final form = GlobalKey<FormState>();
  final inputs = <String, TextEditingController>{};
  final lines = <_RecipeLine>[];
  final variants = <Map<String, dynamic>>[];
  final selectionRules = <Map<String, dynamic>>[];
  String selectionMode = 'BASE_ONLY';
  String recipeStatus = 'DRAFT';
  late final int revision, session;
  late final String path;
  String? categoryId, productId, error;

  // La marque n'est envoyée que si on y a touché : un serveur ancien ou une
  // fiche simplement rouverte ne la modifie jamais.
  String? brandId, brandName;
  bool brandTouched = false;
  bool usesKitchenSlot = true;
  bool busy = false, conflict = false;
  String? previewImage;
  bool uploading = false;
  String? uploadError;

  String? get imageKitchenId => widget.kind == CatalogEditorKind.product
      ? widget.product?.kitchenId ?? widget.kitchenId
      : widget.api.kitchenScope.selectedId ?? widget.kitchenId;

  Future<void> chooseImage() async {
    final kitchen = imageKitchenId;
    if (kitchen == null) {
      setState(
        () =>
            uploadError = 'Sélectionnez une cuisine avant d’envoyer une photo.',
      );
      return;
    }
    setState(() {
      uploading = true;
      uploadError = null;
    });
    try {
      final picked = await widget.imagePicker();
      if (picked == null) return;
      final url = await uploadCatalogImage(
        widget.api,
        kitchenId: kitchen,
        image: picked,
      );
      if (!mounted) return;
      setState(() {
        inputs['imageUrl']!.text = url;
        previewImage = url;
      });
    } catch (e) {
      if (mounted) {
        setState(
          () => uploadError = e is AdminApiException
              ? e.message
              : e is FormatException
              ? e.message
              : 'Photo non envoyée ; vos saisies sont conservées.',
        );
      }
    } finally {
      if (mounted) setState(() => uploading = false);
    }
  }

  List<Widget> photoField(String label) => [
    TextFormField(
      controller: inputs['imageUrl'],
      enabled: !locked && !uploading,
      decoration: InputDecoration(
        labelText: label,
        helperText: 'Facultatif. Choisissez une photo JPEG ou PNG (5 Mo max.) ou collez une adresse HTTPS ; vide pour retirer l’image.',
        helperMaxLines: 3,
      ),
      validator: (v) {
        if (v == null || v.trim().isEmpty) return null;
        final uri = Uri.tryParse(v.trim());
        return v.length > 2000 ||
                uri == null ||
                uri.host.isEmpty ||
                uri.userInfo.isNotEmpty ||
                (uri.scheme != 'https' &&
                    !(uri.scheme == 'http' &&
                        ['localhost', '127.0.0.1'].contains(uri.host)))
            ? 'Adresse HTTPS valide requise.'
            : null;
      },
    ),
    Wrap(
      spacing: 8,
      children: [
        TextButton.icon(
          onPressed: locked || uploading ? null : chooseImage,
          icon: const Icon(Icons.upload_file_outlined),
          label: Text(uploading ? 'Envoi en cours…' : 'Choisir une photo'),
        ),
        TextButton.icon(
          onPressed: locked || uploading
              ? null
              : () => setState(() => previewImage = value('imageUrl')),
          icon: const Icon(Icons.image_outlined),
          label: const Text('Afficher l’aperçu'),
        ),
      ],
    ),
    if (uploading) const LinearProgressIndicator(),
    if (uploadError != null)
      Text(uploadError!, style: const TextStyle(color: AdminColors.errorText)),
    if (previewImage != null && previewImage!.isNotEmpty)
      CatalogImage(
        api: widget.api,
        url: previewImage!,
        height: 160,
        fit: BoxFit.contain,
        fallback: const Text(
          'Photo inaccessible. Vérifiez l’adresse et les droits d’accès ; vos saisies sont conservées.',
        ),
      ),
  ];

  String? get id => switch (widget.kind) {
    CatalogEditorKind.product => widget.product?.id,
    CatalogEditorKind.category => widget.category?.id,
    CatalogEditorKind.recipe => widget.recipe?.id,
  };
  String get permission => widget.kind == CatalogEditorKind.recipe
      ? 'inventory.write'
      : 'catalog.write';
  bool get current =>
      mounted &&
      widget.api.sessionVersion.value == session &&
      widget.api.kitchenScope.revision == revision &&
      widget.api.allows(permission);
  AdminCatalogWrite? get pending => widget.api.pendingCatalogWrite(path);
  bool get locked =>
      widget.readOnly || busy || conflict || !current || pending != null;

  @override
  void initState() {
    super.initState();
    revision = widget.api.kitchenScope.revision;
    session = widget.api.sessionVersion.value;
    final resource = switch (widget.kind) {
      CatalogEditorKind.product => '/admin/catalog/products',
      CatalogEditorKind.category => '/admin/catalog/categories',
      CatalogEditorKind.recipe => '/admin/recipes',
    };
    path = '$resource${id == null ? '' : '/$id'}';
    final initial =
        pending?.body ??
        switch (widget.kind) {
          CatalogEditorKind.product => {
            'name': widget.product?.name ?? '',
            'basePriceMinor': widget.product?.basePriceMinor ?? '',
            'prepMinutes': widget.product?.prepMinutes ?? '',
            'description': widget.product?.description ?? '',
            'categoryId': widget.product?.categoryId,
            'imageUrl': widget.product?.imageUrl,
            'variants':
                widget.product?.toPayload(
                  kitchenId: widget.product!.kitchenId,
                )['variants'] ??
                [],
          },
          CatalogEditorKind.category => {
            'name': widget.category?.name ?? '',
            'sortOrder': widget.category?.sortOrder ?? 0,
            'imageUrl': widget.category?.imageUrl,
          },
          CatalogEditorKind.recipe => {
            'status': widget.recipe?.status ?? 'DRAFT',
            'name': widget.recipe?.name ?? '',
            'instructions': widget.recipe?.instructions ?? '',
            'productId':
                widget.recipe?.productId ?? widget.products.firstOrNull?.id,
            'ingredients': widget.recipe?.ingredients ?? [],
            'selectionMode': widget.recipe?.selectionMode ?? 'BASE_ONLY',
            'selectionRules': widget.recipe?.selectionRules ?? [],
          },
        };
    for (final key in [
      'name',
      'basePriceMinor',
      'prepMinutes',
      'description',
      'sortOrder',
      'instructions',
      'reason',
      'imageUrl',
    ]) {
      inputs[key] = TextEditingController(text: '${initial[key] ?? ''}');
    }
    variants.addAll(
      (jsonDecode(jsonEncode(initial['variants'] ?? [])) as List)
          .cast<Map<String, dynamic>>(),
    );
    selectionRules.addAll(
      (jsonDecode(jsonEncode(initial['selectionRules'] ?? [])) as List)
          .cast<Map<String, dynamic>>(),
    );
    selectionMode = initial['selectionMode'] as String? ?? 'BASE_ONLY';
    recipeStatus = initial['status'] as String? ?? 'DRAFT';
    categoryId = initial['categoryId'] as String?;
    usesKitchenSlot =
        initial['usesKitchenSlot'] as bool? ??
        widget.category?.usesKitchenSlot ??
        true;
    brandId = widget.product?.brandId;
    brandName = widget.product?.brandName;
    productId = initial['productId'] as String?;
    for (final line in (initial['ingredients'] as List? ?? [])) {
      lines.add(
        _RecipeLine(line['ingredientId'] as String?, '${line['quantity']}'),
      );
    }
    if (lines.isEmpty) lines.add(_RecipeLine(null, ''));
    widget.api.kitchenScope.addListener(contextChanged);
    widget.api.sessionVersion.addListener(contextChanged);
  }

  void contextChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.api.kitchenScope.removeListener(contextChanged);
    widget.api.sessionVersion.removeListener(contextChanged);
    for (final c in inputs.values) {
      c.dispose();
    }
    for (final line in lines) {
      line.quantity.dispose();
    }
    super.dispose();
  }

  @override
  ValueChanged<bool>? get onDirtyChanged => widget.onDirtyChanged;

  @override
  String get dirtySignature => jsonEncode([
    for (final c in inputs.values) c.text,
    variants,
    selectionRules,
    [
      for (final l in lines) [l.id, l.quantity.text],
    ],
    selectionMode,
    recipeStatus,
    categoryId,
    productId,
    if (brandTouched) brandId ?? '',
  ]);

  String value(String key) => inputs[key]!.text.trim();
  String slug(String name) {
    final result = name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return result.isEmpty
        ? 'article-${DateTime.now().millisecondsSinceEpoch}'
        : result;
  }

  Map<String, dynamic> payload() {
    final reason = value('reason');
    switch (widget.kind) {
      case CatalogEditorKind.category:
        return {
          'name': value('name'),
          'slug': widget.category?.slug ?? slug(value('name')),
          'sortOrder': int.parse(value('sortOrder')),
          'imageUrl': value('imageUrl').isEmpty ? null : value('imageUrl'),
          // Envoyé seulement s'il change : un serveur ancien ne le connaît pas.
          if (usesKitchenSlot != (widget.category?.usesKitchenSlot ?? true))
            'usesKitchenSlot': usesKitchenSlot,
          'reason': reason,
          if (id != null)
            'expectedUpdatedAt': widget.category!.updatedAt!
                .toUtc()
                .toIso8601String(),
        };
      case CatalogEditorKind.recipe:
        return {
          'status': recipeStatus,
          'kitchenId': widget.recipe?.kitchenId ?? widget.kitchenId,
          'productId': productId,
          'name': value('name'),
          'instructions': value('instructions'),
          'ingredients': [
            for (final line in lines)
              {
                'ingredientId': line.id,
                'quantity': int.parse(line.quantity.text.trim()),
              },
          ],
          'selectionMode': selectionMode,
          'selectionRules': selectionMode == 'BY_SELECTION'
              ? selectionRules
              : [],
          'expectedVersion': widget.recipe?.version ?? 0,
          'reason': reason,
        };
      case CatalogEditorKind.product:
        return {
          if (widget.product != null)
            ...widget.product!.toPayload(kitchenId: widget.product!.kitchenId)
          else ...{
            'kitchenId': widget.kitchenId,
            'slug': slug(value('name')),
            'status': 'DRAFT',
            'available': false,
            'configurable': false,
            'allergens': [],
            'tags': [],
            'variants': [],
            'modifierGroups': [],
            'expectedVersion': 0,
          },
          'name': value('name'),
          'description': value('description'),
          'basePriceMinor': int.parse(value('basePriceMinor')),
          'prepMinutes': int.parse(value('prepMinutes')),
          'categoryId': categoryId,
          if (brandTouched) 'brandId': brandId,
          'imageUrl': value('imageUrl').isEmpty ? null : value('imageUrl'),
          'variants': variants,
          'reason': reason,
        };
    }
  }

  Future<void> submit({bool resume = false}) async {
    if (busy || conflict || !current || !widget.api.kitchenScope.canMutate) {
      return;
    }
    if (!resume && (pending != null || !form.currentState!.validate())) return;
    if (!resume &&
        id != null &&
        ((widget.kind == CatalogEditorKind.product &&
                widget.product!.version < 1) ||
            (widget.kind == CatalogEditorKind.recipe &&
                widget.recipe!.version < 1))) {
      setState(() {
        conflict = true;
        error = 'La version de cette fiche est absente. Ferme et recharge les données.';
      });
      return;
    }

    if (!resume &&
        widget.kind == CatalogEditorKind.category &&
        id != null &&
        widget.category!.updatedAt == null) {
      setState(() {
        conflict = true;
        error = 'La version de cette catégorie est absente. Ferme et recharge les données.';
      });
      return;
    }
    if (!resume &&
        widget.kind == CatalogEditorKind.recipe &&
        lines.map((l) => l.id).toSet().length != lines.length) {
      setState(
        () => error = 'Chaque ingrédient doit apparaître une seule fois.',
      );
      return;
    }
    if (!resume &&
        widget.kind == CatalogEditorKind.recipe &&
        recipeStatus == 'ACTIVE' &&
        selectionMode == 'BY_SELECTION') {
      final product = widget.products
          .where((p) => p.id == productId)
          .firstOrNull;
      final choices = [
        for (final v in product?.variants ?? <Map<String, dynamic>>[])
          'VARIANT:${v['id']}',
        for (final g in product?.modifierGroups ?? <Map<String, dynamic>>[])
          for (final o in g['options'] as List) 'OPTION:${o['id']}',
      ];
      final removals = [
        for (final r
            in product?.removableIngredients ?? <Map<String, dynamic>>[])
          'REMOVAL:${r['id']}',
      ];
      final rules = selectionRules
          .map((r) => '${r['kind']}:${r['selectionId']}')
          .toList();
      if (choices.any((c) => !rules.contains(c)) ||
          rules.any((r) => !choices.contains(r) && !removals.contains(r)) ||
          rules.toSet().length != rules.length) {
        setState(
          () => error = 'Avant activation, définissez une règle par variante et option. Retirez les règles obsolètes ou dupliquées. Une liste vide déclare explicitement une absence d’effet.',
        );
        return;
      }
    }
    final body = resume ? pending!.body : payload();
    setState(() {
      busy = true;
      error = null;
    });
    String? saved;
    try {
      switch (widget.kind) {
        case CatalogEditorKind.product:
          saved = (await widget.api.saveProduct(
            id: id,
            body: body,
            resume: resume,
          )).id;
        case CatalogEditorKind.category:
          await widget.api.saveCategory(id: id, body: body, resume: resume);
        case CatalogEditorKind.recipe:
          await widget.api.saveRecipe(id: id, body: body, resume: resume);
      }
      if (mounted && current) {
        if (widget.embedded) {
          markClean();
          widget.onSaved?.call(saved ?? productId ?? id ?? '');
        } else {
          Navigator.pop(context, true);
        }
      }
    } catch (exception) {
      if (current) {
        setState(() {
          conflict =
              exception is AdminApiException &&
              exception.statusCode == 409 &&
              pending == null;
          error = exception is AdminApiException
              ? exception.message
              : 'Enregistrement non confirmé.';
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget textInput(
    String key,
    String label, {
    int max = 160,
    int min = 1,
    int? integerMax,
    int integerMin = 0,
    int lines = 1,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      controller: inputs[key],
      enabled: !locked,
      maxLines: lines,
      keyboardType: integerMax == null
          ? TextInputType.text
          : TextInputType.number,
      decoration: InputDecoration(labelText: label, errorMaxLines: 3),
      validator: (text) {
        final v = (text ?? '').trim();
        if (integerMax != null) {
          final number = int.tryParse(v);
          return number == null || number < integerMin || number > integerMax
              ? 'Saisis un entier de $integerMin à $integerMax.'
              : null;
        }
        return v.length < min || v.length > max
            ? 'Saisis de $min à $max caractères.'
            : null;
      },
    ),
  );

  Widget recipeLine(_RecipeLine line) {
    final ingredient = DropdownButtonFormField<String>(
      key: ObjectKey(line),
      initialValue: line.id,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Ingrédient',
        errorMaxLines: 3,
      ),
      items: [
        if (line.id != null &&
            !widget.ingredients.any(
              (i) =>
                  i.id == line.id &&
                  i.kitchenId == (widget.recipe?.kitchenId ?? widget.kitchenId),
            ))
          DropdownMenuItem(
            value: line.id,
            child: const Text('Ingrédient de la recette'),
          ),
        for (final i in widget.ingredients.where(
          (i) => i.kitchenId == (widget.recipe?.kitchenId ?? widget.kitchenId),
        ))
          DropdownMenuItem(value: i.id, child: Text('${i.name} · ${i.unit}')),
      ],
      onChanged: locked ? null : (v) => setState(() => line.id = v),
      validator: (v) => v == null
          ? 'Choisis un ingrédient.'
          : !widget.ingredients.any(
              (i) =>
                  i.id == v &&
                  i.kitchenId == (widget.recipe?.kitchenId ?? widget.kitchenId),
            )
          ? 'Ingrédient absent ou hors cuisine.'
          : null,
    );
    final quantity = TextFormField(
      controller: line.quantity,
      enabled: !locked,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(
        label: const Text('Quantité par portion', maxLines: 2),
        helperText: widget.ingredients
            .where((i) => i.id == line.id)
            .firstOrNull
            ?.unit,
        errorMaxLines: 3,
      ),
      validator: (v) {
        final n = int.tryParse(v?.trim() ?? '');
        return n == null || n < 1 || n > 100000000
            ? 'Entier positif requis.'
            : null;
      },
    );
    final remove = IconButton(
      tooltip: 'Retirer',
      onPressed: locked || lines.length <= 1
          ? null
          : () => setState(() {
              lines.remove(line);
              WidgetsBinding.instance.addPostFrameCallback(
                (_) => line.quantity.dispose(),
              );
            }),
      icon: const Icon(Icons.remove_circle_outline),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: LayoutBuilder(
        builder: (context, constraints) => constraints.maxWidth < 400
            ? Column(
                children: [
                  ingredient,
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: quantity),
                      remove,
                    ],
                  ),
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: ingredient),
                  const SizedBox(width: 8),
                  SizedBox(width: 180, child: quantity),
                  remove,
                ],
              ),
      ),
    );
  }

  List<Widget> fields() => [
    textInput(
      'name',
      widget.kind == CatalogEditorKind.product
          ? 'Nom de l’article'
          : widget.kind == CatalogEditorKind.recipe
          ? 'Nom de la recette'
          : 'Nom',
      max: widget.kind == CatalogEditorKind.product ? 160 : 120,
    ),
    if (widget.kind == CatalogEditorKind.product) ...[
      DropdownButtonFormField<String>(
        initialValue: categoryId ?? '',
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Catégorie'),
        items: [
          const DropdownMenuItem(value: '', child: Text('Sans catégorie')),
          if (categoryId != null &&
              !widget.categories.any((c) => c.id == categoryId))
            DropdownMenuItem(
              value: categoryId,
              child: Text(widget.product?.categoryName ?? 'Catégorie actuelle'),
            ),
          for (final c in widget.categories)
            DropdownMenuItem(value: c.id, child: Text(c.name)),
        ],
        onChanged: locked
            ? null
            : (v) => setState(() => categoryId = v == '' ? null : v),
      ),
      const SizedBox(height: 12),
      // Wrap : sur un écran étroit, le bouton passe sous le nom de la marque.
      Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: AdminSpace.m,
        children: [
          Text(
            'Marque : ${brandName ?? (brandId == null ? 'Aucune' : 'définie')}',
          ),
          if (!locked)
            TextButton(
              onPressed: () async {
                final choice = await showDialog<BrandChoice>(
                  context: context,
                  barrierDismissible: false,
                  builder: (_) =>
                      BrandsDialog(api: widget.api, selectedId: brandId),
                );
                if (choice == null || !mounted) return;
                setState(() {
                  brandTouched = choice.id != widget.product?.brandId;
                  brandId = choice.id;
                  brandName = choice.name;
                });
              },
              child: const Text('Choisir une marque'),
            ),
        ],
      ),
      const SizedBox(height: 12),
      Text(
        'Cuisine de rattachement : ${widget.api.kitchenScope.kitchens.where((k) => k.id == (widget.product?.kitchenId ?? widget.kitchenId)).firstOrNull?.name ?? widget.product?.kitchenId ?? widget.kitchenId ?? 'à sélectionner'}',
      ),
      const SizedBox(height: 12),
      textInput('basePriceMinor', 'Prix XOF', integerMax: 100000000),
      textInput(
        'prepMinutes',
        'Préparation (minutes)',
        integerMin: 1,
        integerMax: 1440,
      ),
      textInput('description', 'Description', min: 0, max: 4000, lines: 3),
      ...photoField('Photo · adresse HTTPS'),
      const SizedBox(height: 16),
      ProductVariantsEditor(
        variants: variants,
        locked: locked,
        changed: () => setState(() {}),
      ),
    ],
    if (widget.kind == CatalogEditorKind.category)
      textInput('sortOrder', 'Ordre', integerMax: 10000),
    if (widget.kind == CatalogEditorKind.category)
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Prend une place en cuisine'),
        subtitle: const Text(
          'À désactiver pour les boissons : elles ne comptent pas dans les plats d’un créneau.',
        ),
        value: usesKitchenSlot,
        onChanged: locked ? null : (v) => setState(() => usesKitchenSlot = v),
      ),
    if (widget.kind == CatalogEditorKind.category)
      ...photoField('Image · adresse HTTPS'),
    if (widget.kind == CatalogEditorKind.recipe) ...[
      DropdownButtonFormField<String>(
        initialValue: recipeStatus,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'État de la recette'),
        items: const [
          DropdownMenuItem(value: 'DRAFT', child: Text('Brouillon')),
          DropdownMenuItem(
            value: 'ACTIVE',
            child: Text('Active en production'),
          ),
        ],
        onChanged: locked ? null : (v) => setState(() => recipeStatus = v!),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(
          recipeStatus == 'DRAFT'
              ? 'Brouillon : aucune réservation d’ingrédient à la commande. Valider les grammages, allergènes et stocks réels avant activation.'
              : 'Active : les commandes réservent les ingrédients de cette recette. Utiliser les quantités validées en cuisine.',
        ),
      ),
      DropdownButtonFormField<String>(
        initialValue: productId,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Produit fabriqué'),
        items: [
          if (productId != null &&
              !widget.products.any(
                (p) =>
                    p.id == productId &&
                    p.kitchenId ==
                        (widget.recipe?.kitchenId ?? widget.kitchenId) &&
                    p.status != 'ARCHIVED',
              ))
            DropdownMenuItem(
              value: productId,
              child: const Text('Produit de la recette'),
            ),
          for (final p in widget.products.where(
            (p) =>
                p.kitchenId == (widget.recipe?.kitchenId ?? widget.kitchenId) &&
                p.status != 'ARCHIVED',
          ))
            DropdownMenuItem(value: p.id, child: Text(p.name)),
        ],
        onChanged: locked || id != null
            ? null
            : (v) => setState(() => productId = v),
        validator: (v) => v == null ? 'Choisis le produit fabriqué.' : null,
      ),
      const SizedBox(height: 12),
      const Text(
        'Quantités en g, ml ou pièces par portion vendue. Décrivez le rendement et les pertes dans les instructions ; aucune conversion de lot n’est automatique. Les notes client restent des consignes : seules les règles par sélection changent les matières.',
      ),
      textInput(
        'instructions',
        'Instructions de production',
        max: 10000,
        lines: 3,
      ),
      const Text('Ingrédients de base · quantités par article'),
      for (final line in lines) recipeLine(line),
      OutlinedButton.icon(
        onPressed: locked || lines.length >= 100
            ? null
            : () => setState(() => lines.add(_RecipeLine(null, ''))),
        icon: const Icon(Icons.add),
        label: const Text('Ajouter un ingrédient'),
      ),
      RecipeSelectionEditor(
        product: widget.products.where((p) => p.id == productId).firstOrNull,
        ingredients: widget.ingredients
            .where(
              (i) =>
                  i.kitchenId == (widget.recipe?.kitchenId ?? widget.kitchenId),
            )
            .toList(),
        mode: selectionMode,
        rules: selectionRules,
        locked: locked,
        changeMode: (v) => setState(() => selectionMode = v),
        changed: () => setState(() {}),
      ),
      const SizedBox(height: 12),
    ],
    textInput('reason', 'Motif obligatoire', min: 3, max: 500, lines: 2),
  ];

  @override
  Widget build(BuildContext context) {
    final noun = switch (widget.kind) {
      CatalogEditorKind.product => 'l’article',
      CatalogEditorKind.category => 'la catégorie',
      CatalogEditorKind.recipe => 'la recette',
    };
    trackDirty();
    final unresolved = pending != null && !busy;
    final heading = id == null
        ? switch (widget.kind) {
            CatalogEditorKind.product => 'Nouvel article réel',
            CatalogEditorKind.category => 'Nouvelle catégorie',
            CatalogEditorKind.recipe => 'Nouvelle recette réelle',
          }
        : 'Modifier $noun';
    final content = SingleChildScrollView(
      child: Form(
        key: form,
        onChanged: widget.onDirtyChanged == null ? null : () => setState(() {}),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (busy) const LinearProgressIndicator(),
            if (!current)
              const Text(
                'La session, la cuisine ou les droits ont changé. Ferme ce formulaire et relis les données.',
              ),
            if (error != null)
              Semantics(
                liveRegion: true,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(error!),
                ),
              ),
            if (unresolved)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text(
                  'Résultat incertain. Vérifie l’enregistrement initial avant toute nouvelle modification. Les valeurs envoyées sont conservées.',
                ),
              ),
            if (conflict)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text(
                  'Ferme et recharge les données, puis ouvre une nouvelle édition.',
                ),
              ),
            ...fields(),
          ],
        ),
      ),
    );
    final save = !widget.readOnly && !conflict && current
        ? FilledButton(
            onPressed: busy || pending?.busy == true
                ? null
                : () => submit(resume: unresolved),
            child: Text(
              unresolved ? 'Vérifier l’enregistrement' : 'Enregistrer',
            ),
          )
        : null;
    if (widget.embedded) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: content),
          if (save != null)
            Align(alignment: Alignment.centerRight, child: save),
        ],
      );
    }
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: Text(heading),
        content: SizedBox(
          width: widget.kind == CatalogEditorKind.recipe ? 620 : 450,
          child: content,
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context, false),
            child: Text(
              conflict
                  ? 'Fermer et recharger'
                  : unresolved
                  ? 'Fermer et relire'
                  : 'Annuler',
            ),
          ),
          ?save,
        ],
      ),
    );
  }
}
