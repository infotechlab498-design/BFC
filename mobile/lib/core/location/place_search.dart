import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../network/bfc_api_client.dart';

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

/// Location autosuggestions from OpenStreetMap, known BFC places, and Google Maps.
class PlaceSearchService {
  PlaceSearchService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  final Map<String, PlaceBias> _cityBias = {};
  final Map<String, List<PlaceSuggestion>> _queryCache = {};

  Future<List<PlaceSuggestion>> suggest(
    String query, {
    String city = '',
    String hint = '',
  }) async {
    final text = query.trim();
    if (text.length < 3) return const [];

    final pinned = parsePinnedLocation(text);
    if (pinned != null) return [pinned];

    final cityText = city.trim();
    final cacheKey =
        '${text.toLowerCase()}|${cityText.toLowerCase()}|${hint.trim().toLowerCase()}';
    final cached = _queryCache[cacheKey];
    if (cached != null) return cached;

    final bias = await _biasFor(cityText);
    final queries = placeSearchQueries(text, city: cityText, hint: hint);
    final pool = <PlaceSuggestion>[];
    Object? lastError;
    pool.addAll(await _fetchKnownPlaces(text, city: cityText, hint: hint));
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
      take(_fetchApi(query, bias, limit: limit)),
      take(_fetchRemote(query, bias, limit: limit)),
      take(_fetchNominatim(query, bias, limit: limit)),
      take(_fetchPhoton(query, bias, limit: limit)),
    ]);

    final unique = uniquePlaceSuggestions(collected);
    if (unique.isEmpty && lastError != null) {
      throw lastError!;
    }
    return unique;
  }

  Future<List<PlaceSuggestion>> _fetchApi(
    String query,
    PlaceBias bias, {
    int limit = 8,
  }) async {
    try {
      if (!BfcApiClient.instance.isEnabled) return const [];
      final raw = await BfcApiClient.instance.getJson(
        '/api/places/search?q=${Uri.encodeQueryComponent(query)}',
      );
      final rows = raw is Map ? raw['rows'] : raw;
      if (rows is! List) return const [];
      final suggestions = <PlaceSuggestion>[];
      for (final row in rows) {
        if (row is! Map) continue;
        final lat = double.tryParse('${row['lat'] ?? row['latitude'] ?? ''}');
        final lng = double.tryParse('${row['lon'] ?? row['lng'] ?? row['longitude'] ?? ''}');
        final label = '${row['display_name'] ?? row['label'] ?? row['name'] ?? ''}'.trim();
        if (lat == null || lng == null || label.isEmpty) continue;
        suggestions.add(
          PlaceSuggestion(
            label: label,
            name: '${row['name'] ?? label.split(',').first}'.trim(),
            city: '${row['city'] ?? ''}'.trim(),
            latitude: lat,
            longitude: lng,
          ),
        );
        if (suggestions.length >= limit) break;
      }
      return suggestions;
    } catch (_) {
      return const [];
    }
  }

  Future<List<PlaceSuggestion>> _fetchRemote(
    String query,
    PlaceBias bias, {
    int limit = 8,
  }) async {
    try {
      final response = await Supabase.instance.client.functions
          .invoke(
            'search-places',
            body: {
              'query': query,
              'lat': bias.latitude,
              'lng': bias.longitude,
              'limit': limit,
            },
          )
          .timeout(const Duration(seconds: 8));
      return parseRemotePlaceSuggestions(response.data);
    } catch (_) {
      // Google Maps stays on the server. OSM search still runs in the client.
      return const [];
    }
  }

  Future<List<PlaceSuggestion>> _fetchKnownPlaces(
    String query, {
    required String city,
    required String hint,
  }) async {
    try {
      final client = Supabase.instance.client;
      final needles = <String>{
        knownPlaceNeedle(query, city: city, hint: hint),
        ...placeSearchQueries(query, city: city, hint: hint),
      }.where((needle) => needle.trim().length >= 3).take(5);
      final collected = <PlaceSuggestion>[];
      for (final needle in needles) {
        final pattern = '%${needle.replaceAll('%', '').replaceAll(',', ' ')}%';
        final areas = await client
            .from('delivery_areas')
            .select('name,city,display_label,center_lat,center_lng')
            .eq('is_active', true)
            .or(
              'name.ilike.$pattern,display_label.ilike.$pattern,city.ilike.$pattern',
            )
            .limit(8);
        final merchants = await client
            .from('merchants')
            .select('name,address,lat,lng')
            .eq('is_active', true)
            .or('name.ilike.$pattern,address.ilike.$pattern')
            .limit(8);
        collected.addAll(parseKnownAreaSuggestions(areas));
        collected.addAll(parseKnownMerchantSuggestions(merchants));
      }
      return uniquePlaceSuggestions(collected);
    } catch (_) {
      return const [];
    }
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
    if (response.statusCode == 403 || response.statusCode == 429) {
      // Flutter web cannot send the required Nominatim User-Agent.
      return const [];
    }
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

  final blob = '$query $hint $city'.toLowerCase();
  if (hint.trim().isNotEmpty) {
    add(placeSearchQuery(hint, city));
    add(hint);
  }
  if (blob.contains('46210') ||
      blob.contains('chaklala') ||
      blob.contains('scheme 3') ||
      (blob.contains('scheme') && blob.contains('rawalpindi'))) {
    add('Chaklala Scheme 3 Rawalpindi');
    add('Chaklala Scheme 3');
  }
  final normalized = normalizePlaceQuery(query);
  add(placeSearchQuery(normalized, city));
  add(normalized);
  add(placeSearchQuery(query, city));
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
  text = text.replaceAll(RegExp(r'[#,/.,]+'), ' ');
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

String knownPlaceNeedle(String query, {String city = '', String hint = ''}) {
  final hintText = hint.trim();
  if (hintText.length >= 3) return hintText;
  final normalized = normalizePlaceQuery(query);
  if (normalized.length >= 3) return normalized;
  return query.trim().isNotEmpty ? query.trim() : city.trim();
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
  if (haystack.contains('chaklala') &&
      ('$hint $query'.toLowerCase().contains('scheme') ||
          '$hint $query'.contains('46210'))) {
    score += 8;
  }
  if (suggestion.name.toLowerCase() == 'chaklala scheme 3') score += 20;
  if (hintText.length >= 3 && suggestion.name.toLowerCase() == hintText) {
    score += 10;
  }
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
  if (hintText.length >= 3 && haystack.contains(hintText)) return true;
  if (haystack.contains('chaklala') &&
      ('$hint $query'.toLowerCase().contains('scheme') ||
          query.contains('46210'))) {
    return true;
  }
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

List<PlaceSuggestion> parseRemotePlaceSuggestions(Object? data) {
  Object? decoded = data;
  if (data is String && data.trim().isNotEmpty) {
    decoded = jsonDecode(data);
  }
  if (decoded is Map) {
    decoded = decoded['suggestions'] ?? decoded['results'] ?? decoded['places'];
  }
  if (decoded is! List) return const [];
  final suggestions = <PlaceSuggestion>[];
  for (final row in decoded) {
    if (row is! Map) continue;
    final lat =
        (row['latitude'] as num?)?.toDouble() ??
        (row['lat'] as num?)?.toDouble() ??
        double.tryParse('${row['lat'] ?? ''}');
    final lng =
        (row['longitude'] as num?)?.toDouble() ??
        (row['lng'] as num?)?.toDouble() ??
        double.tryParse('${row['lon'] ?? row['lng'] ?? ''}');
    if (lat == null || lng == null) continue;
    final name = _firstText([row['name'], row['label']]);
    final label = _firstText([row['label'], name]);
    if (name.isEmpty || label.isEmpty) continue;
    suggestions.add(
      PlaceSuggestion(
        label: label,
        name: name,
        city: cleanPlaceCity('${row['city'] ?? ''}'),
        latitude: lat,
        longitude: lng,
      ),
    );
  }
  return suggestions;
}

List<PlaceSuggestion> parseKnownAreaSuggestions(Object? data) {
  if (data is! List) return const [];
  final suggestions = <PlaceSuggestion>[];
  for (final row in data) {
    if (row is! Map) continue;
    final lat = (row['center_lat'] as num?)?.toDouble();
    final lng = (row['center_lng'] as num?)?.toDouble();
    if (lat == null || lng == null) continue;
    final name = _firstText([row['name'], row['display_label']]);
    final city = cleanPlaceCity('${row['city'] ?? ''}');
    final label = _firstText([row['display_label'], name]);
    if (name.isEmpty) continue;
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

List<PlaceSuggestion> parseKnownMerchantSuggestions(Object? data) {
  if (data is! List) return const [];
  final suggestions = <PlaceSuggestion>[];
  for (final row in data) {
    if (row is! Map) continue;
    final lat = (row['lat'] as num?)?.toDouble();
    final lng = (row['lng'] as num?)?.toDouble();
    if (lat == null || lng == null) continue;
    final name = _firstText([row['name'], row['address']]);
    final address = '${row['address'] ?? ''}'.trim();
    if (name.isEmpty) continue;
    suggestions.add(
      PlaceSuggestion(
        label: address.isEmpty ? name : '$name, $address',
        name: name,
        city: '',
        latitude: lat,
        longitude: lng,
      ),
    );
  }
  return suggestions;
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
  return city.trim();
}

String _firstText(List<Object?> values) {
  for (final value in values) {
    final text = '${value ?? ''}'.trim();
    if (text.isNotEmpty) return text;
  }
  return '';
}
