import '../../domain/models/bfc_models.dart';

const defaultCheckoutWallets = <PaymentAccount>[
  PaymentAccount(providerId: 'JAZZCASH', displayTitle: 'JazzCash'),
  PaymentAccount(providerId: 'EASYPAISA', displayTitle: 'Easypaisa'),
  PaymentAccount(providerId: 'NAYAPAY', displayTitle: 'NayaPay'),
];

String paymentAccountField(Map<dynamic, dynamic> row, List<String> keys) {
  for (final key in keys) {
    final value = '${row[key] ?? ''}'.trim();
    if (value.isNotEmpty && value != 'null') return value;
  }
  return '';
}

PaymentAccount paymentAccountFromRow(Map<dynamic, dynamic> row) {
  final providerId = paymentAccountField(row, const [
    'provider',
    'provider_id',
    'id',
  ]).toUpperCase();
  final displayTitle = paymentAccountField(row, const [
    'display_name',
    'display_title',
    'displayTitle',
  ]);
  return PaymentAccount(
    providerId: providerId,
    displayTitle: displayTitle.isEmpty ? providerId : displayTitle,
    accountTitle: paymentAccountField(row, const [
      'account_title',
      'accountTitle',
    ]),
    accountNumber: paymentAccountField(row, const [
      'account_number',
      'accountNumber',
    ]),
    iban: paymentAccountField(row, const ['iban']),
    isEnabled: row['is_enabled'] != false && row['isEnabled'] != false,
  );
}

List<PaymentAccount> checkoutVisiblePaymentAccounts(List<PaymentAccount> live) {
  final byId = <String, PaymentAccount>{
    for (final account in live)
      if (account.providerId.trim().isNotEmpty)
        account.providerId.trim().toUpperCase(): account,
  };
  return [
    for (final fallback in defaultCheckoutWallets)
      byId.remove(fallback.providerId) ?? fallback,
    ...byId.values.where((account) => account.isEnabled),
  ];
}

String checkoutWalletSubtitle(PaymentAccount account) {
  final details = [
    if (account.accountTitle.trim().isNotEmpty) account.accountTitle.trim(),
    if (account.accountNumber.trim().isNotEmpty) account.accountNumber.trim(),
  ].join(' · ');
  if (details.isNotEmpty) return details;
  return 'Pay with ${account.displayTitle} after placing the order.';
}
