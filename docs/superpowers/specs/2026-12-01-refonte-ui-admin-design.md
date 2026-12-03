# Refonte UI/UX de Miadounou Admin — conception

Date : 01/12/2026 · Périmètre : ADMIN (`admin/`, Flutter Web) · Approche retenue : **A, un socle commun puis un passage module par module** (choisie par le propriétaire).

## Intention

L'Admin fonctionne déjà (17 modules branchés sur le Core API, 370 tests verts), mais rien n'en fait un poste de pilotage : on y navigue dans une liste plate de 21 entrées, le tableau de bord met des informations et des alertes au même niveau, et chaque écran porte ses propres couleurs. Le but est que l'équipe d'exploitation voie ce qui demande une action, l'atteigne en un clic et retrouve les mêmes repères d'un module à l'autre, comme dans un SaaS soigné, sans que le moindre comportement métier change.

## Objectifs

- Un système de design unique (`lib/ui/`) : les jetons Design 02 et les composants communs.
- Un shell réorganisé : une sidebar en sections métier et une topbar utile.
- Un tableau de bord avec des KPI réels et un bloc « Attention requise » où chaque élément ouvre l'écran qui le traite.
- Des modules harmonisés : en-têtes, états (vide, chargement, erreur, permission), pastilles de statut, tableaux et pagination identiques partout.
- Le responsive de 360 px à 1440 px et plus, et une accessibilité de base (contrastes ≥ 4,5:1 pour le texte, info-bulles et sémantique sur les boutons icône, cibles de 40 px minimum).

## Non-objectifs

- Aucun nouvel écran métier. Les modules marqués « manquants » dans la demande (promotions et support, par exemple) existent déjà sous les noms Marketing et Assistance : ils seront reclassés, pas recréés.
- Aucune carte nouvelle : la carte du Dispatch existe déjà et repose sur les positions réelles.
- Pas de mode sombre (thème clair uniquement).
- Pas de découpage complet de `main.dart` : seuls le thème, le shell et les composants partagés en sortent (voir Contraintes).

## Anti-objectifs (échec, même si « ça marche »)

- Un chiffre, une tendance ou une alerte qui ne vient pas du serveur.
- Un bouton sans action réelle ou affiché sans la permission correspondante.
- Un test supprimé ou affaibli, ou une fonction perdue (y compris le mode démo, qui sert aux tests).
- Un contrat API, un appel, une permission, une validation ou une transition modifiés.
- Le texte « sans allergène » affiché quelque part.

## Contraintes

- Stack inchangée (Flutter, Material 3, Manrope) et aucune nouvelle dépendance.
- Tous les libellés que vérifient les tests restent identiques : noms des modules, « DÉMO LOCALE », « Bonjour Jean », « Commandes créées », « Réessayer », etc. Un texte ne change que si aucun test ne le vérifie ou si le test garde le même sens.
- Montants : uniquement via `formatXof` (entiers en XOF).
- Git : je travaille sur la branche actuelle `chore/contrat-api-sync`, sans changer de branche, sans stash et sans commit (dossier partagé avec d'autres sessions). La palette Design 02 du commit `5283685` (branche `style/palette-design-02`, non fusionnée) est appliquée en patch dans l'arbre de travail, sans commit.
- Pas de fichier monolithique nouveau : chaque fichier de `lib/ui/` fait moins de 400 lignes environ.

## Approches envisagées

| | Approche | Contrepartie | Décision |
|---|---|---|---|
| A | Socle `lib/ui/` (jetons, thème, composants) + shell + tableau de bord, puis harmonisation des modules par les composants partagés | Résultat moins radical écran par écran, mais aucun risque sur les flux | **Retenue** |
| B | Réécriture de chaque écran | Gain visuel possible, risque de régression élevé sur 54 k lignes et 370 tests | Écartée |
| C | Thème seul | Rapide, mais ne traite ni la navigation, ni « Attention requise », ni l'incohérence | Écartée |

## Conception

### 1. Jetons (`lib/ui/admin_tokens.dart`)

- **Couleurs (`AdminColors`)** : `brand` #F45116 (accents rares : logo, barre active de la sidebar, barres du graphique), `action` #B8360F (boutons et liens), `canvas` #F7F8FA, `surface` blanc, `ink` #24211F, `muted` #705D55, `hairline` #E4E7EC, `success` #16865D, `warning` #EAA238, `error` #D94A55, `errorText` #C23A45, `info` #4A5A6A (gris ardoise neutre).
- **Remplacement des couleurs hors charte** : #6D5CE7 (violet) et #2583D8 (bleu) deviennent `info`, #F59E0B et #B7791F deviennent `warning`, #98A2B3 devient `subtle`, et `Colors.blueGrey` disparaît.
- **Texte sur fond pâle** : la règle `Color.lerp(couleur, ink, .45)` déjà en place dans `StatusPill` est conservée et centralisée dans `AdminColors.onTint(c)`.
- **Espacements et rayons** : 4, 8, 12, 16, 24, 32 ; rayons de 8 (contrôles), 12 (cartes) et 999 (pastilles).
- **Typographie** : Manrope (déjà embarquée), avec un `TextTheme` complet (titre de page 24/700, titre de carte 16/700, corps 14/500, légende 12/500) et des chiffres tabulaires pour les montants et les KPI.

### 2. Thème (`lib/ui/admin_theme.dart`)

`adminTheme()` sort de `main.dart`, qui le réexporte. Le thème reprend `ColorScheme` et les composants actuels, et ajoute la densité adaptée (`VisualDensity.compact` sur desktop), le style des `DataTable`, `TabBar`, `FilledButton`, `OutlinedButton`, `ListTile` et `NavigationDrawer`, des info-bulles sombres et le focus visible.

### 3. Composants (`lib/ui/`)

Les composants suivants sortent de `main.dart` et restent exportés par lui, pour garder intacts les imports des tests :

- `PageFrame`
- `StatCard`
- `StatusPill`
- `LabelPill`
- `EmptyState`
- `ErrorState`
- `PermissionState`
- `StatusText`

Leurs changements visuels :

- **`PageFrame`** : titre, sous-titre, actions qui passent à la ligne sur mobile, largeur de contenu limitée à 1440 px, marges 16/24/32.
- **`StatCard`** : libellé, valeur en grand et légende. Le `FittedBox` qui rapetissait le texte disparaît ; les tailles viennent de la typographie.
- **États** : `EmptyState`, `ErrorState` et `PermissionState` partagent la même grille (icône dans un rond teinté, titre, détail, action facultative). `ErrorState` garde « Réessayer ».
- **Nouveaux composants** : `SectionCard` (carte titrée avec action facultative) et `AttentionItem` (ligne d'alerte avec compteur et bouton « Ouvrir »).

### 4. Shell

- **Navigation (`lib/ui/admin_nav.dart`)** : les mêmes `NavEntry` (libellés et numéros de page inchangés) sont regroupés en sections. Une section est masquée quand aucune de ses entrées n'est autorisée, et l'en-tête de section disparaît en mode réduit.
  - **Pilotage** : Tableau de bord, Rapports, Supervision EXPRESS
  - **Opérations** : Commandes, Poste de cuisine, Devis gâteau, Assistance
  - **Catalogue & stocks** : Catalogue, Food Builder, Stocks & recettes, Inventaire
  - **Logistique** : Dispatch, Livreurs, Cuisines & réseau
  - **Clients & croissance** : Clients, Marketing
  - **Finance** : Finances
  - **Administration** : Personnel, Audit & sécurité, Supervision API, Paramètres, Assistant IA (démo seulement, déjà filtré par `_pageAllowed`)
- **Sidebar** : logo Miadounou (carré orange), entrées de 40 px, élément actif en fond pêche avec une barre orange de 3 px à gauche, carte utilisateur en bas. L'ordre de tabulation et la sémantique `selected` actuels sont conservés.
- **Topbar** :
  - menu (compact)
  - fil « Section › Module » (desktop)
  - recherche de commande (inchangée)
  - sélecteur de cuisine (inchangé)
  - pastille « DÉMO LOCALE » en mode démo uniquement : la pastille « API CORE » / « NON RACCORDÉ » disparaît en session réelle, car elle n'apporte rien
  - notifications, avec une info-bulle ajoutée
  - déconnexion
  - avatar et nom

  Le menu factice de cuisines du mode démo reste, mais en démo seulement (comme aujourd'hui).
- La bannière « Vue globale : consultation uniquement… », aujourd'hui en texte brut, devient un bandeau d'information stylé, avec le même texte.

### 5. Tableau de bord

L'ordre et le contenu restent les mêmes, avec trois changements de forme :

1. **En-tête** : salutation, période et heure de calcul serveur ; les actions (période, Actualiser, Voir les commandes) sont inchangées.
2. **KPI** : les quatre cartes actuelles avec leurs libellés exacts, en 4 colonnes sur desktop et 2 sous 760 px.
3. **« Attention requise »** remplace « À surveiller » (ce libellé n'est vérifié par aucun test). La carte affiche uniquement les compteurs non nuls fournis par le serveur :
   - stock bas (`lowStock`) → Stocks & recettes
   - tickets en production (`pendingProduction`) → Poste de cuisine
   - alertes catalogue de niveau `warning` → Catalogue, ou Devis gâteau pour `CAKE_QUOTES_TO_QUOTE`
   - produits incomplets (`catalog.incomplete`) → Catalogue
   - allergènes non vérifiés (`catalog.allergensUnverified`) → Catalogue

   Le bouton « Ouvrir » n'apparaît que si la page cible est autorisée (`_pageAllowed`). Sans aucun élément, un `EmptyState` affiche « Rien à traiter pour cette période ». Sans données serveur, la carte affiche l'état « Core API indisponible » actuel.
4. **« Activité »** (nouvelle carte, mêmes informations qu'aujourd'hui) : répartition opérationnelle des commandes, résumé catalogue (le doublon « catégories » est corrigé), états de stock, dernière synchronisation et alertes catalogue de niveau info.
5. **Valeur des commandes payées** (graphique `DailyPaidBars` existant) et **Commandes récentes** : inchangées sur le fond, restylées.

Le mode démo garde ses données de test, puisqu'il n'est accessible que par les tests.

### 6. Modules : passage d'harmonisation

L'ordre est celui de la navigation : Commandes, KDS, Catalogue et Food Builder, Stocks et Inventaire, Dispatch et Livreurs, Cuisines, Finance, Clients et Assistance, Marketing, Personnel, Audit, Rapports, Paramètres, Supervision. Pour chaque module :

1. Les couleurs codées en dur sont remplacées par les jetons (environ 550 occurrences : remplacement mécanique de la table du §1, puis relecture).
2. Les en-têtes, cartes et états ad hoc passent aux composants communs quand c'est un remplacement sans perte. Sinon, on ne garde que les jetons.
3. Le rendu est vérifié à 390, 768 et 1280 px, sans débordement (tests widget sur les écrans déjà testables).

Aucune logique, aucun appel et aucun dialogue de confirmation ne change. Les actions sensibles gardent leurs dialogues existants (`order_dialogs.dart`, `mutation_intent`).

### 7. Tests

- Les 370 tests existants doivent rester verts sans être modifiés. Un test ne s'ajuste que si un libellé change avec le même sens, et le rapport le signale.
- Nouveaux tests widget :
  - **Sidebar** : les sections sont dans le bon ordre et une section disparaît quand ses permissions manquent.
  - **« Attention requise »** : seuls les compteurs non nuls s'affichent, « Ouvrir » navigue vers la bonne page et l'état vide apparaît sans élément.
  - **Topbar** : sans pastille « API CORE » en session réelle ; info-bulle sur les notifications.
  - **Responsive** : shell et tableau de bord à 390 px sans exception de débordement.
  - **Jetons** : contraste ≥ 4,5:1 pour `ink`, `muted`, `action` et `errorText` sur blanc et sur `canvas` (contrôle par assertion).
- Sont exigés zéro erreur et zéro avertissement à `flutter analyze`. Les infos déjà présentes (dépréciations de Flutter 3.50 et accolades) sont hors périmètre ; je n'en ajoute pas de nouvelles dans les fichiers que je crée.

### 8. Documentation

À la fin : une entrée dans `docs/PROJECT_STATE.md` à la racine et dans `admin/docs/PROJECT_STATE.md` (fichier déjà modifié dans l'arbre par quelqu'un d'autre, ajout seulement), puis le rapport final.

## Laissé au constructeur

- Le détail des tailles et paddings dans les limites des jetons.
- Le choix des modules qui passent aux composants communs ou ne reçoivent que les jetons, selon le risque.
- Le texte exact des nouveaux libellés (« Attention requise », « Activité », « Rien à traiter pour cette période »).
