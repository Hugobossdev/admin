# Dispatch et livreurs Admin — L04

31 octobre 2026. Flutter Web dans `admin/`, Core API partagé avec Express et Dely. Les confirmations terrain restent exclusivement dans Dely.

## Missions et attribution

- `GET /admin/dispatch/jobs?limit&offset&kitchenId&view=active|history|all` : tableau paginé ; `active` par défaut conserve le contrat mobile/Admin existant. `history` sélectionne DELIVERED/FAILED. Les incidents et RETURN_REQUIRED restent visibles dans la file active.
- `GET /admin/dispatch/jobs/:id` : livraison sans secrets, états de commande/paiement/production, incidents paginés par `limit/offset`, et `pickup {eligible,state,expiresAt,attemptsRemaining}`. Les états de code sont NONE, VALID, EXPIRED, LOCKED.
- `GET /admin/dispatch/jobs/:id/candidates?limit&offset` : droit `dispatch.write`, ADMIN ou STAFF de la cuisine. Projection `userId,fullName,city,vehicleType,eligible,reasons,pendingOffer`. Aucun document, téléphone, plaque, consentement ou GPS. Motifs : INACTIVE_ACCOUNT, NOT_APPROVED, NOT_AVAILABLE, ACTIVE_DELIVERY, CURRENT_DRIVER. L’éligibilité est indicative et revérifiée dans la transaction d’attribution.
- Les routes existantes `POST jobs/:id/offers`, `assign`, `reassign` réutilisent les intentions durables `dispatch.offer/assign/reassign`. Offre valable 15–300 secondes. Offre/attribution seulement UNASSIGNED/OFFERED ; transfert seulement ASSIGNED/TO_PICKUP/AT_PICKUP. Aucun transfert après retrait. Un livreur ne peut avoir deux missions actives ; une mission n’a qu’un attributaire.
- `GET jobs/:id/offers?limit&offset` : historique des offres, expiration réconciliée. `POST jobs/:id/expire-offers` vérifie l’expiration sans forcer d’attribution. L’acceptation ou le refus d’une offre reste une action du livreur dans Dely.
- Le détail de commande contient `deliveryId` nullable ; l’Admin propose un accès à la mission, au retrait et aux incidents si `dispatch.read` est présent.

## Retrait

`POST /admin/dispatch/orders/:id/pickup-code`, droit `dispatch.write`, cuisine vérifiée, commande payée et READY, mission attribuée avant retrait. Réponse `{code,expiresAt}` sans cache. Le code opaque de 48 caractères reste compatible avec le champ Dely existant. Aucun code dans un audit, une liste, le stockage navigateur ou une intention durable.

Migration additive `202610310003_dispatch_pickup` : `Delivery.pickupExpiresAt` nullable et `pickupAttempts` (0–5). Le code expire après **600 secondes** ; cinq erreurs de preuve le verrouillent. Le compteur est enregistré même lorsque la réponse est une erreur ; le rejeu de la même clé d’idempotence ne consomme pas un essai supplémentaire. L’émission explicite remplace le code et remet les essais à zéro, sous le quota existant de dix émissions/minute/acteur, qui échoue si Redis est indisponible. Le transfert et le retrait effacent le code et son échéance. Une ancienne preuve sans échéance est invalide : réémettre depuis l’Admin.

L’écran affiche le secret uniquement après action, le masque à échéance, à la fermeture, à l’invisibilité ou au changement de session/cuisine et revérifie l’état toutes les cinq secondes pendant l’affichage. Aucun retrait ou statut livré n’est simulé dans Admin.

## Dossiers et suspension

- `GET /admin/drivers?status&limit&offset` et `GET /admin/drivers/:id?limit&offset&kitchenId` restent ADMIN + `drivers.read`. Le détail ajoute le nombre global `activeDeliveries` ; son historique peut être filtré par cuisine.
- Validation/refus motivés des candidatures SUBMITTED inchangés. `POST /admin/drivers/:id/suspend` exige APPROVED et **zéro mission active**, puis passe à SUSPENDED/OFFLINE, annule les offres en attente, libère les missions uniquement proposées, purge les points SQL et audite le motif. Les missions actives ne sont jamais détachées automatiquement. Avant retrait : transfert explicite préalable. Après retrait, y compris RETURN_REQUIRED : finir le parcours opérationnel existant avant suspension.
- `POST /admin/drivers/:id/reactivate` exige SUSPENDED et des documents à nouveau vérifiés ; retourne APPROVED/OFFLINE. Les deux mutations exigent ADMIN + `drivers.write`, un motif non blanc de 3–500 caractères et l’idempotence existante. Les accès et missions concurrents sont arbitrés par les transactions Serializable.
- Dely reconnaît SUSPENDED à la connexion et à l’actualisation d’activité, affiche le statut et dirige l’activité vers la page de statut. Le serveur refuse disponibilité, acceptation, transitions et GPS interdits ; les lectures d’historique et de gains existantes sont conservées. Aucun nouveau contrat de règlement : suite dans L06.

## Documents et suivi privé

`GET /admin/drivers/:driverId/documents/:fileId/download-url` : ADMIN + `drivers.write`, fichier référencé dans ce dossier, appartenant au livreur et vérifié. Signature S3 120 secondes avec disposition téléchargement ; aucune publication d’objet. L’Admin prépare le lien, puis l’utilisateur clique pour télécharger ; lien en mémoire seulement, effacé à échéance/invisibilité/changement de contexte. Ouverture sans opener ni referrer. La signature ne garantit pas la disponibilité réelle du stockage ou de l’antivirus.

`GET /admin/dispatch/jobs/:id/tracking` : droit `dispatch.read`, cuisine, mission active, attributaire courant actif et approuvé, consentement ; fraîcheur strictement inférieure à 90 secondes. États FRESH, STALE, INACTIVE, NOT_AUTHORIZED, UNAVAILABLE ; aucune coordonnée pour les quatre derniers. Pas d’historique ni de repli sur un ancien attributaire.

`GET jobs/:id/map` réutilise l’image PNG Google Maps côté serveur et revérifie l’autorisation après l’appel prestataire. Quota, délai, taille maximale, logo et attribution existants conservés. Appel uniquement sur demande ; aucun jeton fournisseur ni nouvelle collecte de GPS dans Admin. L’image est effacée à l’échéance, au changement de contexte/invisibilité et à l’échec de vérification ; autorisation revérifiée toutes les cinq secondes pendant l’affichage. L’absence de fournisseur donne une erreur explicite, jamais une carte fictive.

## Validation et retour arrière

Voir `docs/testing/ADMIN_L04_VALIDATION.md` à la racine, `scripts/verify-admin-dispatch.cjs --flutter` (HTTP réel et clients Dart Admin/Dely) et `scripts/verify-driver-dispatch.cjs` (courses PostgreSQL). Bases créées avec nom aléatoire et supprimées par les scripts, aucun reset partagé.

Contrats OpenAPI exportés de Nest puis types générés et copies Admin synchronisées. Sauvegarde avant lot `/tmp/miadounou-l04-20261031/before.tar` ; patch/empreintes dans les preuves. Pour un retour applicatif, arrêter les mutations dispatch avant restauration et conserver les colonnes additives. L’ancien serveur ne connaît pas l’expiration des preuves : ne pas reprendre les retraits avec cette version sans garde équivalente. Réconcilier les dossiers SUSPENDED avant tout retour à un client qui ignore ce statut. Aucun script destructif automatique de retour SQL.

> Mise à jour du 2026-11-15 : `GET /admin/dispatch/jobs/:id/map` (image fixe) est supprimée. La fiche livraison dessine sur des tuiles Google le point renvoyé par `jobs/:id/tracking`, et `GET /admin/dispatch/map` fournit la carte d’ensemble. Voir `GOOGLE_MAPS.md`.
