# L10 — rapports, exports, dossiers et catalogue avancé

31 octobre 2026. Extension du Core NestJS et de l’Admin Flutter Web. Définitions `l10-v1`. Les contrats générés du Core restent la source API commune ; aucune application Express ou Dely n’a son propre calcul financier.

## Rapports

`GET /api/v1/admin/reports` exige `reports.read`. `ReportQueryDto` conserve le fuseau `BUSINESS_TIMEZONE`, les bornes incluses et les plages `today|7d|30d|90d` décrites dans [les définitions de période](ADMIN_REPORTING_METRICS.md). Sans filtre : 30 dates civiles. STAFF reste limité à sa cuisine ; ADMIN peut consulter une cuisine ou le global. L’utilisateur actif, son rôle, sa cuisine et ses permissions sont relus en transaction.

La réponse contient `period`, `previous.period`, `generatedAt`, `kitchenId`, `scopeLabel`, `definitionVersion`, `metrics`, `distributions`, `currentSnapshot` et `limitations`. Chaque mesure donne sa clé, son libellé, son unité et sa base de calcul. `null` signifie indisponible ; zéro reste une mesure calculée. La comparaison précédente a exactement la même durée en millisecondes et se termine une milliseconde avant la période courante. Elle ne garantit pas le même nombre de jours civils aux changements d’heure.

| Mesure | Définition |
| --- | --- |
| Commandes créées/annulées/payées | Cohorte `Order.createdAt`, états actuels ; annulations exclues de la valeur payée. Valeur avant remboursements, livraison comprise, distincte d’un CA comptable. |
| Encaissements/remboursements/net | Fonction partagée avec `/admin/finance` : registre XOF `customer_payments`, références `payment:*:customer` positives et `refund:*:customer` négatives, à leur date d’écriture. Sous `finance.read`. Le net peut être négatif. |
| Préparation | Moyenne arrondie en secondes entre les premiers événements `order.preparing` et `order.ready` cohérents de la cohorte créée. Dénominateur explicite ; pas de durée déduite de `updatedAt`. |
| Livraison | Couples `pickedUpAt`/`deliveredAt` cohérents, filtrés par date de remise ; dénominateur explicite. |
| Incidents | Date de création, périmètre de la mission. Répartitions production/livraison : tickets/missions créés dans la période, états relus aujourd’hui. |
| Fidélité/campagnes | Global uniquement et permissions respectives : crédits/débits du registre de points, état des campagnes créées dans chaque période. Pas d’attribution de ventes inventée. |
| Stock courant | `quantity × costMinor` actuel, sous `inventory.read`, séparé de la période. Nombre d’ingrédients à coût nul indiqué. |
| Dû livreurs/réservations | Global et `finance.read`, toutes dates : gains du registre moins règlements payés ; réservations affichées séparément. Même base que L06/Dely, sans ventilation artificielle par cuisine. |
| Coût/marge historiques, CA comptable, personnel | Coût de consommation historique non figé : coût et marge indisponibles. La valeur des commandes payées n’est pas un CA comptable certifié. Aucun classement individuel sans attribution fiable. |

## Exports

`POST /api/v1/admin/reports/export` exige ADMIN, `reports.read` et `reports.export`. Cette permission est accordée aux profils super_admin, direction, auditeur et finance ; elle n’est jamais accordée à STAFF. Le motif contient 3 à 500 caractères. Le client transmet les bornes résolues du rapport affiché et la cuisine. Les droits sont revérifiés avant la remise du fichier.

- `dataset=summary` : mesures courantes/précédentes, bornes de comparaison, instantané courant, répartitions et limites.
- `dataset=orders` : exige aussi `orders.read`, identifiants, dates et états, montant total ; aucune coordonnée client.
- `dataset=ledger` : exige aussi `finance.read`, écritures XOF datées, compte, montant, référence et commande éventuelle. Le filtre cuisine ne peut attribuer les écritures sans commande à une cuisine.
- `format=csv` : UTF-8 BOM, séparateur `;`, cellules entre guillemets, protection des textes débutant par une formule, y compris après espaces/contrôles. Les montants négatifs numériques restent numériques. Plafond **5 000 lignes** hors métadonnées/en-tête.
- `format=pdf` : A4 paysage, polices DejaVu incorporées et licence livrée, en-tête répété, pages numérotées. Plafond **500 lignes**. Une cellule dépassant la hauteur d’une page entraîne un refus explicite invitant à utiliser CSV, jamais une coupe silencieuse.

Un dépassement est HTTP 400 et invite à réduire période/périmètre. Le serveur ne conserve pas le document binaire. La réponse JSON expose `id`, `filename`, `mimeType`, `contentBase64`, `sha256`, `rowCount`, `period`, `scopeLabel` et `generatedAt`. L’audit `reports.exported` conserve auteur, motif, format, dataset, période, cuisine, nombre de lignes, SHA-256 et version de définition. Il prouve la préparation du fichier, pas son enregistrement effectif sur le poste. Un nouvel export peut refléter des données corrigées entre-temps ; il ne prétend pas reproduire un instantané comptable immuable. Un échec de génération ou d’autorisation ne produit pas d’audit de succès.

PDFKit 0.20.2 est ajouté avec version exacte (MIT, [documentation officielle](https://pdfkit.org/)). Les fontes et leur licence sont dans `backend/assets/fonts`, copiées dans l’image Docker. Aucune fonte ni génération distante n’est requise.

## Chronologie et dossiers associés

`GET /api/v1/admin/orders/:id/history?section=events|payments|refunds|support&page=1&limit=20` exige `orders.read` et le périmètre cuisine de la commande. Paiements/remboursements exigent aussi `finance.read`, support exige `support.read`. Limite maximale 100, ordre stable date décroissante puis identifiant. Réponse paginée `items,total,page,limit,hasMore` ; chaque ligne projette seulement identifiant, date, libellé, état, montant et détail autorisé. Le payload brut des événements et les secrets des fournisseurs ne font pas partie de ce nouvel endpoint.

L’Admin ouvre les dossiers paginés depuis la commande et les tickets support sous droits dédiés ; le lien de mission L04 reste disponible. Les tableaux historiques du détail restent des aperçus de compatibilité plafonnés à 100, mais l’écran utilise désormais les pages complètes. `refundableAmount` additionne tous les paiements confirmés, partiels ou remboursés puis retranche les remboursements non échoués/annulés. Le serveur de remboursement reste l’autorité lors de la mutation ; ce montant de lecture ne réserve aucun fonds.

## Catalogue

- `GET /admin/catalog/products/:id/history` : `catalog.read`, même cuisine ; pages de révisions, version décroissante.
- `PATCH /admin/catalog/products/:id/advanced` : `catalog.write`, `expectedVersion`, motif, UUID `Idempotency-Key`, `tags` (50 uniques, 80 caractères max chacun), `cake` optionnel. Absent préserve Cake ; `null` le retire. Les autres métadonnées et variantes sont préservées.
- `POST /admin/catalog/products/:id/publication` : mêmes contrôles ; `action=publish|withdraw`. Publier vérifie cuisine active, variantes/options et références Cake puis rend ACTIVE/disponible. Retirer rend DRAFT/indisponible, y compris si une ancienne configuration est invalide. Un article archivé ne peut pas être réactivé par ce parcours.

Cake configure délai minimal (1–4 320 heures), anticipation maximale (1–180 jours), longueurs de message/instructions (1–1 000), option de message, groupe de décorations, seuil de devis (1–100) et options de taille sur devis. Les références doivent exister et le délai minimal ne doit pas dépasser l’anticipation. Le moteur existant recalcule toujours les prix et refuse les configurations nécessitant un devis manuel ; aucune acceptation commerciale, acompte ou capacité sur mesure n’est inventée. Les formulaires réutilisent la reprise idempotente et refusent un contexte cuisine/session changé. L’éditeur simple reste compatible, avec validation des références Cake conservées lors de la modification d’options.

La migration additive `202610310009_reporting_catalog` crée `ProductRevision`. Chaque produit existant reçoit une révision BASELINE explicitement décrite comme **état observé à la migration**, auteur inconnu. Aucune histoire antérieure n’est reconstruite. Les mutations applicatives de création, édition, disponibilité, archivage, réglages et publication capturent ensuite version, auteur, motif et snapshot (dont variantes/métadonnées). Les écritures SQL/imports hors de ces services ne sont pas transformées en historique par un trigger. Un ajustement de stock reste dans son registre et peut laisser des numéros de versions absents de l’historique éditorial.

## Adoption et limites

Seules des bases jetables ont reçu la migration pendant la recette. Avant adoption : sauvegarde de la base visée, déploiement de la migration additive puis du Core avec ses assets et de l’Admin. Le code antérieur peut fonctionner en présence de la table supplémentaire ; revenir au code antérieur interrompt la capture des nouvelles révisions. Ne pas supprimer une table contenant un historique exploité pour annuler un déploiement.

La recette détaillée, les captures, les empreintes et le patch source sont consignés dans [la validation L10](../../../docs/testing/ADMIN_L10_VALIDATION.md). Les routes profondes/navigation globale, la qualification complète L11, l’activation GeniusPay Payout et le circuit commercial de devis restent distincts. Aucun déploiement ni état « prêt pour la production » n’est déduit de ces tests locaux.
