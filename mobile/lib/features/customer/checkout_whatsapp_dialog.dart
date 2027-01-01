import 'package:flutter/material.dart';

import '../../core/payments/checkout_whatsapp.dart';
import '../../core/payments/external_payment_launcher.dart';
import '../../state/app_state.dart';

Future<void> showCheckoutWhatsAppDialog({
  required BuildContext context,
  required AppState state,
  required String reason,
  required String deliveryAddress,
  String? whatsAppNumber,
  ExternalPaymentLauncher? launcher,
}) {
  return showDialog<void>(
    context: context,
    builder: (context) => CheckoutWhatsAppDialog(
      state: state,
      reason: reason,
      deliveryAddress: deliveryAddress,
      whatsAppNumber: checkoutWhatsAppNumber(whatsAppNumber),
      launcher: launcher ?? ExternalPaymentLauncher(),
    ),
  );
}

class CheckoutWhatsAppDialog extends StatelessWidget {
  const CheckoutWhatsAppDialog({
    super.key,
    required this.state,
    required this.reason,
    required this.deliveryAddress,
    required this.whatsAppNumber,
    required this.launcher,
  });

  final AppState state;
  final String reason;
  final String deliveryAddress;
  final String whatsAppNumber;
  final ExternalPaymentLauncher launcher;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Send order on WhatsApp'),
      content: const Text('Send this order on WhatsApp.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF25D366),
            foregroundColor: Colors.white,
          ),
          onPressed: () async {
            final message = buildCheckoutWhatsAppMessage(
              state: state,
              reason: reason,
              deliveryAddress: deliveryAddress,
            );
            final opened = await launcher.openWhatsAppText(
              message: message,
              number: whatsAppNumber,
            );
            if (!context.mounted) return;
            if (!opened) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    'Could not open WhatsApp. Message BFC Admin at $whatsAppNumber.',
                  ),
                ),
              );
            }
          },
          icon: const Icon(Icons.chat, size: 18),
          label: const Text('WhatsApp'),
        ),
      ],
    );
  }
}
