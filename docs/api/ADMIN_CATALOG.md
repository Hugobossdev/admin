> Décision du 17 octobre 2026 : l'interface officielle est Flutter Web dans admin/, connectée directement au Core API NestJS. Les descriptions et lots Next.js/BFF ci-dessous sont historiques et ne doivent pas recréer admin-web/. Voir [ADR 0002](../decisions/0002-admin-flutter-web.md) et [le guide Flutter](../../admin/README.md). Les contrats backend restent applicables.

# Catalogue Admin — L10, première tranche

17 octobre 2026. Cible : `admin-web/` Next.js ; Core API unique conservé.

## Consultation livrée

Le BFF autorise GET `/api/v1/admin/catalog/products` et
`/api/v1/admin/catalog/products/:id`. Les routes et les données métier
existaient déjà ; leurs projections de réponse sont maintenant documentées dans
OpenAPI et générées dans `packages/api-contracts/core.d.ts`.
L'autorisation `catalog.read` et les contrôles ADMIN/STAFF restent au Core.

L'interface envoie `page`, `limit=25`, `search` (nom) et la cuisine UUID choisie.
La vue globale omet le filtre uniquement pour les comptes autorisés par le shell.
Le détail affiche prix XOF, version, préparation, stocks physique/réservé/disponible,
variantes, allergènes et groupes de choix enregistrés. Les données JSON historiques
non lisibles sont signalées sans les convertir silencieusement en règles valides.
Une absence d'allergènes renseignés ne garantit pas une absence de contamination.

Une nouvelle sélection, une recherche et un changement de page effacent le détail.
Changement de cuisine ou de module : démontage du composant et invalidation des
réponses en attente. Une erreur, notamment 403, retire les données ; 401 termine
la session. Actualisation manuelle et cadence existante du shell réutilisées.

## Compatibilité et suite

Aucune migration, dépendance, route mobile, règle de prix, réservation
ni snapshot commandé modifié. Retour arrière : retirer le composant du shell et
les deux lectures de la liste BFF ; les annotations de réponse sont additives.

Historique (tranche Next, remplacée par Flutter Web le 17 octobre 2026). État au
9 novembre 2026 : création, variantes, catégories, publication, archivage,
prévisualisation serveur, recettes et envoi de photos (lot 3 du 10 novembre 2026)
sont raccordés dans Admin Flutter (voir `ADMIN_IMPLEMENTATION_PLAN.md`, L10).

Les tests navigateur utilisent un Core HTTP explicitement synthétique, Next/BFF
et Redis réels. Ils couvrent 26 produits, recherche au-delà de la première page,
détail, changement de cuisine pendant une réponse et refus 403. Les tests support
L09 sont rejoués séparément dans la même série. Résultats : `PROJECT_STATE.md`.

## Édition versionnée — deuxième tranche

`PATCH /api/v1/admin/catalog/products/:id/configuration` accepte `CatalogEditDto`
et exige `Idempotency-Key` UUID. Permission `catalog.write` contrôlée par le
guard et le service ; cuisine active et affectée, article non archivé, périmètre
STAFF conservé. L'interface interdit l'édition dans la vue globale.

Champs obligatoires : `expectedVersion`, `reason`, `name`, `basePriceMinor`,
`available`, `prepMinutes`, `configurable`, `allergens`, `modifierGroups`.
Null, champs étrangers et fractions monétaires refusés. Groupes/options réutilisent
les DTO et `validateCatalog` existants : identifiants uniques, choix unique/multiple,
min/max réalisables, suppléments entiers, disponibilités et incompatibilités connues.
Les dépendances conditionnelles ne figurent pas dans ce contrat ; aucune règle
nouvelle n'est inventée. Les configurations historiques contenant des champs
inconnus sont bloquées en édition pour préserver leurs règles.

La transaction sérialisable compare la version consultée et écrit par condition
sur cette version. Deux éditions concurrentes : une seule réussit, l'autre reçoit
409 sans effet. Aucun remplacement automatique de la version du brouillon.
L'interface conserve le brouillon et impose de fermer/relire avant une autre édition.

Clé, contenu, reçu et effets sont atomiques via l'idempotence centrale existante
(conservation de sept jours). Rejeu identique : même résultat sans effet doublé ;
même clé/autre contenu : conflit. Une réponse incertaine fige le formulaire et
permet de reprendre la même clé et le même contenu. Pas de mutation automatique.
Le suivi navigateur reste local au composant : après fermeture/rechargement,
relire le produit. Pas de reprise persistante via le registre L05 pour cette route.
La version protège aussi d'une nouvelle écriture depuis un ancien brouillon après
perte de sa clé. Le formulaire reste monté pendant les actualisations et occupe
la vue du produit, sans permettre de sélectionner un autre produit en parallèle.

Audit `catalog.updated` avec motif et outbox corrélée : cuisine, versions et prix
de base avant/après. Variantes, catégorie, marque, image, métadonnées, stocks et
snapshots historiques conservés. Les nouveaux calculs consomment les groupes
modifiés via `commerce/pricing`, sans moteur de prix Admin concurrent.
Les suppressions laissant une incompatibilité inconnue sont refusées au serveur :
retirer explicitement les références concernées avant de supprimer leurs choix.

Le PUT historique reste compatible et n'acquiert pas implicitement cette
précondition : ne pas déclarer les anciens éditeurs protégés contre les
brouillons obsolètes. Retour arrière : désactiver l'éditeur/BFF avant retrait de
la route serveur ; conserver données, audits et reçus, sans rollback automatique
des prix. Aucune migration à annuler.

Tests supplémentaires : édition/reprise après réponse perdue, reload, conflit et
lecture seule sur ordinateur/tablette ; PostgreSQL isolé pour concurrence,
rejeux, audit/outbox, périmètre, stock/variantes/snapshots conservés et moteur de prix.

## Mise à jour L01 validée — 31 octobre 2026 (Flutter Web)

Cette section décrit les éditeurs Flutter actuels ; les mentions Next/BFF et les résultats datés ci-dessus sont historiques.

- Les formulaires simples produit et recette transmettent la version chargée (`expectedVersion`, zéro à la création). La catégorie transmet son `expectedUpdatedAt` original. Une version produit/recette absente, mal formée ou non positive, ou un timestamp catégorie absent, bloque l’édition avant relecture ; aucune version 1 n’est inventée. Un motif de 3–500 caractères accompagne l’écriture. Les DTO serveur restent compatibles avec les anciens consommateurs : aucun nouveau champ obligatoire public.
- Le payload de variante contient uniquement `id`, `name`, `sku`, `priceMinor`, `isDefault`, `available`. `productId` reçu de Prisma n’est jamais réémis. Les identifiants sont conservés ; les champs non édités du produit restent préservés. « Sans catégorie » envoie explicitement `categoryId:null`.
- Chaque enregistrement simple conserve un UUID et un corps figé. Le double clic est bloqué. Une réponse réseau inconnue ou une réponse de succès illisible verrouille les champs ; la reprise explicite utilise exactement le même envoi. La demande reste en mémoire dans la session API après fermeture du dialogue, par ressource et cuisine (catégories globales). Un nouveau corps ne peut pas remplacer cette demande en attente.
- Après un conflit définitif, fermer/recharger et ouvrir une nouvelle édition ; la version ne se met pas à jour silencieusement sous le brouillon. Les listes sont relues à la fermeture du dialogue, y compris après erreur.
- La reprise automatique par l’utilisateur est bornée à 24 heures, sous la rétention serveur de sept jours. Après expiration, vérification manuelle requise. Aucun nouveau registre durable ni stockage navigateur : déconnexion/rechargement perd la mémoire locale ; relire les données avant une nouvelle opération. Le registre existant des mutations financières/KDS/stock reste inchangé.
- `POST /admin/catalog/products/:id/preview` exige `catalog.read`, y compris lorsque le guard reçoit le template Nest `:id`. La vue globale peut prévisualiser sans autoriser une écriture. Les réponses tardives restent rejetées après changement de cuisine/session ; les droits et le périmètre STAFF restent imposés au serveur.

Les preuves et limites L01 sont dans `docs/testing/ADMIN_L01_VALIDATION.md` à la racine du workspace. Une compilation ou un test avec double ne vaut pas validation PostgreSQL concurrente.

## Finalisation Flutter Web — 3 novembre 2026

Le bilan `Préparer la mise en vente` sépare publication, disponibilité, stock libre et validation métier. Les points portent `kind` (`TECHNICAL`/`BUSINESS`) et `target` ; les formulaires existants sont ouverts après lecture de la version courante, puis `GET /admin/catalog/products/:id/preparation` relit le bilan. Lecture : `catalog.read`, périmètre cuisine serveur conservé.

`CatalogAdvancedDto.compositionStatus?` accepte `PROPOSED | CONFIRMED` : attestation explicite de composition, distincte du prix et des allergènes. Les prix CONFIRMED ne sont pas remis en attente à cause d’un ancien `reviewRequired` ni d’un simple changement d’ordre/étape. Une modification effective de composition invalide les validations concernées. Les métadonnées historiques non objet sont protégées par un refus 409 sans effacement.

Le configurateur réutilise désormais le registre `saveRecoverable` de session ; fermeture/réouverture conserve l’envoi incertain, sa clé et son contenu. Les bornes/défauts sont contrôlés localement et la faisabilité des choix obligatoires est contrôlée côté serveur avec recherche bornée. Les recettes/consommations et menus restent les modèles existants. Archives : PUT et activation refusés. Rapport : `docs/maintenance/ADMIN_CATALOGUE_FINALISATION_20261103.md` dans l’espace racine.
## Saisie des données cuisine sans fournisseur — 4 novembre 2026

Le fournisseur n’est pas un prérequis de la fiche ingrédient, de son coût, du comptage, de l’ajustement de stock ou d’une recette. L’action « Entrée manuelle sans fournisseur » du stock ingrédient impose une quantité positive et réutilise `ingredient.adjust` via le registre d’intentions existant. Le motif peut contenir la référence du ticket d’achat ou du relevé cuisine ; aucune commande d’achat, facture ou mise à jour automatique du coût n’est créée. Le comptage physique reste une action distincte.

Les coûts unitaires se saisissent dans la fiche ingrédient. Les allergènes se contrôlent avec la composition, les emballages et les étiquettes en cuisine ; une donnée incertaine reste non vérifiée. Aucun contrat API, permission ou statut de validation n’est ajouté.

