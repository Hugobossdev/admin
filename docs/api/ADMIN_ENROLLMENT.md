# Personnel : activation manuelle, MFA et sessions — L02

31 octobre 2026. Core API `/api/v1`, Flutter Web Admin. Canal choisi par le propriétaire : **code remis manuellement après vérification d’identité**. Aucun envoi email/SMS n’est déclenché.

## Parcours opérationnel

1. Dans Personnel, créer un membre avec son email, son profil et sa cuisine pour STAFF. Le mot de passe n’est plus demandé au gestionnaire. Le membre reste sans accès tant que son MFA n’est pas configuré.
2. Sur sa ligne, ouvrir **Configurer l’accès**. Vérifier son identité et le destinataire, saisir un motif, son propre mot de passe et un code MFA courant inutilisé, puis émettre le code.
3. Copier et remettre le code par le canal manuel convenu. Il est affiché uniquement dans cette réponse, pendant l’ouverture de la fenêtre, et expire après 24 h. Aucun message ne doit être présenté comme envoyé automatiquement.
4. Le membre ouvre **Activer mon accès** sur la connexion Admin, saisit son email et le code. L’ouverture consomme ce code et fournit une autorisation distincte valable 15 minutes et une clé MFA privée. Il configure son application d’authentification en TOTP à 6 chiffres / 30 secondes, choisit un mot de passe de 12 à 128 caractères et confirme le nouveau code MFA.
5. La confirmation enregistre atomiquement le mot de passe et le MFA, révoque toutes les anciennes sessions puis renvoie à la connexion normale. Elle ne délivre aucun jeton de session. Le login mot de passe + TOTP reste obligatoire.

Dans Paramètres → Sécurité du compte, **Remplacer mon MFA** exige les facteurs actuels. L’ancien MFA reste effectif tant que la confirmation n’a pas réussi. Mes sessions affiche au maximum 100 connexions actives réellement renvoyées par le serveur, leur date de création/renouvellement/expiration et la session actuelle. Révoquer une autre connexion impose une confirmation ; fermer la session actuelle déconnecte le navigateur.

## Récupération

Un autre ADMIN avec `iam.manage` peut préparer une récupération, après nouvelle authentification et contrôle d’identité. Cette action bloque immédiatement l’ancien accès et révoque les sessions. Elle ne réactive pas un compte désactivé. Le membre termine ensuite le même parcours manuel avec ses nouveaux facteurs.

**Annuler ou laisser expirer le code de récupération ne débloque jamais l’ancien accès.** Réémettre un code après nouveau contrôle si nécessaire. La récupération de soi-même n’offre pas de contournement du MFA : utiliser le remplacement personnel si le facteur existe encore. La perte du facteur du dernier gestionnaire requiert une intervention d’exploitation contrôlée ; il n’existe pas de récupération Web sans preuve du facteur ni de clé universelle.

Après un login ou une action protégée, attendre le prochain code de l’application d’authentification : un TOTP déjà utilisé est rejeté. Une remise initiale ne peut pas remplacer un MFA déjà configuré ; une récupération explicite est requise.

## Routes et contrats

Toutes les réponses nouvelles portent `Cache-Control: no-store` et l’enveloppe `{data: ...}`. Aucune autorité, aucun rôle ou profil n’est accepté dans les corps publics. Les champs inconnus et les paramètres invalides sont rejetés.

| Méthode et route | Autorité | Entrée / résultat |
| --- | --- | --- |
| POST `/admin/staff` | ADMIN + `iam.manage` | Création existante ; `password` devient optionnel. Les anciens payloads valides restent acceptés. |
| GET `/admin/auth/security` | ADMIN/STAFF connecté | `mfaConfigured`, `recoveryPending`, métadonnées de la demande, sans aucun secret |
| GET `/admin/staff/{id}/security` | ADMIN + `iam.manage` | Même état pour un membre administratif |
| POST `/admin/staff/{id}/enrollment` | ADMIN + `iam.manage` et réauthentification | `password`, `totp`, `reason`, `identityVerified:true`, `recover`; réponse `token`, `expiresAt`, `delivery:MANUAL` |
| POST `/admin/staff/{id}/enrollment/cancel` | ADMIN + `iam.manage` et réauthentification | Même DTO ; réponse `cancelled:true` ; aucune réactivation implicite |
| POST `/admin/auth/enrollment/open` | Code + email, sans JWT | `email`, `token` de remise ; réponse nouveau `token`, `secret`, `email`, `expiresAt` |
| POST `/admin/auth/enrollment/finish` | Autorisation de configuration, sans JWT | `token` obtenu à l’ouverture, nouveau `password`, `totp` ; réponse `enrolled:true` |
| POST `/admin/auth/mfa/rotation` | ADMIN/STAFF connecté et réauthentification | `password`, `totp` actuels ; même réponse que l’ouverture |
| GET `/auth/sessions` | Compte connecté | Liste existante, ajout compatible du booléen `current` |
| DELETE `/auth/sessions/{id}` | Propriétaire de la session | Révocation existante de la famille ; un ID étranger ne révoque rien |

États de demande : ISSUED, OPENED, COMPLETED, CANCELLED, EXPIRED. La demande peut aussi être invalidée par un changement du compte ou des droits de l’émetteur ; l’étiquette seule n’accorde jamais d’accès. Le serveur recontrôle l’éligibilité à l’ouverture et à la confirmation.

## Reprise, sécurité et stockage

- Remise : code aléatoire de 256 bits avec UUID ; seul son HMAC est persisté. L’ouverture le remplace par un autre code limité au paramétrage ; le gestionnaire ne reçoit pas le secret MFA du membre.
- Secret MFA : 160 bits aléatoires, chiffrement AES-256-GCM existant lié à l’ID membre. Pas de secret dans une URL, un journal, l’audit ou l’outbox. Mot de passe scrypt existant.
- Une seule demande par membre ; réémission invalide la précédente. Version du compte et empreinte de ses facteurs/attributs d’autorité liées à la demande. Émetteur actif, configuré et autorisé exigé à la finalisation.
- Cinq essais MFA par demande. Les tentatives erronées sont enregistrées même quand la réponse est un refus. Au cinquième échec, la clé en attente est effacée et la demande annulée.
- Limites Redis par IP : ouverture 20/15 min, confirmation 30/15 min, réauthentification 20/15 min ; réauthentification également limitée à 5/15 min par compte. Le MFA courant conserve son contrôle anti-rejeu. Redis indisponible : refus sécurisé.
- Transactions Serializable avec reprise et verrou IAM commun pour émission/annulation/ouverture/finalisation/rotation/modification des rôles. La connexion finale est également Serializable pour empêcher une session tardive avec d’anciens facteurs.
- Perte de réponse à l’ouverture : ne pas retenter aveuglément ; demander un nouveau code. Perte de réponse à la confirmation : le client conserve en mémoire le corps exact et permet son rejeu identique jusqu’à l’expiration. HMAC du reçu, une seule mutation et un seul audit ; un corps différent est refusé. Sans cette mémoire, essayer la connexion normale ou solliciter une nouvelle remise.
- Access/refresh, codes et clés en mémoire Flutter uniquement. Déconnexion ou invalidation de session efface l’état sensible ; fermeture/rechargement perdent la configuration non terminée. Une copie explicite utilise le presse-papiers de l’utilisateur.
- Audit : `staff.enrollment.issued`, `staff.recovery.issued`, `staff.enrollment.cancelled`, `staff.enrollment.opened`, `staff.mfa.rotation.started`, `staff.mfa.enrolled`. Statuts techniques de sécurité sans paramètres sensibles. Les demandes terminées n’ont plus de secret MFA provisoire ; une demande expirée peut conserver son secret chiffré jusqu’à remplacement/annulation, sans possibilité d’utilisation après expiration.

## Migration, déploiement et retour arrière

Migration additive `202610310001_admin_enrollment` : booléen `users.adminRecoveryPending` par défaut faux ; table `AdminEnrollment`, clés étrangères, unicité membre et index d’expiration. Les données/facteurs existants restent inchangés. Pas de modification métier Express/Dely ; login OTP client/livreur inchangé.

Ordre de déploiement à préparer : sauvegarde vérifiée, génération Prisma, migration avec `prisma migrate deploy`, API compatible L02, puis Flutter Web. Conserver la clé `MFA_ENCRYPTION_KEY` et son identifiant existants ; ne jamais générer une autre clé en remplaçant le service. La validation locale a utilisé une clé synthétique uniquement sur des bases jetables.

**Retour arrière : conserver la migration additive et le contrôle serveur `adminRecoveryPending`.** Une ancienne API qui ignore ce champ pourrait réautoriser les anciens facteurs d’un compte en récupération. Avant toute rétrogradation complète, traiter chaque récupération bloquée ou maintenir ces comptes désactivés et leurs sessions révoquées selon une procédure d’exploitation approuvée. Annuler les demandes seules est insuffisant. Ne pas supprimer les comptes, l’audit ni les MFA configurés pour revenir en arrière. Le retour des sources proposé est contrôlé à blanc et n’est pas un rollback automatique de données de production.

## Preuves locales et contrats

Voir le rapport racine `docs/testing/ADMIN_L02_VALIDATION.md`. Tests exécutés avec identités synthétiques, PostgreSQL/PostGIS et Redis jetables ; aucune migration de base partagée, aucune remise réelle ni vérification d’identité humaine certifiée par ces tests. La recette d’un déploiement reste à effectuer.

OpenAPI est exporté des contrôleurs NestJS, puis les types sont régénérés avec `openapi-typescript@7.13.0` (outil temporaire, [MIT et compatibilité Node](https://openapi-ts.dev/introduction)). Les copies Admin/backend doivent être identiques ; ne pas modifier les types à la main. Le générateur n’est pas une dépendance runtime de la plateforme.
