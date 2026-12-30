import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

const adminPaymentNumber = '03053346690';
const adminWhatsAppNumber = '03053346690';

class ExternalPaymentLauncher {
  ExternalPaymentLauncher({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('bfc/external_payments');

  final MethodChannel _channel;

  Future<bool> copyNumber(String number) async {
    final value = number.trim();
    if (value.isEmpty) return false;
    await Clipboard.setData(ClipboardData(text: value));
    return true;
  }

  Future<String?> launchProvider(String providerId) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return 'Open your $providerId app manually and enter the payment number.';
    }
    try {
      final result = await _channel.invokeMethod<Map<Object?, Object?>>(
        'launchProvider',
        {'providerId': providerId},
      );
      final status = '${result?['status'] ?? ''}';
      if (status == 'launched') return null;
      if (status == 'notInstalled') {
        return '${result?['providerTitle'] ?? providerId} is not installed.';
      }
      return 'Could not open ${result?['providerTitle'] ?? providerId}.';
    } on PlatformException {
      return 'Could not open the payment app. Copy the number and pay manually.';
    }
  }

  Future<bool> openWhatsApp({
    required String orderCode,
    required int amountPkr,
    required String providerName,
    required String deliveryAddress,
  }) async {
    final international =
        '92${adminWhatsAppNumber.replaceAll(RegExp(r'\D'), '').replaceFirst(RegExp(r'^0'), '')}';
    final message =
        'Assalam-o-Alaikum BFC Support,\n'
        'Order: $orderCode\n'
        'Amount: Rs. $amountPkr\n'
        'Payment method: $providerName\n'
        'Delivery location: $deliveryAddress\n'
        'I have paid and am attaching the payment screenshot for verification.';
    final uri = Uri.parse(
      'https://wa.me/$international?text=${Uri.encodeComponent(message)}',
    );
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
