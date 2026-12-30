import 'package:bfc/core/location/place_search.dart';
import 'package:bfc/features/admin/delivery_area_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _FakePlaceSearch extends PlaceSearchService {
  @override
  Future<List<PlaceSuggestion>> suggest(
    String query, {
    String city = '',
    String hint = '',
  }) async {
    return const [
      PlaceSuggestion(
        label: 'Satellite Town, Rawalpindi, Punjab',
        name: 'Satellite Town',
        city: 'Rawalpindi',
        latitude: 33.63840,
        longitude: 73.06969,
      ),
    ];
  }
}

void main() {
  test('photon suggestions keep the exact coordinates and readable label', () {
    const body = '''
{
  "features": [
    {
      "properties": {
        "name": "Satellite Town",
        "city": "Metropolitan Corporation Rawalpindi",
        "state": "Punjab",
        "countrycode": "PK"
      },
      "geometry": { "coordinates": [73.0696929, 33.6384026] }
    }
  ]
}
''';
    final suggestions = parsePhotonSuggestions(body);
    expect(suggestions, hasLength(1));
    expect(suggestions.first.name, 'Satellite Town');
    expect(suggestions.first.city, 'Rawalpindi');
    expect(suggestions.first.latitude, 33.6384026);
    expect(suggestions.first.longitude, 73.0696929);
    expect(suggestions.first.label, contains('Satellite Town'));
    expect(suggestions.first.label, contains('Rawalpindi'));
  });

  test('city cleanup drops municipal prefixes', () {
    expect(cleanPlaceCity('Metropolitan Corporation Rawalpindi'), 'Rawalpindi');
    expect(cleanPlaceCity('Quetta City Tehsil'), 'Quetta');
  });

  test('nominatim suggestions keep english labels and coordinates', () {
    const body = '''
[
  {
    "lat": "33.5878597",
    "lon": "73.0872416",
    "name": "Chaklala Scheme 3",
    "display_name": "Chaklala Scheme 3, Chaklala Cantonment, Punjab, Pakistan",
    "address": {
      "suburb": "Chaklala Scheme 3",
      "city": "Rawalpindi City Tehsil",
      "state": "Punjab"
    }
  }
]
''';
    final suggestions = parseNominatimSuggestions(body);
    expect(suggestions, hasLength(1));
    expect(suggestions.first.name, 'Chaklala Scheme 3');
    expect(suggestions.first.city, 'Rawalpindi');
    expect(suggestions.first.latitude, 33.5878597);
    expect(suggestions.first.longitude, 73.0872416);
  });

  test('messy shop queries also search the typed area name', () {
    final queries = placeSearchQueries(
      'my scheme Scheme, Rawalpindi, 46210, Pakistan',
      city: 'Rawalpindi',
      hint: 'scheme 3',
    );
    expect(queries, contains('scheme 3 Rawalpindi'));
    expect(
      queries.any((query) => query.toLowerCase().contains('scheme 3')),
      isTrue,
    );
  });

  test('location search includes the city already typed on the form', () {
    expect(
      placeSearchQuery('Satellite Town', 'Rawalpindi'),
      'Satellite Town Rawalpindi',
    );
    expect(
      placeSearchQuery('Satellite Town Rawalpindi', 'Rawalpindi'),
      'Satellite Town Rawalpindi',
    );
  });

  test('location search has a bounded timeout', () async {
    final service = PlaceSearchService(
      client: MockClient((_) async {
        await Future<void>.delayed(const Duration(seconds: 1));
        return http.Response('[]', 200);
      }),
      searchTimeout: const Duration(milliseconds: 25),
    );

    await expectLater(
      service.suggest('Satellite Town', city: 'Rawalpindi'),
      throwsA(
        isA<StateError>().having(
          (error) => '$error',
          'message',
          contains('timed out'),
        ),
      ),
    );
  });

  test('suggestions in the typed city are listed first', () {
    const quetta = PlaceSuggestion(
      label: 'Satellite Town, Quetta City, Balochistan',
      name: 'Satellite Town',
      city: 'Quetta City',
      latitude: 30.16624,
      longitude: 67.00152,
    );
    const rawalpindi = PlaceSuggestion(
      label: 'Satellite Town, Rawalpindi, Punjab',
      name: 'Satellite Town',
      city: 'Rawalpindi',
      latitude: 33.63840,
      longitude: 73.06969,
    );
    final ranked = rankPlaceSuggestions(const [
      quetta,
      rawalpindi,
    ], 'Rawalpindi');
    expect(ranked.first.city, 'Rawalpindi');
    expect(ranked.last.city, 'Quetta City');
  });

  test('scheme 3 hint ranks Chaklala ahead of a similarly named scheme', () {
    const dha = PlaceSuggestion(
      label: 'Defense Housing Scheme Chakra, Rawalpindi, Punjab',
      name: 'Defense Housing Scheme Chakra',
      city: 'Rawalpindi',
      latitude: 33.58054,
      longitude: 72.97533,
    );
    const chaklala = PlaceSuggestion(
      label: 'Chaklala Scheme 3, Rawalpindi, Punjab',
      name: 'Chaklala Scheme 3',
      city: 'Rawalpindi',
      latitude: 33.58786,
      longitude: 73.08724,
    );
    final ranked = rankPlaceSuggestions(
      const [dha, chaklala],
      'Rawalpindi',
      hint: 'scheme 3',
      query: 'my scheme Scheme, Rawalpindi, 46210, Pakistan',
    );
    expect(ranked.first.name, 'Chaklala Scheme 3');
  });

  testWidgets(
    'add area form shows location autosuggestions and pins the pick',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () =>
                    promptDeliveryAreaForm(context, search: _FakePlaceSearch()),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Search exact location'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Search exact location'),
        'Satellite Town',
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('Satellite Town, Rawalpindi, Punjab'), findsOneWidget);

      await tester.tap(find.text('Satellite Town, Rawalpindi, Punjab'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Pinned:'), findsOneWidget);
      expect(find.textContaining('33.63840'), findsOneWidget);
    },
  );
}
