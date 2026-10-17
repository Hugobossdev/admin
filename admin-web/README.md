# Miadounou Admin — Next.js

Cible web de production distincte du prototype Flutter `../admin/`, même Core API. Socle : connexion mot de passe/TOTP, session serveur, cuisines, dashboard du jour, commandes avec recherche/pagination et affectation de profils aux membres existants. L08 ajoute le dispatch et les dossiers livreurs ; les autres modules restent désactivés, parité complète prévue L15.

## Local

Node 22.13+, PostgreSQL/Core API migrés, Redis accessible. `npm ci`, copier `.env.example` vers `.env.local` puis générer une clé aléatoire base64 de 32 octets pour ADMIN_SESSION_KEY ; aucun défaut de clé. `npm run dev` ouvre http://127.0.0.1:3001. Utiliser un vrai compte Admin/STAFF provisionné et son code MFA. Aucun identifiant de test ne permet de se connecter au backend réel.

Variables serveur : CORE_API_URL, APP_ORIGIN (origine exacte), ADMIN_REDIS_URL, ADMIN_SESSION_KEY. Ne jamais utiliser NEXT_PUBLIC pour ces valeurs. En production : HTTPS, cookie Secure/__Host, clé partagée entre réplicas, réseau Redis privé, secrets de déploiement et sauvegardes vérifiés. Une interruption Redis termine la disponibilité des sessions BFF de manière fermée ; une clé différente exige reconnexion.

## Contrats et vérification

Depuis backend : `npm run contracts:export`. Ici : `npm run contracts:generate`, `npm run typecheck` (génère aussi les types de routes Next), `npm run lint`, `npm test`, `npm run build`. Les types générés dans `../packages/api-contracts` proviennent des schémas Swagger Core API ; ne pas les modifier manuellement. Les tokens visuels communs sont dans `../packages/design-tokens`.

Pour la coordination Redis réelle : définir ADMIN_TEST_REDIS_URL vers un Redis de test puis `npm test` (aucun flush global). `npx playwright install chromium` puis `npm run test:e2e` lancent Next et un **Core HTTP simulé explicitement** sur 3101/3100, avec une clé éphémère ; aucune route fixture dans l'application production. Ils testent le vrai BFF et le navigateur, pas un prestataire/MFA réel. Sous Windows, PLAYWRIGHT_CHANNEL=msedge permet d’utiliser Edge déjà installé ; en CI, Chromium est installé. Les sessions de test utilisent un espace de clés Redis aléatoire distinct. ADMIN_TEST_REDIS_URL configure ce Redis ; défaut local 127.0.0.1:6380/0 avec des clés aléatoires isolées.

Décisions : [ADR](../docs/decisions/0001-admin-nextjs.md), [IAM](../docs/api/ADMIN_IAM.md). Résultats et limites effectifs : [PROJECT_STATE](../docs/PROJECT_STATE.md). Le socle et la CI ne signifient pas préparation production ou parité complète avec Flutter.

Validation L07 du 17 octobre 2026 : 8 tests BFF/Redis et 12 parcours navigateur réussis, TypeScript/lint et build Next.js réussis. Les parcours navigateur utilisent le Core HTTP simulé explicitement ; la concurrence IAM est vérifiée séparément sur PostgreSQL réel isolé. Le rechargement d’une session existante et les réponses tardives de logout sont couverts.

## Dispatch — L08

Le module Dispatch propose les missions actives, les offres et incidents paginés, l’attribution ou le transfert motivé avant retrait, le dossier et l’historique autorisé des livreurs. Préparer une intervention enregistre son contenu dans Core ; l’exécution et la reprise utilisent la même intention persistée L05. Relire le résultat après une coupure avant toute nouvelle action.

La carte est un instantané Mapbox demandé explicitement, avec jeton conservé dans Core et contrôle du consentement/mission/fraîcheur. Sans configuration ou position récente, aucun point n’est inventé. Les documents privés utilisent des liens S3 de 120 secondes réservés aux réviseurs. Les confirmations de retrait et de remise restent dans Dely.

Contrats et limites de recette : [ADMIN_DISPATCH.md](../docs/api/ADMIN_DISPATCH.md).

Validation L08 du 17 octobre 2026 : 9 tests BFF/Redis et 18 parcours navigateur réussis ; TypeScript, lint et build de production réussis. Le navigateur utilise un Core HTTP synthétique. La concurrence, le transfert audité et les preuves de retrait/remise sont vérifiés séparément sur PostgreSQL isolé. Sous environnement local lent, l’exécution finale a utilisé `node node_modules/@playwright/test/cli.js test --timeout=300000` avec `PLAYWRIGHT_CHANNEL=msedge`. Les tests attendent les réponses de session/cuisines ; les assertions métier restent conservées. La CI distante et les prestataires réels n’ont pas été validés.

## Support et demandes du compte — L09

Le module Support et comptes utilise les tickets du Core : recherche, pagination,
conversation avec messages plus anciens, réponse notifiée au client, statut et
navigation vers la commande liée. La projection client respecte `customers.read`.
STAFF conserve ses limites de cuisine. Les tickets généraux sans commande et
les demandes du compte ont une file globale réservée aux ADMIN autorisés.

Une demande de suppression officielle est identifiée par son reçu serveur,
jamais par son seul titre. Réception, vérification motivée et traitement sont
suivis séparément du statut de conversation. La confirmation de suppression
reste indisponible : le propriétaire n’a pas encore défini la politique de
conservation. Aucun compte ni fichier n’est supprimé par cette interface.

Les réponses et revues conservent leur clé lors d’une reprise réseau. Le suivi
du message en attente est local au composant : après fermeture, relire la
conversation avant tout nouvel envoi. Aucun texte de support dans localStorage.
Migration : index de reçus `20261017120000_support_receipt_lookup`.
Contrat, inventaire et retour arrière : [ADMIN_SUPPORT.md](../docs/api/ADMIN_SUPPORT.md).
Résultats réels des vérifications : [PROJECT_STATE.md](../docs/PROJECT_STATE.md).

## Catalogue — première tranche L10

Consultation centrale : recherche par nom, pages de 25, détail, prix XOF,
variantes, allergènes, stock et groupes Food Builder enregistrés. Les refus
d'accès effacent les données ; les réponses d'une ancienne cuisine sont ignorées.
Édition ciblée nom/prix/disponibilité/délai/allergènes et groupes Food Builder
avec version consultée, motif, audit et reprise de la même clé après réponse
incertaine. Les configurations historiques inconnues sont bloquées en édition.
Création, variantes/catégories/images, prévisualisation et recettes restent à livrer.
Contrat et limites : [ADMIN_CATALOG.md](../docs/api/ADMIN_CATALOG.md).

