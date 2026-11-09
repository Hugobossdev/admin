# L06 — règlements livreurs et rapprochement

31 octobre 2026 — Core API et worker, Finance Admin, gains Dely.

## État de l’intégration

Prestataire retenu : **GeniusPay**. Le propriétaire confirme que son accès Payout n’est pas encore activé. La documentation publique [API](https://geniuspay.ci/docs/api) concerne l’encaissement ; le [catalogue MCP officiel](https://geniuspay.ci/docs/mcp) mentionne une ressource Payout réservée. Aucun contrat de création/consultation de transfert ni garantie anti-doublon utilisable n’a été obtenu.

Le fournisseur enregistré par `payoutProvider()` reste donc `geniuspay:unconfigured`, `enabled=false`. Aucun paramètre d’environnement ne permet de sélectionner un faux fournisseur en exploitation. L’approbation répond 503 ; aucun appel externe ne part du worker. Le simulateur contractuel est injecté explicitement uniquement par les tests. Cette tranche est **implémentée, validation externe en attente**, et ne constitue pas un décaissement GeniusPay intégré.

Avant l’activation : obtenir le contrat Payout autorisé, le format des bénéficiaires et sa vérification d’identité, l’authentification et les domaines sandbox/live, la consultation par référence marchande même sans réponse de création, l’idempotence et sa durée, les états terminaux, frais/limites et garanties de finalité. Implémenter ensuite l’adaptateur avec des délais HTTP bornés inférieurs au bail de traitement, la collecte autorisée du bénéficiaire, et éventuellement les notifications signées avec relecture serveur ; exercer la sandbox, les doublons et les incidents. Aucune route de webhook GeniusPay n’est inventée dans L06.

## Soldes et demandes Dely

Les gains acquis proviennent des écritures `DRIVER_EARNING` existantes, produites une fois après livraison prouvée. Les XOF restent entiers. `earned` est leur somme ; `reserved` la somme des demandes REQUESTED, APPROVED, PROCESSING et RECONCILIATION_REQUIRED ; `paid` la somme PAID ; `due = earned - paid` ; `available = due - reserved`. `reservedOrPaid = reserved + paid` est conservé pour les clients antérieurs. Un solde historique négatif/incohérent est refusé, sans remise à zéro silencieuse.

- `GET /api/v1/driver/earnings?limit=25&offset=0` ajoute `reserved`, `paid`, `due`, `entriesTotal`, `limit`, `offset`, `hasMore`. Le tableau `entries` et les champs précédents restent présents.
- `GET /api/v1/driver/payouts?limit=26&offset=0` reste un tableau compatible, ordonné par date puis identifiant ; le client utilise une ligne de plus pour détecter la page suivante.
- `POST /api/v1/driver/payouts`, corps `{amount}`, exige une clé d’idempotence, un livreur approuvé, un entier 1…2147483647 et assez de disponible. Une seule nouvelle demande ouverte par livreur est autorisée par transaction Serializable. Des demandes historiques multiples ne sont ni supprimées ni fusionnées.

Une réponse perdue garde le montant et la clé en mémoire Dely ; la reprise renvoie exactement la même demande. Après redémarrage/déconnexion cette mémoire n’est pas persistée : relire l’historique serveur ; la règle d’une demande ouverte empêche une nouvelle réservation avec une autre clé. Un changement de session interrompt aussi les relances automatiques après 401 et empêche un ancien renouvellement de restaurer ses jetons. Les historiques gains/règlements sont paginés indépendamment. Les coordonnées du bénéficiaire ne sont pas collectées avant adoption du contrat GeniusPay.

## Finance Admin

Périmètre global des comptes livreurs, indépendant de la cuisine sélectionnée. Rôle ADMIN obligatoire ; lecture `finance.read`, décisions `finance.payout` (finance et super_admin seulement). STAFF ne reçoit pas ce droit, même avec un profil finance. Les routes et le service appliquent ces contrôles.

| Route sous `/api/v1/admin/payouts` | Contrat |
| --- | --- |
| GET `/` | `{items,total,limit,offset,hasMore,summary,provider,generatedAt}` ; filtres `status`, `driverId`, `from`, `to` |
| GET `/:id` | Demande, solde global du livreur, paire comptable et historique paginé |
| POST `/:id/approve` | REQUESTED → APPROVED ; prestataire actif, destination vérifiée, livreur éligible |
| POST `/:id/reject` | REQUESTED/APPROVED avant début de soumission → REJECTED ; libère la réservation |
| POST `/:id/reconcile` | Planifie une consultation d’un transfert déjà commencé ; ne renvoie jamais le transfert |
| GET `/export` | CSV d’une page cohérente, métadonnées `count,total,offset,hasMore,generatedAt`, audit d’export |

Chaque décision transmet `expectedVersion`, `reason` (3 à 500 caractères) et `Idempotency-Key`. Toute version périmée est refusée. Les erreurs réseau conservent le corps et la clé pendant la session Admin, même après fermeture du dialogue ou changement de cuisine. L’export représente explicitement **la page demandée**, pas tout l’historique. Valeurs CSV échappées et formules neutralisées. Limites : 100 lignes par page, offset maximal 100000, période explicite au plus 366 jours. Les réponses privées sont `Cache-Control: no-store`. Destination et bail interne ne sont pas sérialisés.

## Traitement et registre

La décision Finance ne constitue jamais une preuve de versement. Le worker prend un bail transactionnel de 60 s, incrémente version/tentatives et écrit `submittedAt` **avant** l’appel externe. La référence marchande est l’identifiant immuable de la demande ; la clé du fournisseur inclut l’environnement. Un autre environnement ne peut pas reprendre le transfert.

Après le premier début de soumission, toute reprise est exclusivement une **consultation**. Même un succès synchrone doit être relu. Un crash avant l’appel peut donc laisser une demande à rapprocher : le résultat NOT_FOUND ne permet ni libération ni renvoi automatique. Cette disponibilité réduite est explicite jusqu’à preuve du contrat fournisseur. Un ancien worker dont le bail est expiré ne peut pas clôturer la demande.

La confirmation doit correspondre à la référence marchande, la référence prestataire, le montant, XOF et la destination figée. Une divergence, un timeout ou une réponse inconnue garde la réservation (`RECONCILIATION_REQUIRED`). Un PENDING conforme reste PROCESSING. Seul un échec terminal vérifié libère (`FAILED`). Seul un succès vérifié écrit atomiquement PAID et deux écritures uniques :

- `driver-payout:{id}:driver`, compte DRIVER_PAYOUT, livreur concerné, `-amount` XOF ;
- `driver-payout:{id}:clearing`, compte PAYOUT_CLEARING, sans utilisateur, `+amount` XOF.

Ces écritures représentent le principal confirmé ; aucun frais, mouvement de compte bancaire réel ou rapprochement de relevé externe n’est inventé. Les états, audit et outbox sont transactionnels. L’observation externe n’est conservée que sous forme d’empreinte et de classification, sans payload sensible. La liste/détail/export signalent les écarts de la paire comptable ; ils ne fabriquent aucune écriture historique manquante. Les erreurs de traitement sont journalisées avec l’identifiant de demande, sans contenu fournisseur. Les contrôles automatiques sont espacés progressivement jusqu’à une heure et isolés de la boucle de heartbeat.

## Migration et réversibilité

Migration additive `202610310005_driver_payouts` : version, destination nullable, référence/environnement prestataire, décision, dates de traitement, bail/tentatives et index. Pas de conversion de REQUESTED en PAID ni de bénéficiaire historique inventé. La contrainte montant positif est NOT VALID pour préserver les anciennes données tout en contrôlant les nouvelles écritures ; audit historique requis avant validation globale de cette contrainte.

Déployer seulement avec une sauvegarde cohérente et une recette approuvée. Après usage des nouveaux états, ne pas revenir au seul ancien code : il ne réserve pas tous les nouveaux états. Privilégier correction en avant, ou restauration cohérente code/base après arrêt du worker et rapprochement de tous les transferts potentiels. Ne jamais supprimer un registre de versement pour « réessayer ». Aucun rollback de base réelle n’est réalisé par ce lot.
