import 'package:bfc/features/merchant/merchant_add_area_dialog.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('merchant area ids are generated from city and area name', () {
    expect(
      previewMerchantAreaId('Rawalpindi', 'Bahria Town Phase 8'),
      'area_rawalpindi_bahria_town_phase_8',
    );
    expect(previewMerchantAreaId('', ''), 'Generated after save');
  });

  test('delivery radius scroller stays between 0.5 and 30 km', () {
    expect(clampMerchantDeliveryRadius(7.24), 7.0);
    expect(clampMerchantDeliveryRadius(0.1), 0.5);
    expect(clampMerchantDeliveryRadius(40), 30);
    expect(clampMerchantDeliveryRadius(double.nan), 7);
  });

  test('missing area save functions show a readable merchant error', () {
    expect(
      merchantAreaFriendlyError(
        'PostgrestException(message: Could not find the function public.merchant_create_delivery_area, code: PGRST202)',
      ),
      'Delivery areas cannot be saved until the kitchen area functions are installed on the server.',
    );
    expect(
      merchantAreaFriendlyError('AREA_RADIUS_INVALID'),
      'Set the delivery radius between 0.5 and 30 km.',
    );
  });
}
