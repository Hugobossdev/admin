# Cuisine visible sur les commandes — design court

Date : 2026-11-21 · Périmètre : ADMIN (commandes) · Taille : petite modification.

## Pourquoi

Le test bout en bout du 21/11 a montré qu'on ne sait pas à quelle cuisine appartient une commande :
ni la liste ni la fiche ne l'indiquent. La cuisine par défaut (Campus France) affichait 0 commande ;
il a fallu essayer les 8 cuisines pour trouver « Hôtel Tiama — Plateau ». En vue « Toutes les
cuisines », tout est en lecture seule et rien ne dit quelle cuisine choisir pour agir.

## Objectifs

- Voir la cuisine de chaque commande sans chercher.
- Depuis la vue globale, passer en un clic dans la bonne cuisine pour agir sur la commande.

## Hors périmètre / à ne pas faire

- Pas de modification du backend ni du contrat d'API.
- La vue « Toutes les cuisines » reste en lecture seule (décision existante).
- Le choix de la cuisine par défaut n'est pas traité ici.

## Approches considérées

- **A — Admin seul (retenue par le propriétaire).** Les commandes renvoyées par
  `GET /admin/orders` et `GET /admin/orders/:id` contiennent déjà `kitchenId` ; le nom vient de
  `AdminKitchenScope.kitchens`, déjà chargé pour le sélecteur. Aucun déploiement serveur.
- **B — Le serveur ajoute le nom de cuisine.** Écartée : redéploiement et contrat à changer, sans
  gain, puisqu'un STAFF ne voit que sa cuisine et qu'un ADMIN les a toutes dans le sélecteur.
- **C — Rendre la vue globale modifiable.** Écartée : contraire à la décision en place.

## Ce qui est décidé

1. **Liste** (`orders_workspace.dart`) : en vue « Toutes les cuisines » seulement, afficher le nom
   de la cuisine de chaque commande. Quand une cuisine est choisie, rien ne change.
2. **Fiche** (`order_detail_view.dart`) : nom de la cuisine sous le numéro de commande, toujours.
3. **Bouton « Gérer dans <cuisine> »** sur la fiche, en vue globale seulement : sélectionne la
   cuisine de la commande (`AdminKitchenScope.select`), ce qui active les actions.

## Laissé au constructeur (mes choix, à corriger si besoin)

- Placement exact dans la ligne : sous le client, comme la zone, ou colonne dédiée ; sur téléphone
  (< 640 px), sous le client.
- `kitchenId` inconnu de la liste des cuisines (cuisine désactivée ou nouvelle) : afficher
  « Cuisine inconnue » plutôt que l'identifiant ; commande sans `kitchenId` : rien.
- `select()` recrée les pages et ferme les dialogues : après le clic, rouvrir la fiche de la même
  commande dans la cuisine choisie si c'est simple, sinon laisser la liste filtrée sur cette cuisine.
- Tests widget : nom affiché en vue globale, absent en vue cuisine, bouton qui change la sélection.
