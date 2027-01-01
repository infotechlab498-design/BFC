import 'package:bfc/app.dart';
import 'package:bfc/core/location/device_location.dart';
import 'package:bfc/core/theme/bfc_responsive.dart';
import 'package:bfc/features/customer/location_gate_screen.dart';
import 'package:bfc/features/customer/catalog_screens.dart';
import 'package:bfc/features/merchant/merchant_dashboard_screen.dart';
import 'package:bfc/features/onboarding/onboarding_screen.dart';
import 'package:bfc/features/splash/splash_screen.dart';
import 'package:bfc/state/app_controller.dart';
import 'package:flutter/material.dart';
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

const _viewports = <Size>[
  Size(320, 640),
  Size(360, 800),
  Size(430, 932),
  Size(800, 360),
  Size(932, 430),
  Size(600, 960),
  Size(1024, 768),
  Size(1366, 900),
];

Future<void> _setViewport(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  testWidgets('offers route shows its header and content', (tester) async {
    await _setViewport(tester, const Size(360, 800));
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: OffersScreen())),
    );
    await tester.pump();

    expect(find.text('Special Offers'), findsWidgets);
    expect(find.text('Delicious Deals Just for You!'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('breakpoints follow logical width bands', () {
    expect(BfcResponsive.of(320).breakpoint, BfcBreakpoint.compact);
    expect(BfcResponsive.of(360).breakpoint, BfcBreakpoint.phone);
    expect(BfcResponsive.of(599).breakpoint, BfcBreakpoint.phone);
    expect(BfcResponsive.of(600).breakpoint, BfcBreakpoint.largePhone);
    expect(BfcResponsive.of(839).breakpoint, BfcBreakpoint.largePhone);
    expect(BfcResponsive.of(840).breakpoint, BfcBreakpoint.tablet);
    expect(BfcResponsive.of(1199).breakpoint, BfcBreakpoint.tablet);
    expect(BfcResponsive.of(1200).breakpoint, BfcBreakpoint.desktop);
  });

  test('short landscape phones keep bottom navigation', () {
    final landscape = BfcResponsive.of(800, height: 360);
    expect(landscape.isLandscape, isTrue);
    expect(landscape.isShort, isTrue);
    expect(landscape.useNavigationRail, isFalse);
    expect(landscape.useMerchantRail, isFalse);
  });

  test('tablets use rail navigation and multi-column grids', () {
    final tablet = BfcResponsive.of(1024, height: 768);
    expect(tablet.useNavigationRail, isTrue);
    expect(tablet.useMerchantRail, isTrue);
    expect(tablet.productGridColumns, 4);
    expect(tablet.categoryGridColumns, 4);
    expect(tablet.useTwoPane, isTrue);
  });

  test('compact phones keep two product columns', () {
    expect(BfcResponsive.of(320, height: 640).productGridColumns, 2);
    expect(BfcResponsive.of(360, height: 800).productGridColumns, 2);
  });

  testWidgets('splash stays usable on a compact landscape viewport', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: SplashScreen())),
    );
    await tester.pump();

    expect(find.text('Tap to continue'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final size in _viewports) {
    testWidgets('splash fits ${size.width.toInt()}x${size.height.toInt()}', (
      tester,
    ) async {
      await _setViewport(tester, size);
      await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: SplashScreen())),
      );
      await tester.pump();
      expect(find.text('Tap to continue'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'location gate fits ${size.width.toInt()}x${size.height.toInt()}',
      (tester) async {
        await _setViewport(tester, size);
        await tester.pumpWidget(
          const ProviderScope(child: MaterialApp(home: LocationGateScreen())),
        );
        await tester.pump();
        expect(find.text('Turn on location'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'onboarding fits ${size.width.toInt()}x${size.height.toInt()}',
      (tester) async {
        await _setViewport(tester, size);
        await tester.pumpWidget(
          const ProviderScope(child: MaterialApp(home: OnboardingScreen())),
        );
        await tester.pump();
        expect(find.text('Welcome to BFC'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'merchant dashboard fits ${size.width.toInt()}x${size.height.toInt()}',
      (tester) async {
        await _setViewport(tester, size);
        await tester.pumpWidget(
          const ProviderScope(
            child: MaterialApp(home: MerchantDashboardScreen()),
          ),
        );
        await tester.pump();
        expect(find.text('Orders'), findsWidgets);
        expect(find.text('Payouts'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'customer home fits ${size.width.toInt()}x${size.height.toInt()}',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        await _setViewport(tester, size);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              deviceLocationProvider.overrideWithValue(_FakeLocation()),
            ],
            child: const BfcApp(),
          ),
        );
        await tester.tap(find.text('Tap to continue'));
        await tester.pumpAndSettle();
        expect(find.text('Home'), findsWidgets);
        expect(find.text('Categories'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
