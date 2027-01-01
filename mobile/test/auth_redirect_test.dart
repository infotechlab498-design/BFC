import 'package:bfc/core/routing/auth_redirect.dart';
import 'package:bfc/domain/models/bfc_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('unauthenticated visitors cannot open protected role routes', () {
    expect(
      resolveAuthRedirect(
        splashDone: true,
        role: null,
        signedIn: false,
        location: '/admin',
      ),
      '/login',
    );
    expect(
      resolveAuthRedirect(
        splashDone: true,
        role: null,
        signedIn: false,
        location: '/merchant',
      ),
      '/login',
    );
    expect(
      resolveAuthRedirect(
        splashDone: true,
        role: null,
        signedIn: false,
        location: '/rider',
      ),
      '/login',
    );
    expect(
      resolveAuthRedirect(
        splashDone: true,
        role: null,
        signedIn: false,
        location: '/notifications',
      ),
      '/login',
    );
  });

  test('customer merchant and rider cannot open the admin dashboard', () {
    expect(
      resolveAuthRedirect(
        splashDone: true,
        role: UserRole.customer,
        signedIn: true,
        location: '/admin',
      ),
      '/home',
    );
    expect(
      resolveAuthRedirect(
        splashDone: true,
        role: UserRole.merchant,
        signedIn: true,
        location: '/admin',
      ),
      '/merchant',
    );
    expect(
      resolveAuthRedirect(
        splashDone: true,
        role: UserRole.rider,
        signedIn: true,
        location: '/admin',
      ),
      '/rider',
    );
  });

  test('login url opens directly without waiting for splash', () {
    expect(
      resolveAuthRedirect(
        splashDone: false,
        role: null,
        signedIn: false,
        location: '/login',
      ),
      isNull,
    );
  });

  test('super admin is sent to the admin dashboard', () {
    expect(homeForRole(UserRole.superAdmin), '/admin');
    expect(
      resolveAuthRedirect(
        splashDone: true,
        role: UserRole.superAdmin,
        signedIn: true,
        location: '/home',
      ),
      '/admin',
    );
    expect(
      resolveAuthRedirect(
        splashDone: true,
        role: UserRole.superAdmin,
        signedIn: true,
        location: '/admin',
      ),
      isNull,
    );
  });

  test('splash waits until the saved session is restored', () {
    expect(
      resolveAuthRedirect(
        splashDone: true,
        sessionReady: false,
        role: UserRole.merchant,
        signedIn: true,
        location: '/splash',
      ),
      isNull,
    );
    expect(
      resolveAuthRedirect(
        splashDone: true,
        sessionReady: true,
        role: UserRole.merchant,
        signedIn: true,
        location: '/splash',
      ),
      '/merchant',
    );
    expect(
      resolveAuthRedirect(
        splashDone: true,
        sessionReady: true,
        role: null,
        signedIn: false,
        location: '/splash',
      ),
      '/home',
    );
  });

  test('signed-in rider must unlock orders with the merchant-issued id', () {
    expect(
      resolveAuthRedirect(
        splashDone: true,
        sessionReady: true,
        role: UserRole.rider,
        signedIn: true,
        riderAccessUnlocked: false,
        location: '/rider',
      ),
      '/rider/unlock',
    );
    expect(
      resolveAuthRedirect(
        splashDone: true,
        sessionReady: true,
        role: UserRole.rider,
        signedIn: true,
        riderAccessUnlocked: true,
        location: '/rider/unlock',
      ),
      '/rider',
    );
  });

  test('customers and visitors must enable location before browsing', () {
    expect(
      resolveAuthRedirect(
        splashDone: true,
        sessionReady: true,
        role: null,
        signedIn: false,
        locationReady: false,
        location: '/splash',
      ),
      '/location',
    );
    expect(
      resolveAuthRedirect(
        splashDone: true,
        sessionReady: true,
        role: UserRole.customer,
        signedIn: true,
        locationReady: false,
        location: '/home',
      ),
      '/location',
    );
    expect(
      resolveAuthRedirect(
        splashDone: true,
        sessionReady: true,
        role: UserRole.customer,
        signedIn: true,
        locationReady: false,
        location: '/login',
      ),
      isNull,
    );
    expect(
      resolveAuthRedirect(
        splashDone: true,
        sessionReady: true,
        role: UserRole.merchant,
        signedIn: true,
        locationReady: false,
        location: '/merchant',
      ),
      isNull,
    );
    expect(
      resolveAuthRedirect(
        splashDone: true,
        sessionReady: true,
        role: UserRole.customer,
        signedIn: true,
        locationReady: true,
        location: '/location',
      ),
      '/home',
    );
  });

  test('merchant can open create deal and coverage screens', () {
    expect(
      resolveAuthRedirect(
        splashDone: true,
        sessionReady: true,
        role: UserRole.merchant,
        signedIn: true,
        location: '/merchant/deals/new',
      ),
      isNull,
    );
    expect(
      resolveAuthRedirect(
        splashDone: true,
        sessionReady: true,
        role: UserRole.merchant,
        signedIn: true,
        location: '/merchant/areas',
      ),
      isNull,
    );
  });

  test('visitors can open merchant registration before browsing', () {
    expect(
      resolveAuthRedirect(
        splashDone: true,
        sessionReady: true,
        role: null,
        signedIn: false,
        locationReady: false,
        location: '/merchant/register',
      ),
      isNull,
    );
  });

  test('admin refresh restore keeps the section query', () {
    expect(
      adminPathFromPending('/admin?section=settings'),
      '/admin?section=settings',
    );
    expect(
      adminPathFromPending('http://localhost:8080/admin?section=orders'),
      '/admin?section=orders',
    );
    expect(adminPathFromPending('/home'), isNull);
  });
}
