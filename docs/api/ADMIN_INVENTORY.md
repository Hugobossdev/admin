# Admin — recettes, stocks et achats (L05)

Contrat du 31 octobre 2026, partagé avec l’Admin Flutter. Préfixe `/api/v1`. Montants XOF entiers, unités de stock `g`, `ml`, `piece`, aucune conversion implicite. Une quantité commandée ou un coût ne provient jamais d’une valeur démonstrative préremplie.

## Recettes et catalogue

`POST /admin/recipes` et `PUT /admin/recipes/:id` acceptent `selectionMode` (`BASE_ONLY`, défaut historique, ou `BY_SELECTION`) et `selectionRules[]` : `{kind: VARIANT|OPTION, selectionId, ingredients: [{ingredientId, quantity}]}`. Quantités signées par article, dans l’unité immuable de chaque ingrédient. La base reste positive. Les écarts s’ajoutent à la base avant multiplication par la quantité commandée ; un total négatif est refusé. Une règle vide confirme explicitement l’absence d’effet. Le mode par sélection exige une règle pour chaque variante/option du catalogue. Une option ajoutée ultérieurement sans règle empêche son devis tant que la recette n’est pas complétée. Le mode historique ne déduit aucun grammage des prix ou libellés.

Les devis enregistrent `ingredients` et `recipeVersions`. La création de commande vérifie les versions et besoins avec une comparaison indépendante de l’ordre des clés JSONB, puis réserve les stocks atomiquement. Les anciens devis comportant une recette mais aucune version doivent être renouvelés. Les devis sans recette restent compatibles. Les snapshots de commande et réservations existants sont conservés.

Les variantes s’éditent avec leur `id` existant : le prix de variante remplace le prix de base, les suppléments s’ajoutent ensuite. Un SKU reste unique. L’éditeur d’article permet de modifier ou retirer `imageUrl` ; HTTPS est requis hors développement local, les identifiants dans l’URL sont interdits. Une URL d’image catalogue interne doit référencer un fichier vérifié dans la cuisine. Le parcours de stockage image préexistant n’est pas remplacé ; L05 n’ajoute pas de nouveau téléverseur ni de dépendance.

## Fournisseurs et ingrédients

Sauvegardes `POST/PUT /admin/suppliers[/id]` : rôle ADMIN et `purchases.write`, `expectedVersion` (0 en création), motif ; `email: null` retire l’adresse. Les anciens clients sans version restent compatibles. La clé d’idempotence est utilisée par les nouveaux formulaires et garantit le même reçu pour le même corps.

`GET /admin/purchase-orders/suppliers` est une recherche paginée des fournisseurs actifs, accessible à `purchases.read`, y compris STAFF affecté. Retour minimal `id/name`, aucun téléphone/email. Elle ne donne pas accès à la gestion globale des fournisseurs.

Sauvegardes `POST/PUT /admin/ingredients[/id]` : `inventory.write`, cuisine autorisée, `expectedUpdatedAt` en modification et motif. Cuisine et unité immuables. Date de fiche et stock sont relus avant sauvegarde. Les formulaires fournisseur/ingrédient et création d’achat conservent en mémoire de session la clé et le corps d’un envoi incertain, y compris après fermeture de la fenêtre ; une reprise n’autorise pas un corps différent. Ce mécanisme ne survit pas à la fermeture complète du navigateur : relire les données avant toute nouvelle création.

## Stock physique

`POST /admin/ingredients/:id/counts` : `countedQuantity`, `expectedQuantity`, `expectedReserved`, `expectedUpdatedAt`, `reason`. Le comptage est refusé si l’instantané a changé ou si la quantité physique est inférieure aux réservations. Un comptage sans écart reste audité. Il s’agit d’un comptage individuel, pas d’une session d’inventaire multi-étapes.

`POST /admin/ingredients/:id/losses` : `quantity > 0`, `category` (`EXPIRED`, `DAMAGED`, `SPOILED`, `OTHER`), `reason`. Une perte ne peut consommer le stock réservé. L’ajustement signé existant reste disponible avec motif.

`StockMovement.kind` distingue `COUNT`, `LOSS_*`, `ADJUSTMENT`, `PURCHASE`, `CONSUMPTION`, `RESTORE`. Les mouvements antérieurs restent `LEGACY`, sans classification inventée. Les écritures, audit, outbox et reçu sont dans la même transaction.

## Commandes fournisseur

- `GET /admin/purchase-orders` : liste paginée par cuisine ; `GET /:id` : détail, réceptions, facture et lignes avec `receivedQuantity/remainingQuantity`.
- `POST /admin/purchase-orders` : cuisine, fournisseur actif, lignes uniques `{ingredientId, quantity, unitCostMinor}`. Le nouveau formulaire envoie `draft: true` et crée `DRAFT`. Sans `draft`, maintien de l’ancien comportement `ORDERED`.
- `POST /:id/approve` : `DRAFT → ORDERED`, fournisseur et cuisine actifs, `reason`, `expectedVersion`.
- `POST /:id/receive` : `reason`, `expectedVersion`, `items: [{ingredientId, quantity}]`. Quantités positives, limitées au reliquat, unités vérifiées contre le snapshot. Omission d’`items` : réception de tout le reliquat pour les anciens clients. États `PARTIALLY_RECEIVED` puis `RECEIVED` ; chaque reçu conserve identifiant, date, acteur, motif et lignes. Une autre clé après réception complète est refusée. Une même clé restitue le reçu sans ajouter de stock.
- `POST /:id/cancel` : annulation du reliquat d’un `DRAFT/ORDERED/PARTIALLY_RECEIVED`, état `CANCELED`. Aucun retrait des réceptions déjà enregistrées.
- `POST /:id/invoice` : référence, date d’émission, montant XOF, motif et version. Une référence informative peut être corrigée ; l’ancienne valeur est conservée dans l’événement d’audit métier. Aucun paiement ou rapprochement comptable n’est déclenché, aucune pièce justificative n’est téléversée par cette route.

Toutes les mutations d’achat et de stock nécessitent `Idempotency-Key: UUID`, la permission d’écriture métier et la cuisine autorisée. Les anciennes réceptions `RECEIVED` sans journal JSON sont reconnues comme entièrement reçues. Les nouveaux formulaires utilisent les versions ; les anciens corps sans version restent acceptés avec les invariants transactionnels.

Coût moyen conservé : `(stock × coût courant + reçu × coût commandé) / (stock + reçu)`, calculé avec BigInt puis arrondi au XOF par unité à chaque réception. Le prix commandé est figé ; pas de flottants ni de changement de prix lors de la réception. L’arrondi par réception est celui du modèle existant : ce n’est pas une valorisation comptable à fractions de XOF, et fractionner les réceptions peut affecter les arrondis successifs.

Les opérations durables `ingredient.count`, `ingredient.loss`, `purchase.approve`, `purchase.receive`, `purchase.cancel`, `purchase.invoice` sont exposées dans le registre de reprise L01, avec corps immuable et permission revérifiée.

## Migration et retour arrière

### Recettes en brouillon — 3 novembre 2026

Migration additive `202611030001_recipe_drafts` : `Recipe.status` vaut `DRAFT` ou `ACTIVE`, défaut historique `ACTIVE`. Les routes existantes acceptent `status` optionnel : absent en création → ACTIVE ; absent en édition → état conservé. Une DRAFT peut avoir une base vide et des règles encore incomplètes ; ses lignes renseignées restent validées. L’activation exige une base quantifiée et, en mode BY_SELECTION, toutes les règles connues. Les DRAFT ne participent ni aux réservations d’ingrédients ni aux versions/couverture matière du checkout. Les snapshots de commandes existants restent figés.

L’Admin affiche les brouillons et conserve leur statut à la sauvegarde. L’activation est un changement explicite dans le formulaire. Les données locales `[TEST]` du 03/11/2026 sont synthétiques : 56 ingrédients/coûts/stocks, 18 recettes DRAFT, 50 règles, 3 fournisseurs fictifs désactivés et 56 ajustements de test. Contacts `.invalid`/`+999`, aucune réception d’achat réelle. Ne pas utiliser ces valeurs comme des comptages ou fiches production validés.

Ne pas revenir à un serveur ignorant DRAFT tant que ces lignes sont présentes ; l’ancien code les traiterait comme des recettes de production. Préférer une correction en avant et un remplacement explicite des propositions par les données vérifiées. L’import ciblé `scripts/prepare-catalogue-test-data.cjs` ne réinitialise pas les modifications Admin lors d’une réexécution.

Migration additive `202610310004_inventory_purchases` : modes/règles recette, version fournisseur/achat, réceptions et référence de facture JSON, type des mouvements. Aucune donnée réelle migrée pendant le développement. Tester les sauvegardes et appliquer la migration avant le nouveau serveur.

Un retour au code antérieur seul est dangereux après usage de `BY_SELECTION` ou des réceptions partielles : ce code ne connaît pas ces invariants. Préférer une correction en avant ; sinon suspendre les nouvelles commandes et restaurer code et base cohérents à partir d’une sauvegarde vérifiée. Le patch inverse de développement sert à revoir les changements, pas à autoriser une suppression des mouvements réels.
