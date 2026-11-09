# L11 — navigation et fonctions complémentaires

Travaux locaux du 1er novembre 2026. La recette en cours est suivie dans le workspace ; ce contrat ne vaut pas déploiement.

## Navigation Admin

Flutter Router conserve le module et son identifiant dans l’URL à fragment, y compris avant connexion. Chemins : `/dashboard`, `/orders`, `/production`, `/catalog`, `/builder`, `/inventory`, `/kitchens`, `/dispatch`, `/drivers`, `/finance`, `/customers`, `/marketing`, `/staff`, `/reports`, `/audit`, `/assistant`, `/settings`, `/support`, `/cake-quotes`.

Les commandes (chronologie et dossiers associés), missions, livreurs, clients, campagnes, tickets et devis Cake acceptent un UUID après le module. `?kitchen=<UUID>` désigne une cuisine autorisée ; `?kitchen=all` est réservé au contexte global autorisé. Toute autre valeur est refusée. L’URL ne contient ni nom, ni téléphone, ni jeton. Les autorisations serveur restent obligatoires. Le bouton de copie n’accorde aucun droit.

Le retour navigateur ferme les superpositions du dossier précédent. Un changement de cuisine ferme ses formulaires. Les routes inconnues et les cuisines non autorisées affichent une erreur explicite. Le point d’entrée `/` choisit un module autorisé si le tableau de bord est interdit.

Manrope 400–800 est livrée dans les assets Admin avec sa licence OFL ; aucun téléchargement de police n’est requis. La palette claire existante est conservée.

## Coûts matière et contribution

Migration `202611010001_material_costs` : `StockMovement.unitCostMinor` nullable et `orderId` nullable avec FK restrictive/index. Les références anciennes reconnues sont associées à leur commande ; **aucun coût ancien n’est reconstitué**.

La consommation au paiement ou au démarrage de production fige le coût unitaire de l’ingrédient dans la transaction. Un coût courant nul, historiquement ambigu, reste inconnu. La restitution reprend le coût de la consommation originale, jamais le coût courant après un nouvel achat.

Le snapshot du devis marque la couverture matière uniquement si tous les produits possèdent une recette et si des besoins existent. Les rapports `l11-v2` calculent la même cohorte de commandes clôturées, créées dans la période, pour le coût et la contribution :

- `costCohortOrders` : commandes clôturées à valoriser ;
- `costCoveredOrders` : commandes dont les recettes et consommations sont intégralement valorisées ;
- `knownMaterialCost` : coût connu de cette partie de la cohorte ;
- `productionCost` : coût matière de toute la cohorte, sinon `null` ;
- `margin` : net client confirmé à ce jour pour ces mêmes commandes, moins matières, sinon `null`.

Cette contribution comprend les frais facturés au client ; salaires, transport, frais du prestataire et autres charges ne sont pas déduits. Elle ne constitue pas une marge nette comptable. Les flux de trésorerie par date d’écriture restent des indicateurs distincts. Les permissions et périmètres des rapports/export restent inchangés.

## Devis Cake sur mesure

Migration `202611010002_cake_quotes` : `CakeQuote`, lié au client, à la cuisine, au produit, au devis de checkout et à la commande. États : `REQUESTED`, `OFFERED`, `ACCEPTED`, `WITHDRAWN`, `CANCELED`. Une expiration est déterminée par `expiresAt`, sans mutation implicite au GET.

Toutes les écritures utilisent `Idempotency-Key`. Un seul gâteau par demande. Les propositions et retraits requièrent une version et un motif ; les prix sont des entiers XOF. Les champs inconnus du DTO sont refusés.

| Méthode et chemin `/api/v1` | Fonction et droit |
| --- | --- |
| `POST /cake-quotes` | Client : `{addressId,item,requestedTime}` ; options et adresse possédée vérifiées |
| `GET /cake-quotes?page=1&limit=20` | Demandes du client, pagination bornée |
| `GET /cake-quotes/:id` | Dossier possédé, proposition et totaux |
| `POST /cake-quotes/:id/accept` | `{version,paymentMethod}` ; crée la commande canonique, paiement séparé |
| `POST /cake-quotes/:id/cancel` | `{version,reason}` ; annule une demande ou proposition ouverte |
| `GET /admin/cake-quotes` | `cake.read` ; pagination et cuisine |
| `GET /admin/cake-quotes/:id` | `cake.read` ; cuisine imposée aux STAFF |
| `POST /admin/cake-quotes/:id/offer` | `cake.write` : `{version,unitPriceMinor,requestedTime,description,reason}` |
| `POST /admin/cake-quotes/:id/withdraw` | `cake.write` : `{version,reason}` |

`cake.write` est attribué à super_admin et chef, dans leur périmètre. Les profils de lecture générale reçoivent `cake.read` ; le marketing ne peut pas proposer un prix. `GET /catalog/products?customization=cake` filtre les produits comportant une politique Cake ; la pagination catalogue existante s’applique.

La proposition vaut **au maximum 48 heures**, avec une échéance raccourcie pour laisser le délai de production/livraison et quinze minutes de paiement. Les coupons ne s’appliquent pas à ce prix négocié. Le prix unitaire fixé par la cuisine plus les frais de livraison du serveur donnent le total présenté au client.

L’acceptation passe par le même `CommerceService.createOrder` que les autres commandes. La version, la propriété, la validité, la cuisine, la zone, le stock, les recettes, le délai et la capacité sont revérifiés en transaction. Une configuration manuelle sans proposition serveur reste refusée au checkout direct. Un changement de proposition invalide l’ancien devis. Une acceptation ne confirme pas le paiement et ne lance pas la production.

Express crée ensuite l’intention de paiement existante et ouvre son URL HTTPS. La confirmation appartient au webhook serveur. Les règles d’annulation/remboursement existantes restent applicables ; aucun acompte ni pénalité commerciale supplémentaire n’est inventé. Après expiration d’une commande impayée, une nouvelle demande est nécessaire. L’exécution locale n’appelle aucun prestataire réel.

## Préparation d’anonymisation — exécution bloquée

Décision du propriétaire : préparer le traitement avec configuration obligatoire. **Aucun effacement effectif ni endpoint d’exécution n’est livré dans cette tranche** ; le périmètre destructif reste bloqué jusqu’à validation de la conservation et des copies externes.

Migration `202611010003_privacy_preparation` : plans immuables `PrivacyPreparation`, sans copie des coordonnées. `GET /admin/support/tickets/:id/privacy-preparation` recense les volumes et les opérations actives. `POST` sur ce chemin enregistre `{expectedFingerprint,reason}` après vérification de l’identité. Permission globale `privacy.prepare`, ADMIN support/super_admin uniquement. La demande doit être identifiée par son reçu serveur ; son seul titre ne suffit pas.

Le plan fige l’empreinte du dossier et de la politique. Un état différent impose un recalcul. Une même clé rejoue la même préparation. États : `BLOCKED_POLICY` et `BLOCKED_EXTERNAL_REVIEW` ; toujours `effectiveDeletion:false` et `executionAvailable:false`.

`PRIVACY_RETENTION_POLICY_JSON` ne comporte aucune durée par défaut. Format exact :

```json
{
  "version": "reference-de-politique",
  "approvalReference": "reference-de-validation",
  "days": {
    "profile": 0,
    "commerce": 0,
    "support": 0,
    "marketing": 0,
    "security": 0
  },
  "externalSystems": ["inventaire-des-systemes-concernes"]
}
```

Les zéros ci-dessus illustrent uniquement la syntaxe : **ce ne sont pas des durées recommandées ni validées**. Chaque durée doit être un entier de 0 à 36 500 jours. La validation syntaxique ne remplace pas la validation métier/juridique. Une configuration complète ne lève pas le blocage externe : objets, sauvegardes, prestataires et données non structurées doivent être recensés et leur traitement prouvé avant une future exécution. Les registres financiers restent intacts.

## GeniusPay

Le propriétaire confirme que Payout n’est pas activé et demande de laisser les versements bloqués. Aucun adaptateur de transfert ou webhook hypothétique n’est ajouté. Les capacités exposent `configured:false` et l’approbation reste indisponible. Le contrat L06 et ses protections demeurent applicables. Les paiements entrants CinetPay sont distincts.

## Migration et retour arrière

Les trois migrations sont additives. Ne pas effacer `CakeQuote`, ses devis/commandes ou les plans d’anonymisation pour revenir à une version antérieure. Un ancien Core refuserait les personnalisations Cake acceptées par ce parcours ; une ancienne interface pourrait masquer les dossiers. Préférer une correction en avant, ou arrêter les créations de devis et réconcilier les dossiers ouverts avant tout retour coordonné code/base. Les coûts anciens restent `null`, et les nouveaux coûts doivent être conservés. Aucun rollback de base métier n’est exécuté.

La réalisation Cake approuvée doit correspondre à la recette et aux options publiées. La description libre ne crée aucune quantité de matière supplémentaire. Le coût mesure les mouvements de matières enregistrés ; les pertes ou ajouts non enregistrés ne sont pas estimés.

Retour arrière : migrations additives à conserver. Si des devis Cake existent déjà, privilégier une correction en avant ; un ancien binaire ne constitue pas une procédure opérationnelle complète pour ces nouveaux dossiers. Aucun retrait de table ni effacement de registre ne fait partie du retour source.
