import '../../state/app_state.dart';
import '../utils/formatters.dart';
import 'external_payment_launcher.dart';

bool checkoutFailureNeedsWhatsApp(String message) {
  final text = message.toLowerCase();
  if (text.contains('sign in') || text.contains('cart is empty')) {
    return false;
  }
  return true;
}

String checkoutWhatsAppNumber(String? configured) {
  final value = (configured ?? '').trim();
  if (value.replaceAll(RegExp(r'\D'), '').length >= 7) return value;
  return adminWhatsAppNumber;
}

String buildCheckoutWhatsAppMessage({
  required AppState state,
  required String reason,
  required String deliveryAddress,
}) {
  final account = state.account;
  final lat = state.deliveryLat;
  final lng = state.deliveryLng;
  final area = state.selectedArea;
  final payment = state.selectedPaymentMethod == 'COD'
      ? 'Cash on Delivery'
      : 'Prepaid${state.selectedPaymentProvider == null ? '' : ' • ${state.selectedPaymentProvider}'}';
  final items = [
    for (final item in state.cartItems)
      '- ${item.quantity}x ${item.name} (${item.optionDisplayLabel}) ${formatPkr(item.lineTotalPkr)}',
  ];
  return [
    'Assalam-o-Alaikum BFC Admin,',
    'Please place this order manually. The app could not complete checkout.',
    '',
    'Reason: $reason',
    'Customer: ${account?.fullName ?? 'Customer'}',
    'Phone: ${account?.phone ?? ''}',
    'Delivery: $deliveryAddress',
    if (lat != null && lng != null)
      'Pin: ${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}',
    'Area: ${area?.displayLabel ?? 'Area not found'}',
    'Payment: $payment',
    if (state.deliveryInstructions.trim().isNotEmpty)
      'Instructions: ${state.deliveryInstructions.trim()}',
    '',
    'Items:',
    ...items,
    '',
    'Subtotal: ${formatPkr(state.cartSubtotal)}',
    'Delivery fee: ${state.deliveryFee == 0 ? 'FREE' : formatPkr(state.deliveryFee)}',
    'Total: ${formatPkr(state.cartTotal)}',
  ].join('\n');
}

String checkoutRestrictionMessage({
  CheckoutValidationLike? validation,
  Object? error,
}) {
  if (validation != null && !validation.eligible) {
    return (validation.message ??
            validation.reason ??
            'Checkout is not eligible')
        .trim();
  }
  var text = '$error'
      .replaceFirst('Bad state: ', '')
      .replaceFirst('PostgrestException(message: ', '');
  final messageMatch = RegExp(r'message:\s*([^,]+)').firstMatch(text);
  if (messageMatch != null) {
    text = messageMatch.group(1)!.trim();
  }
  if (text.contains('NO_ELIGIBLE_MERCHANT')) {
    return 'No kitchen is linked to this delivery area yet.';
  }
  if (text == 'SERVICE_UNAVAILABLE' ||
      text.contains('Service is currently unavailable in this area')) {
    return 'No open kitchen can take this order at your location right now.';
  }
  if (text.contains('Select a delivery area') ||
      text.toLowerCase().contains('area not found')) {
    return 'This delivery area is not available in the system yet.';
  }
  return text.trim().isEmpty ? 'Checkout could not be completed.' : text.trim();
}

class CheckoutValidationLike {
  const CheckoutValidationLike({
    required this.eligible,
    this.reason,
    this.message,
  });

  final bool eligible;
  final String? reason;
  final String? message;
}
