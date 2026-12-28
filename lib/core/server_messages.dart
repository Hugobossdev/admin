/// French text for the Core API refusals an operator can meet. The backend
/// messages are shared with Dely, which recognises the exact English text, so
/// they are translated here. Unknown messages keep the server text.
const _french = {
  'Active driver account required.': 'Ce compte livreur n’est pas actif.',
  'Complete driver onboarding first.':
      'Ce livreur n’a pas terminé son inscription.',
  'Driver approval required.': 'Le dossier de ce livreur doit être validé.',
  'Driver not found.': 'Livreur introuvable.',
  'Delivery not found.': 'Livraison introuvable.',
  'Order not found.': 'Commande introuvable.',
  'Offer not found.': 'Offre introuvable.',
  'Offer is no longer pending.': 'Cette offre n’est plus en attente.',
  'Delivery is not active.': 'Cette livraison n’est plus en cours.',
  'Delivery/order kitchen mismatch.':
      'La livraison et la commande ne dépendent pas de la même cuisine.',
  'Only submitted applications can be reviewed.':
      'Seul un dossier soumis peut être examiné.',
  'Driver status changed. Refresh the dossier.':
      'Le statut du livreur a changé : actualise le dossier.',
  'Transfer missions before pickup, or finish active missions before suspension.': 'Réaffecte ses missions avant le retrait, ou attends leur fin, avant de suspendre ce livreur.',
  'City is required.': 'La ville est requise.',
  'Vehicle registration required.':
      'L’immatriculation du véhicule est requise.',
  'Driver must be approved and available.':
      'Le livreur doit être validé et disponible.',
  'Driver already has an active delivery.':
      'Ce livreur a déjà une livraison en cours.',
  'Driver holds too much cash. Cash must be handed over first.':
      'Ce livreur détient trop d’espèces : il doit d’abord les remettre.',
  'Order is not eligible for delivery.':
      'Cette commande ne peut pas être livrée.',
  'Delivery cannot be assigned in this state.':
      'La livraison ne peut plus être affectée à cette étape.',
  'Already assigned to this driver.':
      'La livraison est déjà confiée à ce livreur.',
  'Assignment changed; retry.':
      'L’affectation vient de changer : actualise puis réessaie.',
  'Delivery already assigned.': 'Cette livraison est déjà affectée.',
  'Driver already has an offer.': 'Ce livreur a déjà une offre en attente.',
  'Too many pending offers.': 'Trop d’offres en attente pour cette livraison.',
  'Invalid delivery transition.': 'Cette étape n’est pas possible maintenant.',
  'Delivery changed; retry.':
      'La livraison vient de changer : actualise puis réessaie.',
  'Order changed; retry.':
      'La commande vient de changer : actualise puis réessaie.',
  'Kitchen has not marked the order ready.':
      'La cuisine n’a pas encore indiqué que la commande est prête.',
  'Proof is unavailable at this stage.':
      'Le code n’est pas disponible à cette étape.',
  'Too many proof requests. Retry after one minute.':
      'Trop de demandes de code. Réessaie dans une minute.',
};

String serverMessage(String message) => _french[message.trim()] ?? message;
