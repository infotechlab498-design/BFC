import 'package:flutter/material.dart';

import '../theme/bfc_colors.dart';

class PaymentProviderLogo extends StatelessWidget {
  const PaymentProviderLogo({
    super.key,
    required this.providerId,
    this.height = 28,
  });

  final String providerId;
  final double height;

  static String? assetFor(String providerId) {
    switch (providerId.trim().toUpperCase()) {
      case 'JAZZCASH':
      case 'JAZZ CASH':
        return 'assets/payments/jazzcash.png';
      case 'EASYPAISA':
      case 'EASY PAISA':
        return 'assets/payments/easypaisa.png';
      case 'NAYAPAY':
      case 'NAYA PAY':
        return 'assets/payments/nayapay.png';
      default:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final asset = assetFor(providerId);
    if (asset == null) {
      return CircleAvatar(
        radius: height / 2,
        backgroundColor: BfcColors.redSoft,
        child: Text(
          providerId.isEmpty ? '?' : providerId.substring(0, 1).toUpperCase(),
          style: const TextStyle(
            color: BfcColors.red,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
    }
    return SizedBox(
      height: height,
      width: height * 2.6,
      child: Image.asset(
        asset,
        height: height,
        fit: BoxFit.contain,
        alignment: Alignment.centerLeft,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, _, _) => const Icon(
          Icons.account_balance_wallet_outlined,
          color: BfcColors.red,
        ),
      ),
    );
  }
}
