# Cuisine visible sur les commandes — plan de mise en œuvre

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** afficher la cuisine de chaque commande (liste en vue globale, fiche toujours) et permettre, depuis la vue globale, de passer en un clic dans la cuisine de la commande.

**Architecture:** Admin seul. `kitchenId` est déjà présent dans les commandes renvoyées par `GET /admin/orders` et `GET /admin/orders/:id` ; le nom est lu dans `AdminKitchenScope.kitchens`. Le bouton « Gérer dans … » réutilise la route existante `/orders/<id>?kitchen=<kitchenId>` (`AdminNavigationScope.open`), qui choisit la cuisine puis rouvre la fiche.

**Tech Stack:** Flutter Web / Dart, `flutter_test`, `http/testing.dart` (`MockClient`).

**Spec:** `docs/superpowers/specs/2026-11-21-cuisine-visible-commandes-design.md`

## Global Constraints

- Aucun changement backend, contrat d'API (`packages/api-contracts`) ni dépendance.
- La vue « Toutes les cuisines » (`kitchenScope.selectedId == null`) reste en lecture seule : le bouton ne fait que changer de cuisine.
- Textes exacts : « Cuisine inconnue », « Gérer dans <nom de la cuisine> ».
- Commande sans `kitchenId` : rien n'est affiché (ni nom, ni bouton).
- Lancer depuis `admin/` : `flutter analyze --no-fatal-infos` et `flutter test` doivent rester verts.

## Review Focus

1. `kitchenId` absent ou vide dans la réponse → aucun libellé, aucun bouton, aucune exception.
2. `kitchenId` absent de la liste des cuisines (désactivée, nouvelle) → « Cuisine inconnue », pas de bouton (sinon `select()` lève « Cuisine non autorisée »).
3. Cuisine déjà choisie (cas STAFF ou ADMIN dans une cuisine) → pas de libellé dans la liste, pas de bouton sur la fiche.
4. Fiche ouverte hors du shell (pas d'`AdminNavigationScope`, ex. tests) → le bouton choisit quand même la cuisine et ferme la fiche.
5. Écran étroit (< 640 px, `compact`) → le nom tient dans la ligne client avec `ellipsis`, sans débordement.

---

### Task 1: Données — `kitchenId` sur la commande et nom de cuisine

**Files:**
- Modify: `lib/core/admin_api.dart` (`AdminOrderRecord`, constructeur ~l.538 et `fromJson` ~l.600)
- Modify: `lib/core/kitchen_scope.dart` (`AdminKitchenScope`)
- Test: `test/order_kitchen_label_test.dart` (nouveau)

**Interfaces:**
- Produces: `AdminOrderRecord.kitchenId` de type `String?` (paramètre nommé optionnel `this.kitchenId`, `null` si `json['kitchenId']` n'est pas une chaîne non vide).
- Produces: `String? AdminKitchenScope.nameOf(String? kitchenId)` → `null` si `kitchenId` est `null` ou vide ; le `name` de la cuisine si elle est dans `kitchens` ; sinon `'Cuisine inconnue'`.

- [ ] **Step 1: Write the failing tests**

```dart
test('fromJson lit kitchenId, null si absent ou vide', () {
  expect(AdminOrderRecord.fromJson({'id': 'o1', 'kitchenId': 'k1'}).kitchenId, 'k1');
  expect(AdminOrderRecord.fromJson({'id': 'o1'}).kitchenId, isNull);
  expect(AdminOrderRecord.fromJson({'id': 'o1', 'kitchenId': ''}).kitchenId, isNull);
});

test('nameOf donne le nom, « Cuisine inconnue » ou null', () {
  final scope = AdminKitchenScope()
    ..configure(const [AdminDashboardKitchen(id: 'k1', name: 'Hôtel Tiama — Plateau')], role: 'ADMIN');
  expect(scope.nameOf('k1'), 'Hôtel Tiama — Plateau');
  expect(scope.nameOf('k9'), 'Cuisine inconnue');
  expect(scope.nameOf(null), isNull);
  expect(scope.nameOf(''), isNull);
});
```

- [ ] **Step 2: Run to verify failure** — `flutter test test/order_kitchen_label_test.dart` → échec de compilation (`kitchenId`, `nameOf` inconnus).
- [ ] **Step 3: Implement** le champ `kitchenId` (constructeur + `fromJson`) et `nameOf`.
- [ ] **Step 4: Run to verify pass** — même commande → 2 tests réussis ; puis `flutter test test/order_management_test.dart` toujours vert.
- [ ] **Step 5: Commit**

```bash
git add lib/core/admin_api.dart lib/core/kitchen_scope.dart test/order_kitchen_label_test.dart
git commit -m "feat(admin): cuisine de la commande lue depuis l'API et nommée"
```

### Task 2: Liste — nom de la cuisine en vue globale

**Files:**
- Modify: `lib/features/orders/management/orders_workspace.dart` (`_OrderLine` ~l.521, bloc `client` ~l.600 ; appel `_OrderLine(...)` ~l.477)
- Test: `test/order_kitchen_label_test.dart`

**Interfaces:**
- Consumes: `AdminOrderRecord.kitchenId`, `AdminKitchenScope.nameOf` (Task 1).
- `_OrderLine` reçoit `final String? kitchenName;` ; l'appelant passe `widget.api.kitchenScope.selectedId == null ? widget.api.kitchenScope.nameOf(order.kitchenId) : null`.
- Le nom s'ajoute à la ligne grise sous le client : `[order.customerPhone, order.zone, kitchenName]` filtrés non vides, joints par `' · '` (même `ellipsis`).

- [ ] **Step 1: Write the failing tests** (harnais de `test/order_management_test.dart` : `apiFor` + `RemoteOrdersPage`, cuisine `kitchen-test` nommée `Test` ; renommer en `Hôtel Tiama` dans le test)

```dart
testWidgets('vue globale : la ligne affiche la cuisine', (tester) async {
  // api configuré avec AdminDashboardKitchen(id: 'kitchen-test', name: 'Hôtel Tiama'),
  // liste renvoyant orderJson() (kitchenId: 'kitchen-test').
  api.kitchenScope.select(null);
  // pump RemoteOrdersPage(api: api), pumpAndSettle
  expect(find.textContaining('Hôtel Tiama'), findsOneWidget);
});

testWidgets('cuisine choisie : la ligne n’affiche pas la cuisine', (tester) async {
  // même harnais, sélection laissée sur 'kitchen-test'
  expect(find.textContaining('Hôtel Tiama'), findsNothing);
});

testWidgets('écran étroit en vue globale : pas de débordement', (tester) async {
  // tester.view.physicalSize = Size(600, 1000); select(null)
  expect(find.textContaining('Hôtel Tiama'), findsOneWidget);
  expect(tester.takeException(), isNull);
});
```

- [ ] **Step 2: Run to verify failure** — `flutter test test/order_kitchen_label_test.dart` → le premier et le troisième échouent (texte introuvable).
- [ ] **Step 3: Implement** `kitchenName` sur `_OrderLine` comme décrit dans Interfaces.
- [ ] **Step 4: Run to verify pass** — même commande, puis `flutter test test/order_management_test.dart`.
- [ ] **Step 5: Commit**

```bash
git add lib/features/orders/management/orders_workspace.dart test/order_kitchen_label_test.dart
git commit -m "feat(admin): cuisine affichée sur les commandes en vue globale"
```

### Task 3: Fiche — nom de la cuisine et bouton « Gérer dans … »

**Files:**
- Modify: `lib/features/orders/management/order_detail_view.dart` (`_header` ~l.366)
- Test: `test/order_kitchen_label_test.dart`

**Interfaces:**
- Consumes: `AdminOrderRecord.kitchenId`, `AdminKitchenScope.nameOf` (Task 1) ; `AdminNavigationScope.open(context, 1, id: orderId, kitchen: kitchenId)` (existant, `lib/core/admin_navigation.dart:155`, renvoie `false` sans shell).
- `_header` ajoute, après « Passée le … » : un `Text` gris avec `nameOf(d.order.kitchenId)` (s'il est non null), toujours.
- Bouton `TextButton.icon(icon: Icons.storefront_outlined, label: 'Gérer dans <nom>')`, visible seulement si `kitchenScope.selectedId == null` et que `kitchenId` est dans `kitchenScope.kitchens`. Au clic : lire `AdminNavigationScope.read(context)` et `Navigator.of(context)` avant de fermer ; fermer la fiche (`pop`) ; si la navigation existe, `go(AdminLocation(page: 1, id: orderId, kitchen: kitchenId))` via `Router.navigate` ; sinon `kitchenScope.select(kitchenId)`.

- [ ] **Step 1: Write the failing tests** (harnais : `showOrderDetail` ou `OrderDetailView` avec `apiFor`, détail `orderJson()`)

```dart
testWidgets('fiche : nom de cuisine toujours affiché', (tester) async {
  // sélection 'kitchen-test'
  expect(find.text('Hôtel Tiama'), findsOneWidget);
  expect(find.textContaining('Gérer dans'), findsNothing);
});

testWidgets('fiche en vue globale : « Gérer dans » choisit la cuisine', (tester) async {
  api.kitchenScope.select(null);
  // ouvrir via showOrderDetail, pumpAndSettle
  await tester.tap(find.text('Gérer dans Hôtel Tiama'));
  await tester.pumpAndSettle();
  expect(api.kitchenScope.selectedId, 'kitchen-test');
  expect(find.byType(OrderDetailView), findsNothing); // fiche fermée, pas de shell
  expect(tester.takeException(), isNull);
});

testWidgets('fiche : cuisine inconnue sans bouton', (tester) async {
  // détail avec 'kitchenId': 'kitchen-absente', select(null)
  expect(find.text('Cuisine inconnue'), findsOneWidget);
  expect(find.textContaining('Gérer dans'), findsNothing);
});

testWidgets('fiche : sans kitchenId, ni nom ni bouton', (tester) async {
  // détail sans clé kitchenId, select(null)
  expect(find.text('Cuisine inconnue'), findsNothing);
  expect(find.textContaining('Gérer dans'), findsNothing);
});
```

- [ ] **Step 2: Run to verify failure** — `flutter test test/order_kitchen_label_test.dart` → les trois premiers échouent ; le dernier peut déjà passer (il protège contre une régression).
- [ ] **Step 3: Implement** le libellé et le bouton dans `_header`.
- [ ] **Step 4: Run to verify pass** — même commande ; puis `flutter test test/order_management_test.dart test/audit_fixes_test.dart`.
- [ ] **Step 5: Vérification complète** — `flutter analyze --no-fatal-infos` (0 erreur, 0 warning) et `flutter test` (tout vert).
- [ ] **Step 6: Vérification navigateur** — sur l'Admin lancé (`http://127.0.0.1:3001`), vue « Toutes les cuisines » : la ligne de #04ED7838 montre « Hôtel Tiama — Plateau » ; la fiche montre le nom et « Gérer dans Hôtel Tiama — Plateau » ; le clic rouvre la fiche avec « Suivi cuisine » utilisable.
- [ ] **Step 7: Journal et commit** — ajouter l'entrée du lot en tête de `docs/PROJECT_STATE.md` (format AGENTS.md §11), puis :

```bash
git add lib/features/orders/management/order_detail_view.dart test/order_kitchen_label_test.dart docs/PROJECT_STATE.md
git commit -m "feat(admin): cuisine sur la fiche commande et accès direct depuis la vue globale"
```
