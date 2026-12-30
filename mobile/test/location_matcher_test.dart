import 'package:bfc/core/location/area_matcher.dart';
import 'package:bfc/core/location/device_location.dart';
import 'package:bfc/domain/models/bfc_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocoding/geocoding.dart';

void main() {
  const satellite = DeliveryArea(
    id: 'area_satellite',
    city: 'Rawalpindi',
    name: 'Satellite Town',
    displayLabel: 'Satellite Town, Rawalpindi',
    centerLat: 33.6261,
    centerLng: 73.0714,
  );
  const bahria = DeliveryArea(
    id: 'area_bahria',
    city: 'Rawalpindi',
    name: 'Bahria Town Phase 7',
    displayLabel: 'Bahria Town Phase 7, Rawalpindi',
    centerLat: 33.5225,
    centerLng: 73.0950,
  );

  test('nearest delivery area follows the live GPS point', () {
    final nearest = nearestDeliveryArea(
      const [satellite, bahria],
      33.5240,
      73.0960,
    );
    expect(nearest?.id, 'area_bahria');
  });

  test('placemark label skips empty and duplicate parts', () {
    expect(
      formatPlacemark(
        const Placemark(
          street: 'Street 9',
          subLocality: 'Satellite Town',
          locality: 'Rawalpindi',
          administrativeArea: 'Rawalpindi',
        ),
      ),
      'Street 9, Satellite Town, Rawalpindi',
    );
  });
}
