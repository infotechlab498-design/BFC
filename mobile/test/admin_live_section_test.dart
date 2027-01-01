import 'package:bfc/core/theme/bfc_theme.dart';
import 'package:bfc/data/repositories/admin_repository.dart';
import 'package:bfc/domain/models/bfc_models.dart';
import 'package:bfc/features/admin/admin_loader.dart';
import 'package:bfc/features/admin/admin_section_pages.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('live merchants page renders search and empty state', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);

    final search = TextEditingController();
    addTearDown(search.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: BfcTheme.light(),
        home: Scaffold(
          body: AdminSectionView(
            section: AdminSection.merchants,
            payload: const AdminSectionPayload(),
            repo: AdminRepository(configuredOverride: false),
            live: true,
            searchController: search,
            status: 'ALL',
            reportType: 'ORDERS',
            merchantId: '',
            onSearch: () {},
            onStatus: (_) {},
            onMerchant: (_) {},
            onReportType: (_) {},
            onReload: () {},
            onNavigate: (_) {},
            onDatePreset: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Search merchants'), findsOneWidget);
    expect(find.text('No merchants found'), findsOneWidget);
  });

  testWidgets('live merchants page shows a delete icon on each merchant', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);

    final search = TextEditingController();
    addTearDown(search.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: BfcTheme.light(),
        home: Scaffold(
          body: AdminSectionView(
            section: AdminSection.merchants,
            payload: const AdminSectionPayload(
              rows: [
                {
                  'id': 'm_test_kitchen',
                  'name': 'Test Kitchen',
                  'owner_name': 'Owner',
                  'owner_email': 'owner@example.com',
                  'contact_phone': '0300-0000000',
                  'address': 'Rawalpindi',
                  'status': 'ACTIVE',
                },
              ],
            ),
            repo: AdminRepository(configuredOverride: false),
            live: true,
            searchController: search,
            status: 'ALL',
            reportType: 'ORDERS',
            merchantId: '',
            onSearch: () {},
            onStatus: (_) {},
            onMerchant: (_) {},
            onReportType: (_) {},
            onReload: () {},
            onNavigate: (_) {},
            onDatePreset: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Test Kitchen'), findsOneWidget);
    expect(find.byTooltip('Delete merchant'), findsOneWidget);
    await tester.tap(find.byTooltip('Delete merchant'));
    await tester.pumpAndSettle();
    expect(find.text('Delete this merchant?'), findsOneWidget);
    expect(find.text('Delete'), findsWidgets);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Delete this merchant?'), findsNothing);
    expect(find.text('Test Kitchen'), findsOneWidget);
  });

  testWidgets('live overview renders KPI cards', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);

    final search = TextEditingController();
    addTearDown(search.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: BfcTheme.light(),
        home: Scaffold(
          body: AdminSectionView(
            section: AdminSection.overview,
            payload: const AdminSectionPayload(
              metrics: {'total_merchants': 2, 'total_products': 33},
            ),
            repo: AdminRepository(configuredOverride: false),
            live: true,
            searchController: search,
            status: 'ALL',
            reportType: 'ORDERS',
            merchantId: '',
            onSearch: () {},
            onStatus: (_) {},
            onMerchant: (_) {},
            onReportType: (_) {},
            onReload: () {},
            onNavigate: (_) {},
            onDatePreset: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Merchants'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
  });

  testWidgets('live products page renders Firebase catalog rows', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);

    final search = TextEditingController();
    addTearDown(search.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: BfcTheme.light(),
        home: Scaffold(
          body: AdminSectionView(
            section: AdminSection.products,
            payload: const AdminSectionPayload(
              rows: [
                {
                  'id': 'p1',
                  'name': 'Chicken Tikka Pizza',
                  'category_id': 'pizza',
                  'base_retail_price_pkr': 899,
                  'is_active': true,
                },
              ],
              secondary: [
                {'id': 'pizza', 'name': 'Pizza'},
              ],
            ),
            repo: AdminRepository(configuredOverride: false),
            live: true,
            searchController: search,
            status: 'ALL',
            reportType: 'ORDERS',
            merchantId: '',
            onSearch: () {},
            onStatus: (_) {},
            onMerchant: (_) {},
            onReportType: (_) {},
            onReload: () {},
            onNavigate: (_) {},
            onDatePreset: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Search products'), findsOneWidget);
    expect(find.text('Chicken Tikka Pizza'), findsOneWidget);
    expect(find.text('Pizza'), findsOneWidget);
    expect(find.byTooltip('Delete product'), findsOneWidget);
    expect(find.byType(Checkbox), findsWidgets);
    expect(find.text('Delete selected'), findsOneWidget);
    expect(find.text('Deactivate selected'), findsOneWidget);
    await tester.tap(find.byTooltip('Delete product'));
    await tester.pumpAndSettle();
    expect(find.text('Delete this product?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Delete this product?'), findsNothing);
    expect(find.text('Chicken Tikka Pizza'), findsOneWidget);
    expect(find.text('Area availability'), findsOneWidget);
    expect(find.text('Select all'), findsOneWidget);
  });

  testWidgets('products merchant dropdown omits deactivated kitchens', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);

    final search = TextEditingController();
    addTearDown(search.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: BfcTheme.light(),
        home: Scaffold(
          body: AdminSectionView(
            section: AdminSection.products,
            payload: const AdminSectionPayload(
              extra: {
                'merchants': [
                  {
                    'id': 'm_live_kitchen',
                    'name': 'Live Kitchen',
                    'status': 'ACTIVE',
                  },
                  {
                    'id': 'm_deleted_kitchen',
                    'name': 'Deleted Kitchen',
                    'status': 'DEACTIVATED',
                  },
                ],
              },
            ),
            repo: AdminRepository(configuredOverride: false),
            live: true,
            searchController: search,
            status: 'ALL',
            reportType: 'ORDERS',
            merchantId: '',
            onSearch: () {},
            onStatus: (_) {},
            onMerchant: (_) {},
            onReportType: (_) {},
            onReload: () {},
            onNavigate: (_) {},
            onDatePreset: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('All merchants'));
    await tester.pumpAndSettle();
    expect(find.text('Live Kitchen'), findsOneWidget);
    expect(find.text('Deleted Kitchen'), findsNothing);
  });
}
