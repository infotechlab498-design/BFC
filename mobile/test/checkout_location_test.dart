import 'package:bfc/domain/models/bfc_models.dart';
import 'package:bfc/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const satellite = DeliveryArea(
    id: 'area_satellite',
    city: 'Rawalpindi',
    name: 'Satellite Town',
    displayLabel: 'Satellite Town, Rawalpindi',
    centerLat: 33.6261,
    centerLng: 73.0714,
  );
  const scheme3 = DeliveryArea(
    id: 'area_scheme_3',
    city: 'Rawalpindi',
    name: 'Chaklala Scheme 3',
    displayLabel: 'Chaklala Scheme 3, Rawalpindi',
    centerLat: 33.5964,
    centerLng: 73.0972,
  );

  test('checkout area follows the GPS pin instead of the first saved area', () {
    const state = AppState(
      selectedLocation: 'Satellite Town, Rawalpindi',
      deliveryAreas: [satellite, scheme3],
      locationReady: true,
      gpsLat: 33.5970,
      gpsLng: 73.0968,
      gpsAddressLabel: 'Chaklala Scheme 3, Rawalpindi',
    );

    expect(state.selectedArea?.id, 'area_scheme_3');
    expect(state.deliveryAddressLabel, 'Chaklala Scheme 3, Rawalpindi');
  });

  test('custom search pin overrides GPS for area matching', () {
    const state = AppState(
      selectedLocation: 'Satellite Town, Rawalpindi',
      deliveryAreas: [satellite, scheme3],
      locationReady: true,
      gpsLat: 33.6261,
      gpsLng: 73.0714,
      gpsAddressLabel: 'Satellite Town, Rawalpindi',
      useCustomDelivery: true,
      customDeliveryLat: 33.5970,
      customDeliveryLng: 73.0968,
      customDeliveryLabel: 'Street 18, Chaklala Scheme 3, Rawalpindi',
    );

    expect(state.selectedArea?.id, 'area_scheme_3');
    expect(
      state.deliveryAddressLabel,
      'Street 18, Chaklala Scheme 3, Rawalpindi',
    );
  });
}
