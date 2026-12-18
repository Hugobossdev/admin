import 'package:flutter_test/flutter_test.dart';
import 'package:miadounou_admin/features/orders/management/order_vocabulary.dart';

void main() {
  test('PAY-10 : les références techniques de création ne sont pas affichées', () {
    expect(isTechnicalPaymentReference('saspay_creating_abc'), isTrue);
    expect(isTechnicalPaymentReference('paydunya_creating_abc'), isTrue);
    expect(isTechnicalPaymentReference('SP-12345'), isFalse);
    expect(isTechnicalPaymentReference(''), isTrue);
  });
}
