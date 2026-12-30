import 'package:bfc/app.dart';
import 'package:bfc/core/location/device_location.dart';
import 'package:bfc/state/app_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeLocation extends DeviceLocationService {
  @override
  Future<DeviceLocationFix> capture({bool requestPermission = true}) async {
    return const DeviceLocationFix(
      latitude: 33.6261,
      longitude: 73.0714,
      label: 'Satellite Town, Rawalpindi',
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('splash renders original BFC branding then home', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [deviceLocationProvider.overrideWithValue(_FakeLocation())],
        child: const BfcApp(),
      ),
    );
    expect(find.text('BFCpak.com • Pakistan'), findsOneWidget);
    expect(find.text('Tap to continue'), findsOneWidget);

    await tester.tap(find.text('Tap to continue'));
    await tester.pumpAndSettle();

    expect(find.text('BFCpak.com'), findsWidgets);
    expect(find.text('Home'), findsWidgets);
    expect(find.text('Categories'), findsWidgets);
    expect(find.text('Special Offers'), findsWidgets);

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.text('Guest Customer'), findsOneWidget);
    expect(find.text('Saved Addresses'), findsOneWidget);
    expect(find.text('Help & Support'), findsOneWidget);
  });

  testWidgets('visitors must enable location before the customer app opens', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const ProviderScope(child: BfcApp()));
    await tester.tap(find.text('Tap to continue'));
    await tester.pumpAndSettle();

    expect(find.text('Turn on location'), findsOneWidget);
    expect(
      find.text('Enable location').evaluate().isNotEmpty ||
          find.text('Reading GPS…').evaluate().isNotEmpty,
      isTrue,
    );
  });
}
