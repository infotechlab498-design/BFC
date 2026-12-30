import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/app_config.dart';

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

const _searchHeaders = {
  'Accept': 'application/json',
  'Accept-Language': 'en',
  'User-Agent': 'BFC-Food/1.0 (location-search)',
};

/// Location autosuggestions from OpenStreetMap, with Google Maps when a key exists.
class PlaceSearchService {
  PlaceSearchService({
    http.Client? client,
    String? googleMapsApiKey,
    Duration searchTimeout = const Duration(seconds: 8),
  }) : _client = client ?? http.Client(),
       // ignore: prefer_initializing_formals
       _searchTimeout = searchTimeout,
       // Optional override used by tests and local config.
       // ignore: prefer_initializing_formals
       _googleMapsApiKey = googleMapsApiKey;

  final http.Client _client;
  final String? _googleMapsApiKey;
  final Duration _searchTimeout;
  final Map<String, PlaceBias> _cityBias = {};
  final Map<String, List<PlaceSuggestion>> _queryCache = {};

  String get googleMapsApiKey =>
      (_googleMapsApiKey ?? AppConfig.googleMapsApiKey).trim();

  Future<List<PlaceSuggestion>> suggest(
    String query, {
    String city = '',
    String hint = '',
  }) {
    return _suggest(query, city: city, hint: hint).timeout(
      _searchTimeout,
      onTimeout: () => throw StateError(
        friendlyPlaceSearchError(TimeoutException('Location search timed out')),
      ),
    );
  }

  Future<List<PlaceSuggestion>> _suggest(
    String query, {
    String city = '',
    String hint = '',
  }) async {
    final text = query.trim();
    if (text.length < 3) return const [];

    final pinned = parsePinnedLocation(text);
    if (pinned != null) return [pinned];

    final cityText = city.trim();
    final cacheKey = '${text.toLowerCase()}|${cityText.toLowerCase()}|$hint';
    final cached = _queryCache[cacheKey];
    if (cached != null) return cached;

    final bias = await _biasFor(cityText);
    final queries = placeSearchQueries(text, city: cityText, hint: hint);
    final pool = <PlaceSuggestion>[];
    Object? lastError;
    for (final candidate in queries.take(4)) {
      try {
        pool.addAll(await _searchProviders(candidate, bias));
        final ranked = rankPlaceSuggestions(
          uniquePlaceSuggestions(pool),
          cityText,
          hint: hint,
          query: text,
        );
        if (ranked.isNotEmpty &&
            _placeSearchLooksResolved(
              ranked.first,
              city: cityText,
              hint: hint,
              query: text,
            )) {
          _queryCache[cacheKey] = ranked;
          return ranked;
        }
      } catch (error) {
        lastError = error;
      }
    }
    final ranked = rankPlaceSuggestions(
      uniquePlaceSuggestions(pool),
      cityText,
      hint: hint,
      query: text,
    );
    if (ranked.isNotEmpty) {
      _queryCache[cacheKey] = ranked;
      return ranked;
    }
    if (lastError != null) {
      throw StateError(friendlyPlaceSearchError(lastError));
    }
    return const [];
  }

  Future<PlaceBias> _biasFor(String city) async {
    if (city.length < 2) return defaultPlaceBias;
    final key = city.toLowerCase();
    final cached = _cityBias[key];
    if (cached != null) return cached;
    try {
      final matches = await _searchProviders(city, defaultPlaceBias, limit: 3);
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

  Future<List<PlaceSuggestion>> _searchProviders(
    String query,
    PlaceBias bias, {
    int limit = 8,
  }) async {
    final collected = <PlaceSuggestion>[];
    Object? lastError;

    Future<void> take(Future<List<PlaceSuggestion>> future) async {
      try {
        collected.addAll(await future);
      } catch (error) {
        lastError ??= error;
      }
    }

    await Future.wait([
      if (googleMapsApiKey.isNotEmpty) take(_fetchGoogle(query, limit: limit)),
      take(_fetchNominatim(query, bias, limit: limit)),
      take(_fetchPhoton(query, bias, limit: limit)),
    ]);

    final unique = uniquePlaceSuggestions(collected);
    if (unique.isEmpty && lastError != null) {
      throw lastError!;
    }
    return unique;
  }

  Future<List<PlaceSuggestion>> _fetchNominatim(
    String query,
    PlaceBias bias, {
    int limit = 8,
  }) async {
    final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
      'q': query,
      'format': 'jsonv2',
      'addressdetails': '1',
      'limit': '$limit',
      'countrycodes': 'pk',
      'accept-language': 'en',
      'viewbox':
          '${bias.longitude - 0.45},${bias.latitude + 0.35},${bias.longitude + 0.45},${bias.latitude - 0.35}',
    });
    final response = await _client
        .get(uri, headers: _searchHeaders)
        .timeout(const Duration(seconds: 6));
    if (response.statusCode != 200) {
      throw StateError('OpenStreetMap search is unavailable right now.');
    }
    return parseNominatimSuggestions(response.body);
  }

  Future<List<PlaceSuggestion>> _fetchPhoton(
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
        .get(uri, headers: _searchHeaders)
        .timeout(const Duration(seconds: 6));
    if (response.statusCode != 200) {
      throw StateError('OpenStreetMap search is unavailable right now.');
    }
    return parsePhotonSuggestions(response.body);
  }

  Future<List<PlaceSuggestion>> _fetchGoogle(
    String query, {
    int limit = 8,
  }) async {
    final uri = Uri.https('maps.googleapis.com', '/maps/api/geocode/json', {
      'address': query,
      'key': googleMapsApiKey,
      'region': 'pk',
      'language': 'en',
    });
    final response = await _client
        .get(uri, headers: const {'Accept': 'application/json'})
        .timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) {
      throw StateError('Google Maps search is unavailable right now.');
    }
    return parseGoogleGeocodeSuggestions(response.body).take(limit).toList();
  }
}

List<String> placeSearchQueries(
  String query, {
  String city = '',
  String hint = '',
}) {
  final queries = <String>[];
  void add(String value) {
    final text = value.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (text.length < 3) return;
    if (queries.any((item) => item.toLowerCase() == text.toLowerCase())) return;
    queries.add(text);
  }

  final normalized = normalizePlaceQuery(query);
  final haystack = '$query $hint $city'.toLowerCase();
  if (hint.trim().isNotEmpty) {
    add(placeSearchQuery(hint, city));
  }
  if (haystack.contains('46210') ||
      haystack.contains('chaklala') ||
      (haystack.contains('scheme 3') && haystack.contains('rawalpindi'))) {
    add('Chaklala Scheme 3 Rawalpindi');
  }
  add(placeSearchQuery(normalized, city));
  add(placeSearchQuery(query, city));
  add(normalized);
  final scheme = RegExp(
    r'scheme\s*\d+',
    caseSensitive: false,
  ).firstMatch('$query $hint');
  if (scheme != null) {
    add(placeSearchQuery(scheme.group(0)!, city));
  }
  return queries;
}

String normalizePlaceQuery(String query) {
  var text = query.trim();
  text = text.replaceAll(RegExp(r'[#,/]+'), ' ');
  text = text.replaceAll(
    RegExp(r'\b(my|the|near|nearby|exact|location)\b', caseSensitive: false),
    ' ',
  );
  text = text.replaceAll(RegExp(r'\b\d{5}\b'), ' ');
  final parts = text
      .split(RegExp(r'\s+'))
      .where((part) => part.trim().isNotEmpty)
      .toList();
  final deduped = <String>[];
  for (final part in parts) {
    if (deduped.isNotEmpty &&
        deduped.last.toLowerCase() == part.toLowerCase()) {
      continue;
    }
    deduped.add(part);
  }
  return deduped.join(' ').trim();
}

PlaceSuggestion? parsePinnedLocation(String query) {
  final text = query.trim();
  final coords = RegExp(r'(-?\d{1,2}\.\d+)\s*,\s*(-?\d{1,3}\.\d+)')
      .firstMatch(text);
  if (coords != null) {
    final lat = double.tryParse(coords.group(1)!);
    final lng = double.tryParse(coords.group(2)!);
    if (lat != null &&
        lng != null &&
        lat >= -90 &&
        lat <= 90 &&
        lng >= -180 &&
        lng <= 180) {
      return PlaceSuggestion(
        label: text,
        name: 'Pinned location',
        city: '',
        latitude: lat,
        longitude: lng,
      );
    }
  }
  return null;
}

String friendlyPlaceSearchError(Object error) {
  final text = '$error';
  if (text.toLowerCase().contains('timeout')) {
    return 'Location search timed out. Try the area name, for example Chaklala Scheme 3.';
  }
  return text.replaceFirst('Bad state: ', '');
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
  String city, {
  String hint = '',
  String query = '',
}) {
  if (suggestions.length < 2) return suggestions;
  final ranked = [...suggestions];
  ranked.sort((a, b) {
    final score = placeSuggestionScore(
      b,
      city: city,
      hint: hint,
      query: query,
    ).compareTo(placeSuggestionScore(a, city: city, hint: hint, query: query));
    if (score != 0) return score;
    return a.label.compareTo(b.label);
  });
  return ranked;
}

int placeSuggestionScore(
  PlaceSuggestion suggestion, {
  String city = '',
  String hint = '',
  String query = '',
}) {
  final haystack = '${suggestion.name} ${suggestion.city} ${suggestion.label}'
      .toLowerCase();
  var score = 0;
  final cityText = city.trim().toLowerCase();
  if (cityText.isNotEmpty && haystack.contains(cityText)) score += 4;
  for (final token in _placeTokens('$hint $query')) {
    if (haystack.contains(token)) score += token.length >= 4 ? 3 : 2;
  }
  final hintText = hint.trim().toLowerCase();
  if (hintText.length >= 3 && haystack.contains(hintText)) score += 6;
  return score;
}

bool _placeSearchLooksResolved(
  PlaceSuggestion suggestion, {
  required String city,
  required String hint,
  required String query,
}) {
  final haystack = '${suggestion.name} ${suggestion.city} ${suggestion.label}'
      .toLowerCase();
  final hintText = hint.trim().toLowerCase();
  if (hintText.length >= 3) return haystack.contains(hintText);
  return placeSuggestionScore(
        suggestion,
        city: city,
        hint: hint,
        query: query,
      ) >=
      6;
}

List<String> _placeTokens(String text) {
  return text
      .toLowerCase()
      .split(RegExp(r'[^a-z0-9]+'))
      .where((token) => token.length >= 2 && token != 'pakistan')
      .toSet()
      .toList();
}

List<PlaceSuggestion> uniquePlaceSuggestions(
  List<PlaceSuggestion> suggestions,
) {
  final seen = <String>{};
  final unique = <PlaceSuggestion>[];
  for (final suggestion in suggestions) {
    final key =
        '${suggestion.latitude.toStringAsFixed(5)},${suggestion.longitude.toStringAsFixed(5)}';
    if (!seen.add(key)) continue;
    unique.add(suggestion);
  }
  return unique;
}

List<PlaceSuggestion> parseNominatimSuggestions(String body) {
  final decoded = jsonDecode(body);
  if (decoded is! List) return const [];
  final suggestions = <PlaceSuggestion>[];
  for (final row in decoded) {
    if (row is! Map) continue;
    final lat = double.tryParse('${row['lat'] ?? ''}');
    final lng = double.tryParse('${row['lon'] ?? ''}');
    if (lat == null || lng == null) continue;
    final address = row['address'];
    final addressMap = address is Map ? address : const {};
    final name = _firstText([
      row['name'],
      addressMap['suburb'],
      addressMap['neighbourhood'],
      addressMap['road'],
      addressMap['city'],
    ]);
    if (name.isEmpty) continue;
    final city = cleanPlaceCity(
      _firstText([
        addressMap['city'],
        addressMap['town'],
        addressMap['municipality'],
        addressMap['county'],
        addressMap['state'],
      ]),
    );
    final label = _firstText([row['display_name'], name]);
    suggestions.add(
      PlaceSuggestion(
        label: label,
        name: name,
        city: city,
        latitude: lat,
        longitude: lng,
      ),
    );
  }
  return suggestions;
}

List<PlaceSuggestion> parseGoogleGeocodeSuggestions(String body) {
  final decoded = jsonDecode(body);
  if (decoded is! Map) return const [];
  if ('${decoded['status']}' != 'OK') return const [];
  final results = decoded['results'];
  if (results is! List) return const [];
  final suggestions = <PlaceSuggestion>[];
  for (final row in results) {
    if (row is! Map) continue;
    final geometry = row['geometry'];
    final location = geometry is Map ? geometry['location'] : null;
    if (location is! Map) continue;
    final lat = (location['lat'] as num?)?.toDouble();
    final lng = (location['lng'] as num?)?.toDouble();
    if (lat == null || lng == null) continue;
    final label = '${row['formatted_address'] ?? ''}'.trim();
    if (label.isEmpty) continue;
    var city = '';
    final components = row['address_components'];
    if (components is List) {
      for (final component in components) {
        if (component is! Map) continue;
        final types = component['types'];
        if (types is List && types.contains('locality')) {
          city = cleanPlaceCity('${component['long_name'] ?? ''}');
          break;
        }
      }
    }
    suggestions.add(
      PlaceSuggestion(
        label: label,
        name: label.split(',').first.trim(),
        city: city,
        latitude: lat,
        longitude: lng,
      ),
    );
  }
  return suggestions;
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
  city = city.replaceFirst(RegExp(r'\s+City$', caseSensitive: false), '');
  return city.trim();
}

String _firstText(List<Object?> values) {
  for (final value in values) {
    final text = '${value ?? ''}'.trim();
    if (text.isNotEmpty) return text;
  }
  return '';
}
