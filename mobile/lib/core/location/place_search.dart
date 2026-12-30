import 'dart:convert';

import 'package:http/http.dart' as http;

class PlaceSuggestion {
  const PlaceSuggestion({
    required this.label,
    required this.name,
    required this.city,
    required this.latitude,
    required this.longitude,
  });

  final String label;
  final String name;
  final String city;
  final double latitude;
  final double longitude;
}

class PlaceBias {
  const PlaceBias(this.latitude, this.longitude);

  final double latitude;
  final double longitude;
}

/// Rawalpindi is the default delivery city on the admin area form.
const defaultPlaceBias = PlaceBias(33.5651, 73.0169);

/// Location autosuggestions for the admin delivery-area form.
class PlaceSearchService {
  PlaceSearchService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  final Map<String, PlaceBias> _cityBias = {};

  Future<List<PlaceSuggestion>> suggest(
    String query, {
    String city = '',
  }) async {
    final text = query.trim();
    if (text.length < 3) return const [];

    final cityText = city.trim();
    final bias = await _biasFor(cityText);
    final focused = placeSearchQuery(text, cityText);
    final focusedResults = await _fetch(focused, bias);
    if (focusedResults.isNotEmpty) {
      return rankPlaceSuggestions(focusedResults, cityText);
    }
    if (focused == text) return const [];
    return rankPlaceSuggestions(await _fetch(text, bias), cityText);
  }

  Future<PlaceBias> _biasFor(String city) async {
    if (city.length < 2) return defaultPlaceBias;
    final key = city.toLowerCase();
    final cached = _cityBias[key];
    if (cached != null) return cached;
    try {
      final matches = await _fetch(city, defaultPlaceBias, limit: 3);
      for (final match in matches) {
        if (match.city.toLowerCase() == key ||
            match.name.toLowerCase() == key ||
            match.label.toLowerCase().contains(key)) {
          final bias = PlaceBias(match.latitude, match.longitude);
          _cityBias[key] = bias;
          return bias;
        }
      }
    } catch (_) {
      // Keep the default city bias when the city lookup is unavailable.
    }
    return defaultPlaceBias;
  }

  Future<List<PlaceSuggestion>> _fetch(
    String query,
    PlaceBias bias, {
    int limit = 8,
  }) async {
    final uri = Uri.https('photon.komoot.io', '/api/', {
      'q': query,
      'limit': '$limit',
      'lang': 'en',
      'lat': bias.latitude.toString(),
      'lon': bias.longitude.toString(),
    });
    final response = await _client
        .get(
          uri,
          headers: const {
            'Accept': 'application/json',
            // Photon rejects the default Dart user agent with HTTP 403.
            'User-Agent': 'BFC-Food/1.0 (location-search)',
          },
        )
        .timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) {
      throw StateError('Location search is unavailable right now.');
    }
    return parsePhotonSuggestions(response.body);
  }
}

String placeSearchQuery(String query, String city) {
  final text = query.trim();
  final cityText = city.trim();
  if (cityText.isEmpty) return text;
  if (text.toLowerCase().contains(cityText.toLowerCase())) return text;
  return '$text $cityText';
}

List<PlaceSuggestion> rankPlaceSuggestions(
  List<PlaceSuggestion> suggestions,
  String city,
) {
  final cityText = city.trim().toLowerCase();
  if (cityText.isEmpty || suggestions.length < 2) return suggestions;
  final matched = <PlaceSuggestion>[];
  final rest = <PlaceSuggestion>[];
  for (final suggestion in suggestions) {
    final haystack = '${suggestion.city} ${suggestion.label} ${suggestion.name}'
        .toLowerCase();
    if (haystack.contains(cityText)) {
      matched.add(suggestion);
    } else {
      rest.add(suggestion);
    }
  }
  return [...matched, ...rest];
}

List<PlaceSuggestion> parsePhotonSuggestions(String body) {
  final decoded = jsonDecode(body);
  if (decoded is! Map) return const [];
  final features = decoded['features'];
  if (features is! List) return const [];

  final suggestions = <({PlaceSuggestion place, bool pakistan})>[];
  final seen = <String>{};
  for (final feature in features) {
    if (feature is! Map) continue;
    final properties = feature['properties'];
    final geometry = feature['geometry'];
    if (properties is! Map || geometry is! Map) continue;
    final coordinates = geometry['coordinates'];
    if (coordinates is! List || coordinates.length < 2) continue;
    final lng = (coordinates[0] as num?)?.toDouble();
    final lat = (coordinates[1] as num?)?.toDouble();
    if (lat == null || lng == null) continue;

    final country = '${properties['countrycode'] ?? ''}'.toUpperCase();
    final name = _firstText([
      properties['name'],
      properties['street'],
      properties['district'],
      properties['city'],
    ]);
    if (name.isEmpty) continue;
    final city = cleanPlaceCity(
      _firstText([
        properties['city'],
        properties['county'],
        properties['state'],
      ]),
    );
    final label = [
      name,
      if ('${properties['street'] ?? ''}'.trim().isNotEmpty &&
          '${properties['street']}' != name)
        '${properties['street']}'.trim(),
      if ('${properties['district'] ?? ''}'.trim().isNotEmpty &&
          '${properties['district']}' != name &&
          '${properties['district']}' != city)
        '${properties['district']}'.trim(),
      if (city.isNotEmpty && city != name) city,
      if ('${properties['state'] ?? ''}'.trim().isNotEmpty)
        '${properties['state']}'.trim(),
    ].join(', ');
    final key = '${lat.toStringAsFixed(5)},${lng.toStringAsFixed(5)},$label';
    if (!seen.add(key)) continue;
    suggestions.add((
      place: PlaceSuggestion(
        label: label,
        name: name,
        city: city,
        latitude: lat,
        longitude: lng,
      ),
      pakistan: country == 'PK',
    ));
  }

  final pakistan = [
    for (final item in suggestions)
      if (item.pakistan) item.place,
  ];
  if (pakistan.isNotEmpty) return pakistan;
  return [for (final item in suggestions) item.place];
}

String cleanPlaceCity(String raw) {
  var city = raw.trim();
  city = city.replaceFirst(
    RegExp(r'^Metropolitan Corporation\s+', caseSensitive: false),
    '',
  );
  city = city.replaceFirst(RegExp(r'\s+District$', caseSensitive: false), '');
  city = city.replaceFirst(RegExp(r'\s+Tehsil$', caseSensitive: false), '');
  return city.trim();
}

String _firstText(List<Object?> values) {
  for (final value in values) {
    final text = '${value ?? ''}'.trim();
    if (text.isNotEmpty) return text;
  }
  return '';
}
