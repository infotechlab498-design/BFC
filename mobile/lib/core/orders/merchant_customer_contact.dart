import 'package:url_launcher/url_launcher.dart';

import '../payments/external_payment_launcher.dart';

String merchantOrderWhatsAppMessage(String orderCode) {
  return 'Assalam-o-Alaikum! This is BFC Partner Kitchen. We received your order $orderCode. We are contacting you regarding your order.';
}

String normalizeCustomerPhoneDigits(String raw) {
  return whatsAppInternationalNumber(raw);
}

bool isUsableCustomerPhone(String raw) {
  final digits = raw.replaceAll(RegExp(r'\D'), '');
  return digits.length >= 10;
}

Future<bool> callCustomerPhone(String raw) async {
  if (!isUsableCustomerPhone(raw)) return false;
  final digits = raw.replaceAll(RegExp(r'[^\d+]'), '');
  final uri = Uri(scheme: 'tel', path: digits);
  return launchUrl(uri);
}

Future<bool> whatsAppCustomer({
  required String phone,
  required String orderCode,
}) async {
  if (!isUsableCustomerPhone(phone)) return false;
  return ExternalPaymentLauncher().openWhatsAppText(
    number: phone,
    message: merchantOrderWhatsAppMessage(orderCode),
  );
}
