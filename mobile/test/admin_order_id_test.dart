import 'package:bfc/features/admin/admin_json.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('admin order actions use order_uuid from admin_list_orders', () {
    expect(
      adminOrderId({
        'order_uuid': '11111111-1111-1111-1111-111111111111',
        'order_code': 'BFC-1027',
      }),
      '11111111-1111-1111-1111-111111111111',
    );
    expect(adminOrderId({'order_code': 'BFC-1027'}), isEmpty);
  });
}
