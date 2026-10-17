# MIADOUNOU Admin

Prototype Flutter Web de l’interface d’exploitation. Le démarrage normal ouvre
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
flutter run -d chrome --dart-define=API_BASE_URL=http://localhost:3000/api/v1
```

Le compte Admin doit disposer d’un email, d’un mot de passe et d’un TOTP
provisionnés côté Core API. Le dashboard, les commandes, le détail commande,
les annulations/remboursements autorisés, le KDS, le catalogue, les catégories,
les stocks, les recettes et les finances en lecture sont connectés aux endpoints Core API. Les autres écrans restent
signalés `MODULE DÉMO` jusqu’à leur connexion à leurs endpoints respectifs.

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
