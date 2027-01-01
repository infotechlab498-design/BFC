import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/payments/checkout_payment_accounts.dart';
import '../../core/payments/external_payment_launcher.dart';
import '../../core/theme/bfc_colors.dart';
import '../../core/widgets/payment_provider_logo.dart';
import '../../domain/models/bfc_models.dart';
import '../../state/app_controller.dart';

class CheckoutWalletOptions extends ConsumerWidget {
  const CheckoutWalletOptions({
    super.key,
    required this.accounts,
    required this.selectedProvider,
    this.launchOnTap = true,
    this.launcher,
  });

  final List<PaymentAccount> accounts;
  final String? selectedProvider;
  final bool launchOnTap;
  final ExternalPaymentLauncher? launcher;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wallets = checkoutVisiblePaymentAccounts(accounts)
        .where(
          (account) => const {
            'JAZZCASH',
            'EASYPAISA',
            'NAYAPAY',
          }.contains(account.providerId),
        )
        .toList();
    final selected = selectedProvider ?? wallets.first.providerId;
    final paymentLauncher = launcher ?? ExternalPaymentLauncher();
    final compact = MediaQuery.sizeOf(context).width < 360;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Pay to BFC Admin',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: BfcColors.charcoal,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: BfcColors.background,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: BfcColors.border),
          ),
          child: Flex(
            direction: compact ? Axis.vertical : Axis.horizontal,
            crossAxisAlignment: compact
                ? CrossAxisAlignment.stretch
                : CrossAxisAlignment.center,
            children: [
              const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Admin number',
                      style: TextStyle(
                        color: BfcColors.mutedText,
                        fontSize: 12,
                      ),
                    ),
                    Text(
                      adminPaymentNumber,
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: BfcColors.charcoal,
                      ),
                    ),
                  ],
                ),
              if (!compact) const Spacer(),
              if (compact) const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () async {
                  final copied = await paymentLauncher.copyNumber(
                    adminPaymentNumber,
                  );
                  ref
                      .read(appControllerProvider.notifier)
                      .showMessage(
                        copied
                            ? 'Admin number $adminPaymentNumber copied.'
                            : 'Could not copy the admin number.',
                      );
                },
                icon: const Icon(Icons.copy, size: 16),
                label: const Text('Copy'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          'Copy the number, tap a wallet icon to open that app, pay the amount, then Place Order.',
          style: TextStyle(color: BfcColors.mutedText, fontSize: 12),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            for (var i = 0; i < wallets.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: _WalletIconButton(
                  account: wallets[i],
                  selected: wallets[i].providerId == selected,
                  onTap: () async {
                    ref
                        .read(appControllerProvider.notifier)
                        .selectPaymentProvider(wallets[i].providerId);
                    await paymentLauncher.copyNumber(adminPaymentNumber);
                    if (!launchOnTap) {
                      ref
                          .read(appControllerProvider.notifier)
                          .showMessage(
                            '${wallets[i].displayTitle} selected. Admin number copied.',
                          );
                      return;
                    }
                    final error = await paymentLauncher.launchProvider(
                      wallets[i].providerId,
                    );
                    ref
                        .read(appControllerProvider.notifier)
                        .showMessage(
                          error ??
                              '${wallets[i].displayTitle} opened. Paste $adminPaymentNumber and pay, then return to Place Order.',
                        );
                  },
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _WalletIconButton extends StatelessWidget {
  const _WalletIconButton({
    required this.account,
    required this.selected,
    required this.onTap,
  });

  final PaymentAccount account;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        decoration: BoxDecoration(
          color: selected ? BfcColors.redSoft : BfcColors.background,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? BfcColors.red : BfcColors.border,
          ),
        ),
        child: Column(
          children: [
            FittedBox(
              fit: BoxFit.contain,
              child: PaymentProviderLogo(
                providerId: account.providerId,
                height: 36,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              account.displayTitle,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 12,
                color: BfcColors.charcoal,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
