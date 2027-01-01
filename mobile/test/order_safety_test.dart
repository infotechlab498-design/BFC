import 'package:bfc/core/network/order_safety.dart';
import 'package:bfc/data/repositories/bfc_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('timeouts are treated as ambiguous order results', () {
    expect(isAmbiguousOrderFailure(Exception('TimeoutException')), isTrue);
    expect(isAmbiguousOrderFailure(Exception('The request timed out')), isTrue);
    expect(isAmbiguousOrderFailure(Exception('CART_EMPTY')), isFalse);
  });

  test('unconfigured repository does not invent a confirmed local order', () async {
    final repo = BfcRepository(configuredOverride: false);
    await expectLater(
      repo.placeOrder(
        prepaid: true,
        area: repo.demoCatalog().deliveryAreas.first,
        fullAddress: 'Test street',
        contactPhone: '03000000000',
        instructions: '',
        items: const [],
      ),
      throwsA(isA<StateError>()),
    );
  });
}
