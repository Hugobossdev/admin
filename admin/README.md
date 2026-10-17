# MIADOUNOU Admin

Interface officielle Flutter Web de l’exploitation. Le démarrage normal ouvre
la connexion réelle au Core API ; le mode local de maquette est réservé aux
tests avec `MiadounouAdminApp(demo: true)`.

## Lancer en développement

Les listes connectées utilisent des pages de 25 lignes, avec recherche serveur
et conservation des filtres lors d'une actualisation ou mutation. Les compteurs
KDS/stock faible et la réconciliation concernent la page affichée. Les choix
complets des formulaires recette sont chargés à leur ouverture.
Voir [le contrat L03](../docs/api/ADMIN_PAGINATION_SEARCH.md), notamment les
champs recherchables, limites et ordre de déploiement API avant Admin.

L04 ajoute le jour métier et les périodes calculées côté serveur avec
`BUSINESS_TIMEZONE` (IANA, UTC par défaut de compatibilité). L'Admin affiche
les bornes et la date de calcul, conserve les dates finance au retour au module
et distingue valeur des commandes et flux confirmés du registre.
Voir [les définitions et limites L04](../docs/api/ADMIN_REPORTING_METRICS.md).

```bash
flutter pub get
flutter run -d chrome --web-port=3001 --dart-define=API_BASE_URL=http://localhost:3000/api/v1
```

Le compte Admin doit disposer d’un email, d’un mot de passe et d’un TOTP
provisionnés côté Core API. Le dashboard, les commandes, le détail commande,
les annulations/remboursements autorisés, le KDS, le catalogue, les catégories,
les stocks, les recettes et les finances en lecture sont connectés aux endpoints Core API.

Depuis la décision du 17 octobre 2026, Flutter Web est l'interface Admin officielle ; Next.js et son BFF sont retirés. Voir [ADR 0002](../docs/decisions/0002-admin-flutter-web.md).

## Modules opérationnels raccordés

- Food Builder : lecture des produits, édition versionnée des groupes/options/minimums/maximums/incompatibilités/allergènes et prévisualisation par le moteur de prix NestJS. La prévisualisation porte sur la version enregistrée ; enregistrer puis rouvrir avant de vérifier une configuration modifiée. Les snapshots des commandes ne sont pas modifiés.
- Cuisines : lecture des cuisines autorisées ; fournisseurs : création/édition ; achats : consultation et réception complète avec reprise persistée. La création d'achat n'est pas proposée par cet écran.
- Dispatch : lecture/détail des missions, offres, attribution et transfert motivé via le registre de mutations existant. Le choix d'un livreur exige les droits de consultation du référentiel livreurs, réservé au rôle ADMIN par le contrat actuel.
- Livreurs : dossiers/historique et approbation/rejet des dossiers soumis. La consultation des fichiers privés et la carte ne sont pas portées dans cet écran ; aucun GPS fictif n'est affiché.
- Clients : consultation CRM et montants/statistiques serveur.
- Marketing : création/édition de coupons et brouillons de campagnes, archivage ; aucun lancement de campagne simulé.
- Personnel : liste/création et modification de rôle, profil métier, cuisine et activation, sous contrôle IAM serveur. Aucun mot de passe existant n'est lu ou affiché.
- Rapports/audit : statistiques serveur sur la période par défaut et journal paginé ; pas d'export inventé.
- Assistance : tickets, conversations avec curseurs, réponses, changement de statut et étapes autorisées de revue de compte. Une revue ne supprime pas effectivement un compte.

Les droits sont chargés depuis `/admin/capabilities` ; un profil sans droit au dashboard peut se connecter. Les refus serveur sont affichés. Les lectures et formulaires vérifient le contexte cuisine ; les actions sensibles de dispatch/réception réutilisent le registre de reprise. Après un résultat réseau incertain sur une autre écriture, relire les données avant toute nouvelle action. Les écrans IA sans contrat restent indisponibles en session réelle ; le mode démonstration est explicite et isolé.

## Configuration et vérification

Le Core API doit être lancé et ses migrations appliquées selon `backend/README.md`. Utiliser un compte Admin/Staff déjà provisionné (mot de passe et TOTP), ou le script backend `npm run admin:create` ; aucun compte ou secret de déploiement n'est inclus dans Flutter.

`API_BASE_URL` est configuré à la compilation. Pour une application hébergée, fournir l'URL HTTPS réelle et ajouter son origine exacte dans `CORS_ALLOWED_ORIGINS` côté NestJS. En développement, Core accepte les origines localhost/127.0.0.1. La connexion est directe à NestJS, sans serveur Next.js. Les jetons restent uniquement en mémoire ; recharger la page exige une nouvelle connexion.

```bash
flutter analyze --no-pub --no-fatal-infos
flutter test --no-pub --concurrency=1
flutter build web --no-pub --no-wasm-dry-run --dart-define=API_BASE_URL=https://api.example.com/api/v1
```

Depuis `backend/`, après `npm run build` : `node scripts/verify-flutter-admin.cjs` vérifie le client Dart contre NestJS/HTTP, PostgreSQL et Redis réels avec une base temporaire locale et des fixtures MFA, supprimées à la fin. Le launcher lance `admin/test_live/core_api_test.dart` ; ces tests ne ciblent pas les données de développement. Le chemin du SDK est fourni par `FLUTTER_ROOT` (défaut Windows `C:\flutter`). Pour des clones GitHub séparés, définir `MIADOUNOU_ADMIN_PROJECT` vers le dossier Flutter contenant son `pubspec.yaml`. Les prestataires de paiement/FCM/Mapbox et la recette navigateur de production restent des vérifications séparées.

## Lot L01 — compositions de préparation

Le KDS réel et le détail commande lisent désormais les articles structurés du
snapshot serveur : identifiants/version produit, quantité, variante, groupes et
options, notes et allergènes. Les textes complets restent accessibles sans
troncature ; les consignes générales sont séparées des notes d’article.
Les snapshots historiques incomplets affichent explicitement les informations
manquantes, sans consultation du catalogue courant pour les reconstruire.

« Marquer prête » ouvre une relecture des compositions et exige une confirmation
opérateur avant l’appel existant au Core API. Cette confirmation est locale au
dialogue : aucun contrôle par article/poste n’est persisté dans ce lot. Les
conditions de transition restent validées par le serveur. La gestion détaillée
par poste nécessite un futur contrat/migration dédié.

## Lot L02 — sélection et périmètre cuisine

À la connexion, Admin charge les cuisines actives autorisées via
`GET /admin/kitchens`, puis affiche la cuisine sélectionnée par UUID. Ce choix
s’applique au dashboard, aux commandes, au KDS, au catalogue, aux stocks/recettes
et aux finances. Changer de cuisine ferme les dialogues de l’ancien contexte,
recharge les pages et ignore les réponses tardives.

STAFF ne voit que son affectation serveur. ADMIN dispose aussi d’une vue globale
en consultation seule ; sélectionner une cuisine pour les modifications.
Sans cuisine active autorisée, les modules connectés sont bloqués explicitement.
Les villes du store local restent uniquement dans le parcours démo.

Déployer l’API avec la nouvelle route avant la nouvelle compilation Admin.
Contrats et limites : [ADMIN_KITCHEN_SCOPE.md](../docs/api/ADMIN_KITCHEN_SCOPE.md).

Les mutations de commande utilisent des clés `Idempotency-Key` UUID v4. Le
remboursement est affiché uniquement pour un compte `ADMIN`, tandis que le
Core API reste l’autorité finale sur les montants, les statuts et le périmètre
de cuisine.

Le module Finances réel est en lecture seule : synthèse encaissé/remboursé/net,
paiements, remboursements et réconciliation. Les exports et règlements des
livreurs restent hors de cette tranche. La période peut être réglée sur 7, 30
ou 90 jours et chaque paiement/remboursement ouvre le détail financier de sa
commande.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Lab: Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Cookbook: Useful Flutter samples](https://docs.flutter.dev/cookbook)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## Version Flutter

Flutter **3.47.7 stable**, Dart **3.13.5**, commun aux trois projets.
Version fixée dans `.fvmrc` ; voir [la configuration commune](../docs/FLUTTER_TOOLCHAIN.md).


### L05 — reprises et sessions

Les mutations sensibles utilisent une intention durable Core API, une clé stable et un contenu figé. Le bandeau « Opérations à reprendre » restaure les actions non classées après reconnexion. Déconnexion locale immédiate, délai HTTP borné et renouvellement concurrent coordonné. Voir [contrat, migration et limites L05](../docs/api/ADMIN_MUTATION_RECOVERY.md). Déployer la migration et l’API avant ce client ; achats/dispatch restent à raccorder dans leurs lots respectifs. Aucun token sauvegardé dans localStorage.

### L06 — notifications et actualisation

La session réelle utilise les notifications personnelles Core API et la recherche de commandes autorisée. Les modules non raccordés affichent une action désactivée. Actualisation REST annoncée toutes les 60 secondes, backoff borné, suspension en arrière-plan et arrêt au logout ; réglage effectif en mémoire de session. Aucun abonnement WebSocket ajouté. Voir [contrat et limites L06](../docs/api/ADMIN_LIVE_SYNC.md).
