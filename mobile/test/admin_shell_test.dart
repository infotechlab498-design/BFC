import 'package:bfc/data/repositories/admin_repository.dart';
import 'package:bfc/domain/models/bfc_models.dart';
import 'package:bfc/features/admin/admin_shell_screen.dart';
import 'package:bfc/state/app_controller.dart';
import 'package:bfc/state/app_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _AdminTestController extends AppController {
  _AdminTestController(this.role);

  final UserRole? role;

  @override
  AppState build() {
    return AppState(
      splashDone: true,
      account: role == null
          ? null
          : CustomerAccount(
              fullName: 'Test User',
              email: 'test@example.com',
              phone: '',
              role: role!,
            ),
    );
  }
}

Widget _app({required UserRole? role, String location = '/admin'}) {
  final router = GoRouter(
    initialLocation: location,
    routes: [
      GoRoute(
        path: '/admin',
        builder: (_, state) => AdminShellScreen(
          initialSection: state.uri.queryParameters['section'],
        ),
      ),
      GoRoute(path: '/login', builder: (_, _) => const Text('Login')),
    ],
  );
  return ProviderScope(
    overrides: [
      appControllerProvider.overrideWith(() => _AdminTestController(role)),
      adminRepositoryProvider.overrideWithValue(
        AdminRepository(configuredOverride: false),
      ),
    ],
    child: MaterialApp.router(routerConfig: router),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('super admin shell maps every menu to a real page', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(_app(role: UserRole.superAdmin));
    await tester.pumpAndSettle();

    expect(find.text('Overview'), findsWidgets);
    expect(find.text('Overview unavailable'), findsOneWidget);
    expect(
      find.textContaining('SUPABASE_ANON_KEY is not configured'),
      findsOneWidget,
    );

    for (final section in AdminSection.values) {
      final menuItem = find.descendant(
        of: find.byType(ListTile),
        matching: find.text(section.title),
      );
      await tester.ensureVisible(menuItem);
      await tester.pumpAndSettle();
      await tester.tap(menuItem);
      await tester.pumpAndSettle();
      expect(find.text(section.title), findsWidgets);
      expect(find.text('${section.title} unavailable'), findsOneWidget);
      expect(find.text(section.subtitle), findsOneWidget);
    }
  });

  testWidgets('non super admin cannot operate the admin shell', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(_app(role: UserRole.customer));
    await tester.pumpAndSettle();
    expect(find.text('Super Admin access required.'), findsOneWidget);
  });

  testWidgets('refresh keeps the selected admin section from the URL', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      _app(role: UserRole.superAdmin, location: '/admin?section=merchants'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Merchants unavailable'), findsOneWidget);
    expect(
      find.text('Create, edit, suspend, and review kitchen operations'),
      findsOneWidget,
    );
  });
}
