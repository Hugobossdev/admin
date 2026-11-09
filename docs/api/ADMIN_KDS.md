# L03 — suivi de production

Date : 31 octobre 2026. Périmètre Admin/Core API ; Express et Dely conservent leurs contrats publics.

## Modèle et historique

Migration additive `202610310002_kds_preparation` : `ProductionTicket.version` (1), `priority` (0/1/2), `estimatedReadyAt` (nullable), `preparation` (JSON nullable). Les contraintes SQL bornent version/priorité. Aucun statut ni contrôle historique n’est déduit.

Le suivi contient le hash canonique des `Order.items` et des consignes, une ligne par index du snapshot, un poste saisi par l’opérateur, un état `PENDING/ACTIVE/BLOCKED/DONE`, motif, auteur et date ; deux attestations `quality` et `packaging` comportent auteur/date. Une ligne couvre **toute sa quantité commandée**, sans modification de recette, prix ou réservations. Les noms de postes ne constituent pas un nouveau catalogue obligatoire. Les changements sont conservés dans `OrderEvent` et corrélés à l’audit/outbox.

GET projette les anciens tickets sans les modifier : articles à faire, aucun contrôle. Les tickets déjà READY/HANDED_OFF restent historiques, sans validation rétroactive. Un snapshot manquant/invalide ou modifié après le suivi rend la validation impossible et affiche une anomalie ; il nécessite une réconciliation opérationnelle, pas une fabrication automatique de données.

## API autorisée

- `GET /admin/kds/tickets` : page filtrée par cuisine/statut ; priorité décroissante puis ancienneté. Permissions `production.read`.
- `GET /admin/kds/tickets/:id` : snapshot et suivi courants, même permission et contrôle cuisine.
- `POST /admin/kds/tickets/:id/update` : `Idempotency-Key` UUID, `production.write`, cuisine autorisée et ticket QUEUED/PREPARING. `expectedVersion` requis.
- `POST /admin/kds/tickets/:id/start`, `/complete`, `/admin/orders/:id/ready` : version attendue facultative pour compatibilité historique ; Flutter l’envoie. Les trois restent idempotents. Toute transition READY utilise la même garde transactionnelle.
- Intentions durables : `kds.update`, `kds.start`, `kds.complete` reprennent les mêmes validations, permissions et corps immuables. Après résultat inconnu, relire/reprendre l’intention existante.

Actions update (champs d’une autre action refusés ; valeurs null refusées) :

| Action | Corps en plus de action/expectedVersion | Effet |
| --- | --- | --- |
| LINE | lineIndex, station (1–60 caractères après trim), state, reason facultatif (500 max) | Le motif est obligatoire pour bloquer, résoudre un blocage ou reprendre une ligne terminée. QUEUED autorise seulement l’affectation PENDING. Invalide les deux contrôles. |
| PLAN | priority 0–2 et/ou etaMinutes 0–1440, reason obligatoire | Estimation relative au serveur, 0 l’efface ; omission la conserve. Ne change ni articles ni attestations. |
| CHECK | quality booléen et packaging booléen | Seulement PREPARING avec tous les articles DONE et affectés ; enregistre ou retire les attestations avec l’identité authentifiée. |

READY exige commande active, paiement admissible, ticket et commande PREPARING, couverture exacte du snapshot, toutes les lignes terminées à un poste et les deux attestations. Transaction Serializable avec reprise sur conflit SQL ; une version périmée reste un 409. Les réservations déjà consommées ne le sont jamais à nouveau. La livraison unique et `order.ready` sont enregistrés dans cette même transaction ; l’outbox publie ensuite.

## Synchronisation

Le Socket.IO existant accepte `subscribe.kitchen({kitchenId})` et accuse `{ok:true}` seulement pour ADMIN/STAFF avec `production.read`, cuisine existante et scope autorisé. Une seule cuisine par socket ; maximum 100 demandes de souscription. Le token/session et les permissions sont relus avant chaque émission. Une perte de permission/périmètre déconnecte le socket lors de l’événement suivant ; REST contrôle chaque requête.

`kitchen.changed` contient seulement `eventId`, `type`, `kitchenId`, `occurredAt`. Le périmètre est résolu depuis la commande persistée, jamais depuis un payload fourni par le client. Les événements internes `kds.updated` ne sont transmis ni aux clients ni aux livreurs ; les événements publics tels que `order.ready` gardent leurs destinataires existants. Le worker traite l’outbox et publie via Redis.

Flutter relit REST après souscription/reconnexion, changement, mutation et conflit. Pause en arrière-plan et fermeture au changement de session/cuisine. Polling de secours de 30 secondes au premier plan ; la vue globale sans cuisine utilise ce polling. Les filtres postes/blocages et les compteurs concernent explicitement la page affichée. L’état « Flux cuisine actif » requiert l’accusé autorisé ; sinon l’interface indique l’actualisation périodique.

Dépendance Admin ajoutée : `socket_io_client 3.1.6`, déjà utilisée par Express ; licence MIT et compatibilité client v3 / serveur Socket.IO v4.7+ vérifiées sur [la documentation du package](https://pub.dev/packages/socket_io_client) et [sa licence](https://github.com/rikulo/socket.io-client-dart/blob/master/LICENSE). Backend actuel Socket.IO 4.8.x. Aucun appel à un service externe supplémentaire. Le build Web standard JavaScript est validé. Le contrôle optionnel WebAssembly signale une incompatibilité JS interop dans `socket_io_common 3.1.1` : ne pas annoncer ni activer une livraison Wasm sur la base de cette validation.

## Mise en service et retour arrière

Aucune base partagée n’a été migrée par le lot local. Après sauvegarde et recette de l’environnement cible : migration additive avant démarrage du nouveau backend/worker, puis Admin compilé ; vérifier API, CORS/WebSocket, worker et droits sur la cuisine cible. Le nouveau backend ne doit pas fonctionner sur un schéma dépourvu de ces colonnes.

Retour arrière applicatif : restaurer les sources/livrables précédents via la sauvegarde et le patch de preuve ; garder les colonnes et leurs données, ne pas DROP la traçabilité. **Suspendre les écritures de production si l’ancien backend est restauré**, car il ne protège pas READY par QA. Aucun script destructif de retour arrière n’est exécuté automatiquement.
