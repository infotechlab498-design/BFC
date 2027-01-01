import 'package:bfc/core/errors/user_facing_error.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('hides Firestore permission-denied text from the UI', () {
    const raw =
        '[cloud_firestore/permission-denied] Missing or insufficient permissions.';
    expect(
      userFacingError(raw),
      'The main server is handling this request. Please try again.',
    );
  });

  test('keeps ordinary checkout messages', () {
    expect(userFacingError('Cart is empty'), 'Cart is empty');
  });

  test('explains why a merchant cannot be deleted yet', () {
    expect(
      userFacingError('MERCHANT_HAS_ACTIVE_ORDERS: 2 active order(s) must finish first'),
      'This merchant still has active orders. Finish or cancel them before deleting.',
    );
    expect(
      userFacingError('MERCHANT_HAS_OUTSTANDING_SETTLEMENT: Rs. 500 unsettled'),
      'This merchant still has an unpaid settlement. Settle the balance before deleting.',
    );
    expect(
      userFacingError('PostgrestException(message: FINANCIAL_HISTORY_IMMUTABLE, code: P0001)'),
      'This merchant has locked financial history, so the kitchen was kept and deactivated instead of being removed.',
    );
  });

  test('explains a missing product or area', () {
    expect(
      userFacingError('PRODUCT_NOT_FOUND'),
      'That product could not be found.',
    );
    expect(
      userFacingError('AREA_NOT_FOUND'),
      'That delivery area could not be found.',
    );
  });

  test('explains API rate limiting', () {
    expect(
      userFacingError('Too many requests. Wait a few seconds and try again.'),
      'Too many requests. Wait a few seconds and try again.',
    );
    expect(
      userFacingError('The BFC API returned 429.'),
      'Too many requests. Wait a few seconds and try again.',
    );
  });
}
