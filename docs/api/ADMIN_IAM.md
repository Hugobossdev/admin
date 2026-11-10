# Core API — profils et capacités Admin L07

Date : 2026-10-16. Source exécutable : `backend/src/modules/identity/admin-permissions.ts`.

## Identité et périmètre

Les quatre rôles UserRole et les JWT existants sont conservés. `users.adminProfile` est nullable, contraint en SQL et limité à ADMIN/STAFF. `super_admin` exige ADMIN. État actuel vérifié le 31 octobre 2026 : null et profil inconnu ne donnent aucune permission. Les droits transitoires STAFF nécessitent le profil explicite `legacy_staff` ; aucun accès historique implicite ne doit être attribué à null. Les profils doivent être affectés explicitement ; les profils ne permettent jamais de dépasser le rôle ou l'affectation cuisine existants. ADMIN conserve le périmètre global adopté ; STAFF reste limité à sa cuisine active. Un profil finance sur STAFF ne donne pas accès aux routes ADMIN de finance.

`GET /api/v1/admin/capabilities` retourne rôle, profil, permissions, profils disponibles, kitchenId et globalScope. Les informations sont calculées côté serveur sur le compte courant, sans faire confiance à un menu ou à un jeton de profil client. AuthService relit compte, session, rôle, cuisine et profil à chaque accès et abonnement WebSocket.

## Matrice des profils

| Profil | Capacités principales |
| --- | --- |
| super_admin | Toutes les permissions, gestion IAM |
| direction | Lecture des modules et indicateurs |
| chef | Dashboard, commandes, production en lecture/écriture, catalogue/stocks/achats en lecture, ruptures de plats et d’options (`catalog.availability`) |
| preparateur | Commandes et production en lecture/écriture, catalogue en lecture, ruptures de plats et d’options (`catalog.availability`) |
| stock | Dashboard, catalogue en lecture, stocks en lecture/écriture |
| achats | Stocks en lecture, approvisionnement en lecture/écriture |
| dispatcher | Commandes/production/livreurs en lecture, dispatch en lecture/écriture |
| finance | Commandes/finance en lecture, remboursement selon contrats existants |
| marketing | Catalogue en lecture, campagnes/promotions en lecture/écriture |
| support | Commandes/clients en lecture, support en lecture/écriture |
| auditeur | Lecture uniquement des modules |

24 permissions explicites distinguent lecture et actions sensibles. Les contrôles de rôle préexistants continuent de s'appliquer : une capacité ne contourne pas @Roles. Les salles de commandes demandent orders.read, en complément des vérifications de cuisine/propriétaire/mission.

## Mutations et révocation

Les routes Admin appliquent une permission déclarée dans le guard global ; une nouvelle route non répertoriée est refusée. Les intentions L05 contrôlent la permission de l'opération à chaque préparation/lecture/exécution, avec le périmètre existant. Les routes alternatives commerce de remboursement/annulation, le support, les broadcasts et les documents privés ne conservent pas un accès ADMIN illimité après affectation d'un profil. Les documents étrangers restent réservés aux gestionnaires IAM ; les autres profils conservent seulement leurs fichiers propres.

Les routes existantes `/admin/staff` sont réutilisées. StaffDto et StaffUpdateDto acceptent adminProfile validé, sans créer un second service IAM ni endpoint concurrent. Le changement de profil, rôle, cuisine, mot de passe ou désactivation révoque les sessions ; l'entrée d'audit est corrélée à l'événement outbox qui contient le profil. La modification prend un verrou transactionnel PostgreSQL commun et relit le gestionnaire dans la transaction. Elle empêche le retrait de son propre accès IAM et la suppression du dernier gestionnaire utilisable (ADMIN disposant de `iam.manage`, mot de passe/MFA configurés et hors récupération), en plus de la règle existante du dernier ADMIN. Isolation Serializable et retries existants conservés. L02 ajoute désormais le parcours d’activation préalable au premier accès (voir le guide ci-dessous).

## Migration et retour arrière

Migration additive `202610160002_admin_permissions` : colonne nullable et contrainte CHECK. Aucun backfill, enum de rôle, état métier ou événement supplémentaire. Appliquer avant la nouvelle API. Une ancienne API ignore la colonne mais n'applique pas les profils : revenir à une ancienne API élargirait les droits des profils restreints. Un retour arrière sûr exige donc de bloquer les connexions administratives concernées et révoquer leurs sessions ; conserver la colonne et l'historique d'audit. Ne pas supprimer la colonne ou les affectations pour faire disparaître le problème. La sauvegarde locale préalable est privée/exclue de Git ; restauration non déclarée testée.

## Vérification

Tests de matrice sur toutes les permissions, couverture de toutes les routes adoptées, opérations alternatives/reprises, révocation et périmètres. `backend/scripts/verify-admin-iam.cjs` crée une base PostgreSQL locale isolée, applique les migrations, oppose deux rétrogradations concurrentes, vérifie un gestionnaire restant, une écriture d'audit et une révocation, puis supprime uniquement cette base de test identifiée. Les résultats réellement obtenus sont dans PROJECT_STATE.md. Les profils proposés ne prouvent pas la disponibilité des modules encore non raccordés au frontend.

## Compléments de validation du 17 octobre

Le guard utilise le chemin canonique reconnu par Express et normalise la casse en repli : modifier la casse de l’URL ne contourne pas une permission. Les actions non déclarées sur commandes, finances et autres collections de lecture sont refusées. Les projections OpenAPI exposent les enums Prisma existants et les montants/compteurs comme entiers ; aucun enum concurrent. Les compteurs de restauration de session et de projection frontend sont distincts pour permettre un rechargement authentifié sans accepter une ancienne réponse de cuisine ou de session.

### Prévisualisation catalogue — correction L01 du 31 octobre 2026

Le POST exact `/admin/catalog/products/:id/preview` relève de `catalog.read`. La classification accepte le template Nest, le template OpenAPI `{id}` et l’URL UUID ; les autres verbes et écritures conservent `catalog.write`. La matrice HTTP L01 traverse le contrôleur et le guard pour les 11 profils ; STAFF hors cuisine est refusé par le service. Aucun rôle ni aucune permission supplémentaire.

## Personnel et sécurité — L02, 31 octobre 2026

Activation par code remis manuellement, récupération contrôlée, remplacement personnel du MFA et gestion des sessions sont décrits dans [ADMIN_ENROLLMENT.md](ADMIN_ENROLLMENT.md). Aucun envoi email/SMS. Les comptes non configurés ou en récupération ne comptent pas comme gestionnaires IAM utilisables pour la protection du dernier gestionnaire.

## Ruptures : permission `catalog.availability` — 9 novembre 2026

- `PATCH /admin/catalog/products/:id/availability` et `PATCH /admin/catalog/products/:id/options/:optionId/availability` relèvent de `catalog.availability` (et non plus de `catalog.write`). Toute autre écriture catalogue garde `catalog.write`.
- Profils : `chef`, `preparateur`, `catalogue`, plus `super_admin`, `administrateur` et `legacy_staff` (implicitement). `preparateur` reçoit aussi `catalog.read` pour consulter la carte qu’il met en rupture.
- La route option ne modifie que `available` : une option par défaut perd ce statut pendant la rupture (identifiant conservé dans `metadata.defaultsOnHold`) et le retrouve à la remise en vente si la configuration l’accepte encore. Refus 409 si un choix obligatoire devient impossible ; `expectedVersion` facultatif (409 si périmé).
- Impact applications : Admin affiche « Rendre (in)disponible » et « Ruptures d’options » avec `catalog.availability`, l’édition et l’archivage avec `catalog.write`. Express lit déjà `available=false` et les défauts ; Dely non concerné.

