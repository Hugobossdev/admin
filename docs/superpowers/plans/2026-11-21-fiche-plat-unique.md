# Fiche plat unique — plan de mise en œuvre

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** une seule fenêtre à onglets (Infos · Options · Publication · Historique) pour gérer un plat, ouverte depuis le Catalogue et le Food Builder, avec Dupliquer et Archiver.

**Architecture:** côté backend, une seule nouvelle route transactionnelle `POST /admin/catalog/products/:id/duplicate`. Côté Admin, les éditeurs existants deviennent intégrables (sans cadre de dialogue) et sont assemblés dans `DishSheet` ; chaque onglet garde son propre enregistrement, la fiche relit le plat après chaque enregistrement. Les points d'entrée existants ouvrent tous `showDishSheet`.

**Tech Stack:** NestJS + Prisma + `node:test` (backend) ; Flutter Web / Dart + `flutter_test` + `MockClient` (Admin).

**Spec:** `docs/superpowers/specs/2026-11-21-fiche-plat-unique-design.md` (dépôt admin)

## Global Constraints

- Dépôts git séparés : `/home/hugo/Bureau/miadounou/backend` et `/home/hugo/Bureau/miadounou/admin`. Branche `feat/fiche-plat` créée depuis `main` dans chacun. Ne jamais pousser ; fusion seulement sur demande du propriétaire.
- Règles `express/AGENTS.md` : prix et validations côté serveur ; mutations idempotentes (`Idempotency-Key`) ; action auditée via `this.changed(...)` ; XOF entiers ; textes en français sans jargon ni tiret cadratin.
- Vue « Toutes les cuisines » (`kitchenScope.selectedId == null`) : fiche en lecture seule. Plat `ARCHIVED` : lecture seule, Dupliquer autorisé.
- Permissions inchangées : écriture `catalog.write`, disponibilité `catalog.availability` ; tout bouton non autorisé est masqué.
- Chaque onglet garde son enregistrement actuel (`PUT catalog/products/:id`, `PATCH .../configuration`, `PATCH .../advanced`, `POST .../publication`) ; pas de « Tout enregistrer ».
- Aucune nouvelle dépendance, aucune migration Prisma.
- Backend : `export PATH="$HOME/.nvm/versions/node/v22.23.4/bin:$PATH"` ; `npm run build` puis `node --test test/<fichier>` ; `npm test` avant le dernier commit backend ; `npx tsc --noEmit -p tsconfig.json`.
- Admin : `flutter analyze --no-pub --no-fatal-infos` sans erreur ni avertissement (les infos `material.dart` existent déjà) ; `flutter test --no-pub` vert ; `dart format` sur les fichiers modifiés seulement.
- Commits en français `type(portée): message`, jamais `git add -A` (fichiers non suivis du backend : `docs/superpowers/`, `scripts/*-tiama.cjs`).
- Chaque dépôt touché reçoit une entrée datée 2026-11-21 en tête de `docs/PROJECT_STATE.md` (format AGENTS.md §11) au dernier commit qui le concerne.

## Review Focus

1. Création dont le premier enregistrement échoue → les onglets Options, Publication, Historique restent grisés, aucun plat fantôme n'apparaît. (Test Task 4.)
2. Changement d'onglet ou fermeture avec des modifications non enregistrées → confirmation ; « Rester » garde la saisie. (Test Task 4.)
3. Enregistrer Options puis Infos sans fermer → pas de refus « Le produit a changé » : la fiche a relu la version. (Test Task 4.)
4. Plat archivé ouvert depuis le Catalogue → aucun bouton d'écriture, « Dupliquer » visible et fonctionnel. (Test Task 4.)
5. Duplication d'un plat gâteau ou avec conditions d'affichage → la copie reste valide, aucune référence vers les identifiants de l'original. (Test Task 1.)

---

### Task 1: Backend — duplication d'un plat

**Files:**
- Modify: `backend/src/modules/admin/admin.rules.ts` (nouvelle fonction pure)
- Modify: `backend/src/modules/admin/admin.service.ts` (près de `saveProduct`, l.593)
- Modify: `backend/src/modules/admin/admin.controller.ts` (près de `createProduct`, l.59)
- Create: `backend/test/catalog-duplicate.test.cjs`
- Regenerate: `backend/packages/api-contracts/core.openapi.json` (`npm run contracts:export`)

**Interfaces:**
- Produces: `export function duplicateCatalogProduct(source: { name: string; modifierGroups: unknown; removableIngredients: unknown; metadata: unknown; variants: { sku: string | null; [k: string]: unknown }[] }, newId: () => string): { name: string; modifierGroups: any[]; removableIngredients: any[]; metadata: Record<string, unknown>; variants: any[] }`
  - Nouveaux identifiants pour chaque groupe, option et ingrédient retirable ; table de correspondance ancien → nouveau.
  - Remplace par la correspondance : `id` des groupes et options, éléments de `visibleWhen[]` et `incompatibleWith[]` dans les groupes, `metadata.defaultsOnHold[]`, et toute chaîne égale à un ancien identifiant dans `metadata.cakeBuilder` (parcours profond). Les libellés ne sont jamais touchés.
  - `name` : `${name} (copie)`, tronqué pour rester ≤ 120 caractères (limite de `ProductDto.name` ; la vérifier dans `admin.dto.ts`, sinon prendre la sienne).
  - Métadonnées remises à zéro : `priceStatus: 'PROPOSED'`, `compositionStatus` supprimé, `allergensStatus: 'UNVERIFIED'`, `reviewRequired: true`, `autoDisabledByStock` et `stockStatus` supprimés ; `portion`, `cakeBuilder` et le reste conservés.
  - Variantes sans `id`, `sku` suffixé `-copie-<6 caractères>` (null reste null).
  - Ne modifie jamais `source`.
- Produces: `AdminService.duplicateProduct(actor: BusinessActor, id: string, key?: string): Promise<CatalogProductView>` — `requirePermission(actor, 'catalog.write')`, `this.product(tx, actor, id)` (portée cuisine), `this.kitchen(tx, actor, source.kitchenId, false)` ; crée le plat : même cuisine, catégorie, description, photo, prix, `prepMinutes`, étiquettes, `configurable`, `allergens` ; `status: 'DRAFT'`, `available: false`, `stockQuantity: 0`, `slug` nouveau unique (`${source.slug}-copie-${6 hex}`), `createdById: actor.id` ; variantes créées ; `validateCakePolicy` si `cakeBuilder` ; audit `this.changed(tx, actor, 'catalog.duplicated', newId, 'Duplication de « <nom> »', { kitchenId, sourceId })`. Statut source `ARCHIVED` accepté. Idempotence via `this.mutate(actor, 'catalog.duplicate', id, key, {}, apply)` quand `key` est fourni, `transact` sinon. P2002 → 409 comme `saveProduct`.
- Produces: route `@Post('catalog/products/:id/duplicate') @ApiOkResponse({ type: CatalogProductEnvelope }) @ApiHeader({ name: 'Idempotency-Key', required: true })` → `this.admin.duplicateProduct(a, id, key)`. Le droit `catalog.write` vient de `permissionForAdminRoute` (préfixe `/admin/catalog`, POST).

- [ ] **Step 1: Write the failing tests** (`catalog-duplicate.test.cjs`, style de `catalog-option-availability.test.cjs`)

```js
test('duplicateCatalogProduct renews every id and remaps references', () => {
  // source : groupe 'base' (options 'riz', 'attieke'), groupe 'extra' visibleWhen ['riz'],
  // option 'alloco' incompatibleWith ['attieke'], metadata { defaultsOnHold: ['riz'],
  // cakeBuilder: { messageOptionId: 'riz', decorationGroupId: 'extra', quoteSizeOptionIds: ['attieke'] },
  // priceStatus: 'CONFIRMED', compositionStatus: 'CONFIRMED', allergensStatus: 'VERIFIED', portion: '1 bol' },
  // removableIngredients [{ id: 'oignon', label: 'Oignon' }], variants [{ id: 'v1', sku: 'BOL-1', name: 'Grand' }]
  const before = structuredClone(source);
  let n = 0; const out = duplicateCatalogProduct(source, () => `n${++n}`);
  const ids = out.modifierGroups.flatMap(g => [g.id, ...g.options.map(o => o.id)]);
  assert.ok(ids.every(id => /^n\d+$/.test(id)));
  const riz = out.modifierGroups[0].options[0].id, attieke = out.modifierGroups[0].options[1].id;
  assert.deepEqual(out.modifierGroups[1].visibleWhen, [riz]);
  assert.deepEqual(out.modifierGroups[1].options.find(o => o.label === 'alloco').incompatibleWith, [attieke]);
  assert.deepEqual(out.metadata.defaultsOnHold, [riz]);
  assert.equal(out.metadata.cakeBuilder.messageOptionId, riz);
  assert.equal(out.metadata.cakeBuilder.decorationGroupId, out.modifierGroups[1].id);
  assert.deepEqual(out.metadata.cakeBuilder.quoteSizeOptionIds, [attieke]);
  assert.equal(out.modifierGroups[0].options[0].label, 'riz');
  assert.equal(out.metadata.priceStatus, 'PROPOSED');
  assert.equal(out.metadata.allergensStatus, 'UNVERIFIED');
  assert.equal(out.metadata.compositionStatus, undefined);
  assert.equal(out.metadata.portion, '1 bol');
  assert.equal(out.name, 'Bol (copie)');
  assert.notEqual(out.removableIngredients[0].id, 'oignon');
  assert.equal(out.variants[0].id, undefined);
  assert.match(out.variants[0].sku, /^BOL-1-copie-[0-9a-f]{6}$/);
  assert.deepEqual(source, before);
});

test('duplicateCatalogProduct truncates a long name', () => { /* nom de 120 car. → out.name.length <= 120 et finit par ' (copie)' */ });

test('duplicateProduct creates a draft copy in the same kitchen and audits it', async () => {
  // tx factice : product.findUnique → source ARCHIVED (kitchenId K), kitchen.findUnique → active,
  // product.create capture args, productVariant.create capture, changed capturé.
  // assert : create.data.status 'DRAFT', available false, stockQuantity 0, kitchenId K,
  // slug !== source.slug, createdById = actor.id ; changed appelé avec 'catalog.duplicated'.
});

test('duplicateProduct is refused without catalog.write', async () => {
  // acteur STAFF adminProfile 'marketing' → rejects e.getStatus() === 403
});
```

- [ ] **Step 2: Run to verify failure** — `npm run build && node --test test/catalog-duplicate.test.cjs` → échec (`duplicateCatalogProduct is not a function`).
- [ ] **Step 3: Implement** `duplicateCatalogProduct`, `duplicateProduct` et la route selon Interfaces.
- [ ] **Step 4: Run to verify pass** — même commande → 4 tests réussis ; `npx tsc --noEmit -p tsconfig.json` sans erreur ; `npm test` vert.
- [ ] **Step 5: Contrats** — `npm run contracts:export` ; copier `backend/packages/api-contracts/core.openapi.json` vers `admin/packages/api-contracts/core.openapi.json` et ajouter l'opération dans `admin/packages/api-contracts/core.d.ts` comme lors de la tâche 5 « Gestion des livreurs » (commit admin 71b8d55).
- [ ] **Step 6: Commit (backend)**

```bash
git add src/modules/admin/admin.rules.ts src/modules/admin/admin.service.ts src/modules/admin/admin.controller.ts test/catalog-duplicate.test.cjs packages/api-contracts/core.openapi.json docs/PROJECT_STATE.md
git commit -m "feat(catalogue): duplication d'un plat en brouillon"
```

### Task 2: Admin — éditeurs intégrables

**Files:**
- Modify: `lib/features/orders/catalog_editor.dart` (`CatalogEditorDialog`, cadre l.731, fermeture l.429 et l.787)
- Modify: `lib/features/orders/configuration/configuration_editor.dart` (`ConfigurationEditor`, l.223 et l.555)
- Modify: `lib/features/orders/catalog_advanced.dart` (`CatalogAdvancedDialog`, l.176 et l.307)
- Modify: `lib/features/orders/catalog_preparation.dart` (`CatalogPreparationDetail`, l.242)
- Test: `test/dish_sheet_test.dart` (nouveau)

**Interfaces:**
- Chacun de ces quatre widgets gagne trois paramètres nommés, sans changer le comportement par défaut :
  - `final bool embedded` (défaut `false`) : rendu du contenu et des boutons d'action sans `AlertDialog` / `Dialog` ni bouton Fermer/Annuler.
  - `final ValueChanged<String>? onSaved` : appelé avec l'identifiant du plat après un enregistrement réussi quand `embedded` ; sinon `Navigator.pop` comme aujourd'hui. Pour une création `CatalogEditorKind.product`, l'identifiant est celui renvoyé par `api.saveProduct`.
  - `final ValueChanged<bool>? onDirtyChanged` : `true` dès qu'une saisie diffère de la version chargée, `false` après enregistrement.
- `CatalogPreparationDetail` gagne en plus `final ValueChanged<String>? onCorrect` : si fourni, « Corriger » appelle `onCorrect(target)` au lieu de `correctPreparation(...)` (cibles existantes `product`, `configuration`, `advanced`, `recipe`, ...).

- [ ] **Step 1: Write the failing tests** — pour chacun des quatre widgets, pompé avec `embedded: true` dans un `Scaffold` (harnais `apiFor` / `orderJson` de `test/order_management_test.dart`, adapté au catalogue comme dans `test/catalog_*_test.dart`) :

```dart
expect(find.byType(AlertDialog), findsNothing);
// saisie puis enregistrement :
expect(dirty, isTrue);          // via onDirtyChanged
await tester.tap(find.text('Enregistrer'));
expect(savedId, productId);     // via onSaved
expect(find.text('hôte'), findsOneWidget); // le Scaffold hôte (Text('hôte')) est toujours là : aucun Navigator.pop
```
  et pour `CatalogPreparationDetail` : tap sur un « Corriger » → `corrected == 'configuration'`.

- [ ] **Step 2: Run to verify failure** — `flutter test --no-pub test/dish_sheet_test.dart` → échec de compilation (paramètres inconnus).
- [ ] **Step 3: Implement** les paramètres dans les quatre widgets.
- [ ] **Step 4: Run to verify pass** — même commande, puis `flutter test --no-pub test/` des tests catalogue existants (`ls test | grep -iE 'catalog|config|preparation'`) toujours verts.
- [ ] **Step 5: Commit**

```bash
git add lib/features/orders/catalog_editor.dart lib/features/orders/configuration/configuration_editor.dart lib/features/orders/catalog_advanced.dart lib/features/orders/catalog_preparation.dart test/dish_sheet_test.dart
git commit -m "refactor(catalogue): éditeurs de plat intégrables dans une fiche"
```

### Task 3: Admin — Options : « Ajouter un groupe » en haut et sommaire

**Files:**
- Modify: `lib/features/orders/configuration/configuration_editor.dart` (bouton l.~421, boucle des groupes l.~406)
- Test: `test/dish_sheet_test.dart`

**Interfaces:**
- « Ajouter un groupe » placé **avant** la liste des groupes (même action, mêmes conditions `writable`, `editing`, `groups.length < 20`) ; le nouveau groupe est inséré en tête et la vue défile jusqu'à lui.
- Sommaire au-dessus des groupes, visible dès 2 groupes : une ligne par groupe `« <titre> · <règle> · <n> option(s) »`, où règle = `1 choix` (single), `jusqu'à <max>` (multiple, min 0) ou `<min> à <max>` ; « obligatoire » ajouté si `min > 0`. Clic : `Scrollable.ensureVisible` sur la carte du groupe (`GlobalKey` par groupe).

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('Ajouter un groupe est au-dessus du premier groupe', (t) async {
  // produit à 3 groupes ; embedded: true
  expect(t.getTopLeft(find.text('Ajouter un groupe')).dy,
      lessThan(t.getTopLeft(find.byType(GroupCard).first).dy));
});
testWidgets('le sommaire liste les groupes et mène au groupe', (t) async {
  expect(find.text('Boisson · 1 choix · obligatoire · 2 option(s)'), findsOneWidget);
  await t.tap(find.text('Suppléments · jusqu\'à 2 · 2 option(s)'));
  await t.pumpAndSettle();
  // la carte « Suppléments » est visible à l'écran
});
testWidgets('un seul groupe : pas de sommaire', (t) async { /* findsNothing sur le texte du sommaire */ });
```

- [ ] **Step 2: Run to verify failure** — `flutter test --no-pub test/dish_sheet_test.dart` → les trois nouveaux échouent.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run to verify pass** — même commande + tests de configuration existants.
- [ ] **Step 5: Commit** `feat(catalogue): ajouter un groupe en haut et sommaire des groupes`.

### Task 4: Admin — la fiche plat `DishSheet`

**Files:**
- Create: `lib/features/orders/dish_sheet.dart`
- Modify: `lib/core/admin_api.dart` (méthode de duplication, près de `saveProduct` l.2200)
- Modify: `lib/main.dart` (déplacer la logique de `_archive` du Catalogue, l.~5576, dans une fonction réutilisable)
- Test: `test/dish_sheet_test.dart`

**Interfaces:**
- `enum DishTab { infos, options, publication, history }`
- `Future<bool> showDishSheet(BuildContext context, {required AdminApiClient api, String? productId, DishTab initialTab = DishTab.infos, required String? kitchenId, List<AdminCategoryRecord> categories = const []})` — `productId == null` : création. Renvoie `true` quand quelque chose a été enregistré (l'appelant recharge sa liste).
- `Future<AdminProductRecord> AdminApiClient.duplicateProduct(String id)` : `POST /admin/catalog/products/$id/duplicate` avec `Idempotency-Key` (`newMutationKey()`), comme les autres écritures du catalogue.
- `Future<bool> archiveDish(BuildContext context, AdminApiClient api, AdminProductRecord product)` (dans `dish_sheet.dart`) : la boîte « Archiver <nom> ? » avec motif actuelle ; le Catalogue l'appelle à la place de son code.
- Comportement :
  - `Dialog` large ; `Dialog.fullscreen` sous 720 px de large (comme `OrderDetailDialog`).
  - En-tête : nom, pastille de statut (Brouillon / Publié / Archivé), nom court de la cuisine (`kitchenShortName(api.kitchenScope.nameOf(kitchenId))`), boutons « Dupliquer » et « Archiver » (masqués sans `catalog.write`, Archiver masqué si archivé ou vue globale, Dupliquer masqué en vue globale).
  - Onglets : Infos = `CatalogEditorDialog(kind: product, embedded: true)` + interrupteur « Disponible » (`api.setProductAvailability`, masqué sans `catalog.availability`) ; Options = `ConfigurationEditor(embedded: true)` ; Publication = `CatalogAdvancedDialog(embedded: true)` puis `CatalogPreparationDetail(embedded: true, onCorrect: …)` (cible → onglet : `product` → Infos, `configuration` → Options, `advanced` → Publication, autre → `correctPreparation` existant) et bouton « Ruptures d'options » qui ouvre `OptionAvailabilityDialog` ; Historique = `RecordHistory` du plat.
  - Création : seuls Infos actifs ; les autres onglets grisés avec « Enregistre d'abord les infos du plat ». Au premier `onSaved(id)`, la fiche charge le plat et passe sur Options.
  - Après tout `onSaved`, relecture `GET /admin/catalog/products/<id>` et reconstruction des onglets avec la nouvelle version.
  - Modifications non enregistrées (`onDirtyChanged(true)`) : changer d'onglet ou fermer ouvre « Modifications non enregistrées » avec « Rester » et « Quitter sans enregistrer ».
  - Plat `ARCHIVED` ou vue globale : éditeurs en lecture seule (aucun bouton d'écriture), Historique consultable.
  - Dupliquer : appelle `duplicateProduct`, ferme la fiche, rouvre `showDishSheet` sur la copie (onglet Infos), message « Copie créée en brouillon ».

- [ ] **Step 1: Write the failing tests** (`dish_sheet_test.dart`, `MockClient`)

```dart
testWidgets('création : onglets grisés puis bascule sur Options', ...)
  // avant enregistrement : tap 'Options' sans effet, texte 'Enregistre d\'abord les infos du plat'
  // POST /admin/catalog/products → 200 {id: P} ; GET P → plat ; onglet Options affiché
testWidgets('création refusée : onglets toujours grisés', ...)          // POST → 409
testWidgets('modifs non enregistrées : Rester garde la saisie', ...)
testWidgets('Options puis Infos : la seconde écriture porte la nouvelle version', ...)
  // PATCH configuration → GET renvoie version 5 ; PUT products/P body['expectedVersion'] == 5
testWidgets('plat archivé : lecture seule, Dupliquer ouvre la copie', ...)
  // aucun 'Enregistrer', 'Archiver' absent ; tap 'Dupliquer' → POST .../duplicate ; en-tête de la copie
testWidgets('vue globale : ni Dupliquer ni Archiver', ...)
testWidgets('écran étroit : plein écran sans débordement', ...)       // 600x900, takeException null
testWidgets('Corriger « configuration » ouvre l’onglet Options', ...)
```

- [ ] **Step 2: Run to verify failure** — `flutter test --no-pub test/dish_sheet_test.dart` → échec (`showDishSheet` inconnu).
- [ ] **Step 3: Implement** `dish_sheet.dart`, `duplicateProduct`, `archiveDish` ; le Catalogue appelle `archiveDish`.
- [ ] **Step 4: Run to verify pass** — même commande, puis `flutter test --no-pub` complet.
- [ ] **Step 5: Commit** `feat(catalogue): fiche plat unique à onglets`.

### Task 5: Admin — points d'entrée vers la fiche

**Files:**
- Modify: `lib/main.dart` — Catalogue distant : bouton « Nouvel article » (l.~5056 → `_productDialog`), ligne d'article (ajouter `onTap`), menu ⋮ (`onSelected` l.5463, `itemBuilder` l.5474)
- Modify: `lib/features/orders/catalog_configuration.dart` (`edit`, l.33)
- Modify: `lib/features/orders/catalog_preparation.dart` (ouverture d'une ligne de la page « Préparer la mise en vente »)
- Test: `test/dish_sheet_test.dart`

**Interfaces:**
- Consumes: `showDishSheet`, `DishTab` (Task 4).
- Catalogue : « Nouvel article » → `showDishSheet(productId: null)` ; clic sur une ligne → `DishTab.infos` ; ⋮ « Modifier l'article » → `infos`, nouvelle entrée « Personnaliser les options » (valeur `customize`, juste après « Modifier l'article », masquée pour un plat archivé) → `options`, « Réglages, publication et historique » → `publication`, « Ruptures d'options » → `publication`. « Déplacer vers une catégorie », disponibilité, « Historique du stock », « Archiver » inchangés. Rechargement de la liste si `showDishSheet` renvoie `true`.
- Food Builder : « Configurer / vérifier le prix » → `showDishSheet(productId: p.id, initialTab: DishTab.options)`.
- Préparer la mise en vente : ouvrir un plat → `showDishSheet(..., initialTab: DishTab.publication)`.
- `_productDialog` reste pour la démo (`AdminStore`) uniquement ; la version distante est remplacée.

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('Catalogue : « Personnaliser les options » ouvre la fiche sur Options', ...)
testWidgets('Catalogue : « Nouvel article » ouvre la fiche en création', ...)
testWidgets('Food Builder : Configurer ouvre la fiche sur Options', ...)
```

- [ ] **Step 2: Run to verify failure.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run to verify pass** — `flutter test --no-pub` complet ; `flutter analyze --no-pub --no-fatal-infos` sans erreur ni avertissement.
- [ ] **Step 5: Vérification navigateur** — Admin relancé sur `http://127.0.0.1:3001` (cuisine Hôtel Tiama choisie) : ouvrir « Menu familial » depuis le Catalogue, aller sur Options (bouton en haut, sommaire), revenir sur Infos sans rien changer ; « Nouvel article » montre les onglets grisés. Ne rien enregistrer sur l'API hébergée sans l'accord du propriétaire.
- [ ] **Step 6: Journal et commit** — entrée en tête de `docs/PROJECT_STATE.md` (admin), puis

```bash
git add lib/main.dart lib/features/orders/catalog_configuration.dart lib/features/orders/catalog_preparation.dart test/dish_sheet_test.dart docs/PROJECT_STATE.md
git commit -m "feat(catalogue): la fiche plat s'ouvre depuis le catalogue, le Food Builder et la mise en vente"
```
