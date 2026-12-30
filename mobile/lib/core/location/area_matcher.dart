import 'dart:math' as math;

import '../../domain/models/bfc_models.dart';

/// Distance in kilometres between two WGS84 points.
double distanceKm(double lat1, double lng1, double lat2, double lng2) {
  const earthKm = 6371.0;
  final dLat = _rad(lat2 - lat1);
  final dLng = _rad(lng2 - lng1);
  final a =
      math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(_rad(lat1)) *
          math.cos(_rad(lat2)) *
          math.sin(dLng / 2) *
          math.sin(dLng / 2);
  return earthKm * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
}

DeliveryArea? nearestDeliveryArea(
  List<DeliveryArea> areas,
  double lat,
  double lng,
) {
  DeliveryArea? best;
  var bestKm = double.infinity;
  for (final area in areas) {
    final km = distanceKm(lat, lng, area.centerLat, area.centerLng);
    if (km < bestKm) {
      bestKm = km;
      best = area;
    }
  }
  return best;
}

double _rad(double degrees) => degrees * math.pi / 180;
