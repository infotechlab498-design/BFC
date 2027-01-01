import 'package:bfc/features/admin/admin_loader.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('merchant filter keeps only products owned by the selected merchant', () {
    const merchantId = 'm_m24_pizza_9015';

    expect(
      productBelongsToMerchant({
        'owner_merchant_id': merchantId,
        'merchant_id': merchantId,
        'merchant_name': 'M24 PIZZA',
      }, merchantId),
      isTrue,
    );
    expect(
      productBelongsToMerchant({
        'owner_merchant_id': 'm_ops_verify_kitchen_1_1391',
        'merchant_id': 'm_ops_verify_kitchen_1_1391',
        'merchant_name': 'Ops Verify Kitchen 154310',
      }, merchantId),
      isFalse,
    );
    expect(
      productBelongsToMerchant({
        'owner_merchant_id': null,
        'merchant_id': merchantId,
        'merchant_name': 'M24 PIZZA',
      }, merchantId),
      isFalse,
    );
    expect(
      productBelongsToMerchant({
        'owner_merchant_id': '',
        'merchant_id': merchantId,
      }, merchantId),
      isFalse,
    );
    expect(
      productBelongsToMerchant({
        'name': 'Zinger Burger',
        'merchant_name': null,
      }, merchantId),
      isFalse,
    );
  });
}
