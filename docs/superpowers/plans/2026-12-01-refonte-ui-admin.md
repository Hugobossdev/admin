# Refonte UI Admin — plan d'implémentation

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal :** donner à l'Admin un système de design Design 02 unique, un shell en sections et un tableau de bord orienté action, sans changer aucun comportement métier.

**Architecture :** un dossier `lib/ui/` (jetons, thème, composants, navigation) que `main.dart` réexporte pour que les imports des tests restent valables. Les couleurs codées en dur des modules sont remplacées mécaniquement par les jetons.

**Tech Stack :** Flutter 3.50 / Dart 3.13, Material 3, Manrope. Aucune nouvelle dépendance.

**Spec :** `docs/superpowers/specs/2026-12-01-refonte-ui-admin-design.md`

## Contraintes globales

- Aucun changement des appels API, des permissions (`_pagePermission`, `_pageAllowed`), des validations, des transitions ni des dialogues de confirmation.
- Les libellés vérifiés par les tests ne changent pas. Le fil « Section › Module » de la topbar est **un seul** `Text` (`'Opérations › Poste de cuisine'`), parce que `widget_test.dart` attend `find.text('Poste de cuisine')` exactement 2 fois.
- Les en-têtes de section ne doivent reprendre aucun libellé de module (« Finance » ≠ « Finances »).
- Git : pas de changement de branche, pas de stash, pas de commit. Les étapes « Commit » sont remplacées par « Vérifier » (`flutter analyze` + tests ciblés).
- `flutter analyze` : 0 erreur, 0 avertissement, et aucune nouvelle info dans les fichiers créés (ne pas importer `material.dart` dans `lib/ui/` si l'analyseur le signale ; suivre l'usage du projet).
- Montants : `formatXof` uniquement. Jamais « sans allergène ».

## Points de vigilance de relecture

1. Rôle sans aucune page d'une section → l'en-tête de section ne s'affiche pas (test, tâche 3).
2. Snapshot avec tous les compteurs à 0 → « Rien à traiter pour cette période », aucun bouton (test, tâche 4).
3. Page cible non autorisée → l'élément d'attention s'affiche **sans** bouton « Ouvrir » (test, tâche 4).
4. Largeur de 390 px → shell et tableau de bord sans exception de débordement (test, tâche 4).
5. Session réelle → pas de pastille « API CORE » ; la démo garde « DÉMO LOCALE » (test, tâche 3).

---

### Tâche 1 : palette Design 02, jetons et thème

**Fichiers :**
- Patch : `git show 5283685 -- lib | git apply` (palette déjà validée, sans commit)
- Créer : `lib/ui/admin_tokens.dart`, `lib/ui/admin_theme.dart`
- Modifier : `lib/main.dart` (supprimer les constantes `_brandCoral…_softCoral` et `adminTheme()`, ajouter `export 'ui/admin_theme.dart'; export 'ui/admin_tokens.dart';`)
- Test : `test/ui_tokens_test.dart`

**Interfaces :**
- Produit : `abstract final class AdminColors { static const brand, action, canvas, surface, ink, muted, subtle, hairline, softBrand, success, warning, error, errorText, info; static Color onTint(Color c); }`, `abstract final class AdminSpace { xs=4, s=8, m=12, l=16, xl=24, xxl=32 }`, `ThemeData adminTheme()`.
- Valeurs : brand #F45116, action #B8360F, canvas #F7F8FA, ink #24211F, muted #705D55, subtle #8A7A73, hairline #E4E7EC, softBrand #FFE5D8, success #16865D, warning #EAA238, error #D94A55, errorText #C23A45, info #4A5A6A. `onTint(c) = Color.lerp(c, ink, .45)!`.

- [ ] Appliquer le patch, puis lancer `flutter analyze` et `flutter test` : tout vert (référence : 370 réussis, 2 ignorés).
- [ ] Écrire `test/ui_tokens_test.dart` : `contrast(AdminColors.ink|muted|action|errorText|info, Colors.white) >= 4.5` et la même chose sur `AdminColors.canvas` (luminance relative WCAG calculée dans le test), plus `onTint(warning)` sur `warning.withValues(alpha:.11)` composé sur blanc ≥ 4.5.
- [ ] Créer les jetons et le thème (en reprenant le `ColorScheme` actuel ; `textTheme` avec des tailles 24/16/14/12 ; `tooltipTheme` sombre ; boutons de 40 px minimum).
- [ ] Vérifier : analyze propre, `flutter test test/ui_tokens_test.dart test/widget_test.dart` vert.

### Tâche 2 : composants partagés

**Fichiers :**
- Créer : `lib/ui/page_frame.dart` (`PageFrame`), `lib/ui/stat_card.dart` (`StatCard`), `lib/ui/pills.dart` (`StatusPill`, `LabelPill`, `StatusText`), `lib/ui/states.dart` (`EmptyState`, `ErrorState`, `PermissionState`, `InfoBanner`), `lib/ui/section_card.dart` (`SectionCard`, `AttentionItem`)
- Modifier : `lib/main.dart` (déplacer les classes avec la même API publique et les exporter)
- Test : `test/ui_components_test.dart`

**Interfaces :**
- Consomme : `AdminColors`, `AdminSpace`.
- Produit (constructeurs **inchangés** pour les classes existantes) :
  - `SectionCard({required String title, Widget? action, required Widget child})`
  - `AttentionItem({required IconData icon, required String title, required String detail, required Color tone, VoidCallback? onOpen})` : bouton « Ouvrir » seulement si `onOpen != null`
  - `InfoBanner({required String text})`
- `StatusPill` dépend de `OrderStatus`, qui est défini dans `main.dart` : il reste dans `main.dart` et utilise `AdminColors.onTint`.

- [ ] Test : `AttentionItem` sans `onOpen` → `find.text('Ouvrir')` donne `findsNothing` ; avec `onOpen` → le tap appelle le callback. `ErrorState(onRetry:)` → « Réessayer » est présent. `StatCard` à 180 px de large → aucune exception.
- [ ] Déplacer et restyler (`StatCard` sans `FittedBox`, avec un `Text` à `maxLines: 2` et `overflow: ellipsis` ; les états suivent la même grille).
- [ ] Vérifier : analyze, puis `flutter test` complet vert.

### Tâche 3 : shell (navigation en sections et topbar)

**Fichiers :**
- Créer : `lib/ui/admin_nav.dart`
- Modifier : `lib/main.dart` (`_AdminShellState.nav`, `_buildSidebar`, `_navItem`, `_buildTopbar`, bannière « Vue globale »)
- Test : `test/shell_sections_test.dart`

**Interfaces :**
- Produit :
  - `class NavEntry` (déplacé, même constructeur)
  - `class NavSection { const NavSection(this.title, this.entries); final String title; final List<NavEntry> entries; }`
  - `const adminNavSections = <NavSection>[...]`, dans l'ordre et avec la composition du spec §4
  - `NavSection? sectionOf(int page)`
- `nav` devient `adminNavSections.expand((s) => s.entries)`.

- [ ] Test (mode démo, 1280×900) : les titres de section apparaissent dans l'ordre Pilotage < Opérations < … < Administration (comparer les `tester.getTopLeft(...).dy`) ; le fil « Pilotage › Tableau de bord » est présent ; `find.byTooltip('Notifications')` est trouvé.
- [ ] Test (session réelle) : en reprenant le montage `AdminShell(api: …)` d'un test existant (`navigation_l11_test.dart`) avec des permissions limitées à `dashboard.read`, seul l'en-tête « Pilotage » est visible et `find.text('API CORE')` donne `findsNothing`.
- [ ] Implémenter : en-têtes de section (12/700, couleur `subtle`, masqués quand la sidebar est réduite ou quand aucune entrée n'est autorisée), entrée active en fond `softBrand` avec une barre `brand` de 3 px, fil de navigation sur desktop seulement, `InfoBanner` pour la vue globale, pastille seulement si `demoMode`.
- [ ] Vérifier : analyze, puis `flutter test` complet vert (notamment `widget_test`, `navigation_l11_test`, `kitchen_scope_test`).

### Tâche 4 : tableau de bord

**Fichiers :**
- Créer : `lib/features/dashboard/attention_items.dart`
- Modifier : `lib/main.dart` (`DashboardPage` : `_incidentsCard` devient « Attention requise » + « Activité »)
- Test : `test/dashboard_attention_test.dart`

**Interfaces :**
- Produit :
  - `class AttentionEntry { final IconData icon; final String title, detail; final Color tone; final int page; }`
  - `List<AttentionEntry> attentionEntries(AdminDashboardSnapshot d)` : fonction pure. Elle ne retient que les compteurs > 0 : `lowStock` → page 5, `pendingProduction` → page 2, alertes `severity == 'warning'` → page 18 si `code == 'CAKE_QUOTES_TO_QUOTE'` et page 3 sinon, `catalog.incomplete` → 3, `catalog.allergensUnverified` → 3.
- `DashboardPage` reçoit `bool Function(int page)? canOpen` (le shell passe `_pageAllowed`) ; `null` signifie que tout est autorisé (mode démo).

- [ ] Test unitaire : snapshot avec tous les compteurs à 0 → liste vide ; `lowStock: 3` → une entrée en page 5 dont le détail contient « 3 » ; une alerte `CAKE_QUOTES_TO_QUOTE` de niveau warning → page 18 ; une alerte de niveau info → absente.
- [ ] Test widget : `DashboardPage` avec un snapshot à zéro → « Rien à traiter pour cette période » ; avec `lowStock: 2` et `canOpen: (p) => p != 5` → l'élément est visible et `find.text('Ouvrir')` donne `findsNothing` ; avec `canOpen` à vrai, le tap sur « Ouvrir » appelle `goTo(5)`. À 390×800 → aucune exception.
- [ ] Implémenter la carte « Attention requise » et la carte « Activité » (récapitulatif opérationnel, catalogue sans le doublon « catégories », états de stock, dernière synchro, alertes de niveau info), puis passer le libellé du bouton « Ouvrir les stocks » à la carte Activité.
- [ ] Vérifier : `flutter test` complet vert.

### Tâche 5 : harmonisation des modules

**Fichiers :** tous les `lib/**/*.dart` qui contiennent `Color(0x…)` ou `Colors.blueGrey`.

- [ ] Remplacement par script (sed), selon la table : `0xFF667085`/`0xFF705D55` → `AdminColors.muted` ; `0xFF98A2B3` → `subtle` ; `0xFF16865D` → `success` ; `0xFFD94A55` → `error` ; `0xFFEAA238`, `0xFFF59E0B`, `0xFFB7791F`, `0xFFD97706` → `warning` ; `0xFF2583D8`, `0xFF6D5CE7` → `info` ; `0xFFF45116` → `brand` ; `0xFFB8360F`/`0xFFAD351E` → `action` ; `0xFF24211F`/`0xFF1D2430` → `ink` ; `0xFFE4E7EC`/`0xFFE5E7EB`/`0xFFEFF1F4` → `hairline` ; `0xFFF7F8FA` → `canvas`. Gérer les `const` : `const Color(…)` devient `AdminColors.x`, et les `const` parents restent valides puisque les jetons sont `static const`. Ajouter l'import `ui/admin_tokens.dart` là où c'est nécessaire.
- [ ] `Colors.blueGrey.shade500` → `AdminColors.muted`.
- [ ] Relecture par module, dans l'ordre du spec §6 : remplacer les en-têtes et états ad hoc par `PageFrame`, `EmptyState` et `ErrorState` **seulement** si le texte et le comportement sont identiques ; sinon, garder les jetons seuls.
- [ ] Vérifier après chaque groupe de modules : `flutter analyze` (0 erreur / 0 avertissement) et `flutter test` complet vert.

### Tâche 6 : vérification finale et documentation

- [ ] `flutter analyze` : 0 erreur / 0 avertissement, et compter les infos par rapport à la base (132).
- [ ] `flutter test` complet : ≥ 370 réussis + les nouveaux, 2 ignorés.
- [ ] Capture visuelle si `flutter build web` est possible (sinon, le signaler dans le rapport).
- [ ] Ajouter une entrée dans `docs/PROJECT_STATE.md` (racine) et `admin/docs/PROJECT_STATE.md` (ajout seulement).
- [ ] Rédiger le rapport final.
