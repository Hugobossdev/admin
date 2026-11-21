# Fiche plat unique — design

Date : 2026-11-21 · Périmètre : ADMIN (catalogue, Food Builder) + BACKEND (une route de duplication) · Taille : projet.

## Pourquoi

Le propriétaire veut « gérer ses plats » sans chercher. Aujourd'hui un plat est éparpillé :

- **Catalogue → « Nouvel article »** (`CatalogEditorDialog`, `CatalogEditorKind.product`) crée le plat (nom, prix, photo, variantes) mais pas ses options.
- **Catalogue → menu ⋮** ouvre des fenêtres séparées : « Modifier l'article », « Réglages, publication et historique » (`CatalogAdvancedDialog`), « Déplacer vers une catégorie », disponibilité, « Ruptures d'options » (`OptionAvailabilityDialog`), « Archiver ». Aucune entrée vers les options.
- **Food Builder** (autre page, `CatalogConfigurationPage`) est le seul accès à `ConfigurationEditor` (groupes et options). Son bouton « Ajouter un groupe » est sous tous les groupes existants, introuvable sur un plat comme « Menu familial ».

Constat en direct le 21/11 : en créant un article, le propriétaire ne trouvait pas où ajouter les options, puis ne trouvait pas le bouton dans le Food Builder.

## Objectifs

- Un plat s'ouvre dans **une seule fenêtre à onglets** : **Infos · Options · Publication · Historique**.
- On y arrive **depuis le Catalogue** (clic sur la ligne et entrées du menu ⋮) **et depuis le Food Builder** (« Configurer / vérifier le prix »), toujours la même fiche.
- **Créer un plat** ouvre cette fiche ; après le premier enregistrement des Infos, l'onglet **Options** est disponible tout de suite.
- **Options** : « Ajouter un groupe » en haut, et un **sommaire des groupes** cliquable (titre, règle de choix, nombre d'options) pour aller directement à un groupe.
- En-tête de la fiche : nom, statut (brouillon / publié / archivé), cuisine, et les actions **Dupliquer** et **Archiver**.
- **Dupliquer** crée une copie en brouillon (nom « <nom> (copie) »), non publiée, avec ses options, et ouvre la fiche de la copie.

## Hors périmètre / à ne pas faire

- Pas de suppression définitive d'un plat : on archive (les commandes passées gardent leur instantané ; AGENTS.md §4).
- Pas de nouvelle règle métier sur les options (min/max, conditions, suppléments) : l'éditeur existant est réutilisé tel quel, seul son placement change.
- Pas de refonte du Catalogue ni du Food Builder au-delà de leurs points d'entrée.
- La gestion des catégories (fenêtre « Catégories ») et des recettes reste où elle est.
- Allergènes : non traités ici (sujet séparé en attente de décision).

## Contraintes

- Règles AGENTS.md : prix et validations recalculés côté serveur ; mutations idempotentes (clé d'idempotence comme les éditeurs actuels) ; audit des actions sensibles ; montants XOF entiers ; textes en français, sans jargon.
- Vue « Toutes les cuisines » : lecture seule, comme partout (onglets consultables, actions masquées ou désactivées).
- Permissions existantes inchangées (`catalog.*`, rôle ADMIN là où le serveur l'exige) ; un onglet ou bouton non autorisé est masqué.
- Chaque onglet garde **son propre enregistrement** vers sa route actuelle (`PUT catalog/products/:id`, `PATCH .../configuration`, `PATCH .../advanced`, `POST .../publication`) avec sa version et son motif : pas de bouton « Tout enregistrer » qui mélangerait plusieurs écritures.
- Quitter un onglet ou fermer la fiche avec des modifications non enregistrées demande confirmation.
- Pas de nouvelle dépendance. Flutter Web responsive : sur écran étroit, la fiche passe en plein écran et les onglets restent accessibles.

## Approches considérées

- **A — Fiche plat unique (retenue par le propriétaire).** Une fenêtre à onglets qui accueille les éditeurs existants. Tout ce qui concerne un plat est au même endroit.
- **B — Relier les deux écrans.** Ajouter « Personnaliser » au menu ⋮ et un bouton après création, remonter « Ajouter un groupe ». Écartée : rapide, mais deux écrans à connaître restent.
- **C — Tout fusionner dans un seul formulaire avec un seul enregistrement.** Écartée : mélange des écritures serveur distinctes (versions, motifs, droits différents), risque d'enregistrements partiels.

## Ce qui est décidé

1. **Onglets** :
   - **Infos** : le contenu actuel de « Modifier l'article » / « Nouvel article » (nom, description, catégorie, prix, photo, variantes, préparation, disponibilité).
   - **Options** : `ConfigurationEditor` (groupes, options, ingrédients retirables, vue client, « Vérifier le prix serveur ») + « Ajouter un groupe » en haut + sommaire.
   - **Publication** : le contenu de « Réglages, publication et historique » hors historique (statut, préparation de mise en vente, publier) et les « Ruptures d'options ».
   - **Historique** : `RecordHistory` du plat.
2. **Création** : « Nouvel article » ouvre la fiche sur Infos ; les autres onglets sont grisés avec la mention « Enregistre d'abord les infos du plat » jusqu'au premier enregistrement réussi, puis la fiche bascule sur l'onglet Options.
3. **Points d'entrée** : clic sur une ligne du Catalogue → fiche, onglet Infos ; menu ⋮ « Modifier l'article » → Infos, « Personnaliser les options » (nouvelle entrée) → Options, « Réglages, publication et historique » → Publication ; Food Builder « Configurer / vérifier le prix » → Options. Les entrées ⋮ « Déplacer vers une catégorie », disponibilité, « Historique du stock », « Archiver » restent dans le menu.
4. **Dupliquer** : nouvelle route serveur `POST /admin/catalog/products/:id/duplicate` (idempotente, auditée, même droit que la création) qui copie dans une transaction les infos, variantes et la configuration d'options dans un nouveau plat de la **même cuisine**, au statut brouillon, non disponible, sans stock ni historique ni vérifications (prix, composition, allergènes repartent « à confirmer »). La réponse est le nouveau plat ; l'Admin ouvre sa fiche.

## Précisions après relecture (mes choix, à corriger si besoin)

- **Préparation de mise en vente** : l'onglet Publication embarque la liste par plat de `CatalogPreparationDetail` (`GET catalog/products/:id/preparation`). Ses boutons « Corriger » font basculer la fiche sur l'onglet concerné (Infos, Options, Publication) au lieu d'ouvrir une ancienne fenêtre par-dessus ; seule la recette, hors fiche, garde sa fenêtre actuelle. La page « Préparer la mise en vente » ouvre la fiche du plat.
- **Disponibilité** : l'onglet Infos montre l'interrupteur de disponibilité, branché sur la route existante `PATCH .../availability` avec son droit `catalog.availability` (masqué sans ce droit). Les entrées ⋮ « disponibilité » et « Ruptures d'options » restent dans le menu comme raccourcis ; « Ruptures d'options » ouvre la fiche sur Publication.
- **Rechargement après enregistrement** : Infos (`PUT products/:id`) et Options (`PATCH .../configuration`) envoient chacun leur copie du plat ; après tout enregistrement réussi, la fiche relit le plat et rafraîchit tous les onglets, pour qu'aucun onglet n'écrase l'autre ni n'échoue sur une version périmée.
- **Plat archivé** : la fiche s'ouvre en lecture seule (le serveur refuse toute modification) ; **Dupliquer reste possible**, c'est la façon de repartir d'un plat archivé.
- **Contenu de la copie** : sont copiés les infos, la photo, les variantes, les groupes et options (avec leurs ruptures), les ingrédients retirables, `metadata.cakeBuilder` (la politique gâteau est revalidée par `validateCakePolicy`), les étiquettes et la portion. Sont **remis à zéro** : statut (brouillon, non disponible), stock, statuts de revue (prix, composition, allergènes « à confirmer »), vérifications d'allergènes, historique, recette. **Slug et SKU de variantes** sont régénérés (uniques).
- **Identifiants** : la copie reçoit de **nouveaux identifiants** de groupes, d'options et de variantes, et toutes les références internes du plat sont remappées (conditions d'affichage, `defaultsOnHold`, politique gâteau). Rien n'est partagé avec l'original.

## Laissé au constructeur (mes choix, à corriger si besoin)

- Fiche en `Dialog` large (plein écran sous 720 px, comme la fiche commande) plutôt qu'une nouvelle page routée ; adresse partageable `/catalog/<id>` si `LinkedRecord` peut l'ouvrir simplement, sinon plus tard.
- Façon d'embarquer les éditeurs existants (extraire leur corps en widgets réutilisables sans leur cadre de dialogue) : au constructeur, sans changer leur comportement ni leurs appels serveur ; leurs tests existants doivent continuer à passer.
- Le sommaire des groupes : liste repliable au-dessus des groupes ; clic = défilement jusqu'au groupe.
- Nom de la copie : « <nom> (copie) », tronqué si la limite de longueur du nom est atteinte.
- Copie d'une recette liée et de la photo : la photo est reprise (même URL) ; la recette n'est pas copiée (elle reste à créer pour la copie).
- Tests : widgets (onglets, création puis bascule sur Options, entrées du Catalogue et du Food Builder, sommaire, garde des modifications non enregistrées) ; backend `node:test` pour la duplication (copie complète, brouillon, idempotence, droit, cuisine).
