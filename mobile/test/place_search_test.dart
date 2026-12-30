import 'package:bfc/core/location/place_search.dart';
import 'package:bfc/features/admin/delivery_area_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakePlaceSearch extends PlaceSearchService {
  @override
  Future<List<PlaceSuggestion>> suggest(
    String query, {
    String city = '',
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
    expect(cleanPlaceCity('Quetta City Tehsil'), 'Quetta City');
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
