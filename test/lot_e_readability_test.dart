import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/features/shell/kitchen_selector.dart';
import 'package:miadounou_admin/features/shell/operation_records.dart';

void main() {
  test('UUID → numéro court, texte libre conservé', () {
    expect(
      shortenIds('Réclamation commande 04ed7838-d684-4a1b-9c2d-0123456789ab'),
      'Réclamation commande #04ED7838',
    );
    expect(shortenIds('#MD-1042'), '#MD-1042');
  });

  test('valeurs techniques traduites', () {
    expect(displayValue('super_admin'), 'Super administrateur');
    expect(displayValue('STAFF'), 'Équipe cuisine');
    expect(displayValue('checkout.quoted'), 'Paiement — calcul du montant');
    expect(displayValue('cart.updated'), 'Panier — mise à jour');
    expect(displayValue('inconnu.truc'), 'inconnu.truc');
  });

  test('nom de cuisine sans le préfixe de marque', () {
    expect(
      kitchenShortName('Miadounou Express — Hôtel Kanty — Hall'),
      'Hôtel Kanty — Hall',
    );
    expect(kitchenShortName('Miadounou Express'), 'Miadounou Express');
  });
}
