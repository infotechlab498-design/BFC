import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/payments/checkout_payment_accounts.dart';
import '../../core/payments/external_payment_launcher.dart';
import '../../core/theme/bfc_colors.dart';
import '../../core/utils/formatters.dart';
import '../../domain/models/bfc_models.dart';
import '../../state/app_controller.dart';
import '../../state/app_state.dart';

class PrepaidPaymentProofCard extends ConsumerStatefulWidget {
  const PrepaidPaymentProofCard({
    super.key,
    required this.order,
    required this.state,
    this.launcher,
  });

  final CustomerOrder order;
  final AppState state;
  final ExternalPaymentLauncher? launcher;

  @override
  ConsumerState<PrepaidPaymentProofCard> createState() =>
      _PrepaidPaymentProofCardState();
}

class _PrepaidPaymentProofCardState
    extends ConsumerState<PrepaidPaymentProofCard> {
  final _txn = TextEditingController();
  String? _screenshotPath;
  bool _sending = false;

  @override
  void dispose() {
    _txn.dispose();
    super.dispose();
  }

  String get _providerName {
    final selected = widget.state.selectedPaymentProvider ?? 'JAZZCASH';
    return checkoutVisiblePaymentAccounts(widget.state.paymentAccounts)
        .firstWhere(
          (account) => account.providerId == selected,
          orElse: () => defaultCheckoutWallets.first,
        )
        .displayTitle;
  }

  String _whatsAppMessage() {
    final order = widget.order;
    final account = widget.state.account;
    final lat = widget.state.deliveryLat ?? widget.state.gpsLat;
    final lng = widget.state.deliveryLng ?? widget.state.gpsLng;
    return [
      'Assalam-o-Alaikum BFC Admin,',
      'I have paid for this order. Please verify the payment screenshot.',
      '',
      'Order: ${order.orderId}',
      'Amount: ${formatPkr(order.totalPkr)}',
      'Payment: $_providerName',
      'Paid to: $adminPaymentNumber',
      'Customer: ${account?.fullName ?? 'Customer'}',
      'Phone: ${account?.phone ?? order.contactPhone}',
      'Location: ${order.deliveryAddress}',
      if (lat != null && lng != null)
        'Pin: ${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}',
      '',
      'Items:',
      for (final item in order.items)
        '- ${item.quantity}x ${item.name} ${formatPkr(item.lineTotalPkr)}',
    ].join('\n');
  }

  Future<void> _pickScreenshot() async {
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (picked == null) return;
    setState(() => _screenshotPath = picked.path);
  }

  Future<void> _sendWhatsApp() async {
    setState(() => _sending = true);
    final opened = await (widget.launcher ?? ExternalPaymentLauncher())
        .sharePaymentOnWhatsApp(
          message: _whatsAppMessage(),
          imagePath: _screenshotPath,
          number: adminWhatsAppNumber,
        );
    if (!mounted) return;
    setState(() => _sending = false);
    ref
        .read(appControllerProvider.notifier)
        .showMessage(
          opened
              ? (_screenshotPath == null
                    ? 'WhatsApp opened. Attach the payment screenshot and send it to $adminWhatsAppNumber.'
                    : 'WhatsApp opened with the order details. Send the payment screenshot to $adminWhatsAppNumber.')
              : 'Could not open WhatsApp. Message $adminWhatsAppNumber.',
        );
  }

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: BfcColors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: BfcColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'UNPAID — PAYMENT NOT VERIFIED',
            style: TextStyle(
              color: BfcColors.orange,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Enter the transaction ID, or send the payment screenshot on WhatsApp.',
          ),
          const SizedBox(height: 10),
          Text(
            'Paid to $adminPaymentNumber via $_providerName',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _txn,
            decoration: const InputDecoration(
              labelText: 'Transaction ID',
              hintText: 'Enter the wallet transaction ID',
            ),
            onChanged: ref.read(appControllerProvider.notifier).updateTxnRef,
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: order.dbOrderUuid == null
                  ? null
                  : () => ref
                        .read(appControllerProvider.notifier)
                        .submitPaymentProof(order.dbOrderUuid!),
              child: const Text('Submit transaction ID'),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _pickScreenshot,
              icon: const Icon(Icons.image_outlined),
              label: Text(
                _screenshotPath == null
                    ? 'Attach payment screenshot'
                    : 'Payment screenshot attached',
              ),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF25D366),
                foregroundColor: Colors.white,
              ),
              onPressed: _sending ? null : _sendWhatsApp,
              icon: Image.asset(
                'assets/payments/whatsapp.png',
                width: 22,
                height: 22,
              ),
              label: Text(
                _sending ? 'Opening WhatsApp…' : 'Send screenshot on WhatsApp',
              ),
            ),
          ),
        ],
      ),
    );
  }
}
