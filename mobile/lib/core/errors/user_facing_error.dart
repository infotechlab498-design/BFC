/// Hides raw backend exception text that should never appear in the UI.
String userFacingError(
  Object error, {
  String fallback = 'Something went wrong. Please try again.',
}) {
  final text = '$error'.trim();
  if (text.isEmpty) return fallback;
  final lower = text.toLowerCase();
  if (lower.contains('cloud_firestore') ||
      lower.contains('permission-denied') ||
      lower.contains('missing or insufficient permissions')) {
    return 'The main server is handling this request. Please try again.';
  }
  if (text.startsWith('Exception: ')) {
    return text.substring('Exception: '.length);
  }
  if (text.startsWith('Bad state: ')) {
    return text.substring('Bad state: '.length);
  }
  if (text.contains('MERCHANT_HAS_ACTIVE_ORDERS')) {
    return 'This merchant still has active orders. Finish or cancel them before deleting.';
  }
  if (text.contains('MERCHANT_HAS_OUTSTANDING_SETTLEMENT')) {
    return 'This merchant still has an unpaid settlement. Settle the balance before deleting.';
  }
  if (text.contains('MERCHANT_NOT_FOUND')) {
    return 'That merchant could not be found.';
  }
  if (text.contains('PRODUCT_NOT_FOUND')) {
    return 'That product could not be found.';
  }
  if (text.contains('AREA_NOT_FOUND')) {
    return 'That delivery area could not be found.';
  }
  if (text.contains('REASON_REQUIRED')) {
    return 'Enter a reason with at least 3 characters.';
  }
  if (text.contains('SUPER_ADMIN_ONLY')) {
    return 'Only Super Admin can do this.';
  }
  if (text.contains('invalid input syntax for type uuid')) {
    return 'This order could not be identified. Refresh Orders and try again.';
  }
  if (text.contains('PAYMENT_METHOD_DISABLED')) {
    return 'This wallet is only used to open the payment app. You can still submit the transaction ID.';
  }
  if (text.contains('ORDER_NOT_AWAITING_APPROVAL')) {
    return 'This order is not waiting for dispatch approval.';
  }
  if (text.contains('PREPAID_PAYMENT_NOT_VERIFIED')) {
    return 'Approve and dispatch marks the payment as received. Refresh and try again.';
  }
  if (lower.contains('too many requests') ||
      lower.contains('rate_limited') ||
      text.contains('429')) {
    return 'Too many requests. Wait a few seconds and try again.';
  }
  if (text.contains('FINANCIAL_HISTORY_IMMUTABLE')) {
    return 'This merchant has locked financial history, so the kitchen was kept and deactivated instead of being removed.';
  }
  return text;
}
