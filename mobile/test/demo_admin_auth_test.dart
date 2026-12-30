import 'package:bfc/core/auth/demo_admin_auth.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('demo super admin credentials are recognized', () {
    expect(DemoAdminAuth.isAdminEmail('bestfc@gmail.com'), isTrue);
    expect(DemoAdminAuth.isAdminEmail('BestFC@gmail.com'), isTrue);
    expect(DemoAdminAuth.matches('bestfc@gmail.com', 'Usama998@@..//'), isTrue);
    expect(
      DemoAdminAuth.matches('bestfc@gmail.com', 'wrong-password'),
      isFalse,
    );
    expect(
      DemoAdminAuth.matches('demo.customer@bfcpak.com', 'password123'),
      isFalse,
    );
  });
}
